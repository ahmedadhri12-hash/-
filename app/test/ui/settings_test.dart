import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:date_agency/app.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:date_agency/domain/units.dart';
import 'package:date_agency/ui/export/export_actions.dart';
import 'package:date_agency/ui/founder_credit.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

final _now = DateTime.now();
final _lastMonth = _now.subtract(const Duration(days: 30));

/// Season 2026 with a farmer owed 862.000 د (451 kg gross, 10 boxes of 2 kg
/// tare, 2.000 د/kg, nothing paid) from a delivery a month ago.
Future<FakeFirebaseFirestore> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  await db.doc('seasons/s1').set({
    'name': 'موسم 2026',
    'startDate': Timestamp.fromDate(DateTime(2020, 9, 1)),
  });
  final repo = repoFor(db);
  final farmer = await repo.addFarmer(number: 17, name: 'محمد');
  final factory = await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.factory, name: 'معمل الواحة'),
  );
  await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.delivery,
      date: _lastMonth,
      seasonId: 's1',
      farmerId: farmer,
      buyerId: factory,
      boxCount: 10,
      tareGrams: 2000,
      grossGrams: 451000,
      variety: 'صنف أول',
      createdBy: 'owner1',
    ),
    price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2000),
  );
  return db;
}

Finder _in(String key, String text) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

/// Opens the start-season dialog, names the season and confirms twice.
Future<void> _startSeason(WidgetTester tester, String name) async {
  await tester.tap(find.text(S.startNewSeason));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('seasonName')), name);
  await tester.tap(
    find.descendant(of: find.byType(AlertDialog), matching: find.text(S.save)),
  );
  await tester.pumpAndSettle();
  // The confirmation before switching.
  expect(find.textContaining('الموسم الجديد يبدا'), findsOneWidget);
  await tester.tap(find.text(S.startNewSeason).last);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 3600);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });

  testWidgets('both roles see About with the founder photo and credit', (
    tester,
  ) async {
    for (final uid in ['owner1', 'worker1']) {
      final db = await _seeded();
      await pumpAt(tester, db, uid: uid, location: '/settings');
      expect(find.text(S.aboutSection), findsOneWidget);
      expect(find.byType(FounderCredit), findsOneWidget);
      expect(find.text('تصميم أحمد عذري'), findsOneWidget);
      expect(find.byType(Image), findsWidgets);
    }
  });

  testWidgets('worker sees no owner controls, only About and sign out', (
    tester,
  ) async {
    final db = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/settings');
    expect(find.text(S.startNewSeason), findsNothing);
    expect(find.text(S.workersSection), findsNothing);
    expect(find.text(S.varietiesSection), findsNothing);
    expect(find.text(S.overdueDaysLabel), findsNothing);
    expect(find.text(S.signOut), findsOneWidget);
  });

  testWidgets('starting موسم 2027 makes new movements carry its id', (
    tester,
  ) async {
    final db = await _seeded();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/settings');
    await _startSeason(tester, 'موسم 2027');

    final settings = await db.doc('settings/app').get();
    final newId = settings.data()!['activeSeasonId'] as String;
    expect(newId, isNot('s1'));
    expect(settings.data()!['version'], 2);
    final season = await db.doc('seasons/$newId').get();
    expect(season.data()!['name'], 'موسم 2027');
    expect(season.data()!['seasonId'], newId);
    expect(
      (await db.doc('history/seasons_${newId}_1').get()).exists,
      isTrue,
      reason: 'season creation is versioned with a history doc',
    );
    expect(
      (await db.doc('history/settings_app_2').get()).exists,
      isTrue,
      reason: 'the settings edit is versioned too',
    );

    // The rebuilt repository stamps the new season on new docs.
    expect(c.read(repoProvider)!.seasonId, newId);
    final id = await c
        .read(repoProvider)!
        .addMovement(
          Movement(
            id: '',
            kind: MovementKind.farmerBoxesOut,
            date: _now,
            seasonId: '',
            farmerId: 'f',
            buyerId: 'b',
            boxCount: 3,
            createdBy: 'owner1',
          ),
        );
    expect((await db.doc('movements/$id').get()).data()!['seasonId'], newId);
  });

  testWidgets('a farmer owed 862 in 2026 still shows يسالني 862.000 د', (
    tester,
  ) async {
    final db = await _seeded();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/settings');
    await _startSeason(tester, 'موسم 2027');
    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    // All-time balance across seasons.
    expect(_in('moneyIOwe', '862.000 د'), findsOneWidget);
    final farmerId = (await db.collection('farmers').get()).docs.single.id;
    c.read(routerProvider).go('/farmers/$farmerId');
    await tester.pumpAndSettle();
    expect(find.text(S.iOweHim), findsOneWidget);
    expect(find.text('862.000 د'), findsWidgets);
  });

  testWidgets('season chip summary excludes the old season', (tester) async {
    final db = await _seeded();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/');
    // Season 2026 (open-ended): the delivery counts.
    expect(_in('datesIn', formatKg(431000)), findsOneWidget);
    c.read(routerProvider).go('/settings');
    await tester.pumpAndSettle();
    await _startSeason(tester, 'موسم 2027');
    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.periodSeason));
    await tester.pumpAndSettle();
    expect(_in('datesIn', formatKg(431000)), findsNothing);
    expect(_in('datesIn', formatKg(0)), findsOneWidget);
  });

  testWidgets('season chip ends where the next season starts', (tester) async {
    final db = await _seeded();
    // A later season already exists but is not active.
    await db.doc('seasons/s2').set({
      'name': 'موسم 2027',
      'startDate': Timestamp.fromDate(_now.subtract(const Duration(days: 10))),
    });
    await pumpAt(tester, db, uid: 'owner1', location: '/');
    // s1 is active and s2 starts 10 days ago: the range of s1 stops there, so
    // the delivery of 30 days ago still counts.
    expect(_in('datesIn', formatKg(431000)), findsOneWidget);
    await db.doc('seasons/s2').update({
      'startDate': Timestamp.fromDate(_now.subtract(const Duration(days: 40))),
    });
    await tester.pumpAndSettle();
    expect(_in('datesIn', formatKg(431000)), findsNothing);
  });

  testWidgets('agency name, overdue days, varieties and categories', (
    tester,
  ) async {
    final db = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/settings');

    Future<Map<String, dynamic>> settings() async =>
        (await db.doc('settings/app').get()).data()!;

    await tester.enterText(find.byKey(const Key('agencyName')), 'وكالة النخلة');
    await tester.tap(find.byKey(const Key('saveAgencyName')));
    await tester.pumpAndSettle();
    expect((await settings())['agencyName'], 'وكالة النخلة');

    await tester.enterText(find.byKey(const Key('ownBoxes')), '250');
    await tester.tap(find.byKey(const Key('saveOwnBoxes')));
    await tester.pumpAndSettle();
    expect((await settings())['ownBoxes'], 250);

    // Overdue days must be an integer >= 1.
    await tester.enterText(find.byKey(const Key('overdueDays')), '0');
    await tester.tap(find.byKey(const Key('saveOverdueDays')));
    await tester.pumpAndSettle();
    expect((await settings())['overdueDays'], 10);
    await tester.enterText(find.byKey(const Key('overdueDays')), '14');
    await tester.tap(find.byKey(const Key('saveOverdueDays')));
    await tester.pumpAndSettle();
    expect((await settings())['overdueDays'], 14);

    // Add a variety, then hide one (never removed).
    await tester.enterText(find.byKey(const Key('newVariety')), 'ديقلة');
    await tester.tap(find.byKey(const Key('addVariety')));
    await tester.pumpAndSettle();
    expect((await settings())['varieties'], contains('ديقلة'));
    await tester.tap(find.byKey(const Key('toggleVariety-ديقلة')));
    await tester.pumpAndSettle();
    var s = await settings();
    expect(s['varieties'], contains('ديقلة'));
    expect(s['hiddenVarieties'], ['ديقلة']);
    expect(
      AppSettings.fromMap({...s, 'id': 'app'}).activeVarieties,
      isNot(contains('ديقلة')),
    );
    // Show it again.
    await tester.tap(find.byKey(const Key('toggleVariety-ديقلة')));
    await tester.pumpAndSettle();
    s = await settings();
    expect(s['hiddenVarieties'], isEmpty);

    // Expense categories work the same way.
    await tester.enterText(find.byKey(const Key('newCategory')), 'صيانة');
    await tester.tap(find.byKey(const Key('addCategory')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('toggleCategory-صيانة')));
    await tester.pumpAndSettle();
    s = await settings();
    expect(s['expenseCategories'], contains('صيانة'));
    expect(s['hiddenExpenseCategories'], ['صيانة']);
  });

  testWidgets('a start date on or before the active season is rejected', (
    tester,
  ) async {
    final db = await _seeded();
    // The active season starts in the future, so today is too early.
    await db.doc('seasons/s1').update({
      'startDate': Timestamp.fromDate(_now.add(const Duration(days: 5))),
    });
    await pumpAt(tester, db, uid: 'owner1', location: '/settings');
    await tester.tap(find.text(S.startNewSeason));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(S.save),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('seasonStartError')), findsOneWidget);
    // Still on the dialog, nothing confirmed, nothing written.
    expect(find.byKey(const Key('seasonName')), findsOneWidget);
    expect(find.textContaining('الموسم الجديد يبدا'), findsNothing);
    expect(
      (await db.doc('settings/app').get()).data()!['activeSeasonId'],
      's1',
    );
    expect((await db.collection('seasons').get()).docs, hasLength(1));
  });

  testWidgets('seasons starting on or before the active one are never next', (
    tester,
  ) async {
    final db = await _seeded();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/');
    final start = DateTime(2020, 9, 1);
    // Same start as the active season, and an earlier one.
    await db.doc('seasons/same').set({
      'name': 'نفس البداية',
      'startDate': Timestamp.fromDate(start),
    });
    await db.doc('seasons/old').set({
      'name': 'قبل',
      'startDate': Timestamp.fromDate(DateTime(2019, 9, 1)),
    });
    await tester.pumpAndSettle();
    expect(c.read(seasonsProvider).value, hasLength(3));
    expect(c.read(nextSeasonProvider), isNull);
    // A really later season is next.
    await db.doc('seasons/later').set({
      'name': 'بعد',
      'startDate': Timestamp.fromDate(DateTime(2021, 9, 1)),
    });
    await tester.pumpAndSettle();
    expect(c.read(nextSeasonProvider)?.id, 'later');
  });

  testWidgets('a hidden variety leaves the picker; old records keep it', (
    tester,
  ) async {
    final db = await _seeded();
    final repo = repoFor(db);
    await repo.setVarietyHidden('مجبودة', hidden: true);
    await repo.setVarietyHidden('صنف أول', hidden: true);
    final id = (await db.collection('movements').get()).docs.single.id;

    // New delivery: the hidden ones are not offered, the others are.
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new');
    await tester.tap(find.byKey(const Key('varietyPicker')));
    await tester.pumpAndSettle();
    expect(find.text('صنف ثاني'), findsOneWidget);
    expect(find.text('مجبودة'), findsNothing);
    expect(find.text('صنف أول'), findsNothing);

    // The existing delivery (صنف أول, now hidden) still shows its name.
    await pumpAt(tester, db, uid: 'owner1', location: '/delivery/new?edit=$id');
    expect(find.text('صنف أول'), findsWidgets);
  });

  testWidgets('an old-season movement stays editable after the switch', (
    tester,
  ) async {
    final db = await _seeded();
    final c = await pumpAt(tester, db, uid: 'owner1', location: '/settings');
    await _startSeason(tester, 'موسم 2027');
    final id = (await db.collection('movements').get()).docs.single.id;
    c.read(routerProvider).go('/delivery/new?edit=$id');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('gross')), '500');
    await tester.pump();
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final m = (await db.doc('movements/$id').get()).data()!;
    expect(m['grossGrams'], 500000);
    expect(m['version'], 2);
    expect(m['seasonId'], 's1', reason: 'it stays in its own season');
    // Balances recompute: (500 kg - 10 x 2 kg) at 2.000 د/kg.
    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    expect(_in('moneyIOwe', '960.000 د'), findsOneWidget);
  });

  test('the receipt carries the custom agency name, else the default', () {
    expect(
      agencyNameOf(const AppSettings(agencyName: ' وكالة النخلة ')),
      'وكالة النخلة',
    );
    expect(agencyNameOf(const AppSettings()), S.appTitle);
    expect(agencyNameOf(null), S.appTitle);
  });
}
