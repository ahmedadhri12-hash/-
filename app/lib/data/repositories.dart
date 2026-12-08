// Firestore access for the whole app. Every write goes through one WriteBatch
// that also writes a `history/{collection}_{id}_{version}` snapshot. Nothing is
// ever deleted: cancel = status 'cancelled'. DateTime <-> Timestamp conversion
// happens here only.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/models.dart';
import 'firestore_paths.dart';

class DuplicateFarmerNumber implements Exception {
  final int number;
  const DuplicateFarmerNumber(this.number);
  @override
  String toString() => 'DuplicateFarmerNumber($number)';
}

typedef _Json = Map<String, dynamic>;

/// One version of a doc, from `history/`.
class HistoryEntry {
  final int version;
  final String by;
  final DateTime? at;
  final Map<String, dynamic> data;
  const HistoryEntry({
    required this.version,
    required this.by,
    required this.at,
    required this.data,
  });
}

/// Collections whose docs carry version/status and may be cancelled.
const _versioned = {
  Paths.movements,
  Paths.movementPrices,
  Paths.payments,
  Paths.expenses,
  Paths.farmers,
  Paths.buyers,
  Paths.photos,
};

const _metaKeys = ['createdBy', 'createdAt', 'seasonId', 'status'];

class AgencyRepository {
  final FirebaseFirestore db;
  final String uid;
  final String seasonId;
  AgencyRepository(this.db, this.uid, {required this.seasonId});

  final _errors = StreamController<Object>.broadcast();

  /// Failures of write batches (e.g. rejected by rules on sync). Writes are
  /// never awaited for server acknowledgement so they work offline.
  Stream<Object> get writeErrors => _errors.stream;

  void dispose() {
    _errors.close();
    _priceHub?.close();
    _priceSub?.cancel();
  }

  CollectionReference<_Json> _col(String name) => db.collection(name);

  /// Starts the commit without waiting for the server.
  void _commit(WriteBatch b) {
    b.commit().catchError((Object e) {
      if (!_errors.isClosed) _errors.add(e);
    });
  }

  // ---------------------------------------------------------------- encoding

  static Object? _encode(Object? v) {
    if (v is DateTime) return Timestamp.fromDate(v);
    if (v is Map) {
      return {for (final e in v.entries) e.key as String: _encode(e.value)};
    }
    if (v is List) return v.map(_encode).toList();
    return v;
  }

  static Object? _decode(Object? v) {
    if (v is Timestamp) return v.toDate();
    if (v is Map) {
      return {for (final e in v.entries) e.key as String: _decode(e.value)};
    }
    if (v is List) return v.map(_decode).toList();
    return v;
  }

  /// Model map -> stored map: no id; DateTime -> Timestamp. Nulls are dropped
  /// unless [keepNulls] (updates: a null clears the stored field).
  static _Json _stored(_Json modelMap, {bool keepNulls = false}) {
    final out = <String, dynamic>{};
    modelMap.forEach((k, v) {
      if (k == 'id' || k == 'movementId') return;
      if (v == null && !keepNulls) return;
      out[k] = _encode(v);
    });
    return out;
  }

  static _Json _read(String id, _Json data) => {
    ..._decode(data) as _Json,
    'id': id,
  };

  // --------------------------------------------------------------- streams

  Stream<List<T>> _list<T>(String col, T Function(_Json) from) =>
      _col(col)
          .snapshots()
          .map((s) => s.docs.map((d) => from(_read(d.id, d.data()))).toList());

  Stream<List<Farmer>> farmers() => _list(Paths.farmers, Farmer.fromMap);
  Stream<List<Buyer>> buyers() => _list(Paths.buyers, Buyer.fromMap);
  Stream<List<Movement>> movements() =>
      _list(Paths.movements, Movement.fromMap);
  Stream<List<Payment>> payments() => _list(Paths.payments, Payment.fromMap);
  Stream<List<Expense>> expenses() => _list(Paths.expenses, Expense.fromMap);

  /// Farmer numbers ever used (the create-only guard docs). Listening keeps the
  /// collection cached for offline duplicate checks.
  Stream<Set<int>> takenNumbers() => _col(Paths.farmerNumbers).snapshots().map(
    (s) => {
      for (final d in s.docs)
        if (int.tryParse(d.id) != null) int.parse(d.id),
    },
  );

  /// number -> farmerId from the guard docs. A farmer whose own id is not the
  /// holder of their number lost the race on sync (duplicate number).
  Stream<Map<int, String>> numberOwners() =>
      _col(Paths.farmerNumbers).snapshots().map(
        (s) => {
          for (final d in s.docs)
            if (int.tryParse(d.id) != null)
              int.parse(d.id): (d.data()['farmerId'] as String?) ?? '',
        },
      );

  // One shared Firestore listener on movementPrices for both price streams.
  StreamController<QuerySnapshot<_Json>>? _priceHub;
  StreamSubscription<QuerySnapshot<_Json>>? _priceSub;
  QuerySnapshot<_Json>? _priceLast;

  Stream<QuerySnapshot<_Json>> _priceSnaps() async* {
    if (_priceHub == null) {
      final hub = StreamController<QuerySnapshot<_Json>>.broadcast();
      _priceHub = hub;
      _priceSub = _col(Paths.movementPrices).snapshots().listen((s) {
        _priceLast = s;
        hub.add(s);
      }, onError: hub.addError);
    }
    final buffer = StreamController<QuerySnapshot<_Json>>();
    final sub = _priceHub!.stream.listen(buffer.add, onError: buffer.addError);
    try {
      if (_priceLast != null) yield _priceLast!;
      yield* buffer.stream;
    } finally {
      await sub.cancel();
      unawaited(buffer.close());
    }
  }

  Stream<Map<String, DeliveryPrice>> deliveryPrices() => _priceSnaps().map(
    (s) => {
      for (final d in s.docs)
        if (d.data().containsKey('buyPriceMillimesPerKg'))
          d.id: DeliveryPrice.fromMap({
            ..._read(d.id, d.data()),
            'movementId': d.id,
          }),
    },
  );

  Stream<Map<String, ShipmentPrice>> shipmentPrices() => _priceSnaps().map(
    (s) => {
      for (final d in s.docs)
        if (d.data().containsKey('factoryWeightGrams') ||
            d.data().containsKey('saleLines'))
          d.id: ShipmentPrice.fromMap({
            'factoryWeightGrams': 0,
            ..._read(d.id, d.data()),
            'movementId': d.id,
          }),
    },
  );

  /// All versions of `collection/id`, newest first (owner only: the rules
  /// forbid workers to read history).
  Stream<List<HistoryEntry>> history(String collection, String id) =>
      _col(Paths.history)
          .where('path', isEqualTo: '$collection/$id')
          .snapshots()
          .map((s) {
            final list = [
              for (final d in s.docs)
                HistoryEntry(
                  version: (d.data()['version'] as int?) ?? 0,
                  by: (d.data()['by'] as String?) ?? '',
                  at: _decode(d.data()['at']) as DateTime?,
                  data: Map<String, dynamic>.from(
                    _decode(d.data()['data']) as Map? ?? const {},
                  ),
                ),
            ]..sort((a, b) => b.version.compareTo(a.version));
            return list;
          });

  Stream<AppSettings> settings() => _col(Paths.settings)
      .doc(Paths.settingsDocId)
      .snapshots()
      .map(
        (d) => d.exists
            ? AppSettings.fromMap(_read(d.id, d.data()!))
            : const AppSettings(),
      );

  // ---------------------------------------------------------------- helpers

  /// Local-first read for edits: cache, then server with a short timeout.
  /// Null when the doc is unknown.
  Future<_Json?> _currentOrNull(String collection, String id) async {
    final ref = _col(collection).doc(id);
    try {
      final s = await ref.get(const GetOptions(source: Source.cache));
      if (s.exists) return s.data();
    } catch (_) {}
    try {
      final s = await ref.get().timeout(const Duration(seconds: 5));
      if (s.exists) return s.data();
    } catch (_) {}
    return null;
  }

  Future<_Json> _current(String collection, String id) async =>
      await _currentOrNull(collection, id) ??
      (throw StateError(
        '$collection/$id is not available locally or on the server',
      ));

  /// Unknown (cache miss / offline) counts as free; the create-only
  /// farmerNumbers rule enforces uniqueness on sync.
  Future<void> _assertNumberFree(int number) async {
    const cache = GetOptions(source: Source.cache);
    try {
      if ((await _col(Paths.farmerNumbers).doc('$number').get(cache)).exists) {
        throw DuplicateFarmerNumber(number);
      }
    } on FirebaseException catch (_) {}
    try {
      final q = await _col(Paths.farmers)
          .where('number', isEqualTo: number)
          .get(cache);
      if (q.docs.isNotEmpty) throw DuplicateFarmerNumber(number);
    } on FirebaseException catch (_) {}
  }

  Map<String, dynamic> _meta({String? seasonIdOverride}) => {
    'createdBy': uid,
    'createdAt': FieldValue.serverTimestamp(),
    'seasonId': seasonIdOverride ?? seasonId,
    'status': 'active',
  };

  void _history(
    WriteBatch b,
    String collection,
    String id,
    int version,
    _Json snapshot,
  ) {
    final clean = {...snapshot}..remove('createdAt');
    b.set(_col(Paths.history).doc(Paths.historyId(collection, id, version)), {
      'path': '$collection/$id',
      'version': version,
      'data': clean,
      'by': uid,
      'at': FieldValue.serverTimestamp(),
    });
  }

  /// Creates a new doc at version 1 plus its history doc.
  void _create(
    WriteBatch b,
    String collection,
    String id,
    _Json fields, {
    String? seasonIdOverride,
  }) {
    final data = {
      ...fields,
      ..._meta(seasonIdOverride: seasonIdOverride),
      'version': 1,
    };
    b.set(_col(collection).doc(id), data);
    _history(b, collection, id, 1, data);
  }

  /// Writes the doc as (stored version + 1): meta from the current doc, the
  /// rest from current + [changes] (null value = field removed), or only
  /// [changes] when [replace]. The history snapshot is the same map.
  /// createdAt is never written: it is immutable under the security rules,
  /// and a doc created offline reads it back as null (pending server time),
  /// so the edit is an update of every other field (dropped ones deleted).
  /// Commits unless [into] is given (the caller commits then).
  Future<void> _amend(
    String collection,
    String id,
    _Json changes, {
    bool replace = false,
    WriteBatch? into,
  }) async {
    final current = await _current(collection, id);
    final next = ((current['version'] as int?) ?? 1) + 1;
    final doc = <String, dynamic>{};
    if (!replace) doc.addAll(current);
    for (final k in _metaKeys) {
      if (current.containsKey(k)) doc[k] = current[k];
    }
    changes.forEach((k, v) => v == null ? doc.remove(k) : doc[k] = v);
    doc
      ..remove('createdAt')
      ..['version'] = next;
    final b = into ?? db.batch();
    b.update(_col(collection).doc(id), {
      for (final k in current.keys)
        if (k != 'createdAt' && !doc.containsKey(k)) k: FieldValue.delete(),
      ...doc,
    });
    _history(b, collection, id, next, doc);
    if (into == null) _commit(b);
  }

  // --------------------------------------------------------------- farmers

  Future<String> addFarmer({
    required int number,
    required String name,
    String? phone,
  }) async {
    await _assertNumberFree(number);
    final ref = _col(Paths.farmers).doc();
    final b = db.batch();
    _create(b, Paths.farmers, ref.id, {
      'number': number,
      'name': name,
      'phone': phone ?? '',
    });
    b.set(_col(Paths.farmerNumbers).doc('$number'), {
      'farmerId': ref.id,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    _commit(b);
    return ref.id;
  }

  /// The old farmerNumbers doc stays (rules forbid delete).
  Future<void> changeFarmerNumber(String farmerId, int newNumber) async {
    await _assertNumberFree(newNumber);
    final b = db.batch();
    b.set(_col(Paths.farmerNumbers).doc('$newNumber'), {
      'farmerId': farmerId,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await _amend(Paths.farmers, farmerId, {'number': newNumber}, into: b);
    _commit(b);
  }

  /// Name and phone only; use [changeFarmerNumber] for the number.
  Future<void> updateFarmer(String id, {String? name, String? phone}) =>
      _amend(Paths.farmers, id, {'name': ?name, 'phone': ?phone});

  // ---------------------------------------------------------------- buyers

  Future<String> addBuyer(Buyer buyer) async {
    final ref = _col(Paths.buyers).doc();
    final b = db.batch();
    _create(b, Paths.buyers, ref.id, _stored(buyer.toMap()));
    _commit(b);
    return ref.id;
  }

  Future<void> updateBuyer(Buyer buyer) => _amend(Paths.buyers, buyer.id, {
    'type': buyer.type.name,
    'name': buyer.name,
    'phone': buyer.phone,
    'address': buyer.address,
  });

  // ------------------------------------------------------------- movements

  /// Identity/meta fields of [m] (id, createdBy, seasonId, status, version) are
  /// replaced by the repository's own.
  Future<String> addMovement(Movement m, {DeliveryPrice? price}) async {
    final ref = _col(Paths.movements).doc();
    final b = db.batch();
    _create(b, Paths.movements, ref.id, _movementFields(m));
    if (price != null) {
      _create(b, Paths.movementPrices, ref.id, _stored(price.toMap()));
    }
    _commit(b);
    return ref.id;
  }

  static _Json _movementFields(Movement m, {bool keepNulls = false}) =>
      _stored(m.toMap(), keepNulls: keepNulls)
        ..remove('createdBy')
        ..remove('seasonId')
        ..remove('status')
        ..remove('version');

  /// The doc becomes (stored version + 1); [m.version] is not trusted. Null
  /// optional fields of [m] are removed from the doc.
  Future<void> updateMovement(Movement m) =>
      _amend(Paths.movements, m.id, _movementFields(m, keepNulls: true));

  /// [price] is a [DeliveryPrice] or a [ShipmentPrice]; stored at
  /// movementPrices/{movementId}: v1, or the whole doc replaced at version + 1.
  Future<void> setPrice(String movementId, Object price) async {
    final _Json fields;
    if (price is DeliveryPrice) {
      fields = _stored(price.toMap());
    } else if (price is ShipmentPrice) {
      fields = _stored(price.toMap());
    } else {
      throw ArgumentError('price must be DeliveryPrice or ShipmentPrice');
    }
    if (await _currentOrNull(Paths.movementPrices, movementId) != null) {
      await _amend(Paths.movementPrices, movementId, fields, replace: true);
    } else {
      final b = db.batch();
      _create(b, Paths.movementPrices, movementId, fields);
      _commit(b);
    }
  }

  // -------------------------------------------------- payments and expenses

  Future<String> addPayment(Payment p) async {
    final ref = _col(Paths.payments).doc();
    final b = db.batch();
    _create(
      b,
      Paths.payments,
      ref.id,
      _stored(p.toMap())
        ..remove('status')
        ..remove('seasonId'),
    );
    _commit(b);
    return ref.id;
  }

  Future<String> addExpense(Expense e) async {
    final ref = _col(Paths.expenses).doc();
    final b = db.batch();
    _create(
      b,
      Paths.expenses,
      ref.id,
      _stored(e.toMap())
        ..remove('status')
        ..remove('seasonId'),
    );
    _commit(b);
    return ref.id;
  }

  Future<void> updatePayment(Payment p) => _amend(Paths.payments, p.id, {
    'direction': p.direction.name,
    'partyId': p.partyId,
    'amountMillimes': p.amountMillimes,
    'date': Timestamp.fromDate(p.date),
    'note': p.note,
  });

  Future<void> updateExpense(Expense e) => _amend(Paths.expenses, e.id, {
    'category': e.category,
    'amountMillimes': e.amountMillimes,
    'date': Timestamp.fromDate(e.date),
    'note': e.note,
    'truckMovementId': e.truckMovementId,
  });

  // ---------------------------------------------------------------- cancel

  /// Same as an update with status 'cancelled'; the doc is kept. The new
  /// version is the stored version + 1 ([currentVersion] is informational).
  Future<void> cancel(String collection, String id, int currentVersion) {
    if (!_versioned.contains(collection)) {
      throw ArgumentError.value(
        collection,
        'collection',
        'not a cancellable collection',
      );
    }
    return _amend(collection, id, {'status': 'cancelled'});
  }

  // -------------------------------------------------------------- settings

  /// settings/app is created by owner setup, never here.
  Future<void> _amendSettings(
    _Json Function(AppSettings current) change,
  ) async {
    final cur = await _current(Paths.settings, Paths.settingsDocId);
    await _amend(
      Paths.settings,
      Paths.settingsDocId,
      change(AppSettings.fromMap(_read(Paths.settingsDocId, cur))),
    );
  }

  Future<void> addVariety(String name) => _amendSettings(
    (s) => {
      'varieties': s.varieties.contains(name)
          ? s.varieties
          : [...s.varieties, name],
    },
  );

  Future<void> addExpenseCategory(String name) => _amendSettings(
    (s) => {
      'expenseCategories': s.expenseCategories.contains(name)
          ? s.expenseCategories
          : [...s.expenseCategories, name],
    },
  );

  Future<void> setOverdueDays(int days) =>
      _amendSettings((_) => {'overdueDays': days});

  /// Opens ([pending] true) or closes (false) the self-signup window of a
  /// worker username: a versioned edit of settings/app. Unlike the other
  /// writes this one WAITS for the server: the worker's signup is checked by
  /// the rules against the committed flag, so it needs a connection.
  Future<void> setWorkerPending(String username, bool pending) async {
    final b = db.batch();
    final cur = await _current(Paths.settings, Paths.settingsDocId);
    final map = {
      for (final e in ((cur['pendingWorkers'] as Map?) ?? const {}).entries)
        e.key as String: e.value,
    };
    if (pending) {
      map[username] = true;
    } else {
      map.remove(username);
    }
    await _amend(Paths.settings, Paths.settingsDocId, {
      'pendingWorkers': map,
    }, into: b);
    if (!pending) {
      // Workaround for fake_cloud_firestore only: it merges nested maps on
      // update, so the whole-map replacement above would not drop the key.
      // Redundant on real Firestore (the map was already replaced).
      b.update(_col(Paths.settings).doc(Paths.settingsDocId), {
        FieldPath(['pendingWorkers', username]): FieldValue.delete(),
      });
    }
    await b.commit();
  }

  // ---------------------------------------------------------------- seasons

  /// Creates season [id] (version 1 + history). Its own seasonId is [id].
  /// Used by owner setup, which is online-only, so this waits for the server
  /// and throws on rejection (unlike the offline-first writes above).
  Future<void> createSeason({
    required String id,
    required String name,
    required DateTime startDate,
  }) {
    final b = db.batch();
    _create(b, Paths.seasons, id, {
      'name': name,
      'startDate': Timestamp.fromDate(startDate),
    }, seasonIdOverride: id);
    return b.commit();
  }
}
