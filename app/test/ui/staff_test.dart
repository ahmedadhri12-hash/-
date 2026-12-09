import 'package:date_agency/domain/models.dart';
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
}
