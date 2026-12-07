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

  Future<Map<String, dynamic>?> doc(String path) async =>
      (await db.doc(path).get()).data();

  test('addFarmer writes farmer and farmerNumbers guard; duplicate throws', () async {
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

    await expectLater(repo.addFarmer(number: 17, name: 'سالم'), throwsA(isA<DuplicateFarmerNumber>()));
    expect((await db.collection('farmers').get()).docs.length, 1);
  });

  test('changeFarmerNumber keeps old guard, versions farmer', () async {
    final id = await repo.addFarmer(number: 17, name: 'علي');
    await repo.changeFarmerNumber(id, 18);
    expect((await doc('farmers/$id'))!['number'], 18);
    expect((await doc('farmers/$id'))!['version'], 2);
    expect((await doc('farmerNumbers/18'))!['farmerId'], id);
    expect(await doc('farmerNumbers/17'), isNotNull);
    expect((await doc('history/farmers_${id}_2'))!['data']['number'], 18);
    await expectLater(repo.changeFarmerNumber(id, 17), throwsA(isA<DuplicateFarmerNumber>()));
  });

  test('addMovement writes movement and history v1; stream decodes dates', () async {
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

    final list = await repo.movements().first;
    expect(list.single.id, id);
    expect(list.single.date, DateTime(2026, 11, 3));
    expect(list.single.kind, MovementKind.delivery);
  });

  test('delivery with price writes movementPrices/<sameId> with history', () async {
    final id = await repo.addMovement(_delivery(),
        price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 4500));
    expect((await doc('movementPrices/$id'))!['buyPriceMillimesPerKg'], 4500);
    expect(await doc('history/movementPrices_${id}_1'), isNotNull);
    final prices = await repo.deliveryPrices().first;
    expect(prices[id]!.buyPriceMillimesPerKg, 4500);
    expect(await repo.shipmentPrices().first, isEmpty);
  });

  test('updateMovement makes v2 and keeps v1 history', () async {
    final id = await repo.addMovement(_delivery());
    await repo.updateMovement(
        Movement.fromMap({..._delivery(note: 'تعديل').toMap(), 'id': id}));
    final m = await doc('movements/$id');
    expect(m!['version'], 2);
    expect(m['note'], 'تعديل');
    expect(m['createdBy'], 'u1');
    expect((await doc('history/movements_${id}_2'))!['data']['note'], 'تعديل');
    expect((await doc('history/movements_${id}_1'))!['data']['note'], '');
  });

  test('cancel sets status, keeps doc and history', () async {
    final id = await repo.addMovement(_delivery());
    await repo.cancel('movements', id, 1);
    final m = await doc('movements/$id');
    expect(m!['status'], 'cancelled');
    expect(m['version'], 2);
    expect(m['boxCount'], 10);
    expect((await doc('history/movements_${id}_2'))!['data']['status'], 'cancelled');
    expect((await repo.movements().first).single.isCancelled, isTrue);
  });

  test('setPrice for a truck creates then versions ShipmentPrice', () async {
    final id = await repo.addMovement(_delivery());
    const p1 = ShipmentPrice(movementId: '', factoryWeightGrams: 1000000, saleLines: [
      SaleLine(variety: 'دقلة نور', factoryGrams: 1000000, priceMillimesPerKg: 3000),
    ]);
    await repo.setPrice(id, p1);
    expect((await doc('movementPrices/$id'))!['version'], 1);
    await repo.setPrice(
        id, const ShipmentPrice(movementId: '', factoryWeightGrams: 990000));
    expect((await doc('movementPrices/$id'))!['version'], 2);
    expect(await doc('history/movementPrices_${id}_1'), isNotNull);
    expect(await doc('history/movementPrices_${id}_2'), isNotNull);
    final sp = await repo.shipmentPrices().first;
    expect(sp[id]!.factoryWeightGrams, 990000);
  });

  test('buyers, payments, expenses are versioned', () async {
    final bid = await repo.addBuyer(
        const Buyer(id: '', type: BuyerType.factory, name: 'معمل', phone: '1'));
    await repo.updateBuyer(
        Buyer(id: bid, type: BuyerType.factory, name: 'معمل 2', phone: '1'));
    expect((await doc('buyers/$bid'))!['version'], 2);
    expect((await repo.buyers().first).single.name, 'معمل 2');

    final pid = await repo.addPayment(Payment(
        id: '', direction: PaymentDirection.fromBuyer, partyId: bid,
        amountMillimes: 5000, date: DateTime(2026, 11, 4), seasonId: 'x'));
    expect(await doc('history/payments_${pid}_1'), isNotNull);
    expect((await repo.payments().first).single.amountMillimes, 5000);

    final eid = await repo.addExpense(Expense(
        id: '', category: 'كراء', amountMillimes: 100, date: DateTime(2026, 11, 5), seasonId: 'x'));
    await repo.cancel('expenses', eid, 1);
    expect((await repo.expenses().first).single.isCancelled, isTrue);
  });

  test('settings default, then mutators version settings/app', () async {
    expect((await repo.settings().first).overdueDays, 10);
    await repo.addVariety('جديدة');
    await repo.setOverdueDays(14);
    final s = await repo.settings().first;
    expect(s.varieties.last, 'جديدة');
    expect(s.varieties.length, 5);
    expect(s.overdueDays, 14);
    expect((await doc('settings/app'))!['version'], 2);
    expect(await doc('history/settings_app_2'), isNotNull);
  });
}
