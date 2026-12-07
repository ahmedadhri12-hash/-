// Firestore access for the whole app. Every write goes through one WriteBatch
// that also writes a `history/{collection}_{id}_{version}` snapshot. Nothing is
// ever deleted: cancel = status 'cancelled'. DateTime <-> Timestamp conversion
// happens here only.
import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/models.dart';
import 'firestore_paths.dart';

class DuplicateFarmerNumber implements Exception {
  final int number;
  const DuplicateFarmerNumber(this.number);
  @override
  String toString() => 'DuplicateFarmerNumber($number)';
}

/// App-wide settings stored in `settings/app`.
class Settings {
  final String ownerUid;
  final List<String> varieties;
  final List<String> expenseCategories;
  final int overdueDays;
  final String activeSeasonId;
  const Settings({
    this.ownerUid = '',
    this.varieties = defaultVarieties,
    this.expenseCategories = defaultExpenseCategories,
    this.overdueDays = 10,
    this.activeSeasonId = '',
  });

  static const defaultVarieties = ['دقلة نور', 'علّيق', 'كنتيشي', 'أخرى'];
  static const defaultExpenseCategories = [
    'يد عاملة تعبية',
    'يد عاملة أخرى',
    'كراء',
    'ضوء وماء',
    'أخرى',
  ];

  factory Settings.fromMap(Map<String, dynamic> m) => Settings(
        ownerUid: (m['ownerUid'] as String?) ?? '',
        varieties: (m['varieties'] as List?)?.cast<String>() ?? defaultVarieties,
        expenseCategories:
            (m['expenseCategories'] as List?)?.cast<String>() ?? defaultExpenseCategories,
        overdueDays: (m['overdueDays'] as int?) ?? 10,
        activeSeasonId: (m['activeSeasonId'] as String?) ?? '',
      );

  Map<String, dynamic> toMap() => {
        'ownerUid': ownerUid,
        'varieties': varieties,
        'expenseCategories': expenseCategories,
        'overdueDays': overdueDays,
        'activeSeasonId': activeSeasonId,
      };
}

typedef _Json = Map<String, dynamic>;

class AgencyRepository {
  final FirebaseFirestore db;
  final String uid;
  final String seasonId;
  AgencyRepository(this.db, this.uid, {required this.seasonId});

  CollectionReference<_Json> _col(String name) => db.collection(name);

  // ---------------------------------------------------------------- encoding

  static Object? _encode(Object? v) {
    if (v is DateTime) return Timestamp.fromDate(v);
    if (v is Map) return {for (final e in v.entries) e.key as String: _encode(e.value)};
    if (v is List) return v.map(_encode).toList();
    return v;
  }

  static Object? _decode(Object? v) {
    if (v is Timestamp) return v.toDate();
    if (v is Map) return {for (final e in v.entries) e.key as String: _decode(e.value)};
    if (v is List) return v.map(_decode).toList();
    return v;
  }

  /// Model map -> stored map: no id, no nulls, DateTime -> Timestamp.
  static _Json _stored(_Json modelMap) {
    final out = <String, dynamic>{};
    modelMap.forEach((k, v) {
      if (k == 'id' || k == 'movementId' || v == null) return;
      out[k] = _encode(v);
    });
    return out;
  }

  static _Json _read(String id, _Json data) =>
      {..._decode(data) as _Json, 'id': id};

  // --------------------------------------------------------------- streams

  Stream<List<T>> _list<T>(String col, T Function(_Json) from) => _col(col)
      .snapshots()
      .map((s) => s.docs.map((d) => from(_read(d.id, d.data()))).toList());

  Stream<List<Farmer>> farmers() => _list(Paths.farmers, Farmer.fromMap);
  Stream<List<Buyer>> buyers() => _list(Paths.buyers, Buyer.fromMap);
  Stream<List<Movement>> movements() => _list(Paths.movements, Movement.fromMap);
  Stream<List<Payment>> payments() => _list(Paths.payments, Payment.fromMap);
  Stream<List<Expense>> expenses() => _list(Paths.expenses, Expense.fromMap);

  Stream<Map<String, DeliveryPrice>> deliveryPrices() =>
      _col(Paths.movementPrices).snapshots().map((s) => {
            for (final d in s.docs)
              if (d.data().containsKey('buyPriceMillimesPerKg'))
                d.id: DeliveryPrice.fromMap({..._read(d.id, d.data()), 'movementId': d.id}),
          });

  Stream<Map<String, ShipmentPrice>> shipmentPrices() =>
      _col(Paths.movementPrices).snapshots().map((s) => {
            for (final d in s.docs)
              if (d.data().containsKey('factoryWeightGrams'))
                d.id: ShipmentPrice.fromMap({..._read(d.id, d.data()), 'movementId': d.id}),
          });

  Stream<Settings> settings() => _col(Paths.settings)
      .doc(Paths.settingsDocId)
      .snapshots()
      .map((d) => d.exists ? Settings.fromMap(_read(d.id, d.data()!)) : const Settings());

  // ---------------------------------------------------------------- helpers

  /// Reads a doc, falling back to the local cache when the server is unreachable.
  Future<DocumentSnapshot<_Json>> _get(DocumentReference<_Json> ref) async {
    try {
      return await ref.get();
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable') rethrow;
      return ref.get(const GetOptions(source: Source.cache));
    }
  }

  Map<String, dynamic> _meta() => {
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'seasonId': seasonId,
        'status': 'active',
      };

  void _history(WriteBatch b, String collection, String id, int version, _Json snapshot) {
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
  void _create(WriteBatch b, String collection, String id, _Json fields,
      {bool withMeta = true}) {
    final data = {...fields, if (withMeta) ..._meta(), 'version': 1};
    b.set(_col(collection).doc(id), data);
    _history(b, collection, id, 1, {
      ...data,
      if (withMeta) 'createdBy': uid,
      if (withMeta) 'status': 'active',
    });
  }

  /// Applies [changes] on top of the current doc as version + 1.
  Future<void> _amend(String collection, String id, _Json changes,
      {int? expectedVersion, WriteBatch? into, bool commit = true}) async {
    final ref = _col(collection).doc(id);
    final snap = await _get(ref);
    if (!snap.exists) throw StateError('$collection/$id does not exist');
    final current = snap.data()!;
    final next = ((expectedVersion ?? current['version'] as int?) ?? 1) + 1;
    final merged = {...current, ...changes, 'version': next};
    final b = into ?? db.batch();
    b.set(ref, {...changes, 'version': next}, SetOptions(merge: true));
    _history(b, collection, id, next, merged);
    if (commit) await b.commit();
  }

  // --------------------------------------------------------------- farmers

  Future<String> addFarmer({required int number, required String name, String? phone}) async {
    await _assertNumberFree(number);
    final ref = _col(Paths.farmers).doc();
    final b = db.batch();
    _create(b, Paths.farmers, ref.id, {'number': number, 'name': name, 'phone': phone ?? ''});
    b.set(_col(Paths.farmerNumbers).doc('$number'), {
      'farmerId': ref.id,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await b.commit();
    return ref.id;
  }

  Future<void> _assertNumberFree(int number) async {
    final snap = await _get(_col(Paths.farmerNumbers).doc('$number'));
    if (snap.exists) throw DuplicateFarmerNumber(number);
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
  }

  /// Name and phone only; use [changeFarmerNumber] for the number.
  Future<void> updateFarmer(String id, {String? name, String? phone}) =>
      _amend(Paths.farmers, id, {
        'name': ?name,
        'phone': ?phone,
      });

  // ---------------------------------------------------------------- buyers

  Future<String> addBuyer(Buyer buyer) async {
    final ref = _col(Paths.buyers).doc();
    final b = db.batch();
    _create(b, Paths.buyers, ref.id, _stored(buyer.toMap()));
    await b.commit();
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
    await b.commit();
    return ref.id;
  }

  static _Json _movementFields(Movement m) => _stored(m.toMap())
    ..remove('createdBy')
    ..remove('seasonId')
    ..remove('status')
    ..remove('version');

  /// [m.version] is the version being replaced; the doc becomes m.version + 1.
  Future<void> updateMovement(Movement m) => _amend(
        Paths.movements,
        m.id,
        {..._movementFields(m), 'note': m.note},
        expectedVersion: m.version,
      );

  /// [price] is a [DeliveryPrice] or a [ShipmentPrice]; stored at
  /// movementPrices/{movementId}, created at v1 or versioned if it exists.
  Future<void> setPrice(String movementId, Object price) async {
    final _Json fields;
    if (price is DeliveryPrice) {
      fields = _stored(price.toMap());
    } else if (price is ShipmentPrice) {
      fields = _stored(price.toMap());
    } else {
      throw ArgumentError('price must be DeliveryPrice or ShipmentPrice');
    }
    final ref = _col(Paths.movementPrices).doc(movementId);
    if ((await _get(ref)).exists) {
      await _amend(Paths.movementPrices, movementId, fields);
    } else {
      final b = db.batch();
      _create(b, Paths.movementPrices, movementId, fields);
      await b.commit();
    }
  }

  // -------------------------------------------------- payments and expenses

  Future<String> addPayment(Payment p) async {
    final ref = _col(Paths.payments).doc();
    final b = db.batch();
    _create(b, Paths.payments, ref.id, _stored(p.toMap())..remove('status')..remove('seasonId'));
    await b.commit();
    return ref.id;
  }

  Future<String> addExpense(Expense e) async {
    final ref = _col(Paths.expenses).doc();
    final b = db.batch();
    _create(b, Paths.expenses, ref.id, _stored(e.toMap())..remove('status')..remove('seasonId'));
    await b.commit();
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
        if (e.truckMovementId != null) 'truckMovementId': e.truckMovementId,
      });

  // ---------------------------------------------------------------- cancel

  /// Same as an update with status 'cancelled'; the doc is kept.
  Future<void> cancel(String collection, String id, int currentVersion) =>
      _amend(collection, id, {'status': 'cancelled'}, expectedVersion: currentVersion);

  // -------------------------------------------------------------- settings

  Future<void> _amendSettings(_Json Function(Settings current) change) async {
    final ref = _col(Paths.settings).doc(Paths.settingsDocId);
    final snap = await _get(ref);
    if (!snap.exists) {
      final b = db.batch();
      _create(b, Paths.settings, Paths.settingsDocId,
          {...const Settings().toMap(), ...change(const Settings())});
      await b.commit();
      return;
    }
    await _amend(Paths.settings, Paths.settingsDocId,
        change(Settings.fromMap(_read(snap.id, snap.data()!))));
  }

  Future<void> addVariety(String name) => _amendSettings((s) => {
        'varieties': s.varieties.contains(name) ? s.varieties : [...s.varieties, name],
      });

  Future<void> addExpenseCategory(String name) => _amendSettings((s) => {
        'expenseCategories':
            s.expenseCategories.contains(name) ? s.expenseCategories : [...s.expenseCategories, name],
      });

  Future<void> setOverdueDays(int days) => _amendSettings((_) => {'overdueDays': days});
}
