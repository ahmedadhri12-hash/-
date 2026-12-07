import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:date_agency/data/repositories.dart';
import 'package:date_agency/domain/models.dart';

Movement _delivery({int version = 1, String note = ''}) => Movement(
  id: '',
  kind: MovementKind.delivery,
  date: DateTime(2026, 11, 3),
  seasonId: 'ignored',
  farmerId: 'f1',
  buyerId: 'b1',
  boxCount: 10,
  grossGrams: 300000,
  tareGrams: 2000,
  variety: 'دقلة نور',
  note: note,
  createdBy: 'ignored',
  version: version,
);

void main() {
  late FakeFirebaseFirestore db;
  late AgencyRepository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    repo = AgencyRepository(db, 'u1', seasonId: 's1');
  });

  // The fake applies batches asynchronously; let a just-started commit land.
  Future<Map<String, dynamic>?> doc(String path) async {
    await pumpEventQueue();
    return (await db.doc(path).get()).data();
  }

  Future<T> first<T>(Stream<T> s) async {
    await pumpEventQueue();
    return s.first;
  }

  test(
    'addFarmer writes farmer and farmerNumbers guard; duplicate throws',
    () async {
      await pumpEventQueue();
      final id = await repo.addFarmer(number: 17, name: 'علي', phone: '123');
      final f = await doc('farmers/$id');
      expect(f!['number'], 17);
      expect(f['version'], 1);
      expect(f['status'], 'active');
      expect(f['createdBy'], 'u1');
      expect(f['seasonId'], 's1');
      expect(f['createdAt'], isA<Timestamp>());
      expect((await doc('farmerNumbers/17'))!['farmerId'], id);
      expect(await doc('history/farmers_${id}_1'), isNotNull);

      await expectLater(
        repo.addFarmer(number: 17, name: 'سالم'),
        throwsA(isA<DuplicateFarmerNumber>()),
      );
      expect((await db.collection('farmers').get()).docs.length, 1);
    },
  );

  test('changeFarmerNumber keeps old guard, versions farmer', () async {
    await pumpEventQueue();
    final id = await repo.addFarmer(number: 17, name: 'علي');
    await pumpEventQueue();
    await repo.changeFarmerNumber(id, 18);
    expect((await doc('farmers/$id'))!['number'], 18);
    expect((await doc('farmers/$id'))!['version'], 2);
    expect((await doc('farmerNumbers/18'))!['farmerId'], id);
    expect(await doc('farmerNumbers/17'), isNotNull);
    expect((await doc('history/farmers_${id}_2'))!['data']['number'], 18);
    await expectLater(
      repo.changeFarmerNumber(id, 17),
      throwsA(isA<DuplicateFarmerNumber>()),
    );
  });

  test(
    'addMovement writes movement and history v1; stream decodes dates',
    () async {
      await pumpEventQueue();
      final id = await repo.addMovement(_delivery());
      final m = await doc('movements/$id');
      expect(m!['createdBy'], 'u1');
      expect(m['seasonId'], 's1');
      expect(m['version'], 1);
      expect(m['date'], isA<Timestamp>());
      expect(m.containsKey('id'), isFalse);
      final h = await doc('history/movements_${id}_1');
      expect(h!['path'], 'movements/$id');
      expect(h['version'], 1);
      expect(h['by'], 'u1');
      expect(h['data']['boxCount'], 10);

      final list = await first(repo.movements());
      expect(list.single.id, id);
      expect(list.single.date, DateTime(2026, 11, 3));
      expect(list.single.kind, MovementKind.delivery);
    },
  );

  test(
    'delivery with price writes movementPrices/<sameId> with history',
    () async {
      await pumpEventQueue();
      final id = await repo.addMovement(
        _delivery(),
        price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 4500),
      );
      expect((await doc('movementPrices/$id'))!['buyPriceMillimesPerKg'], 4500);
      expect(await doc('history/movementPrices_${id}_1'), isNotNull);
      final prices = await first(repo.deliveryPrices());
      expect(prices[id]!.buyPriceMillimesPerKg, 4500);
      expect(await first(repo.shipmentPrices()), isEmpty);
    },
  );

  test('updateMovement makes v2 and keeps v1 history', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    await pumpEventQueue();
    await repo.updateMovement(
      Movement.fromMap({..._delivery(note: 'تعديل').toMap(), 'id': id}),
    );
    final m = await doc('movements/$id');
    expect(m!['version'], 2);
    expect(m['note'], 'تعديل');
    expect(m['createdBy'], 'u1');
    expect((await doc('history/movements_${id}_2'))!['data']['note'], 'تعديل');
    expect((await doc('history/movements_${id}_1'))!['data']['note'], '');
  });

  test('cancel sets status, keeps doc and history', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    await pumpEventQueue();
    await repo.cancel('movements', id, 1);
    final m = await doc('movements/$id');
    expect(m!['status'], 'cancelled');
    expect(m['version'], 2);
    expect(m['boxCount'], 10);
    expect(
      (await doc('history/movements_${id}_2'))!['data']['status'],
      'cancelled',
    );
    expect((await first(repo.movements())).single.isCancelled, isTrue);
  });

  test('setPrice for a truck creates then versions ShipmentPrice', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    const p1 = ShipmentPrice(
      movementId: '',
      factoryWeightGrams: 1000000,
      saleLines: [
        SaleLine(
          variety: 'دقلة نور',
          factoryGrams: 1000000,
          priceMillimesPerKg: 3000,
        ),
      ],
    );
    await pumpEventQueue();
    await repo.setPrice(id, p1);
    expect((await doc('movementPrices/$id'))!['version'], 1);
    await pumpEventQueue();
    await repo.setPrice(
      id,
      const ShipmentPrice(movementId: '', factoryWeightGrams: 990000),
    );
    expect((await doc('movementPrices/$id'))!['version'], 2);
    expect(await doc('history/movementPrices_${id}_1'), isNotNull);
    expect(await doc('history/movementPrices_${id}_2'), isNotNull);
    final sp = await first(repo.shipmentPrices());
    expect(sp[id]!.factoryWeightGrams, 990000);
  });

  test('buyers, payments, expenses are versioned', () async {
    await pumpEventQueue();
    final bid = await repo.addBuyer(
      const Buyer(id: '', type: BuyerType.factory, name: 'معمل', phone: '1'),
    );
    await pumpEventQueue();
    await repo.updateBuyer(
      Buyer(id: bid, type: BuyerType.factory, name: 'معمل 2', phone: '1'),
    );
    expect((await doc('buyers/$bid'))!['version'], 2);
    expect((await first(repo.buyers())).single.name, 'معمل 2');

    await pumpEventQueue();
    final pid = await repo.addPayment(
      Payment(
        id: '',
        direction: PaymentDirection.fromBuyer,
        partyId: bid,
        amountMillimes: 5000,
        date: DateTime(2026, 11, 4),
        seasonId: 'x',
      ),
    );
    expect(await doc('history/payments_${pid}_1'), isNotNull);
    expect((await first(repo.payments())).single.amountMillimes, 5000);

    await pumpEventQueue();
    final eid = await repo.addExpense(
      Expense(
        id: '',
        category: 'كراء',
        amountMillimes: 100,
        date: DateTime(2026, 11, 5),
        seasonId: 'x',
      ),
    );
    await pumpEventQueue();
    await repo.cancel('expenses', eid, 1);
    expect((await first(repo.expenses())).single.isCancelled, isTrue);
  });

  test('settings default, then mutators version settings/app', () async {
    expect((await first(repo.settings())).overdueDays, 10);
    await pumpEventQueue();
    await expectLater(repo.addVariety('x'), throwsStateError);
    await db.doc('settings/app').set({
      'ownerUid': 'u1',
      'varieties': ['أ'],
      'expenseCategories': ['ب'],
      'overdueDays': 10,
      'activeSeasonId': 's1',
      'version': 1,
    });
    await pumpEventQueue();
    await repo.addVariety('جديدة');
    await pumpEventQueue();
    await repo.setOverdueDays(14);
    final s = AppSettings.fromMap((await doc('settings/app'))!);
    expect(s.varieties.last, 'جديدة');
    expect(s.varieties, ['أ', 'جديدة']);
    expect(s.overdueDays, 14);
    expect((await doc('settings/app'))!['version'], 3);
    expect(await doc('history/settings_app_3'), isNotNull);
  });

  test('clearing optional fields removes them; meta preserved', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    final cur = Movement.fromMap({..._delivery().toMap(), 'id': id});
    await pumpEventQueue();
    await repo.updateMovement(
      Movement(
        id: id,
        kind: cur.kind,
        date: cur.date,
        seasonId: 's1',
        farmerId: 'f1',
        buyerId: 'b1',
        boxCount: 10,
        createdBy: 'u1',
      ),
    );
    final m = await doc('movements/$id');
    expect(m!.containsKey('tareGrams'), isFalse);
    expect(m.containsKey('variety'), isFalse);
    expect(m['createdBy'], 'u1');
    expect(m['seasonId'], 's1');
    expect(m['status'], 'active');
    expect(m['createdAt'], isNotNull);
    final h = (await doc('history/movements_${id}_2'))!['data'] as Map;
    expect(h.containsKey('variety'), isFalse);
    expect(h['version'], 2);
  });

  test('edits never rewrite createdAt (rules keep it immutable)', () async {
    final created = Timestamp.fromDate(DateTime.utc(2026, 11, 2, 8));
    final stored = <String, dynamic>{
      'kind': 'delivery',
      'date': Timestamp.fromDate(DateTime(2026, 11, 3)),
      'boxCount': 10,
      'note': '',
      'createdBy': 'u1',
      'seasonId': 's1',
      'status': 'active',
      'version': 1,
    };
    // Synced doc: createdAt kept exactly.
    await db.doc('movements/m1').set({...stored, 'createdAt': created});
    // Doc created offline: its server timestamp is still pending and reads
    // back as null. The edit must not stamp a new one.
    await db.doc('movements/m2').set({...stored, 'createdAt': null});
    await pumpEventQueue();
    await repo.cancel('movements', 'm1', 1);
    await repo.cancel('movements', 'm2', 1);
    final m1 = await doc('movements/m1');
    expect(m1!['createdAt'], created);
    expect(m1['status'], 'cancelled');
    final m2 = await doc('movements/m2');
    expect(m2!['createdAt'], isNull);
    expect(m2['version'], 2);

    await db.doc('settings/app').set({'ownerUid': 'u1', 'overdueDays': 10});
    await pumpEventQueue();
    await repo.setOverdueDays(12);
    final s = await doc('settings/app');
    expect(s!.containsKey('createdAt'), isFalse);
    expect(s['version'], 2);
    expect((await doc('history/settings_app_2'))!['data']['overdueDays'], 12);
  });

  test('second ShipmentPrice replaces saleLines', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    await pumpEventQueue();
    await repo.setPrice(
      id,
      const ShipmentPrice(
        movementId: '',
        factoryWeightGrams: 5,
        saleLines: [
          SaleLine(variety: 'أ', factoryGrams: 5, priceMillimesPerKg: 1),
        ],
      ),
    );
    await pumpEventQueue();
    await repo.setPrice(
      id,
      const ShipmentPrice(movementId: '', factoryWeightGrams: 6),
    );
    final d = await doc('movementPrices/$id');
    expect(d!['saleLines'], isEmpty);
    expect(d['factoryWeightGrams'], 6);
    expect(d['createdBy'], 'u1');
  });

  test(
    'updateMovement uses stored version + 1, not the model version',
    () async {
      await pumpEventQueue();
      final id = await repo.addMovement(_delivery());
      await pumpEventQueue();
      await repo.updateMovement(
        Movement.fromMap({..._delivery(version: 7).toMap(), 'id': id}),
      );
      expect((await doc('movements/$id'))!['version'], 2);
      expect(await doc('history/movements_${id}_8'), isNull);
    },
  );

  test(
    'cancel rejects non-versioned collections; missing doc is StateError',
    () async {
      expect(() => repo.cancel('history', 'x', 1), throwsArgumentError);
      await pumpEventQueue();
      await expectLater(repo.cancel('movements', 'nope', 1), throwsStateError);
    },
  );

  test('takenNumbers streams farmer numbers', () async {
    await pumpEventQueue();
    await repo.addFarmer(number: 5, name: 'أ');
    expect(await first(repo.takenNumbers()), {5});
  });

  test(
    'writes are visible right after the call without awaiting commit',
    () async {
      await pumpEventQueue();
      final id = await repo.addBuyer(
        const Buyer(id: '', type: BuyerType.person, name: 'ب'),
      );
      expect(await doc('buyers/$id'), isNotNull);
      expect(await doc('history/buyers_${id}_1'), isNotNull);
    },
  );
}
