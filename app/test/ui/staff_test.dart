import 'package:date_agency/domain/models.dart';
import 'package:date_agency/domain/staff.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

Future<FakeFirebaseFirestore> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  await db.doc('users/chief1').set({
    'role': 'chief',
    'username': 'chief1',
    'displayName': 'الشاف',
    'active': true,
  });
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2400);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });

  testWidgets('owner adds a worker with his day rate', (tester) async {
    final db = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/staff');
    await tester.tap(find.byKey(const Key('addStaff')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('staffName')), 'علي');
    await tester.enterText(find.byKey(const Key('staffRate')), '30');
    await tester.tap(find.byKey(const Key('saveStaff')));
    await tester.pumpAndSettle();
    final staff = (await db.collection('staff').get()).docs.single;
    expect(staff['name'], 'علي');
    final rate = (await db.doc('staffRates/${staff.id}').get()).data()!;
    expect(rate['dayRateMillimes'], 30000);
    expect(find.text(S.dayRateText('30.000 د')), findsOneWidget);
  });

  testWidgets('chief marks a worker in, then out', (tester) async {
    final db = await _seeded();
    final id = await repoFor(db).addStaff(name: 'علي');
    await pumpAt(tester, db, uid: 'chief1', location: '/');
    await tester.tap(find.text(S.homeAttendance));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('in:$id')));
    await tester.pumpAndSettle();
    var shift = (await db.collection('attendance').get()).docs.single;
    expect(shift['staffId'], id);
    expect(shift['createdBy'], 'chief1');
    expect(shift.data().containsKey('outAt'), isFalse);
    await tester.tap(find.byKey(ValueKey('out:$id')));
    await tester.pumpAndSettle();
    shift = (await db.collection('attendance').get()).docs.single;
    expect(shift['outAt'], isNotNull);
    expect(find.byKey(ValueKey('in:$id')), findsOneWidget);
  });

  testWidgets('a plain worker has no attendance button nor screen', (
    tester,
  ) async {
    final db = await _seeded();
    await repoFor(db).addStaff(name: 'علي');
    await pumpAt(tester, db, uid: 'worker1', location: '/');
    expect(find.text(S.homeAttendance), findsNothing);
    await pumpAt(tester, db, uid: 'worker1', location: '/attendance');
    expect(find.text(S.movementNotAllowed), findsOneWidget);
  });

  testWidgets('owner sees pay: worked time × day rate − advances', (
    tester,
  ) async {
    final db = await _seeded();
    final repo = repoFor(db);
    final id = await repo.addStaff(name: 'علي');
    await repo.setStaffRate(id, 30000);
    final now = DateTime.now();
    final a = await repo.checkIn(
      id,
      at: DateTime(now.year, now.month, now.day, 0, 10),
    );
    // 12 h: a day and a half at 8 h a day.
    await repo.setShiftTimes(
      a,
      DateTime(now.year, now.month, now.day, 0, 10),
      DateTime(now.year, now.month, now.day, 12, 10),
    );
    await pumpAt(tester, db, uid: 'owner1', location: '/staff');
    await tester.tap(find.byKey(ValueKey('advance:$id')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('advanceAmount')), '10');
    await tester.tap(find.byKey(const Key('saveAdvance')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(ValueKey('net:$id')),
        matching: find.text('35.000 د'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('owner makes a worker chief in the settings', (tester) async {
    final db = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/settings');
    await tester.ensureVisible(find.byKey(const ValueKey('chief:worker1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chief:worker1')));
    await tester.pumpAndSettle();
    expect((await db.doc('users/worker1').get())['role'], Role.chief.name);
  });

  testWidgets('«خلّصت» records the rest as an expense and resets the unpaid', (
    tester,
  ) async {
    final db = await _seeded();
    final repo = repoFor(db);
    final id = await repo.addStaff(name: 'علي');
    await repo.setStaffRate(id, 30000);
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    final a = await repo.checkIn(id, at: day.add(const Duration(minutes: 10)));
    await repo.setShiftTimes(
      a,
      day.add(const Duration(minutes: 10)),
      day.add(const Duration(hours: 8, minutes: 10)),
    );
    await pumpAt(tester, db, uid: 'owner1', location: '/staff');
    // The advance is an expense the same day.
    await tester.tap(find.byKey(ValueKey('advance:$id')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('advanceAmount')), '10');
    await tester.tap(find.byKey(const Key('saveAdvance')));
    await tester.pumpAndSettle();
    var exps = (await db.collection('expenses').get()).docs;
    expect(exps.single['amountMillimes'], 10000);
    expect(exps.single['category'], staffPayCategory);
    expect(exps.single['staffId'], id);

    expect(
      find.descendant(
        of: find.byKey(ValueKey('unpaid:$id')),
        matching: find.text('20.000 د'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(ValueKey('pay:$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('pay:$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmPay')));
    await tester.pumpAndSettle();
    exps = (await db.collection('expenses').get()).docs;
    final paid = exps.singleWhere((e) => e.data()['paidUntil'] != null);
    expect(paid['amountMillimes'], 20000);
    expect(paid['staffId'], id);
    expect(paid['category'], staffPayCategory);
    final settings = (await db.doc('settings/app').get()).data()!;
    expect(settings['expenseCategories'], contains(staffPayCategory));
    expect(
      find.descendant(
        of: find.byKey(ValueKey('unpaid:$id')),
        matching: find.text('0.000 د'),
      ),
      findsOneWidget,
    );
    final btn = tester.widget<ButtonStyleButton>(
      find.byKey(ValueKey('pay:$id')),
    );
    expect(btn.onPressed, isNull);
  });
}
