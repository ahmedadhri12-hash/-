import 'dart:async';

import 'package:date_agency/app.dart';
import 'package:date_agency/data/auth_service.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _NoCreator implements WorkerAccountCreator {
  @override
  Future<String> create({
    required String username,
    required String password,
    required String displayName,
  }) => throw UnimplementedError();
}

Future<void> _seed(
  FakeFirebaseFirestore db, {
  required String uid,
  required String role,
  bool active = true,
  bool withSettings = true,
}) async {
  if (withSettings) {
    await db.doc('settings/app').set({
      'ownerUid': 'owner1',
      'varieties': AppSettings.defaultVarieties,
      'expenseCategories': AppSettings.defaultExpenseCategories,
      'overdueDays': 10,
      'activeSeasonId': 's1',
      'pendingWorkers': <String, bool>{},
    });
  }
  await db.doc('users/$uid').set({
    'role': role,
    'username': uid,
    'displayName': 'الاسم $uid',
    'active': active,
  });
}

ProviderContainer _container(FakeFirebaseFirestore db, MockFirebaseAuth auth) =>
    ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(auth),
        firestoreProvider.overrideWithValue(db),
        workerAccountCreatorProvider.overrideWithValue(_NoCreator()),
      ],
    );

Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  FakeFirebaseFirestore db,
  MockFirebaseAuth auth,
) async {
  final container = _container(db, auth);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const AgencyApp(),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

MockFirebaseAuth _signedInAs(String uid) =>
    MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid));

/// The top route, including pushed ones.
String _location(ProviderContainer c) => c
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Tall enough for the whole home dashboard (it is a lazy list).
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2800);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });

  group('redirectFor', () {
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

    test('worker cannot reach money screens', () {
      expect(redirectFor(worker, '/money/payments'), '/');
      expect(redirectFor(worker, '/money'), '/');
      expect(redirectFor(worker, '/'), isNull);
      expect(redirectFor(worker, '/settings'), isNull);
    });

    test('owner can', () {
      expect(redirectFor(owner, '/money/payments'), isNull);
    });

    test('signed-in users leave login, setup and splash', () {
      for (final l in ['/login', '/setup', '/splash']) {
        expect(redirectFor(owner, l), '/');
        expect(redirectFor(worker, l), '/');
      }
    });

    test('signed out goes to login; setup stays reachable', () {
      const out = Session(SessionStatus.signedOut);
      expect(redirectFor(out, '/'), '/login');
      expect(redirectFor(out, '/money/payments'), '/login');
      expect(redirectFor(out, '/login'), isNull);
      expect(redirectFor(out, '/setup'), isNull);
    });

    test('no settings/app yet means owner setup', () {
      const s = Session(SessionStatus.needsSetup);
      expect(redirectFor(s, '/'), '/setup');
      expect(redirectFor(s, '/setup'), isNull);
    });

    test('loading shows the splash but keeps login/setup forms', () {
      const s = Session(SessionStatus.loading);
      expect(redirectFor(s, '/'), '/splash');
      expect(redirectFor(s, '/splash'), isNull);
      expect(redirectFor(s, '/login'), isNull);
      expect(redirectFor(s, '/setup'), isNull);
    });
  });

  testWidgets('login screen shows founder photo and credit', (tester) async {
    final db = FakeFirebaseFirestore();
    await _pumpApp(tester, db, MockFirebaseAuth());

    expect(find.text('تصميم أحمد عذري'), findsOneWidget);
    final photo = tester.widget<Image>(
      find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName == 'assets/images/founder.jpg',
      ),
    );
    expect(photo.width, 72);
    expect(photo.height, 72);
    expect(find.byType(ClipOval), findsOneWidget);
  });

  testWidgets('worker: /money/payments redirects home, no money tile',
      (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'w1', role: 'worker');
    final c = await _pumpApp(tester, db, _signedInAs('w1'));

    expect(c.read(isOwnerProvider), isFalse);
    expect(_location(c), '/');
    expect(find.text(S.homeBoxes), findsOneWidget);
    expect(find.text(S.moneySection), findsNothing);

    c.read(routerProvider).go('/money/payments');
    await tester.pumpAndSettle();
    expect(_location(c), '/');
    expect(find.text(S.paymentsTitle), findsNothing);
  });

  testWidgets('owner sees the money section and can open expenses',
      (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'owner1', role: 'owner');
    final c = await _pumpApp(tester, db, _signedInAs('owner1'));

    expect(c.read(isOwnerProvider), isTrue);
    expect(find.text(S.homeNewExpense), findsOneWidget);
    expect(find.text(S.moneySection), findsOneWidget);

    await tester.tap(find.text(S.expensesTitle));
    await tester.pumpAndSettle();
    expect(_location(c), '/money/expenses');
  });

  testWidgets('ready owner with a missing active season gets it created',
      (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'owner1', role: 'owner');
    expect((await db.doc('seasons/s1').get()).exists, isFalse);
    await _pumpApp(tester, db, _signedInAs('owner1'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect((await db.doc('seasons/s1').get()).exists, isTrue);
  });

  testWidgets('signed out deep link lands on login', (tester) async {
    final db = FakeFirebaseFirestore();
    final c = await _pumpApp(tester, db, MockFirebaseAuth());
    c.read(routerProvider).go('/money/payments');
    await tester.pumpAndSettle();
    expect(_location(c), '/login');
  });

  testWidgets('signed in but no settings/app goes to owner setup',
      (tester) async {
    final db = FakeFirebaseFirestore();
    final c = await _pumpApp(tester, db, _signedInAs('new1'));
    expect(_location(c), '/setup');
    expect(find.text(S.needInternetFirstTime), findsOneWidget);
  });

  testWidgets('owner setup through the UI ends on the home screen',
      (tester) async {
    final db = FakeFirebaseFirestore();
    final auth = MockFirebaseAuth();
    final c = await _pumpApp(tester, db, auth);
    c.read(routerProvider).go('/setup');
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'الباهي');
    await tester.enterText(find.byType(TextField).at(1), 'Boss');
    await tester.enterText(find.byType(TextField).at(2), 'secret1');
    await tester.tap(find.text(S.createOwner));
    await tester.pumpAndSettle();

    expect(_location(c), '/');
    expect(find.text(S.moneySection), findsOneWidget);
  });

  test('session stays loading while the owner setup runs', () async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'owner1', role: 'owner');
    final c = _container(db, _signedInAs('owner1'));
    addTearDown(c.dispose);
    c.listen(sessionProvider, (_, _) {});
    await pumpEventQueue();
    expect(c.read(sessionProvider).status, SessionStatus.ready);

    c.read(ownerSetupBusyProvider.notifier).set(true);
    expect(c.read(sessionProvider).status, SessionStatus.loading);
    expect(redirectFor(c.read(sessionProvider), '/setup'), isNull);

    c.read(ownerSetupBusyProvider.notifier).set(false);
    await pumpEventQueue();
    expect(c.read(sessionProvider).status, SessionStatus.ready);
  });

  testWidgets('owner setup on an agency that has its owner explains why',
      (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'owner1', role: 'owner');
    final auth = MockFirebaseAuth();
    final c = await _pumpApp(tester, db, auth);
    c.read(routerProvider).go('/setup');
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'علي');
    await tester.enterText(find.byType(TextField).at(1), 'ali');
    await tester.enterText(find.byType(TextField).at(2), 'secret1');
    await tester.tap(find.text(S.createOwner));
    await tester.pumpAndSettle();

    expect(_location(c), '/setup');
    expect(find.text(S.alreadySetUp), findsOneWidget);
    expect(auth.currentUser, isNull);
  });

  testWidgets('a deactivated worker is not let in', (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'w1', role: 'worker', active: false);
    final c = await _pumpApp(tester, db, _signedInAs('w1'));
    expect(_location(c), '/login');
  });

  testWidgets('owner-only providers do not read data for a worker',
      (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'w1', role: 'worker');
    await db.collection('payments').add({'amountMillimes': 5});
    final c = await _pumpApp(tester, db, _signedInAs('w1'));

    final subs = <ProviderSubscription<AsyncValue<Object?>>>[
      c.listen(paymentsProvider, (_, _) {}),
      c.listen(expensesProvider, (_, _) {}),
      c.listen(deliveryPricesProvider, (_, _) {}),
      c.listen(shipmentPricesProvider, (_, _) {}),
      c.listen(workersProvider, (_, _) {}),
    ];
    addTearDown(() {
      for (final s in subs) {
        s.close();
      }
    });
    await tester.pumpAndSettle();
    for (final s in subs) {
      final v = s.read().value;
      expect(v is Iterable || v is Map, isTrue);
      expect(v is Iterable ? v : (v as Map).entries, isEmpty);
    }
  });

  testWidgets('owner-only providers do read for the owner', (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'owner1', role: 'owner');
    await db.collection('payments').add({
      'direction': 'fromBuyer',
      'partyId': 'b1',
      'amountMillimes': 5000,
      'date': DateTime(2026, 11, 3),
      'note': '',
      'createdBy': 'owner1',
      'seasonId': 's1',
      'status': 'active',
      'version': 1,
    });
    final c = await _pumpApp(tester, db, _signedInAs('owner1'));
    final sub = c.listen(paymentsProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.pumpAndSettle();
    expect(sub.read().value, hasLength(1));
  });

  testWidgets('settings: workers section for the owner only', (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'owner1', role: 'owner');
    await _seed(db, uid: 'w1', role: 'worker');
    final c = await _pumpApp(tester, db, _signedInAs('owner1'));
    c.read(routerProvider).go('/settings');
    await tester.pumpAndSettle();
    expect(find.text(S.workersSection), findsOneWidget);
    expect(find.text('الاسم w1'), findsOneWidget);
    expect(find.text(S.addWorker), findsOneWidget);

    await tester.tap(find.text(S.deactivateWorker));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.deactivateWorker).last);
    await tester.pumpAndSettle();
    expect((await db.doc('users/w1').get()).data()!['active'], false);
  });

  testWidgets('settings: no workers section for a worker', (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'w1', role: 'worker');
    final c = await _pumpApp(tester, db, _signedInAs('w1'));
    c.read(routerProvider).go('/settings');
    await tester.pumpAndSettle();
    expect(find.text(S.settingsTitle), findsOneWidget);
    expect(find.text(S.workersSection), findsNothing);
  });

  testWidgets('write failures show "ما تسجّلش: <reason>"', (tester) async {
    final db = FakeFirebaseFirestore();
    await _seed(db, uid: 'owner1', role: 'owner');
    final errors = StreamController<Object>.broadcast();
    addTearDown(errors.close);
    final container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(_signedInAs('owner1')),
        firestoreProvider.overrideWithValue(db),
        writeErrorsProvider.overrideWith((_) => errors.stream),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AgencyApp(),
      ),
    );
    await tester.pumpAndSettle();

    errors.add(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'));
    await tester.pump();
    await tester.pump();
    expect(find.text(S.writeFailed(S.permissionDenied)), findsOneWidget);
  });
}
