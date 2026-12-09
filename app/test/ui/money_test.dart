import 'package:date_agency/app.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/domain/accounts.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

const _plate = '123 تونس 4567';

class _Seed {
  _Seed(this.db, this.farmer, this.factory, this.truck);
  final FakeFirebaseFirestore db;
  final String farmer;
  final String factory;
  final String truck;
}

/// Farmer delivery worth 862.000 د (344.8 kg x 2.5), a factory and a truck
/// sold for 27000.000 د.
Future<_Seed> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final farmer = await repo.addFarmer(number: 17, name: 'محمد بن علي');
  final factory = await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.factory, name: 'معمل الواحة'),
  );
  await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.delivery,
      date: DateTime.now(),
      seasonId: 's1',
      farmerId: farmer,
      buyerId: factory,
      boxCount: 1,
      tareGrams: 2000,
      grossGrams: 346800,
      variety: 'صنف أول',
      createdBy: 'owner1',
    ),
    price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
  );
  final truck = await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.shipment,
      date: DateTime.now(),
      seasonId: 's1',
      buyerId: factory,
      boxCount: 100,
      tareGrams: 2000,
      grossGrams: 10350000,
      truck: const Truck(plate: _plate),
      createdBy: 'owner1',
    ),
  );
  await repo.setPrice(
    truck,
    const ShipmentPrice(
      movementId: '',
      factoryWeightGrams: 10000000,
      saleLines: [
        SaleLine(
          variety: allVarieties,
          factoryGrams: 10000000,
          priceMillimesPerKg: 2700,
        ),
      ],
    ),
  );
  return _Seed(db, farmer, factory, truck);
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.enterText(find.byKey(Key(key)), text);
  await t.pump();
}

Future<void> _pick(
  WidgetTester t,
  String key,
  String text, {
  bool partial = false,
}) async {
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(partial ? find.textContaining(text) : find.text(text));
  await t.pumpAndSettle();
}

Future<void> _menu(WidgetTester t, Finder row, String action) async {
  await t.tap(find.descendant(of: row, matching: find.byIcon(Icons.more_vert)));
  await t.pumpAndSettle();
  await t.tap(find.text(action));
  await t.pumpAndSettle();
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

  test('every money route is owner-only in redirectFor', () {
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
    for (final l in [
      '/money/payments/new',
      '/money/expenses',
      '/money/expenses/new',
      '/money/payments/p1/history',
      '/money/expenses/e1/history',
    ]) {
      expect(redirectFor(worker, l), '/', reason: l);
      expect(redirectFor(owner, l), isNull, reason: l);
    }
  });

  testWidgets('paying a farmer 862 brings يسالني to 0.000 د', (tester) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'owner1', location: '/farmers/${s.farmer}');
    expect(find.text('862.000 د'), findsWidgets);
    await tester.tap(find.text(S.payFarmer));
    await tester.pumpAndSettle();
    await _type(tester, 'amount', '862');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();

    final docs = (await s.db.collection('payments').get()).docs;
    expect(docs, hasLength(1));
    expect(docs.single['direction'], 'toFarmer');
    expect(docs.single['partyId'], s.farmer);
    expect(docs.single['amountMillimes'], 862000);
    expect(docs.single['version'], 1);
    // Back on the farmer file: nothing left to pay.
    expect(find.text(S.iOweHim), findsOneWidget);
    expect(find.text('0.000 د'), findsOneWidget);
  });

  testWidgets('pay a chosen delivery: the newer one, not the oldest', (
    tester,
  ) async {
    final s = await _seeded();
    final repo = repoFor(s.db);
    final newer = await repo.addMovement(
      Movement(
        id: '',
        kind: MovementKind.delivery,
        date: DateTime.now().add(const Duration(minutes: 1)),
        seasonId: 's1',
        farmerId: s.farmer,
        buyerId: s.factory,
        boxCount: 0,
        tareGrams: 0,
        grossGrams: 200000,
        variety: 'مجبودة',
        createdBy: 'owner1',
      ),
      price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 1000),
    );
    final oldest =
        (await s.db
                .collection('movements')
                .where('grossGrams', isEqualTo: 346800)
                .get())
            .docs
            .single
            .id;
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpAt(
      tester,
      s.db,
      uid: 'owner1',
      location: '/money/payments/new?party=${s.farmer}',
    );
    expect(find.byKey(Key('payDelivery:$oldest')), findsOneWidget);
    await tester.tap(find.byKey(Key('payDelivery:$newer')));
    await tester.pumpAndSettle();
    // Amount filled with what is left on it: 200 kg x 1 د.
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('amount')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '200',
    );
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final p = (await s.db.collection('payments').get()).docs.single;
    expect(p['movementIds'], [newer]);
    expect(p['amountMillimes'], 200000);
    // Farmer file: the newer is paid, the oldest still has all left.
    await pumpAt(tester, s.db, uid: 'owner1', location: '/farmers/${s.farmer}');
    expect(
      tester.widget<Text>(find.byKey(Key('deliveryPaid:$newer'))).data,
      S.farmerPaid,
    );
    expect(
      tester.widget<Text>(find.byKey(Key('deliveryPaid:$oldest'))).data,
      S.leftToPay('862.000 د'),
    );
    // The form no longer offers the paid one.
    await pumpAt(
      tester,
      s.db,
      uid: 'owner1',
      location: '/money/payments/new?party=${s.farmer}',
    );
    expect(find.byKey(Key('payDelivery:$newer')), findsNothing);
  });

  testWidgets('buyer file pays fromBuyer; amount must be positive', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'owner1', location: '/buyers/${s.factory}');
    await tester.tap(find.text(S.factoryPaidMe));
    await tester.pumpAndSettle();
    await _type(tester, 'amount', '0');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text(S.amountMustBePositive), findsOneWidget);
    expect((await s.db.collection('payments').get()).docs, isEmpty);
    await _type(tester, 'amount', '5000');
    await _type(tester, 'note', 'تحويل');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final d = (await s.db.collection('payments').get()).docs.single;
    expect(d['direction'], 'fromBuyer');
    expect(d['partyId'], s.factory);
    expect(d['amountMillimes'], 5000000);
    expect(d['note'], 'تحويل');
    // 27000 - 5000
    expect(find.text('22000.000 د'), findsOneWidget);
  });

  testWidgets('fix and cancel a payment keep history; cancel frees the debt', (
    tester,
  ) async {
    final s = await _seeded();
    await repoFor(s.db).addPayment(
      Payment(
        id: '',
        direction: PaymentDirection.toFarmer,
        partyId: s.farmer,
        amountMillimes: 100000,
        date: DateTime.now(),
        seasonId: 's1',
      ),
    );
    await pumpAt(tester, s.db, uid: 'owner1', location: '/farmers/${s.farmer}');
    expect(find.text('762.000 د'), findsOneWidget);
    final row = find.byKey(const Key('paymentRow'));
    await _menu(tester, row, S.fix);
    expect(find.text(S.editPayment), findsOneWidget);
    await _type(tester, 'amount', '200');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    var doc = (await s.db.collection('payments').get()).docs.single;
    expect(doc['amountMillimes'], 200000);
    expect(doc['version'], 2);
    expect(find.text('662.000 د'), findsOneWidget);

    await _menu(tester, find.byKey(const Key('paymentRow')), S.cancel);
    await tester.tap(find.text(S.yes));
    await tester.pumpAndSettle();
    doc = (await s.db.collection('payments').get()).docs.single;
    expect(doc['status'], 'cancelled');
    expect(doc['version'], 3);
    expect(find.text('862.000 د'), findsWidgets);
    expect(find.textContaining(S.cancelledTag), findsOneWidget);

    await _menu(tester, find.byKey(const Key('paymentRow')), S.historyAction);
    expect(find.text(S.versionN(3)), findsOneWidget);
    expect(find.text(S.versionN(1)), findsOneWidget);
  });

  testWidgets('worker sees no payment buttons and cannot open the form', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(
      tester,
      s.db,
      uid: 'worker1',
      location: '/farmers/${s.farmer}',
    );
    expect(find.text(S.payFarmer), findsNothing);
    await pumpAt(
      tester,
      s.db,
      uid: 'worker1',
      location: '/buyers/${s.factory}',
    );
    expect(find.text(S.factoryPaidMe), findsNothing);
    await pumpAt(
      tester,
      s.db,
      uid: 'worker1',
      location: '/money/payments/new?party=${s.farmer}',
    );
    expect(find.byKey(const Key('amount')), findsNothing);
    await pumpAt(tester, s.db, uid: 'worker1', location: '/');
    expect(find.text(S.expensesTitle), findsNothing);
  });

  testWidgets('expense linked to a truck shows بعد اليد العاملة on the truck', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'owner1', location: '/money/expenses/new');
    await _pick(tester, 'category', 'يد عاملة تعبية');
    await _type(tester, 'amount', '300');
    await _pick(tester, 'truck', _plate, partial: true);
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();

    final e = (await s.db.collection('expenses').get()).docs.single;
    expect(e['category'], 'يد عاملة تعبية');
    expect(e['amountMillimes'], 300000);
    expect(e['truckMovementId'], s.truck);

    await pumpAt(
      tester,
      s.db,
      uid: 'owner1',
      location: '/truck/${s.truck}/complete',
    );
    expect(find.text(S.afterLabour), findsOneWidget);
    expect(find.text('26700.000 د'), findsOneWidget);

    await pumpAt(tester, s.db, uid: 'owner1', location: '/buyers/${s.factory}');
    expect(find.text('26700.000 د'), findsWidgets);
  });

  testWidgets('adding a category persists to settings and selects it', (
    tester,
  ) async {
    final s = await _seeded();
    await pumpAt(tester, s.db, uid: 'owner1', location: '/money/expenses/new');
    await _pick(tester, 'category', S.addCategory);
    await _type(tester, 'newCategory', 'نقل');
    await tester.tap(find.text(S.save).last);
    await tester.pumpAndSettle();
    final settings = await s.db.doc('settings/app').get();
    expect(settings['expenseCategories'], contains('نقل'));
    expect(settings['version'], 2);
    await _type(tester, 'amount', '10');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(
      (await s.db.collection('expenses').get()).docs.single['category'],
      'نقل',
    );
  });

  testWidgets('expenses list totals, fixes and cancels', (tester) async {
    final s = await _seeded();
    final repo = repoFor(s.db);
    Expense e(int m) => Expense(
      id: '',
      category: 'كراء',
      amountMillimes: m,
      date: DateTime.now(),
      seasonId: 's1',
    );
    await repo.addExpense(e(100000));
    await repo.addExpense(e(50000));
    await pumpAt(tester, s.db, uid: 'owner1', location: '/money/expenses');
    expect(find.text('150.000 د'), findsOneWidget);
    final rows = find.byKey(const Key('expenseRow'));
    expect(rows, findsNWidgets(2));
    await _menu(tester, rows.first, S.cancel);
    await tester.tap(find.text(S.yes));
    await tester.pumpAndSettle();
    final docs = (await s.db.collection('expenses').get()).docs;
    expect(docs.where((d) => d['status'] == 'cancelled'), hasLength(1));
    expect(find.textContaining(S.cancelledTag), findsOneWidget);
    expect(rows, findsNWidgets(2));

    await _menu(tester, rows.last, S.fix);
    expect(find.text(S.editExpense), findsOneWidget);
    await _type(tester, 'amount', '70');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final fixed = (await s.db.collection('expenses').get()).docs.where(
      (d) => d['version'] == 2 && d['status'] == 'active',
    );
    expect(fixed.single['amountMillimes'], 70000);
  });
}
