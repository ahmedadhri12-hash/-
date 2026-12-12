// Shared harness for screen tests: the real app over a fake Firestore,
// signed in as owner or worker.
import 'package:date_agency/app.dart';
import 'package:date_agency/data/auth_service.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/data/repositories.dart';
import 'package:date_agency/data/signature_store.dart';
import 'package:date_agency/domain/models.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoCreator implements WorkerAccountCreator {
  @override
  Future<String> create({
    required String username,
    required String password,
    required String displayName,
  }) => throw UnimplementedError();
}

Future<void> seedUsers(FakeFirebaseFirestore db) async {
  await db.doc('settings/app').set({
    'ownerUid': 'owner1',
    'varieties': AppSettings.defaultVarieties,
    'expenseCategories': AppSettings.defaultExpenseCategories,
    'overdueDays': 10,
    'activeSeasonId': 's1',
    'pendingWorkers': <String, bool>{},
  });
  for (final (uid, role) in [('owner1', 'owner'), ('worker1', 'worker')]) {
    await db.doc('users/$uid').set({
      'role': role,
      'username': uid,
      'displayName': uid,
      'active': true,
    });
  }
}

AgencyRepository repoFor(FakeFirebaseFirestore db) =>
    AgencyRepository(db, 'owner1', seasonId: 's1');

AgencyRepository repoForUid(FakeFirebaseFirestore db, String uid) =>
    AgencyRepository(db, uid, seasonId: 's1');

Future<ProviderContainer> pumpAt(
  WidgetTester tester,
  FakeFirebaseFirestore db, {
  required String uid,
  required String location,
  List overrides = const [],
  SignatureStore? signatureStore,
  // false when something stays loading (a spinner never settles).
  bool settle = true,
}) async {
  final container = ProviderContainer(
    overrides: [
      firebaseAuthProvider.overrideWithValue(
        MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid)),
      ),
      firestoreProvider.overrideWithValue(db),
      workerAccountCreatorProvider.overrideWithValue(_NoCreator()),
      // No real files in widget tests: a store in memory, empty at start.
      signatureStoreProvider.overrideWithValue(
        signatureStore ?? MemorySignatureStore(),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const AgencyApp()),
  );
  Future<void> settleOrPump() async {
    if (settle) {
      await tester.pumpAndSettle();
      return;
    }
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  await settleOrPump();
  container.read(routerProvider).go(location);
  await settleOrPump();
  return container;
}
