import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:date_agency/data/auth_service.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mock_exceptions/mock_exceptions.dart';

class FakeCreator implements WorkerAccountCreator {
  final FakeFirebaseFirestore db;
  FakeCreator(this.db);
  Object? failWith;
  bool? pendingDuringCreate;
  final created = <String>[];

  @override
  Future<String> create({
    required String username,
    required String password,
    required String displayName,
  }) async {
    final s = await db.doc('settings/app').get();
    pendingDuringCreate = (s.data()!['pendingWorkers'] as Map)[username] == true;
    if (failWith != null) throw failWith!;
    final uid = 'uid-$username';
    await db.doc('users/$uid').set({
      'role': 'worker',
      'username': username,
      'displayName': displayName,
      'active': true,
    });
    created.add(username);
    return uid;
  }
}

/// Applies writes locally at once (like the offline cache) but only reports
/// the commit as done once [online] completes: an offline phone.
class OfflineDb extends FakeFirebaseFirestore {
  final online = Completer<void>();
  @override
  WriteBatch batch() => _OfflineBatch(super.batch(), online.future);
}

class _OfflineBatch implements WriteBatch {
  _OfflineBatch(this._inner, this._online);
  final WriteBatch _inner;
  final Future<void> _online;

  @override
  Future<void> commit() async {
    await _inner.commit();
    await _online;
  }

  @override
  void delete(DocumentReference document) => _inner.delete(document);

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      _inner.set(document, data, options);

  @override
  void update<T>(DocumentReference<T> document, T data) =>
      _inner.update(document, data);
}

void main() {
  late FakeFirebaseFirestore db;
  late MockFirebaseAuth auth;
  late FakeCreator creator;
  late AuthService service;

  Future<Map<String, dynamic>?> doc(String path) async {
    await pumpEventQueue();
    return (await db.doc(path).get()).data();
  }

  setUp(() {
    db = FakeFirebaseFirestore();
    auth = MockFirebaseAuth();
    creator = FakeCreator(db);
    service = AuthService(auth, db, creator);
  });

  test('usernameToEmail trims and lowercases', () {
    expect(usernameToEmail('Ali '), 'ali@agency.local');
  });

  group('setupOwner', () {
    test('bootstraps settings + owner profile, then the first season', () async {
      await service.setupOwner(' Boss ', 'secret1', 'الباهي');
      final uid = auth.currentUser!.uid;
      expect(auth.currentUser!.email, 'boss@agency.local');

      final settings = await doc('settings/app');
      expect(settings!['ownerUid'], uid);
      expect(settings['varieties'], AppSettings.defaultVarieties);
      expect(settings['expenseCategories'], AppSettings.defaultExpenseCategories);
      expect(settings['overdueDays'], 10);
      expect(settings['pendingWorkers'], <String, dynamic>{});
      final seasonId = settings['activeSeasonId'] as String;
      expect(seasonId, isNotEmpty);

      final user = await doc('users/$uid');
      expect(user!['role'], 'owner');
      expect(user['username'], 'boss');
      expect(user['displayName'], 'الباهي');
      expect(user['active'], true);

      final season = await doc('seasons/$seasonId');
      expect(season!['name'], 'موسم ${DateTime.now().year}');
      expect(season['version'], 1);
      expect(season['status'], 'active');
      expect(season['seasonId'], seasonId);
      expect(season['createdBy'], uid);
      expect(await doc('history/seasons_${seasonId}_1'), isNotNull);
    });

    test('rejects bad input without touching Firestore', () async {
      await expectLater(
        service.setupOwner('', 'secret1', 'x'),
        throwsA(isA<AuthFailure>()),
      );
      await expectLater(
        service.setupOwner('boss', '123', 'x'),
        throwsA(isA<AuthFailure>()),
      );
      await expectLater(
        service.setupOwner('boss', 'secret1', ' '),
        throwsA(isA<AuthFailure>()),
      );
      expect((await db.collection('settings').get()).docs, isEmpty);
    });

    test('on an agency that already has its owner: clear message, signed out',
        () async {
      await db.doc('settings/app').set({
        'ownerUid': 'o1',
        'activeSeasonId': 'sX',
        'pendingWorkers': <String, bool>{},
      });

      await expectLater(
        service.setupOwner('ali', 'secret1', 'علي'),
        throwsA(
          isA<AuthFailure>().having((e) => e.message, 'message', S.alreadySetUp),
        ),
      );
      expect(auth.currentUser, isNull);
      expect((await doc('settings/app'))!['ownerUid'], 'o1');
      expect((await db.collection('users').get()).docs, isEmpty);
    });

    test('a username taken with another password says so', () async {
      whenCalling(Invocation.method(#createUserWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'email-already-in-use'));
      whenCalling(Invocation.method(#signInWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'invalid-credential'));

      await expectLater(
        service.setupOwner('boss', 'secret1', 'الباهي'),
        throwsA(
          isA<AuthFailure>().having((e) => e.message, 'message', S.usernameTaken),
        ),
      );
      expect((await db.collection('settings').get()).docs, isEmpty);
    });

    test('Email/Password disabled in Firebase is named', () async {
      whenCalling(Invocation.method(#createUserWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'operation-not-allowed'));

      await expectLater(
        service.setupOwner('boss', 'secret1', 'الباهي'),
        throwsA(
          isA<AuthFailure>()
              .having((e) => e.message, 'message', S.passwordSignInDisabled),
        ),
      );
    });
  });

  group('interrupted setup resumes', () {
    Future<void> seedBatch1() async {
      await db.doc('settings/app').set({
        'ownerUid': 'o1',
        'varieties': AppSettings.defaultVarieties,
        'expenseCategories': AppSettings.defaultExpenseCategories,
        'overdueDays': 10,
        'activeSeasonId': 'sX',
        'pendingWorkers': <String, bool>{},
      });
      await db.doc('users/o1').set({
        'role': 'owner',
        'username': 'boss',
        'displayName': 'الباهي',
        'active': true,
      });
    }

    test('setupOwner after batch 1: keeps settings, creates the season sX',
        () async {
      await seedBatch1();
      auth = MockFirebaseAuth(
        mockUser: MockUser(uid: 'o1', email: 'boss@agency.local'),
      );
      whenCalling(Invocation.method(#createUserWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'email-already-in-use'));
      service = AuthService(auth, db, creator);

      await service.setupOwner('boss', 'secret1', 'الباهي');

      final settings = await doc('settings/app');
      expect(settings!['activeSeasonId'], 'sX');
      expect(settings['version'], isNull);
      final season = await doc('seasons/sX');
      expect(season!['version'], 1);
      expect(season['seasonId'], 'sX');
      expect(await doc('history/seasons_sX_1'), isNotNull);
    });

    test('ensureSeasonExists creates a missing season, leaves an existing one',
        () async {
      await seedBatch1();
      await service.ensureSeasonExists('o1', 'sX');
      expect((await doc('seasons/sX'))!['name'], 'موسم ${DateTime.now().year}');
      await db.doc('seasons/sX').update({'name': 'x'});
      await service.ensureSeasonExists('o1', 'sX');
      expect((await doc('seasons/sX'))!['name'], 'x');
    });
  });

  group('createWorker', () {
    Future<void> setUpOwner() async {
      await service.setupOwner('boss', 'secret1', 'الباهي');
      await pumpEventQueue();
    }

    test('opens the pending flag, creates the account, closes the flag',
        () async {
      await setUpOwner();
      await service.createWorker(' Salem ', 'pw1234', 'سالم');

      expect(creator.pendingDuringCreate, true);
      expect(creator.created, ['salem']);
      final settings = await doc('settings/app');
      expect(settings!['pendingWorkers'], <String, dynamic>{});
      // setup wrote v1 implicitly; open = v2, close = v3, each with history.
      expect(settings['version'], 3);
      expect(await doc('history/settings_app_2'), isNotNull);
      expect(await doc('history/settings_app_3'), isNotNull);
      // The owner stays signed in.
      expect(auth.currentUser!.email, 'boss@agency.local');
    });

    test('a failing creation still closes the pending flag and throws',
        () async {
      await setUpOwner();
      creator.failWith = AuthFailure('boom');
      await expectLater(
        service.createWorker('salem', 'pw1234', 'سالم'),
        throwsA(isA<AuthFailure>()),
      );
      expect((await doc('settings/app'))!['pendingWorkers'],
          <String, dynamic>{});
      expect(creator.created, isEmpty);
    });

    test('offline: the opening write times out, the closing one is still '
        'queued, so the signup window never stays open', () async {
      await setUpOwner();
      final offline = OfflineDb();
      // Copy the owner's settings into the offline db.
      await offline
          .doc('settings/app')
          .set((await db.doc('settings/app').get()).data()!);
      final svc = AuthService(
        auth,
        offline,
        FakeCreator(offline),
        queueTimeout: const Duration(milliseconds: 20),
      );
      await expectLater(
        svc.createWorker('salem', 'pw1234', 'سالم'),
        throwsA(
          isA<AuthFailure>().having(
            (f) => f.message,
            'message',
            // Nothing was created and nothing will be later: say so.
            S.needInternet,
          ),
        ),
      );
      await pumpEventQueue();
      final s = (await offline.doc('settings/app').get()).data()!;
      expect(s['pendingWorkers'], <String, dynamic>{});
      // open = v2, close = v3, both queued in order.
      expect(s['version'], 3);
      offline.online.complete();
      await pumpEventQueue();
    });

    test('invalid usernames are rejected before any write', () async {
      await setUpOwner();
      await expectLater(
        service.createWorker('سالم', 'pw1234', 'سالم'),
        throwsA(isA<AuthFailure>()),
      );
      expect((await doc('settings/app'))!['version'], isNull);
    });
  });

  test('deactivateWorker sets users/{uid}.active to false', () async {
    await db.doc('users/w1').set({
      'role': 'worker',
      'username': 'w1',
      'displayName': 'w',
      'active': true,
    });
    await service.deactivateWorker('w1');
    expect((await doc('users/w1'))!['active'], false);
  });

  group('signIn', () {
    test('maps the username to the agency email', () async {
      auth = MockFirebaseAuth(
        mockUser: MockUser(uid: 'w1', email: 'salem@agency.local'),
      );
      service = AuthService(auth, db, creator);
      await db.doc('users/w1').set({
        'role': 'worker',
        'username': 'salem',
        'displayName': 'سالم',
        'active': true,
      });
      await service.signIn(' Salem', 'pw1234');
      expect(auth.currentUser!.uid, 'w1');
    });

    test('a deactivated worker is signed out again and refused', () async {
      auth = MockFirebaseAuth(
        mockUser: MockUser(uid: 'w1', email: 'salem@agency.local'),
      );
      service = AuthService(auth, db, creator);
      await db.doc('users/w1').set({
        'role': 'worker',
        'username': 'salem',
        'displayName': 'سالم',
        'active': false,
      });
      await expectLater(
        service.signIn('salem', 'pw1234'),
        throwsA(isA<AuthFailure>()),
      );
      expect(auth.currentUser, isNull);
    });

    test('wrong credentials surface as AuthFailure', () async {
      auth = MockFirebaseAuth();
      whenCalling(Invocation.method(#signInWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'invalid-credential'));
      service = AuthService(auth, db, creator);
      await expectLater(
        service.signIn('salem', 'bad'),
        throwsA(isA<AuthFailure>()),
      );
    });
  });
}
