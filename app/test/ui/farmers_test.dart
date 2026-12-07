import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:date_agency/ui/widgets/call_button.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

Future<FakeFirebaseFirestore> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final f17 = await repo.addFarmer(number: 17, name: 'محمد بن علي', phone: '98123456');
  await repo.addFarmer(number: 170, name: 'سالم', phone: '');
  await repo.addFarmer(number: 5, name: 'علي', phone: '');
  final id = await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.farmerBoxesOut,
      date: DateTime(2026, 12, 1),
      seasonId: 's1',
      farmerId: f17,
      buyerId: 'b1',
      boxCount: 50,
      createdBy: 'owner1',
    ),
  );
  expect(id, isNotEmpty);
  final d = await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.delivery,
      date: DateTime(2026, 12, 5),
      seasonId: 's1',
      farmerId: f17,
      buyerId: 'b1',
      boxCount: 25,
      tareGrams: 2000,
      grossGrams: 550000,
      variety: 'دقلة نور',
      createdBy: 'owner1',
    ),
    price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
  );
  expect(d, isNotEmpty);
  return db;
}

Future<String> _id17(FakeFirebaseFirestore db) async =>
    (await db.collection('farmers').where('number', isEqualTo: 17).get())
        .docs
        .single
        .id;

void main() {
  testWidgets('search 17 finds only farmer 17', (tester) async {
    final db = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers');
    expect(find.text(S.farmerHeader(17, 'محمد بن علي')), findsOneWidget);
    expect(find.text(S.farmerHeader(170, 'سالم')), findsOneWidget);
    await tester.enterText(find.byType(TextField), '17');
    await tester.pumpAndSettle();
    expect(find.text(S.farmerHeader(17, 'محمد بن علي')), findsOneWidget);
    expect(find.text(S.farmerHeader(170, 'سالم')), findsNothing);
    expect(find.text(S.farmerHeader(5, 'علي')), findsNothing);
    await tester.enterText(find.byType(TextField), 'سالم');
    await tester.pumpAndSettle();
    expect(find.text(S.farmerHeader(170, 'سالم')), findsOneWidget);
  });

  testWidgets('farmer whose number is held by another farmer shows badge', (
    tester,
  ) async {
    final db = await _seeded();
    // A second farmer doc claiming number 5 that lost the race on sync.
    await db.collection('farmers').doc('loser').set({
      'number': 5,
      'name': 'خاسر',
      'phone': '',
      'status': 'active',
      'version': 1,
      'seasonId': 's1',
      'createdBy': 'worker1',
    });
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers');
    expect(find.text(S.duplicateNumber), findsOneWidget);
  });

  testWidgets('worker farmer file shows weights and boxes but no money', (
    tester,
  ) async {
    final db = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/${await _id17(db)}',
    );
    expect(find.text(S.farmerHeader(17, 'محمد بن علي')), findsWidgets);
    expect(find.text('صافي 500 كغ'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d د$')), findsNothing);
    expect(find.text(S.accountTitle), findsNothing);
    expect(find.text(S.iOweHim), findsNothing);
  });

  testWidgets('owner farmer file shows price, value and account', (
    tester,
  ) async {
    final db = await _seeded();
    final id = await _id17(db);
    await repoFor(db).addPayment(
      Payment(
        id: '',
        direction: PaymentDirection.toFarmer,
        partyId: id,
        amountMillimes: 250000,
        date: DateTime(2026, 12, 6),
        seasonId: 's1',
      ),
    );
    await pumpAt(tester, db, uid: 'owner1', location: '/farmers/$id');
    expect(find.text('السوم 2.500 د'), findsOneWidget);
    expect(find.text('1250.000 د'), findsNWidgets(2)); // line value + الجملة
    expect(find.text(S.accountTotal), findsOneWidget);
    expect(find.text(S.accountPaid), findsOneWidget);
    expect(find.text('250.000 د'), findsOneWidget);
    expect(find.text('1000.000 د'), findsOneWidget); // يسالني
  });

  testWidgets('new farmer form suggests next number and rejects a taken one', (
    tester,
  ) async {
    final db = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers/new');
    final fields = find.byType(TextFormField);
    expect(
      tester.widget<TextFormField>(fields.at(0)).controller!.text,
      '171',
    );
    await tester.enterText(fields.at(0), '17');
    await tester.enterText(fields.at(1), 'x');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text(S.numberTaken), findsOneWidget);
  });

  testWidgets('saving a free number creates the farmer and opens the file', (
    tester,
  ) async {
    final db = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers/new');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'فلاح جديد');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text(S.farmerHeader(171, 'فلاح جديد')), findsWidgets);
  });

  testWidgets('call button launches tel: uri', (tester) async {
    final db = await _seeded();
    final launched = <Uri>[];
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/${await _id17(db)}',
      overrides: [
        uriLauncherProvider.overrideWithValue((u) async {
          launched.add(u);
          return true;
        }),
      ],
    );
    await tester.tap(find.byIcon(Icons.call));
    await tester.pump();
    expect(launched.single.toString(), 'tel:98123456');
  });
}
