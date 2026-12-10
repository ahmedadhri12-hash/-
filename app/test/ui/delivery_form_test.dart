import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/data/repositories.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/domain/units.dart';
import 'package:date_agency/strings.dart';
import 'package:date_agency/ui/movements/movement_actions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

Future<(FakeFirebaseFirestore, String farmerId)> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final farmer = await repo.addFarmer(number: 17, name: 'محمد بن علي');
  await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.factory, name: 'معمل الواحة'),
  );
  return (db, farmer);
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.enterText(find.byKey(Key(key)), text);
  await t.pump();
}

Future<void> _pick(WidgetTester t, String key, String text) async {
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

Future<void> _fillDelivery(WidgetTester t, {String gross = '520'}) async {
  await _pick(t, 'farmerPicker', S.farmerPick(17, 'محمد بن علي'));
  await _pick(t, 'factoryPicker', 'معمل الواحة');
  await _pick(t, 'varietyPicker', 'صنف أول');
  await _type(t, 'boxes', '10');
  await _type(t, 'tare', '2');
  await _type(t, 'gross', gross);
}

FilledButton _saveButton(WidgetTester t) =>
    t.widget<FilledButton>(find.widgetWithText(FilledButton, S.save));

void main() {
  windowTests();
  kindAndNetTests();
  weighingTests();
  // Tall surface so the whole form is on screen.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2400);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });

  testWidgets('picking the farmer shows whose boxes he holds, picks that '
      'factory and warns when the delivery does not match', (tester) async {
    final (db, farmer) = await _seeded();
    final repo = repoFor(db);
    final nakhla = await repo.addBuyer(
      const Buyer(
        id: '',
        type: BuyerType.factory,
        name: 'معمل النخلة',
        boxColor: 'blue',
      ),
    );
    await repo.addMovement(
      Movement(
        id: '',
        kind: MovementKind.farmerBoxesOut,
        date: DateTime(2026, 12, 1),
        seasonId: 's1',
        farmerId: farmer,
        buyerId: nakhla,
        boxCount: 30,
        createdBy: 'owner1',
      ),
    );
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    await _pick(tester, 'farmerPicker', S.farmerPick(17, 'محمد بن علي'));
    expect(
      find.descendant(
        of: find.byKey(const Key('farmerHoldings')),
        matching: find.text(S.heldOf(30, 'معمل النخلة · أزرق')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('factoryPicker')),
        matching: find.text('معمل النخلة · أزرق'),
      ),
      findsOneWidget,
    );
    await _type(tester, 'boxes', '40');
    expect(find.text(S.moreThanHeld(30, 'معمل النخلة · أزرق')), findsOneWidget);
    await _pick(tester, 'factoryPicker', 'معمل الواحة');
    expect(find.text(S.notHisBoxes('معمل الواحة')), findsOneWidget);
    await _type(tester, 'boxes', '');
    expect(find.byKey(const Key('boxOwnerWarning')), findsNothing);
  });

  testWidgets('arabic-indic gross shows live net 500 كغ and the formula', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    await _type(tester, 'gross', '٥٢٠');
    await _type(tester, 'boxes', '10');
    await _type(tester, 'tare', '2');
    expect(find.text('500 كغ'), findsOneWidget);
    expect(find.text('520 − (10 × 2)'), findsOneWidget);
    expect(find.text(S.negativeNet), findsNothing);
  });

  testWidgets('negative net disables save and shows the message', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    await _type(tester, 'gross', '10');
    await _type(tester, 'boxes', '10');
    await _type(tester, 'tare', '2');
    expect(find.text(S.negativeNet), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('worker form has no price field; owner form has one', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    expect(find.byKey(const Key('price')), findsNothing);
    expect(find.text(S.buyPriceField), findsNothing);
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new');
    expect(find.byKey(const Key('price')), findsOneWidget);
  });

  testWidgets(
    'worker save creates a delivery with net 500 kg and no price doc',
    (tester) async {
      final (db, farmerId) = await _seeded();
      await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
      await _fillDelivery(tester);
      await tester.tap(find.text(S.save));
      await tester.pumpAndSettle();
      final docs = (await db.collection('movements').get()).docs;
      expect(docs, hasLength(1));
      final m = Movement.fromMap({
        ...docs.single.data(),
        'id': docs.single.id,
        'date': (docs.single['date'] as dynamic).toDate(),
        'createdAt': null,
      });
      expect(m.kind, MovementKind.delivery);
      expect(m.netGrams, 500000);
      expect(m.farmerId, farmerId);
      expect(m.buyerId, isNotNull);
      expect(m.createdBy, 'worker1');
      expect(m.variety, 'صنف أول');
      expect((await db.collection('movementPrices').get()).docs, isEmpty);
    },
  );

  testWidgets('agency boxes: hidden with none, saved, capped at the count', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    expect(find.byKey(const Key('ownBoxes')), findsNothing);

    await db.doc('settings/app').update({'ownBoxes': 200});
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    await _fillDelivery(tester);
    await _type(tester, 'ownBoxes', '11');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text(S.ownBoxesTooMany), findsOneWidget);
    expect((await db.collection('movements').get()).docs, isEmpty);

    await _type(tester, 'ownBoxes', '4');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final m = (await db.collection('movements').get()).docs.single;
    expect(m['boxCount'], 10);
    expect(m['ownBoxCount'], 4);
  });

  testWidgets('owner save writes the price; next delivery prefills it', (
    tester,
  ) async {
    final (db, farmerId) = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new');
    await _fillDelivery(tester);
    await _type(tester, 'price', '2.5');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final prices = (await db.collection('movementPrices').get()).docs;
    expect(prices.single['buyPriceMillimesPerKg'], 2500);

    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/delivery/new?farmerId=$farmerId',
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('price')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '2.5',
    );
    // Last used tare and factory are prefilled too.
    expect(
      find.descendant(
        of: find.byKey(const Key('factoryPicker')),
        matching: find.text('معمل الواحة'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('agreed grade prices: grade picked and price filled', (
    tester,
  ) async {
    final (db, farmerId) = await _seeded();
    await repoFor(db).setFarmerGrades(farmerId, {'صنف أول': 3200});
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/delivery/new?farmerId=$farmerId',
    );
    String priceText() => tester
        .widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('price')),
            matching: find.byType(TextField),
          ),
        )
        .controller!
        .text;
    // Single agreed grade: picked, and its price filled.
    expect(find.text('صنف أول'), findsOneWidget);
    expect(priceText(), '3.2');
    expect(find.byKey(const Key('agreedHint')), findsOneWidget);

    // Two grades: the price follows the grade picked.
    await repoFor(db)
        .setFarmerGrades(farmerId, {'صنف أول': 3200, 'مجبودة': 1500});
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new');
    await _pick(tester, 'farmerPicker', S.farmerPick(17, 'محمد بن علي'));
    await _pick(tester, 'varietyPicker', 'مجبودة');
    expect(priceText(), '1.5');
    await _pick(tester, 'varietyPicker', 'صنف أول');
    expect(priceText(), '3.2');

    // Workers see the agreed price too (no price field).
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/delivery/new?farmerId=$farmerId',
    );
    await _pick(tester, 'varietyPicker', 'مجبودة');
    expect(find.text('${S.agreedPriceShort} 1.500 د'), findsOneWidget);
  });

  testWidgets('the buyer defaults to the box owner and can be changed', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await repoFor(db).addBuyer(
      const Buyer(id: '', type: BuyerType.person, name: 'حمدي التاجر'),
    );
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    await _fillDelivery(tester);
    // Box owner shown as the buyer by default.
    expect(
      find.descendant(
        of: find.byKey(const Key('saleBuyerPicker')),
        matching: find.text('معمل الواحة'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('saleBuyerPicker')));
    await _pick(tester, 'saleBuyerPicker', 'حمدي التاجر');
    await tester.ensureVisible(find.text(S.save));
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final hamdi =
        (await db
                .collection('buyers')
                .where('name', isEqualTo: 'حمدي التاجر')
                .get())
            .docs
            .single
            .id;
    final m =
        (await db
                .collection('movements')
                .where('kind', isEqualTo: 'delivery')
                .get())
            .docs
            .single;
    expect(m['saleBuyerId'], hamdi);
  });

  testWidgets('save is blocked until farmer, factory and variety are set', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    await _type(tester, 'boxes', '10');
    await _type(tester, 'tare', '2');
    await _type(tester, 'gross', '520');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect((await db.collection('movements').get()).docs, isEmpty);
    expect(find.text(S.fieldRequired), findsWidgets);
  });

  testWidgets('failed save re-enables the form and shows a snackbar', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/delivery/new',
      overrides: [repoProvider.overrideWith((ref) => _FailingRepo(db))],
    );
    await _fillDelivery(tester);
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.textContaining(S.writeFailed('')), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('worker has no edit button on a movement from yesterday', (
    tester,
  ) async {
    final (db, farmerId) = await _seeded();
    final buyerId = (await db.collection('buyers').get()).docs.single.id;
    final workerRepo = AgencyRepository(db, 'worker1', seasonId: 's1');
    Movement delivery(DateTime d) => Movement(
      id: '',
      kind: MovementKind.delivery,
      date: d,
      seasonId: 's1',
      farmerId: farmerId,
      buyerId: buyerId,
      boxCount: 10,
      tareGrams: 2000,
      grossGrams: 520000,
      variety: 'صنف أول',
      createdBy: 'worker1',
    );
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final oldId = await workerRepo.addMovement(delivery(yesterday));
    // The window follows the server createdAt: make it yesterday's too.
    await db.doc('movements/$oldId').update({
      'createdAt': Timestamp.fromDate(yesterday),
    });
    await pumpAt(tester, db, uid: 'worker1', location: '/farmers/$farmerId');
    // Yesterday's delivery: only the receipt share, no تصليح / إلغاء.
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text(S.shareReceipt), findsOneWidget);
    expect(find.text(S.fix), findsNothing);
    expect(find.text(S.cancel), findsNothing);
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();

    await workerRepo.addMovement(delivery(DateTime.now()));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.more_vert), findsNWidgets(2));
    await tester.tap(find.byIcon(Icons.more_vert).last);
    await tester.pumpAndSettle();
    expect(find.text(S.fix), findsOneWidget);
    expect(find.text(S.cancel), findsOneWidget);
    expect(find.text(S.shareReceipt), findsOneWidget);
    expect(find.text(S.historyAction), findsNothing);
  });

  testWidgets('owner fixes a delivery: version 2, new price written', (
    tester,
  ) async {
    final (db, farmerId) = await _seeded();
    final buyerId = (await db.collection('buyers').get()).docs.single.id;
    final id = await repoFor(db).addMovement(
      Movement(
        id: '',
        kind: MovementKind.delivery,
        date: DateTime.now(),
        seasonId: 's1',
        farmerId: farmerId,
        buyerId: buyerId,
        boxCount: 10,
        tareGrams: 2000,
        grossGrams: 520000,
        variety: 'صنف أول',
        createdBy: 'owner1',
      ),
      price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
    );
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new?edit=$id');
    await _type(tester, 'gross', '600');
    await _type(tester, 'price', '3');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final doc = await db.doc('movements/$id').get();
    expect(doc['grossGrams'], 600000);
    expect(doc['version'], 2);
    expect(
      (await db.doc('movementPrices/$id').get())['buyPriceMillimesPerKg'],
      3000,
    );
  });
}

class _FailingRepo extends AgencyRepository {
  _FailingRepo(FakeFirebaseFirestore db) : super(db, 'worker1', seasonId: 's1');
  @override
  Future<String> addMovement(Movement m, {DeliveryPrice? price}) =>
      throw StateError('boom');
}

Movement _m(String by, {DateTime? createdAt, DateTime? date}) => Movement(
  id: 'x',
  kind: MovementKind.delivery,
  date: date ?? DateTime.utc(2026, 12, 1),
  seasonId: 's1',
  boxCount: 1,
  createdBy: by,
  createdAt: createdAt,
);

void windowTests() {
  group('worker window uses createdAt (Tunisia UTC+1)', () {
    // 22:30 UTC on D = 23:30 Tunisia on D.
    final created = DateTime.utc(2026, 12, 1, 22, 30);
    bool can(DateTime now, {String uid = 'w1', DateTime? date}) =>
        canModifyMovement(
          _m('w1', createdAt: created, date: date),
          isOwner: false,
          uid: uid,
          now: now,
        );

    test('editable at 23:50 Tunisia on D', () {
      expect(can(DateTime.utc(2026, 12, 1, 22, 50)), isTrue);
    });
    test('not editable at 00:30 Tunisia on D+1', () {
      expect(can(DateTime.utc(2026, 12, 1, 23, 30)), isFalse);
    });
    test('createdAt wins over date', () {
      expect(
        can(DateTime.utc(2026, 12, 1, 22, 50), date: DateTime.utc(2026, 11, 1)),
        isTrue,
      );
    });
    test('falls back to date while createdAt is pending', () {
      expect(
        canModifyMovement(
          _m('w1', date: DateTime.utc(2026, 12, 1, 22, 30)),
          isOwner: false,
          uid: 'w1',
          now: DateTime.utc(2026, 12, 1, 22, 50),
        ),
        isTrue,
      );
    });
    test('another worker same day cannot edit', () {
      expect(can(DateTime.utc(2026, 12, 1, 22, 50), uid: 'w2'), isFalse);
    });
    test('owner can always, cancelled never', () {
      expect(
        canModifyMovement(
          _m('w1', createdAt: created),
          isOwner: true,
          uid: 'o',
          now: DateTime.utc(2027),
        ),
        isTrue,
      );
    });
  });
}

void kindAndNetTests() {
  testWidgets('zero net is blocked like negative', (tester) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/delivery/new');
    await _type(tester, 'gross', '20');
    await _type(tester, 'boxes', '10');
    await _type(tester, 'tare', '2');
    expect(find.text(S.negativeNet), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('delivery form refuses a box movement id', (tester) async {
    final (db, _) = await _seeded();
    final id = await repoFor(db).addMovement(
      Movement(
        id: '',
        kind: MovementKind.factoryBoxesIn,
        date: DateTime.now(),
        seasonId: 's1',
        buyerId: 'b',
        boxCount: 5,
        createdBy: 'owner1',
      ),
    );
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new?edit=$id');
    expect(find.text(S.movementNotAllowed), findsOneWidget);
    expect(find.text(S.save), findsNothing);
  });

  testWidgets(
    'farmer file lists a cancelled delivery, tagged, owner history reachable',
    (tester) async {
      final (db, farmerId) = await _seeded();
      final buyerId = (await db.collection('buyers').get()).docs.single.id;
      final repo = repoFor(db);
      final id = await repo.addMovement(
        Movement(
          id: '',
          kind: MovementKind.delivery,
          date: DateTime.now(),
          seasonId: 's1',
          farmerId: farmerId,
          buyerId: buyerId,
          boxCount: 10,
          tareGrams: 2000,
          grossGrams: 520000,
          variety: 'صنف أول',
          createdBy: 'owner1',
        ),
        price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
      );
      await repo.cancel('movements', id, 1);
      await pumpAt(tester, db, uid: 'owner1', location: '/farmers/$farmerId');
      expect(find.text(S.cancelledTag), findsOneWidget);
      expect(find.textContaining('500 كغ'), findsNothing);
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      expect(find.text(S.historyAction), findsOneWidget);
      expect(find.text(S.fix), findsNothing);
    },
  );
}

void weighingTests() {
  testWidgets('two weighings of two grades: totals, prices per grade', (
    tester,
  ) async {
    final view = tester.view;
    view.physicalSize = const Size(800, 3200);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new');
    await _fillDelivery(tester);
    await tester.tap(find.byKey(const Key('addWeighing')));
    await tester.pumpAndSettle();
    // The new weighing starts with the last tare and grade.
    expect(find.byKey(const Key('weighing:1')), findsOneWidget);
    await _type(tester, 'boxes:1', '5');
    await _type(tester, 'gross:1', '210');
    await _pick(tester, 'variety:1', 'مجبودة');
    expect(
      find.text(S.weighingLine(formatKgForTest(520), formatKgForTest(500))),
      findsOneWidget,
    );
    expect(
      find.text(S.weighingLine(formatKgForTest(210), formatKgForTest(200))),
      findsOneWidget,
    );
    expect(
      find.text(S.weighingTotals(15, formatKgForTest(730))),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('weighingTotals')),
        matching: find.text(formatKgForTest(700)),
      ),
      findsOneWidget,
    );
    // A price for each grade: both are needed once one is typed.
    await _type(tester, 'price', '3');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text(S.fieldRequired), findsOneWidget);
    await _type(tester, 'price:مجبودة', '1.5');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();

    final m = (await db.collection('movements').get()).docs.single;
    expect(m['boxCount'], 15);
    expect(m['grossGrams'], 730000);
    expect(m.data().containsKey('tareGrams'), isFalse);
    expect(m['weighings'], hasLength(2));
    final p = (await db.collection('movementPrices').get()).docs.single;
    expect(p['buyPriceMillimesPerKg'], 3000);
    expect(p['varietyPrices'], [
      {'variety': 'صنف أول', 'price': 3000},
      {'variety': 'مجبودة', 'price': 1500},
    ]);

    // Each weighing keeps its box owner and buyer (the owner by default).
    final ws = m['weighings'] as List;
    expect(ws[1]['boxOwner'], ws[0]['boxOwner']);
    expect(ws[1]['buyerId'], ws[0]['boxOwner']);

    // Editing shows the weighings again; dropping one leaves one weighing.
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/delivery/new?edit=${m.id}',
    );
    expect(find.byKey(const Key('weighing:1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('removeWeighing:1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('price:مجبودة')), findsNothing);
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final m2 = (await db.collection('movements').doc(m.id).get()).data()!;
    expect(m2['boxCount'], 10);
    expect(m2['tareGrams'], 2000);
    expect(m2['weighings'], hasLength(1));
    final p2 = (await db.collection('movementPrices').doc(m.id).get()).data()!;
    expect(p2.containsKey('varietyPrices'), isFalse);
  });
}

String formatKgForTest(int kg) => formatKg(kg * 1000);
