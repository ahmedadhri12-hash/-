import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:date_agency/app.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:date_agency/ui/movements/box_movement_form_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

/// The top route, including pushed ones.
String _location(ProviderContainer c) => c
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

final _now = DateTime.now();
final _yesterday = _now.subtract(const Duration(days: 1));

Movement _delivery({
  required String farmer,
  required String buyer,
  required int gross,
  required DateTime date,
}) => Movement(
  id: '',
  kind: MovementKind.delivery,
  date: date,
  seasonId: 's1',
  farmerId: farmer,
  buyerId: buyer,
  boxCount: 0,
  tareGrams: 0,
  grossGrams: gross,
  variety: 'صنف أول',
  createdBy: 'owner1',
);

Movement _truck(String buyer, {int gross = 0}) => Movement(
  id: '',
  kind: MovementKind.shipment,
  date: _now,
  seasonId: 's1',
  buyerId: buyer,
  boxCount: 0,
  tareGrams: 0,
  grossGrams: gross,
  truck: const Truck(plate: '123 تونس 4567'),
  createdBy: 'owner1',
);

/// The home scenario: a farmer owed 1862.000 د of which 1000.000 د is paid,
/// a factory that bought 27000.000 د of which 20000.000 د is paid, expenses
/// of 2.250 د today and 4.500 د yesterday, one farmer holding boxes for 15
/// days, one unpriced مخطر and one truck without a sale.
Future<FakeFirebaseFirestore> _scenario() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  await db.doc('seasons/s1').set({
    'name': 'موسم 2026',
    'startDate': Timestamp.fromDate(DateTime(2026, 9, 1)),
  });
  final repo = repoFor(db);
  final a = await repo.addFarmer(number: 17, name: 'محمد بن علي');
  final b = await repo.addFarmer(number: 18, name: 'صالح');
  final f = await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.factory, name: 'معمل الواحة'),
  );
  await repo.addMovement(
    _delivery(farmer: a, buyer: f, gross: 500000, date: _now),
    price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
  );
  await repo.addMovement(
    _delivery(farmer: a, buyer: f, gross: 255000, date: _yesterday),
    price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2400),
  );
  // Unpriced مخطر.
  await repo.addMovement(
    _delivery(farmer: a, buyer: f, gross: 100000, date: _now),
  );
  final t1 = await repo.addMovement(_truck(f, gross: 10000000));
  await repo.setPrice(
    t1,
    const ShipmentPrice(
      movementId: '',
      factoryWeightGrams: 10000000,
      saleLines: [
        SaleLine(
          variety: 'صنف أول',
          factoryGrams: 6000000,
          priceMillimesPerKg: 3500,
        ),
        SaleLine(
          variety: 'صنف ثاني',
          factoryGrams: 4000000,
          priceMillimesPerKg: 1500,
        ),
      ],
    ),
  );
  // Truck without a sale yet.
  await repo.addMovement(_truck(f));
  await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.farmerBoxesOut,
      date: _now.subtract(const Duration(days: 15)),
      seasonId: 's1',
      farmerId: b,
      buyerId: f,
      boxCount: 5,
      createdBy: 'owner1',
    ),
  );
  await repo.addPayment(
    Payment(
      id: '',
      direction: PaymentDirection.toFarmer,
      partyId: a,
      amountMillimes: 1000000,
      date: _now,
      seasonId: 's1',
    ),
  );
  await repo.addPayment(
    Payment(
      id: '',
      direction: PaymentDirection.fromBuyer,
      partyId: f,
      amountMillimes: 20000000,
      date: _now,
      seasonId: 's1',
    ),
  );
  for (final (amount, date) in [(2250, _now), (4500, _yesterday)]) {
    await repo.addExpense(
      Expense(
        id: '',
        category: 'كراء',
        amountMillimes: amount,
        date: date,
        seasonId: 's1',
      ),
    );
  }
  return db;
}

/// Any Text that looks like an amount (`1.500 د`).
Finder _moneyTexts() => find.byWidgetPredicate(
  (w) => w is Text && RegExp(r'\d د$').hasMatch(w.data ?? ''),
);

Finder _in(String key, String text) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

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

  testWidgets('owner: money card with the scenario values', (tester) async {
    final db = await _scenario();
    await pumpAt(tester, db, uid: 'owner1', location: '/');
    expect(find.text(S.moneySection), findsOneWidget);
    expect(_in('moneyOwedToMe', '7000.000 د'), findsOneWidget);
    expect(_in('moneyIOwe', '862.000 د'), findsOneWidget);
    expect(_in('moneyReceived', '20000.000 د'), findsOneWidget);
    expect(_in('moneyPaidOut', '1000.000 د'), findsOneWidget);
    expect(find.text(S.factoriesOweMe), findsOneWidget);
    expect(find.text(S.iOweFarmers), findsOneWidget);
    // Season: both expenses; 27000 - 1862 - 6.750.
    expect(_in('moneyExpenses', '6.750 د'), findsOneWidget);
    expect(_in('moneyProfit', '+25131.250 د'), findsOneWidget);
  });

  testWidgets('اليوم excludes yesterday\'s expense; balances stay', (
    tester,
  ) async {
    final db = await _scenario();
    await pumpAt(tester, db, uid: 'owner1', location: '/');
    await tester.tap(find.text(S.periodToday));
    await tester.pumpAndSettle();
    expect(_in('moneyExpenses', '2.250 د'), findsOneWidget);
    expect(_in('moneyExpenses', '6.750 د'), findsNothing);
    expect(_in('moneyOwedToMe', '7000.000 د'), findsOneWidget);
    await tester.tap(find.text(S.periodSeason));
    await tester.pumpAndSettle();
    expect(_in('moneyExpenses', '6.750 د'), findsOneWidget);
  });

  testWidgets('profit is flagged as approximate while items are unpriced', (
    tester,
  ) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/');
    expect(find.text(S.unpricedDeliveries(1)), findsOneWidget);
    expect(find.text(S.trucksWithoutSale(1)), findsOneWidget);
    await tester.tap(find.text(S.unpricedDeliveries(1)));
    await tester.pumpAndSettle();
    expect(_location(c), '/pending');
  });

  testWidgets('alerts card: overdue farmers and pending counts', (
    tester,
  ) async {
    final db = await _scenario();
    await pumpAt(tester, db, uid: 'owner1', location: '/');
    expect(find.text(S.overdueFarmers(1, 10)), findsOneWidget);
    expect(find.text(S.pendingDeliveriesAlert(1)), findsOneWidget);
    expect(find.text(S.pendingTrucksAlert(1)), findsOneWidget);
  });

  testWidgets('boxes card: totals and the per-factory table, always shown; '
      'the title opens the boxes screen', (tester) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/');
    expect(_in('boxesWithFarmers', '5'), findsOneWidget);
    expect(_in('boxOwnersTable', 'معمل الواحة'), findsOneWidget);
    await tester.tap(find.text(S.boxesTitle).first);
    await tester.pumpAndSettle();
    expect(_location(c), '/boxes');
  });

  testWidgets(
    'dates card shows in / out and what is left per grade, no total',
    (tester) async {
      final db = await _scenario();
      await pumpAt(tester, db, uid: 'owner1', location: '/');
      // In: 500 + 255 + 100 = 855 kg; out: 10000 kg.
      expect(_in('datesIn', '855 كغ'), findsOneWidget);
      expect(_in('datesOut', '10000 كغ'), findsOneWidget);
      // The owner asked to drop the overall "left" total.
      expect(find.byKey(const Key('datesLeft')), findsNothing);
      // Per grade: in, out and left in one row.
      final row = find.byKey(const ValueKey('variety:صنف أول'));
      expect(row, findsOneWidget);
      expect(find.text(S.datesHeroTitle), findsOneWidget);
      Finder inTable(String t) => find.descendant(
        of: find.byKey(const Key('varietyTable')),
        matching: find.text(t),
      );
      expect(inTable('855'), findsNWidgets(2)); // in and left
      expect(inTable('0'), findsOneWidget); // out (truck has no lines)
      // The truck has no variety lines: the card says so.
      expect(find.text(S.unlinedTrucks), findsOneWidget);
      expect(_in('unlinedTrucks', '10000 كغ'), findsOneWidget);
    },
  );

  testWidgets('owner sees each buying price per grade; worker does not', (
    tester,
  ) async {
    final db = await _scenario();
    await pumpAt(tester, db, uid: 'owner1', location: '/');
    final table = find.byKey(const Key('priceTable'));
    expect(table, findsOneWidget);
    Finder inPrices(String t) =>
        find.descendant(of: table, matching: find.text(t));
    expect(inPrices(S.boughtAt), findsOneWidget);
    expect(inPrices(S.priceCol), findsOneWidget);
    // Cheapest first, each price on its own row.
    expect(inPrices('2.400'), findsOneWidget);
    expect(inPrices('255 كغ'), findsOneWidget);
    expect(inPrices('2.500'), findsOneWidget);
    expect(inPrices('500 كغ'), findsOneWidget);
    expect(
      tester.getTopLeft(inPrices('2.400')).dy,
      lessThan(tester.getTopLeft(inPrices('2.500')).dy),
    );
    await pumpAt(tester, db, uid: 'worker1', location: '/');
    expect(find.byKey(const Key('priceTable')), findsNothing);
  });

  testWidgets('agency boxes card: only once the agency has boxes', (
    tester,
  ) async {
    final db = await _scenario();
    await pumpAt(tester, db, uid: 'worker1', location: '/');
    expect(find.byKey(const Key('agencyBoxes')), findsNothing);
    await db.doc('settings/app').update({'ownBoxes': 120});
    await pumpAt(tester, db, uid: 'worker1', location: '/');
    expect(find.byKey(const Key('agencyBoxes')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('agencyBoxes')),
        matching: find.text('120'),
      ),
      findsNWidgets(2), // total and in the agency
    );
  });

  testWidgets('search: hits as you type; a tap or Enter opens the page', (
    tester,
  ) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'worker1', location: '/');
    await tester.enterText(find.byKey(const Key('homeSearch')), '17');
    await tester.pump();
    final hit = find.descendant(
      of: find.byKey(const Key('searchResults')),
      matching: find.text(S.farmerPick(17, 'محمد بن علي')),
    );
    expect(hit, findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(_location(c), startsWith('/farmers/'));

    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('homeSearch')), 'الواحة');
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('searchResults')),
        matching: find.text('معمل الواحة'),
      ),
    );
    await tester.pumpAndSettle();
    expect(_location(c), startsWith('/buyers/'));

    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('homeSearch')), '999');
    await tester.pump();
    expect(find.text(S.searchNothing), findsOneWidget);
  });

  testWidgets('the title is the agency name the owner set', (tester) async {
    final db = await _scenario();
    await db.doc('settings/app').update({'agencyName': 'وكالة النخلة'});
    await pumpAt(tester, db, uid: 'owner1', location: '/');
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('وكالة النخلة'),
      ),
      findsOneWidget,
    );
    expect(find.text(S.appTitle), findsNothing);
  });

  testWidgets('worker: boxes and dates only, three buttons, no money', (
    tester,
  ) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'worker1', location: '/');
    expect(find.text(S.emptyInAgency), findsWidgets);
    expect(find.text(S.datesHeroTitle), findsOneWidget);
    expect(find.text(S.approxProfit), findsNothing);
    expect(find.text(S.moneySection), findsNothing);
    expect(find.text(S.factoriesOweMe), findsNothing);
    expect(find.text(S.alertsTitle), findsNothing);
    expect(find.text(S.homeNewExpense), findsNothing);
    expect(find.text(S.homePayment), findsNothing);
    expect(find.text(S.homeDeliveryShort), findsOneWidget);
    expect(find.text(S.homeNewTruck), findsOneWidget);
    expect(find.text(S.homeBoxes), findsOneWidget);
    expect(_moneyTexts(), findsNothing);

    await tester.tap(find.text(S.homeDeliveryShort));
    await tester.pumpAndSettle();
    expect(_location(c), '/delivery/new');
  });

  testWidgets('owner quick buttons reach every entry point', (tester) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/');
    final router = c.read(routerProvider);

    await tester.tap(find.text(S.homeNewDelivery));
    await tester.pumpAndSettle();
    expect(_location(c), '/delivery/new');
    router.go('/');
    await tester.pumpAndSettle();

    await tester.tap(find.text(S.homeNewTruck));
    await tester.pumpAndSettle();
    expect(_location(c), '/truck/new');
    router.go('/');
    await tester.pumpAndSettle();

    await tester.tap(find.text(S.homeNewExpense));
    await tester.pumpAndSettle();
    expect(_location(c), '/money/expenses/new');
    router.go('/');
    await tester.pumpAndSettle();

    // + خلاص asks who paid, then goes to the matching list.
    await tester.tap(find.text(S.homePayment));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.factoryPaidMe));
    await tester.pumpAndSettle();
    expect(_location(c), '/buyers');
    router.go('/');
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.homePayment));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.payFarmer));
    await tester.pumpAndSettle();
    expect(_location(c), '/farmers');
  });

  testWidgets('المصاريف row opens the expenses list', (tester) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/');
    await tester.tap(find.byKey(const Key('moneyExpenses')));
    await tester.pumpAndSettle();
    expect(_location(c), '/money/expenses');
  });

  testWidgets('+ صناديق asks the kind then opens the box entry', (
    tester,
  ) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'worker1', location: '/');
    await tester.tap(find.text(S.homeBoxes));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.kindFarmerBoxesOut));
    await tester.pumpAndSettle();
    expect(_location(c), '/boxes/new');
    expect(
      tester
          .widget<BoxMovementFormScreen>(find.byType(BoxMovementFormScreen))
          .kind,
      MovementKind.farmerBoxesOut,
    );
  });

  testWidgets('bottom nav: both roles reach farmers, buyers and boxes', (
    tester,
  ) async {
    final db = await _scenario();
    for (final uid in ['owner1', 'worker1']) {
      final c = await pumpAt(tester, db, uid: uid, location: '/');
      final nav = find.byType(NavigationBar);
      expect(nav, findsOneWidget);
      for (final (label, path) in [
        (S.farmersTitle, '/farmers'),
        (S.buyersTitle, '/buyers'),
        (S.boxesTitle, '/boxes'),
        (S.navHome, '/'),
      ]) {
        await tester.tap(find.descendant(of: nav, matching: find.text(label)));
        await tester.pumpAndSettle();
        expect(_location(c), path, reason: '$uid $label');
      }
    }
  });

  testWidgets('boxes tab lists balances per factory, no money', (tester) async {
    final db = await _scenario();
    final c = await pumpAt(tester, db, uid: 'worker1', location: '/boxes');
    expect(find.text('معمل الواحة'), findsOneWidget);
    expect(_moneyTexts(), findsNothing);
    await tester.tap(find.byKey(const Key('addBoxMovement')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.kindFactoryBoxesIn));
    await tester.pumpAndSettle();
    expect(_location(c), '/boxes/new');
  });

  // Until the buyers load, a person's sale cannot be told from a factory's:
  // box balances wait instead of booking it as a box movement.
  testWidgets('box balances wait for the buyers to load', (tester) async {
    final db = await _scenario();
    final repo = repoFor(db);
    final person = await repo.addBuyer(
      const Buyer(id: '', type: BuyerType.person, name: 'سالم التاجر'),
    );
    await repo.addMovement(
      Movement(
        id: '',
        kind: MovementKind.shipment,
        date: _now,
        seasonId: 's1',
        buyerId: person,
        boxCount: 30,
        tareGrams: 1000,
        grossGrams: 500000,
        createdBy: 'owner1',
      ),
    );
    final buyers = StreamController<List<Buyer>>();
    addTearDown(buyers.close);
    final c = await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/boxes',
      overrides: [buyersProvider.overrideWith((ref) => buyers.stream)],
      settle: false,
    );
    expect(c.read(personBuyerIdsProvider), isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('سالم التاجر'), findsNothing);
    expect(find.text('-30'), findsNothing);

    buyers.add(
      (await db.collection('buyers').get()).docs
          .map((d) => Buyer.fromMap({...d.data(), 'id': d.id}))
          .toList(),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.read(personBuyerIdsProvider), {person});
    expect(find.text('معمل الواحة'), findsOneWidget);
    expect(find.text('سالم التاجر'), findsNothing);
  });
}
