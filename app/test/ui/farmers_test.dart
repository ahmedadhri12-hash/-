import 'package:date_agency/app.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/data/repositories.dart';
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
  final f17 = await repo.addFarmer(
    number: 17,
    name: 'محمد بن علي',
    phone: '98123456',
  );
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
      variety: 'صنف أول',
      createdBy: 'owner1',
    ),
    price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
  );
  expect(d, isNotEmpty);
  return db;
}

void _tall(WidgetTester t) {
  t.view.physicalSize = const Size(800, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _tapSave(WidgetTester t) => t.tap(find.text(S.save));

Future<String> _id17(FakeFirebaseFirestore db) async =>
    (await db.collection('farmers').where('number', isEqualTo: 17).get())
        .docs
        .single
        .id;

void main() {
  testWidgets('search 17 finds only farmer 17', (tester) async {
    final db = await _seeded();
    _tall(tester);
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
    _tall(tester);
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
    _tall(tester);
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
    // Whose boxes the 25 still held are.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('heldBy:b1')),
        matching: find.text(S.boxesCount(25)),
      ),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp(r'\d د$')), findsNothing);
    expect(find.text(S.accountTitle), findsNothing);
    expect(find.text(S.iOweHim), findsNothing);
  });

  testWidgets('owner farmer file shows price, value and account', (
    tester,
  ) async {
    final db = await _seeded();
    _tall(tester);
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
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpAt(tester, db, uid: 'owner1', location: '/farmers/$id');
    expect(find.text('السوم 2.500 د'), findsOneWidget);
    expect(find.text('1250.000 د'), findsNWidgets(2)); // line value + الجملة
    expect(find.text(S.accountTotal), findsOneWidget);
    expect(find.text(S.accountPaid), findsOneWidget);
    expect(find.text('250.000 د'), findsWidgets); // paid + payments list
    expect(find.text('1000.000 د'), findsOneWidget); // يسالني
  });

  testWidgets('new farmer form suggests next number and rejects a taken one', (
    tester,
  ) async {
    final db = await _seeded();
    _tall(tester);
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers/new');
    final fields = find.byType(TextFormField);
    expect(tester.widget<TextFormField>(fields.at(0)).controller!.text, '171');
    await tester.enterText(fields.at(0), '17');
    await tester.enterText(fields.at(1), 'x');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text(S.numberTaken), findsOneWidget);
  });

  testWidgets('saving a free number creates the farmer and opens the file', (
    tester,
  ) async {
    final db = await _seeded();
    _tall(tester);
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers/new');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'فلاح جديد');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text(S.farmerHeader(171, 'فلاح جديد')), findsWidgets);
  });

  testWidgets('new farmer with boxes from two owners records both lines', (
    tester,
  ) async {
    final db = await _seeded();
    _tall(tester);
    await db.collection('buyers').doc('bW').set({
      'type': 'factory',
      'name': 'معمل الواحة',
      'phone': '',
      'address': '',
      'version': 1,
      'status': 'active',
    });
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers/new');
    await tester.enterText(find.byType(TextFormField).at(1), 'فلاح بصناديق');
    // A count without an owner is refused.
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('lineCount:0')),
        matching: find.byType(TextField),
      ),
      '30',
    );
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text(S.fieldRequired), findsOneWidget);
    expect(find.text(S.farmerHeader(171, 'فلاح بصناديق')), findsNothing);

    await tester.tap(find.byKey(const Key('lineOwner:0')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('معمل الواحة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addBoxLine')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('lineCount:1')),
        matching: find.byType(TextField),
      ),
      '20',
    );
    await tester.tap(find.byKey(const Key('lineOwner:1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.agencyBoxes).last);
    await tester.pumpAndSettle();
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text(S.farmerHeader(171, 'فلاح بصناديق')), findsWidgets);

    final fid =
        (await db.collection('farmers').where('number', isEqualTo: 171).get())
            .docs
            .single
            .id;
    final ms =
        (await db
                .collection('movements')
                .where('farmerId', isEqualTo: fid)
                .get())
            .docs
            .map((d) => d.data())
            .toList();
    expect(ms, hasLength(2));
    expect(
      {for (final m in ms) m['buyerId']: m['boxCount']},
      {'bW': 30, '_agency': 20},
    );
    expect(ms.every((m) => m['kind'] == 'farmerBoxesOut'), isTrue);
  });

  testWidgets('new farmer with grades and agreed prices; worker sees them', (
    tester,
  ) async {
    final db = await _seeded();
    _tall(tester);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers/new');
    await tester.enterText(find.byType(TextFormField).at(1), 'فلاح بأصناف');
    // A price without a grade is refused.
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('gradePrice:0')),
        matching: find.byType(TextField),
      ),
      '3.2',
    );
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text(S.fieldRequired), findsOneWidget);
    await tester.tap(find.byKey(const Key('gradeVariety:0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('صنف أول').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addGradeLine')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gradeVariety:1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مجبودة').last);
    await tester.pumpAndSettle();
    await _tapSave(tester);
    await tester.pumpAndSettle();
    final doc =
        (await db.collection('farmers').where('number', isEqualTo: 171).get())
            .docs
            .single;
    expect(doc['grades'], [
      {'variety': 'صنف أول', 'price': 3200},
      {'variety': 'مجبودة', 'price': 0},
    ]);
    expect(find.byKey(const Key('farmerGrades')), findsOneWidget);
    expect(find.text(S.pricePerKg('3.200 د')), findsOneWidget);
    expect(find.text(S.noAgreedPrice), findsOneWidget);
  });

  testWidgets('owner edits the agreed price', (tester) async {
    final db = await _seeded();
    _tall(tester);
    final id = await _id17(db);
    await repoFor(db).setFarmerGrades(id, {'صنف أول': 2500});
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpAt(tester, db, uid: 'owner1', location: '/farmers/$id');
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('gradePrice:0')),
        matching: find.byType(TextField),
      ),
      '2.8',
    );
    await _tapSave(tester);
    await tester.pumpAndSettle();
    final d = await db.doc('farmers/$id').get();
    expect(d['grades'], [
      {'variety': 'صنف أول', 'price': 2800},
    ]);
  });

  testWidgets('call button launches tel: uri', (tester) async {
    final db = await _seeded();
    _tall(tester);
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

  testWidgets('owner edits name and changes number 17 -> 18', (tester) async {
    final db = await _seeded();
    _tall(tester);
    final id = await _id17(db);
    await pumpAt(tester, db, uid: 'owner1', location: '/farmers/$id');
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    expect(tester.widget<TextFormField>(fields.at(0)).controller!.text, '17');
    await tester.enterText(fields.at(0), '18');
    await tester.enterText(fields.at(1), 'محمد الجديد');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    final doc = await db.doc('farmers/$id').get();
    expect(doc['number'], 18);
    expect(doc['name'], 'محمد الجديد');
    expect(doc['version'], greaterThan(1));
    expect((await db.doc('farmerNumbers/18').get())['farmerId'], id);
    expect(find.text(S.farmerHeader(18, 'محمد الجديد')), findsWidgets);
  });

  testWidgets('owner cannot change to a taken number', (tester) async {
    final db = await _seeded();
    _tall(tester);
    final id = await _id17(db);
    await pumpAt(tester, db, uid: 'owner1', location: '/farmers/$id');
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '5');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text(S.numberTaken), findsOneWidget);
    expect((await db.doc('farmers/$id').get())['number'], 17);
  });

  testWidgets('worker is redirected away from the edit route', (tester) async {
    final db = await _seeded();
    _tall(tester);
    final id = await _id17(db);
    final c = await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/$id/edit',
    );
    expect(c.read(routerProvider).routeInformationProvider.value.uri.path, '/');
    expect(find.text(S.editFarmer), findsNothing);
  });

  testWidgets('DuplicateFarmerNumber from the repo shows numberTaken', (
    tester,
  ) async {
    final db = await _seeded();
    _tall(tester);
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/new',
      overrides: [repoProvider.overrideWith((ref) => _RacingRepo(db))],
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'سباق');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text(S.numberTaken), findsOneWidget);
    // Form is usable again after the failure.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, S.save))
          .onPressed,
      isNotNull,
    );
  });
}

class _RacingRepo extends AgencyRepository {
  _RacingRepo(FakeFirebaseFirestore db) : super(db, 'worker1', seasonId: 's1');
  @override
  Future<String> addFarmer({
    required int number,
    required String name,
    String? phone,
    Map<String, int> agreedPrices = const {},
  }) => throw DuplicateFarmerNumber(number);
}
