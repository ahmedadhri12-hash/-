// Firestore access for the whole app. Every write goes through one WriteBatch
// that also writes a `history/{collection}_{id}_{version}` snapshot. Nothing is
// ever deleted: cancel = status 'cancelled'. DateTime <-> Timestamp conversion
// happens here only.
import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/models.dart';
import '../domain/staff.dart';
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

/// A photo's metadata with its small thumbnail (the full image lives in
/// `photoData/{id}` and is loaded only by the viewer).
class PhotoThumb {
  final Photo photo;
  final Uint8List thumb;
  const PhotoThumb(this.photo, this.thumb);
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
  Paths.staff,
  Paths.staffRates,
  Paths.attendance,
  Paths.advances,
  Paths.buyerPrices,
};

const _metaKeys = ['createdBy', 'createdAt', 'seasonId', 'status'];

/// Computes an edit's field changes from the doc it is applied to (so a
/// retry after a conflict recomputes them from the server's version).
typedef _Changes = _Json Function(_Json current);

/// An edit of one doc not yet confirmed by the server.
class _PendingAmend {
  _PendingAmend(
    this.changesFor, {
    this.replace = false,
    this.extras,
    this.extrasKey,
  });
  final _Changes changesFor;
  final bool replace;

  /// Other writes of the same batch (e.g. a guard doc), replayed on retry.
  final void Function(WriteBatch b)? extras;

  /// Replays keep only the newest [extras] per key (e.g. one number guard:
  /// a stale one would fail the rules).
  final String? extrasKey;

  /// Rejected by the server and not yet re-applied: the next edit of the
  /// same doc carries it.
  bool rejected = false;
}

class AgencyRepository {
  final FirebaseFirestore db;
  final String uid;
  final String seasonId;

  /// [commitBatch] replaces `WriteBatch.commit` and [readServer] the
  /// server read of a doc after a rejection (tests inject failures/delays).
  AgencyRepository(
    this.db,
    this.uid, {
    required this.seasonId,
    Future<void> Function(WriteBatch b)? commitBatch,
    this.readServer,
  }) : _commitBatch = commitBatch ?? ((b) => b.commit());

  final Future<void> Function(WriteBatch b) _commitBatch;
  final Future<Map<String, dynamic>?> Function(String collection, String id)?
  readServer;

  /// How many times an edit rejected because another phone edited the same
  /// doc first is re-applied on top of the server's version.
  static const maxConflictRetries = 3;

  final _errors = StreamController<Object>.broadcast();
  bool _disposed = false;

  /// Unconfirmed edits per doc path, oldest first.
  final _pending = <String, List<_PendingAmend>>{};

  /// Failures of write batches (e.g. rejected by rules on sync). Writes are
  /// never awaited for server acknowledgement so they work offline.
  Stream<Object> get writeErrors => _errors.stream;

  void dispose() {
    _disposed = true;
    _pending.clear();
    _errors.close();
    _priceHub?.close();
    _priceSub?.cancel();
  }

  CollectionReference<_Json> _col(String name) => db.collection(name);

  void _report(Object e) {
    if (!_errors.isClosed) _errors.add(e);
  }

  /// Starts the commit without waiting for the server.
  void _commit(WriteBatch b) {
    _commitBatch(b).catchError(_report);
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
  Stream<List<Staff>> staff() => _list(Paths.staff, Staff.fromMap);
  Stream<List<Attendance>> attendance() =>
      _list(Paths.attendance, Attendance.fromMap);
  Stream<List<Advance>> advances() => _list(Paths.advances, Advance.fromMap);

  /// Agreed price per kg (millimes) by grade, by buyer id; owner only.
  Stream<Map<String, Map<String, int>>> buyerPrices() =>
      _col(Paths.buyerPrices).snapshots().map(
        (s) => {
          for (final d in s.docs)
            if (d.data()['status'] != 'cancelled')
              d.id: {
                for (final l in (d.data()['lines'] as List?) ?? const [])
                  (l as Map)['variety'] as String:
                      (l['priceMillimesPerKg'] as int?) ?? 0,
              },
        },
      );

  /// Day rate (millimes) by staff id; owner only.
  Stream<Map<String, int>> staffRates() => _col(Paths.staffRates)
      .snapshots()
      .map(
        (s) => {
          for (final d in s.docs)
            if (d.data()['status'] != 'cancelled')
              d.id: (d.data()['dayRateMillimes'] as int?) ?? 0,
        },
      );

  /// Thumbnails of one party's photos (or one truck's), newest first. The
  /// rules let a worker read only their own photos, and a query is allowed
  /// only if every possible result is: so [ownOnly] (workers) adds the
  /// `createdBy == uid` filter, or the listener is denied.
  Stream<List<PhotoThumb>> photos(
    PhotoPartyType partyType,
    String partyId, {
    String? movementId,
    required bool ownOnly,
  }) {
    Query<_Json> q = _col(Paths.photos)
        .where('partyType', isEqualTo: partyType.name)
        .where('partyId', isEqualTo: partyId);
    if (movementId != null) q = q.where('movementId', isEqualTo: movementId);
    if (ownOnly) q = q.where('createdBy', isEqualTo: uid);
    return q.snapshots().map((s) {
      final list = [
        for (final d in s.docs)
          PhotoThumb(
            Photo.fromMap(_read(d.id, d.data())),
            _bytes(d.data()['thumb']),
          ),
      ]..sort((a, b) => b.photo.date.compareTo(a.photo.date));
      return list;
    });
  }

  static Uint8List _bytes(Object? v) =>
      v is Blob ? v.bytes : (v is Uint8List ? v : Uint8List(0));

  /// One photo's metadata (null when unknown). Single-doc get: allowed for a
  /// worker on their own photo.
  Future<Photo?> photo(String id) async {
    final d = await _col(Paths.photos).doc(id).get();
    return d.exists ? Photo.fromMap(_read(d.id, d.data()!)) : null;
  }

  /// The full JPEG of a photo, loaded only when it is opened.
  Future<Uint8List?> photoJpeg(String id) async {
    final d = await _col(Paths.photoData).doc(id).get();
    return d.exists ? _bytes(d.data()!['jpeg']) : null;
  }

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

  static int _versionOf(_Json doc) => (doc['version'] as int?) ?? 1;

  /// Writes `collection/id` as ([current] version + 1) with [amends] applied
  /// in order: each keeps the meta fields of [current] and takes the rest
  /// from the doc so far + its changes (null value = field removed), or only
  /// its changes when `replace`. The history snapshot is the same map.
  /// createdAt is never written: it is immutable under the security rules,
  /// and a doc created offline reads it back as null (pending server time),
  /// so the edit is an update of every other field (dropped ones deleted).
  void _writeAmend(
    WriteBatch b,
    String collection,
    String id,
    _Json current,
    List<_PendingAmend> amends,
  ) {
    var doc = <String, dynamic>{...current};
    for (final a in amends) {
      final changes = a.changesFor(doc);
      final next = <String, dynamic>{if (!a.replace) ...doc};
      for (final k in _metaKeys) {
        if (current.containsKey(k)) next[k] = current[k];
      }
      changes.forEach((k, v) => v == null ? next.remove(k) : next[k] = v);
      doc = next;
    }
    final version = _versionOf(current) + 1;
    doc
      ..remove('createdAt')
      ..['version'] = version;
    b.update(_col(collection).doc(id), {
      for (final k in current.keys)
        if (k != 'createdAt' && !doc.containsKey(k)) k: FieldValue.delete(),
      ...doc,
    });
    _history(b, collection, id, version, doc);
  }

  /// Edits a doc as (stored version + 1) with [changes] (see [_writeAmend])
  /// plus [extras] in the same batch; the commit is not awaited.
  Future<void> _amend(
    String collection,
    String id,
    _Json changes, {
    bool replace = false,
    void Function(WriteBatch b)? extras,
    String? extrasKey,
  }) => _amendWith(
    collection,
    id,
    (_) => changes,
    replace: replace,
    extras: extras,
    extrasKey: extrasKey,
  );

  /// Like [_amend], with changes computed from the doc they apply to.
  ///
  /// Two phones editing the same doc offline both write version N+1; the
  /// rules reject the later one on sync. The owner's rule is last writer
  /// wins with both versions in history, so a rejected edit is re-applied
  /// (its changes recomputed) on top of the server's version as version + 1
  /// with its own history doc, up to [maxConflictRetries] times; only then
  /// is the failure reported on [writeErrors].
  Future<void> _amendWith(
    String collection,
    String id,
    _Changes changesFor, {
    bool replace = false,
    void Function(WriteBatch b)? extras,
    String? extrasKey,
  }) async {
    final current = await _current(collection, id);
    final amend = _PendingAmend(
      changesFor,
      replace: replace,
      extras: extras,
      extrasKey: extrasKey,
    );
    final list = _pending.putIfAbsent('$collection/$id', () => []);
    // A rejected edit still being retried is no longer in the cache this
    // edit was built on: carry it, so it is not lost when this one wins.
    final amends = [...list.where((a) => a.rejected), amend];
    list.add(amend);
    final b = db.batch();
    _replayExtras(b, amends);
    _writeAmend(b, collection, id, current, amends);
    unawaited(
      _settle(collection, id, amend, _versionOf(current), _commitBatch(b)),
    );
  }

  static bool _isRejection(Object e) =>
      e is FirebaseException &&
      const {
        'permission-denied',
        'failed-precondition',
        'aborted',
        'already-exists',
      }.contains(e.code);

  bool _isNewest(String path, _PendingAmend amend) =>
      _pending[path]?.lastOrNull == amend;

  /// Writes the [extras] of [amends], only the newest one per key.
  static void _replayExtras(WriteBatch b, List<_PendingAmend> amends) {
    final byKey = <Object, void Function(WriteBatch)>{};
    for (final a in amends) {
      final e = a.extras;
      if (e != null) byKey[a.extrasKey ?? a] = e;
    }
    for (final e in byKey.values) {
      e(b);
    }
  }

  Future<_Json?> _serverDoc(String collection, String id) async {
    final read = readServer;
    if (read != null) return read(collection, id);
    final s = await _col(collection)
        .doc(id)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 10));
    return s.exists ? s.data() : null;
  }

  /// Waits for [commit] of [amend] (built on version [base]) and resolves a
  /// version conflict. A newer edit of the same doc from this phone was built
  /// on the local doc that already held this one, so while it is in flight
  /// this one is left to it; when it is confirmed (or retried) this one is
  /// too.
  Future<void> _settle(
    String collection,
    String id,
    _PendingAmend amend,
    int base,
    Future<void> commit,
  ) async {
    final path = '$collection/$id';
    Object? error;
    try {
      await commit;
    } catch (e) {
      error = e;
    }
    for (var i = 0; error != null && i < maxConflictRetries; i++) {
      if (_disposed || !_isRejection(error)) break;
      amend.rejected = true;
      if (!_isNewest(path, amend)) return;
      final _Json? server;
      try {
        server = await _serverDoc(collection, id);
      } catch (_) {
        break;
      }
      if (!_isNewest(path, amend)) return;
      final list = _pending[path]!;
      // Same version as when built: rejected for another reason.
      if (server == null || _versionOf(server) <= base) break;
      final amends = [...list];
      final b = db.batch();
      _replayExtras(b, amends);
      _writeAmend(b, collection, id, server, amends);
      base = _versionOf(server);
      try {
        await _commitBatch(b);
        error = null;
      } catch (e) {
        error = e;
      }
    }
    final list = _pending[path];
    if (list != null) {
      final at = list.indexOf(amend);
      if (at < 0 && error == null) return;
      if (at >= 0) list.removeRange(0, at + 1);
      if (list.isEmpty) _pending.remove(path);
    }
    if (error != null) _report(error);
  }

  // --------------------------------------------------------------- farmers

  Future<String> addFarmer({
    required int number,
    required String name,
    String? phone,
    Map<String, int> agreedPrices = const {},
  }) async {
    await _assertNumberFree(number);
    final ref = _col(Paths.farmers).doc();
    final b = db.batch();
    _create(b, Paths.farmers, ref.id, {
      'number': number,
      'name': name,
      'phone': phone ?? '',
      if (agreedPrices.isNotEmpty)
        'grades': Farmer.gradesToList(agreedPrices),
    });
    b.set(_col(Paths.farmerNumbers).doc('$number'), {
      'farmerId': ref.id,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    _commit(b);
    return ref.id;
  }

  /// Grades and agreed buy prices (owner); empty removes the field.
  Future<void> setFarmerGrades(String id, Map<String, int> agreedPrices) =>
      _amend(Paths.farmers, id, {
        'grades': agreedPrices.isEmpty
            ? null
            : Farmer.gradesToList(agreedPrices),
      });

  /// The old farmerNumbers doc stays (rules forbid delete).
  Future<void> changeFarmerNumber(String farmerId, int newNumber) async {
    await _assertNumberFree(newNumber);
    await _amend(
      Paths.farmers,
      farmerId,
      {'number': newNumber},
      extrasKey: 'farmerNumber',
      extras: (b) => b.set(_col(Paths.farmerNumbers).doc('$newNumber'), {
        'farmerId': farmerId,
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      }),
    );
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

  /// The grades [buyerId] takes, in the settings order the caller gives.
  Future<void> setBuyerVarieties(String buyerId, List<String> varieties) =>
      _amend(Paths.buyers, buyerId, {'varieties': varieties});

  /// Grams wanted per grade; zero entries are dropped, none removes the field.
  Future<void> setBuyerNeeds(String buyerId, Map<String, int> grams) {
    final needs = [
      for (final e in grams.entries)
        if (e.value > 0) {'variety': e.key, 'grams': e.value},
    ];
    return _amend(Paths.buyers, buyerId, {
      'needs': needs.isEmpty ? null : needs,
    });
  }

  /// How [buyerId]'s boxes look; an empty value removes the field.
  Future<void> setBuyerBoxSpec(String buyerId,
          {required String color, required String note}) =>
      _amend(Paths.buyers, buyerId, {
        'boxColor': color.isEmpty ? null : color,
        'boxNote': note.trim().isEmpty ? null : note.trim(),
      });

  /// The agreed price per kg (millimes) of each grade for [buyerId]; owner
  /// only, one doc per buyer (id = buyer id).
  Future<void> setBuyerPrices(String buyerId, Map<String, int> prices) async {
    final lines = [
      for (final e in prices.entries)
        if (e.value > 0) {'variety': e.key, 'priceMillimesPerKg': e.value},
    ];
    final cur = await _currentOrNull(Paths.buyerPrices, buyerId);
    if (cur == null) {
      final b = db.batch();
      _create(b, Paths.buyerPrices, buyerId, {'lines': lines});
      _commit(b);
    } else {
      await _amend(Paths.buyerPrices, buyerId, {'lines': lines});
    }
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
    'movementIds': p.movementIds.isEmpty ? null : p.movementIds,
  });

  Future<void> updateExpense(Expense e) => _amend(Paths.expenses, e.id, {
    'category': e.category,
    'amountMillimes': e.amountMillimes,
    'date': Timestamp.fromDate(e.date),
    'note': e.note,
    'truckMovementId': e.truckMovementId,
  });

  // ----------------------------------------------------------------- staff

  Future<String> addStaff({required String name, String phone = ''}) async {
    final ref = _col(Paths.staff).doc();
    final b = db.batch();
    _create(b, Paths.staff, ref.id, {
      'name': name.trim(),
      'phone': phone.trim(),
    });
    _commit(b);
    return ref.id;
  }

  Future<void> updateStaff(Staff s) => _amend(Paths.staff, s.id, {
    'name': s.name.trim(),
    'phone': s.phone.trim(),
  });

  /// Sets the day rate of [staffId] (doc id = staff id).
  Future<void> setStaffRate(String staffId, int dayRateMillimes) async {
    if (dayRateMillimes < 0) {
      throw ArgumentError.value(dayRateMillimes, 'dayRateMillimes');
    }
    final cur = await _currentOrNull(Paths.staffRates, staffId);
    if (cur == null) {
      final b = db.batch();
      _create(b, Paths.staffRates, staffId, {
        'dayRateMillimes': dayRateMillimes,
      });
      _commit(b);
    } else {
      await _amend(Paths.staffRates, staffId, {
        'dayRateMillimes': dayRateMillimes,
      });
    }
  }

  /// A shift starting at [at] (now by default).
  Future<String> checkIn(String staffId, {DateTime? at}) async {
    final ref = _col(Paths.attendance).doc();
    final b = db.batch();
    _create(b, Paths.attendance, ref.id, {
      'staffId': staffId,
      'inAt': Timestamp.fromDate(at ?? DateTime.now()),
    });
    _commit(b);
    return ref.id;
  }

  /// Sets the in and out times of a shift (out null = still working).
  Future<void> setShiftTimes(String id, DateTime inAt, DateTime? outAt) =>
      _amend(Paths.attendance, id, {
        'inAt': Timestamp.fromDate(inAt),
        'outAt': outAt == null ? null : Timestamp.fromDate(outAt),
      });

  /// The advance and, in the same batch, its expense (money out that day).
  Future<String> addAdvance(Advance a, {String staffName = ''}) async {
    final ref = _col(Paths.advances).doc();
    final exp = _col(Paths.expenses).doc();
    final b = db.batch();
    _create(b, Paths.advances, ref.id, _stored(a.toMap())..remove('status'));
    _create(b, Paths.expenses, exp.id, {
      'category': staffPayCategory,
      'amountMillimes': a.amountMillimes,
      'date': Timestamp.fromDate(a.date),
      'note': [
        'تسبقة',
        if (staffName.trim().isNotEmpty) staffName.trim(),
        if (a.note.trim().isNotEmpty) a.note.trim(),
      ].join(' — '),
      'staffId': a.staffId,
      'advanceId': ref.id,
    });
    _commit(b);
    return ref.id;
  }

  /// Records [staffId]'s pay of [amountMillimes] as an expense covering his
  /// work up to [paidUntil].
  Future<String> payStaff({
    required String staffId,
    required int amountMillimes,
    required DateTime paidUntil,
    String note = '',
  }) => addExpense(
    Expense(
      id: '',
      category: staffPayCategory,
      amountMillimes: amountMillimes,
      date: paidUntil,
      note: note,
      seasonId: '',
      staffId: staffId,
      paidUntil: paidUntil,
    ),
  );

  Future<void> setDayHours(int hours) {
    if (hours < 1 || hours > 24) throw ArgumentError.value(hours, 'hours');
    return _amendSettings((_) => {'dayHours': hours});
  }

  /// Makes a worker account a chief ([chief] true) or a plain worker.
  Future<void> setChief(String uid, bool chief) => db
      .collection(Paths.users)
      .doc(uid)
      .update({'role': chief ? Role.chief.name : Role.worker.name});

  // ---------------------------------------------------------------- photos

  /// photos/{id} (version 1 + history, thumbnail included) and photoData/{id}
  /// in ONE batch; the commit is not awaited (offline-first).
  Future<String> addPhoto({
    required PhotoPartyType partyType,
    required String partyId,
    String? movementId,
    required String note,
    required DateTime date,
    required Uint8List jpeg,
    required Uint8List thumb,
  }) async {
    final ref = _col(Paths.photos).doc();
    final b = db.batch();
    _create(b, Paths.photos, ref.id, {
      'partyType': partyType.name,
      'partyId': partyId,
      'movementId': ?movementId,
      'thumb': Blob(thumb),
      'note': note,
      'date': Timestamp.fromDate(date),
    });
    b.set(_col(Paths.photoData).doc(ref.id), {
      'jpeg': Blob(jpeg),
      'createdBy': uid,
      // Box photos are readable by every staff member (rules).
      if (partyType == PhotoPartyType.buyerBoxes) 'shared': true,
    });
    _commit(b);
    return ref.id;
  }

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
  Future<void> _amendSettings(_Json Function(AppSettings current) change) =>
      _amendWith(
        Paths.settings,
        Paths.settingsDocId,
        (cur) => change(AppSettings.fromMap(_read(Paths.settingsDocId, cur))),
      );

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

  Future<void> setOverdueDays(int days) {
    if (days < 1) throw ArgumentError.value(days, 'days', 'must be >= 1');
    return _amendSettings((_) => {'overdueDays': days});
  }

  Future<void> setOwnBoxes(int count) {
    if (count < 0) throw ArgumentError.value(count, 'count', 'must be >= 0');
    return _amendSettings((_) => {'ownBoxes': count});
  }

  Future<void> setAgencyName(String name) =>
      _amendSettings((_) => {'agencyName': name.trim()});

  /// Hides ([hidden] true) or shows a variety in the pickers; it stays in the
  /// list so old records keep their name.
  Future<void> setVarietyHidden(String name, {required bool hidden}) =>
      _amendSettings(
        (s) => {'hiddenVarieties': _toggled(s.hiddenVarieties, name, hidden)},
      );

  Future<void> setExpenseCategoryHidden(String name, {required bool hidden}) =>
      _amendSettings(
        (s) => {
          'hiddenExpenseCategories': _toggled(
            s.hiddenExpenseCategories,
            name,
            hidden,
          ),
        },
      );

  static List<String> _toggled(List<String> list, String name, bool on) => [
    for (final x in list)
      if (x != name) x,
    if (on) name,
  ];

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
    _writeAmend(b, Paths.settings, Paths.settingsDocId, cur, [
      _PendingAmend((_) => {'pendingWorkers': map}),
    ]);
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

  /// Starts a new season and makes it the active one: the season doc (version
  /// 1 + history) and the settings edit (activeSeasonId, version + 1 +
  /// history) go in ONE batch. Not awaited for the server (offline-first);
  /// failures surface on [writeErrors]. Returns the new season id.
  Future<String> startSeason({
    required String name,
    required DateTime startDate,
  }) async {
    final id = _col(Paths.seasons).doc().id;
    await _amend(
      Paths.settings,
      Paths.settingsDocId,
      {'activeSeasonId': id},
      extras: (b) => _create(b, Paths.seasons, id, {
        'name': name,
        'startDate': Timestamp.fromDate(startDate),
      }, seasonIdOverride: id),
    );
    return id;
  }

  /// All seasons, oldest first.
  Stream<List<Season>> seasons() => _col(Paths.seasons).snapshots().map((s) {
    final list = <Season>[];
    for (final d in s.docs) {
      final data = _read(d.id, d.data());
      final start = data['startDate'];
      if (start is! DateTime) continue;
      list.add(
        Season(
          id: d.id,
          name: (data['name'] as String?) ?? '',
          startDate: start,
        ),
      );
    }
    return list..sort((a, b) => a.startDate.compareTo(b.startDate));
  });
}
