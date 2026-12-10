import 'package:date_agency/app.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/data/repositories.dart';
import 'package:date_agency/domain/accounts.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

const _plate = '123 تونس 4567';

class _Seed {
  _Seed(this.db, this.factory, this.person, this.farmer);
  final FakeFirebaseFirestore db;
  final String factory;
  final String person;
  final String farmer;
}

Future<_Seed> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final farmer = await repo.addFarmer(number: 17, name: 'محمد بن علي');
  final factory = await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.factory, name: 'معمل الواحة'),
  );
  final person = await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.person, name: 'سالم التاجر'),
  );
  return _Seed(db, factory, person, farmer);
}

/// A saved truck (step 1 done): 100 boxes x 2 kg, gross 10350 -> net 10150 kg.
Future<String> _truck(
  _Seed s, {
  int boxes = 100,
  int gross = 10350000,
  String status = 'active',
}) async {
  final id = await repoFor(s.db).addMovement(
    Movement(
      id: '',
      kind: MovementKind.shipment,
      date: DateTime.now(),
      seasonId: 's1',
      buyerId: s.factory,
      boxCount: boxes,
      tareGrams: 2000,
      grossGrams: gross,
      truck: const Truck(plate: _plate, driverName: 'علي'),
      createdBy: 'owner1',
    ),
  );
  if (status == 'cancelled') {
    await s.db.doc('movements/$id').update({'status': 'cancelled'});
  }
  return id;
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

FilledButton _saveButton(WidgetTester t) =>
    t.widget<FilledButton>(find.widgetWithText(FilledButton, S.save));

Future<void> _completeTwoLines(WidgetTester t) async {
  await _pick(t, 'lineVariety0', 'صنف أول');
  await _type(t, 'lineKg0', '6000');
  await _type(t, 'linePrice0', '3.5');
  await t.tap(find.text(S.addVarietyLine));
  await t.pumpAndSettle();
  await _pick(t, 'lineVariety1', 'صنف ثاني');
  await _type(t, 'lineKg1', '4000');
  await _type(t, 'linePrice1', '1.5');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2800);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });

  test('truck completion is owner-only in redirectFor', () {
    const worker = Session(
      SessionStatus.ready,
      user: AppUser(
        uid: 'w',
        username: 'w',
        displayName: 'w',
        role: Role.worker,
      ),
    );
    const owner = Session(
      SessionStatus.ready,
      user: AppUser(
        uid: 'o',
        username: 'o',
        displayName: 'o',
        role: Role.owner,
      ),
    );
    expect(redirectFor(worker, '/truck/abc/complete'), '/');
    expect(redirectFor(worker, '/pending'), '/');
    expect(redirectFor(worker, '/truck/new'), isNull);
    expect(redirectFor(owner, '/truck/abc/complete'), isNull);
    expect(redirectFor(owner, '/pending'), isNull);
  });

  testWidgets('worker form has no money fields; saves a truck with no price', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new');
    expect(find.byKey(const Key('linePrice0')), findsNothing);
    expect(find.text(S.buyPriceField), findsNothing);
    await _pick(tester, 'buyerPicker', 'معمل الواحة');
    await _type(tester, 'plate', _plate);
    await _type(tester, 'driverName', 'علي');
    await _type(tester, 'driverPhone', '98000000');
    await _type(tester, 'boxes', '100');
    await _type(tester, 'tare', '2');
    await _type(tester, 'gross', '10350');
    expect(find.text('10150 كغ'), findsOneWidget);
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final docs = (await s.db.collection('movements').get()).docs;
    expect(docs, hasLength(1));
    final d = docs.single.data();
    expect(d['kind'], 'shipment');
    expect(d['buyerId'], s.factory);
    expect(d['boxCount'], 100);
    expect(d['tareGrams'], 2000);
    expect(d['grossGrams'], 10350000);
    expect(d['createdBy'], 'worker1');
    expect(d['truck'], {
      'plate': _plate,
      'driverName': 'علي',
      'driverPhone': '98000000',
    });
    expect((await s.db.collection('movementPrices').get()).docs, isEmpty);
  });

  testWidgets('person buyer may have 0 boxes; factory may not', (tester) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new');
    await _pick(tester, 'buyerPicker', 'معمل الواحة');
    await _type(tester, 'plate', _plate);
    await _type(tester, 'boxes', '0');
    await _type(tester, 'tare', '2');
    await _type(tester, 'gross', '500');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect((await s.db.collection('movements').get()).docs, isEmpty);

    await _pick(tester, 'buyerPicker', 'سالم التاجر');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final docs = (await s.db.collection('movements').get()).docs;
    expect(docs.single['boxCount'], 0);
    expect(docs.single['buyerId'], s.person);
  });

  testWidgets('plate is optional for a person, required for a factory', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new');
    await _pick(tester, 'buyerPicker', 'معمل الواحة');
    await _type(tester, 'boxes', '10');
    await _type(tester, 'tare', '2');
    await _type(tester, 'gross', '500');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect((await s.db.collection('movements').get()).docs, isEmpty);
    expect(find.text(S.fieldRequired), findsOneWidget);

    await _pick(tester, 'buyerPicker', 'سالم التاجر');
    expect(find.text(S.fieldRequired), findsNothing);
    // The person's own boxes only serve the net: the hint says so.
    expect(find.text(S.personBoxesHint), findsOneWidget);
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final docs = (await s.db.collection('movements').get()).docs;
    expect(docs.single['buyerId'], s.person);
    expect(docs.single['truck']['plate'], '');
  });

  testWidgets('warns, without blocking, when boxes exceed full ones', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new');
    await _pick(tester, 'buyerPicker', 'معمل الواحة');
    await _type(tester, 'boxes', '5');
    expect(find.text(S.boxesExceedWarning(5, 0)), findsOneWidget);
    expect(find.text(S.fullOfFactory(0)), findsOneWidget);
    await _type(tester, 'tare', '2');
    await _type(tester, 'gross', '100');
    await _type(tester, 'plate', _plate);
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('too many boxes: lists the full boxes of other factories', (
    tester,
  ) async {
    final s = await _seeded();
    final repo = repoFor(s.db);
    final nakhla = await repo.addBuyer(
      const Buyer(
        id: '',
        type: BuyerType.factory,
        name: 'معمل النخلة',
        boxColor: 'red',
      ),
    );
    Movement mv(MovementKind k, int n, {String? farmer}) => Movement(
      id: '',
      kind: k,
      date: DateTime(2026, 12, 1),
      seasonId: 's1',
      farmerId: farmer,
      buyerId: nakhla,
      boxCount: n,
      tareGrams: k == MovementKind.delivery ? 2000 : null,
      grossGrams: k == MovementKind.delivery ? 800000 : null,
      variety: k == MovementKind.delivery ? 'صنف أول' : null,
      createdBy: 'owner1',
    );
    await repo.addMovement(mv(MovementKind.factoryBoxesIn, 40));
    await repo.addMovement(
      mv(MovementKind.farmerBoxesOut, 40, farmer: s.farmer),
    );
    await repo.addMovement(mv(MovementKind.delivery, 40, farmer: s.farmer));
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new');
    await _pick(tester, 'buyerPicker', 'معمل الواحة');
    await _type(tester, 'boxes', '40');
    expect(
      find.descendant(
        of: find.byKey(const Key('boxesExceed')),
        matching: find.text(S.heldOf(40, 'معمل النخلة · أحمر')),
      ),
      findsOneWidget,
    );
    // The right factory: no warning.
    await _pick(tester, 'buyerPicker', 'معمل النخلة');
    expect(find.text(S.fullOfFactory(40)), findsOneWidget);
    expect(find.byKey(const Key('boxesExceed')), findsNothing);
  });

  testWidgets('negative net blocks save', (tester) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new');
    await _type(tester, 'boxes', '10');
    await _type(tester, 'tare', '2');
    await _type(tester, 'gross', '10');
    expect(find.text(S.negativeNet), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('loading in weighings: totals and the net of each grade', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new');
    await _pick(tester, 'buyerPicker', 'سالم التاجر');
    await _type(tester, 'plate', _plate);
    await _pick(tester, 'variety', 'صنف أول');
    await _type(tester, 'boxes', '10');
    await _type(tester, 'tare', '2');
    await _type(tester, 'gross', '520');
    await tester.tap(find.byKey(const Key('addWeighing')));
    await tester.pumpAndSettle();
    // Same grade and tare as the last one.
    await _pick(tester, 'variety:1', 'صنف ثاني');
    await _type(tester, 'boxes:1', '5');
    await _type(tester, 'gross:1', '310');
    await tester.tap(find.byKey(const Key('addWeighing')));
    await tester.pumpAndSettle();
    await _type(tester, 'boxes:2', '4');
    await _type(tester, 'gross:2', '208');
    expect(find.text(S.weighingTotals(19, '1038 كغ')), findsOneWidget);
    // The third weighing kept صنف ثاني and the 2 كغ tare.
    expect(find.text('صنف أول: 500 كغ'), findsOneWidget);
    expect(find.text('صنف ثاني: 500 كغ'), findsOneWidget);
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final doc = (await s.db.collection('movements').get()).docs.single;
    expect(doc['boxCount'], 19);
    expect(doc['grossGrams'], 1038000);
    expect(doc['varietyLines'], [
      {'variety': 'صنف أول', 'agencyNetGrams': 500000},
      {'variety': 'صنف ثاني', 'agencyNetGrams': 500000},
    ]);
    expect(doc['weighings'], hasLength(3));
    expect((doc['weighings'] as List)[2], {
      'boxCount': 4,
      'tareGrams': 2000,
      'grossGrams': 208000,
      'variety': 'صنف ثاني',
    });
  });


  testWidgets('failed save re-enables the form and shows a snackbar', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(
      tester,
      s.db,
      uid: 'worker1',
      location: '/truck/new',
      overrides: [repoProvider.overrideWith((ref) => _FailingRepo(s.db))],
    );
    await _pick(tester, 'buyerPicker', 'سالم التاجر');
    await _type(tester, 'plate', _plate);
    await _type(tester, 'boxes', '0');
    await _type(tester, 'gross', '500');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.textContaining(S.writeFailed('')), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('saved truck without price is pending; completing clears it and '
      'the buyer account shows 27000.000 د', (tester) async {
    final s = await _seeded();
    final id = await _truck(s);
    await pumpAt(tester, s.db, uid: 'owner1', location: '/pending');
    expect(find.text(S.pendingTrucks), findsOneWidget);
    expect(find.textContaining(_plate), findsOneWidget);
    await tester.tap(find.textContaining(_plate));
    await tester.pumpAndSettle();
    expect(find.text(S.completeTruck), findsOneWidget);
    // No saved sale yet: no "after labour" figure.
    expect(find.text(S.afterLabour), findsNothing);
    await _completeTwoLines(tester);
    expect(find.textContaining('-150 كغ'), findsOneWidget);
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();

    final price = await s.db.doc('movementPrices/$id').get();
    expect(price['factoryWeightGrams'], 10000000);
    expect(price['saleLines'], hasLength(2));
    // The movement doc itself never carries money.
    expect(
      (await s.db.doc('movements/$id').get()).data()!.keys,
      isNot(contains('saleLines')),
    );

    await pumpAt(tester, s.db, uid: 'owner1', location: '/pending');
    expect(find.textContaining(_plate), findsNothing);
    expect(find.text(S.nothingPending), findsNWidgets(3));

    await pumpAt(tester, s.db, uid: 'owner1', location: '/buyers/${s.factory}');
    expect(find.text('27000.000 د'), findsWidgets);
  });

  testWidgets('completion form is prefilled when a sale exists', (
    tester,
  ) async {
    final s = await _seeded();
    final id = await _truck(s);
    await repoFor(s.db).setPrice(
      id,
      const ShipmentPrice(
        movementId: '',
        factoryWeightGrams: 10000000,
        saleLines: [
          SaleLine(
            variety: allVarieties,
            factoryGrams: 10000000,
            priceMillimesPerKg: 2000,
          ),
        ],
      ),
    );
    await pumpAt(tester, s.db, uid: 'owner1', location: '/truck/$id/complete');
    expect(find.text(S.afterLabour), findsOneWidget);
    await _type(tester, 'linePrice0', '2.5');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final price = await s.db.doc('movementPrices/$id').get();
    expect(price['version'], 2);
    expect((price['saleLines'] as List).single['priceMillimesPerKg'], 2500);
  });

  testWidgets('worker cannot open /truck/:id/complete', (tester) async {
    final s = await _seeded();
    final id = await _truck(s);
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/$id/complete');
    expect(find.text(S.completeTruck), findsNothing);
    expect(find.text(S.appTitle), findsWidgets);
  });

  testWidgets('pending lists deliveries without price and skips cancelled', (
    tester,
  ) async {
    final s = await _seeded();
    final repo = repoFor(s.db);
    Movement delivery() => Movement(
      id: '',
      kind: MovementKind.delivery,
      date: DateTime.now(),
      seasonId: 's1',
      farmerId: s.farmer,
      buyerId: s.factory,
      boxCount: 10,
      tareGrams: 2000,
      grossGrams: 520000,
      variety: 'صنف أول',
      createdBy: 'owner1',
    );
    final noPrice = await repo.addMovement(delivery());
    await repo.addMovement(
      delivery(),
      price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
    );
    final cancelled = await repo.addMovement(delivery());
    await s.db.doc('movements/$cancelled').update({'status': 'cancelled'});
    await _truck(s, status: 'cancelled');

    await pumpAt(tester, s.db, uid: 'owner1', location: '/pending');
    expect(find.text(S.pendingDeliveries), findsOneWidget);
    expect(find.textContaining('محمد بن علي'), findsOneWidget);
    expect(find.textContaining(_plate), findsNothing);
    await tester.tap(find.textContaining('محمد بن علي'));
    await tester.pumpAndSettle();
    expect(find.text(S.editDelivery), findsOneWidget);
    expect(noPrice, isNotEmpty);
  });

  testWidgets('worker fixes today\'s truck: version 2, price untouched', (
    tester,
  ) async {
    final s = await _seeded();
    final id = await AgencyRepository(s.db, 'worker1', seasonId: 's1')
        .addMovement(
          Movement(
            id: '',
            kind: MovementKind.shipment,
            date: DateTime.now(),
            seasonId: 's1',
            buyerId: s.person,
            boxCount: 0,
            tareGrams: 0,
            grossGrams: 500000,
            truck: const Truck(plate: _plate),
            createdBy: 'worker1',
          ),
        );
    await pumpAt(tester, s.db, uid: 'worker1', location: '/truck/new?edit=$id');
    await _type(tester, 'gross', '600');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final doc = await s.db.doc('movements/$id').get();
    expect(doc['grossGrams'], 600000);
    expect(doc['version'], 2);
    expect((await s.db.collection('movementPrices').get()).docs, isEmpty);
  });

  testWidgets('buyer file lists cancelled trucks with a tag', (tester) async {
    final s = await _seeded();
    await _truck(s, status: 'cancelled');
    await pumpAt(tester, s.db, uid: 'owner1', location: '/buyers/${s.factory}');
    expect(find.textContaining(S.cancelledTag), findsOneWidget);
    expect(find.text(S.owesMe), findsOneWidget);
    expect(find.text('0.000 د'), findsWidgets);
  });
  testWidgets('a new sale gets one line per grade at the agreed prices', (
    tester,
  ) async {
    final s = await _seeded();
    final repo = repoFor(s.db);
    await repo.setBuyerPrices(s.factory, {'صنف أول': 3200});
    final id = await repo.addMovement(
      Movement(
        id: '',
        kind: MovementKind.shipment,
        date: DateTime.now(),
        seasonId: 's1',
        buyerId: s.factory,
        boxCount: 100,
        tareGrams: 2000,
        grossGrams: 10350000,
        truck: const Truck(plate: _plate),
        varietyLines: const [
          VarietyLine(variety: 'صنف أول', agencyNetGrams: 6000000),
          VarietyLine(variety: 'مجبودة', agencyNetGrams: 4150000),
        ],
        createdBy: 'owner1',
      ),
    );
    await pumpAt(tester, s.db, uid: 'owner1', location: '/truck/$id/complete');
    String price(int i) => tester
        .widget<TextField>(
          find.descendant(
            of: find.byKey(Key('linePrice$i')),
            matching: find.byType(TextField),
          ),
        )
        .controller!
        .text;
    expect(price(0), '3.2');
    // No agreed price for مجبودة: left empty to type.
    expect(price(1), '');
  });
}

class _FailingRepo extends AgencyRepository {
  _FailingRepo(FakeFirebaseFirestore db) : super(db, 'worker1', seasonId: 's1');
  @override
  Future<String> addMovement(Movement m, {DeliveryPrice? price}) =>
      throw StateError('boom');
}
