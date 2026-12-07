import 'package:material_ui/material_ui.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

Future<(FakeFirebaseFirestore, String)> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final buyer = await repo.addBuyer(
    const Buyer(
      id: '',
      type: BuyerType.factory,
      name: 'معمل الواحة',
      phone: '71000000',
      address: 'توزر',
    ),
  );
  await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.shipment,
      date: DateTime(2026, 12, 6),
      seasonId: 's1',
      buyerId: buyer,
      boxCount: 100,
      tareGrams: 2000,
      grossGrams: 5200000,
      truck: const Truck(plate: '123 تونس 4567'),
      createdBy: 'owner1',
    ),
  );
  final truckId = (await db.collection('movements').get()).docs.single.id;
  await repo.setPrice(
    truckId,
    ShipmentPrice(
      movementId: truckId,
      factoryWeightGrams: 4900000,
      saleLines: const [
        SaleLine(
          variety: 'دقلة نور',
          factoryGrams: 4900000,
          priceMillimesPerKg: 3000,
        ),
      ],
    ),
  );
  await repo.addPayment(
    Payment(
      id: '',
      direction: PaymentDirection.fromBuyer,
      partyId: buyer,
      amountMillimes: 10000000,
      date: DateTime(2026, 12, 7),
      seasonId: 's1',
    ),
  );
  return (db, buyer);
}

void main() {
  testWidgets('owner buyer file shows the account with نسالو', (tester) async {
    final (db, id) = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/buyers/$id');
    expect(find.text(S.owesMe), findsOneWidget);
    expect(find.text(S.factoryWeight), findsOneWidget);
    expect(find.text('4900 كغ'), findsOneWidget);
    expect(find.text('14700.000 د'), findsWidgets);
    expect(find.text('4700.000 د'), findsOneWidget);
  });

  testWidgets('worker buyer file lists trucks without any money', (
    tester,
  ) async {
    final (db, id) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers/$id');
    expect(find.text('معمل الواحة'), findsWidgets);
    expect(find.textContaining('100 صندوق'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d د$')), findsNothing);
    expect(find.text(S.owesMe), findsNothing);
    expect(find.text(S.accountTitle), findsNothing);
  });

  testWidgets('buyers list and new buyer form', (tester) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers');
    expect(find.text('معمل الواحة'), findsOneWidget);
    await tester.tap(find.text(S.addBuyer));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'سالم التاجر');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text('سالم التاجر'), findsWidgets);
  });
}
