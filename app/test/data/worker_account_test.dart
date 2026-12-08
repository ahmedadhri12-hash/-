import 'package:date_agency/data/auth_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_exceptions/mock_exceptions.dart';

void main() {
  late FakeFirebaseFirestore db;
  setUp(() => db = FakeFirebaseFirestore());

  Future<String> create(MockFirebaseAuth auth) => createWorkerAccount(
    auth,
    db,
    username: 'Nabil',
    password: 'secret1',
    displayName: ' نبيل ',
  );

  test('new account gets its worker profile', () async {
    final auth = MockFirebaseAuth();
    final uid = await create(auth);
    final doc = await db.doc('users/$uid').get();
    expect(doc.data(), {
      'role': 'worker',
      'username': 'nabil',
      'displayName': 'نبيل',
      'active': true,
    });
    expect(auth.currentUser, isNull);
  });

  MockFirebaseAuth existingAccount() {
    final auth = MockFirebaseAuth(
      mockUser: MockUser(uid: 'u-nabil', email: 'nabil@agency.local'),
    );
    whenCalling(Invocation.method(#createUserWithEmailAndPassword, null))
        .on(auth)
        .thenThrow(FirebaseAuthException(code: 'email-already-in-use'));
    return auth;
  }

  test(
    'account left by an earlier attempt is completed, not "taken"',
    () async {
      final uid = await create(existingAccount());
      expect(uid, 'u-nabil');
      expect((await db.doc('users/u-nabil').get()).data()!['role'], 'worker');
    },
  );

  test('existing profile is kept as is', () async {
    await db.doc('users/u-nabil').set({
      'role': 'worker',
      'username': 'nabil',
      'displayName': 'نبيل الأول',
      'active': true,
    });
    expect(await create(existingAccount()), 'u-nabil');
    expect(
      (await db.doc('users/u-nabil').get()).data()!['displayName'],
      'نبيل الأول',
    );
  });

  test('a name owned with another password stays taken', () async {
    final auth = existingAccount();
    whenCalling(Invocation.method(#signInWithEmailAndPassword, null))
        .on(auth)
        .thenThrow(FirebaseAuthException(code: 'wrong-password'));
    await expectLater(
      create(auth),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'email-already-in-use',
        ),
      ),
    );
    expect((await db.collection('users').get()).docs, isEmpty);
  });
}
