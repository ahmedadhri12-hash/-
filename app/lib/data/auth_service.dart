// Firebase Auth + the user/settings bootstrap writes, behind one class so
// tests run on firebase_auth_mocks + fake_cloud_firestore.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../domain/models.dart';
import '../strings.dart';
import 'firestore_paths.dart';
import 'repositories.dart';

/// Usernames are trimmed and lowercased everywhere.
String normalizeUsername(String u) => u.trim().toLowerCase();

/// Firebase email of a username (workers and owner alike).
String usernameToEmail(String u) => '${normalizeUsername(u)}@agency.local';

/// A failure whose [message] is Arabic copy fit for the user.
class AuthFailure implements Exception {
  final String message;
  const AuthFailure(this.message);
  @override
  String toString() => 'AuthFailure($message)';
}

/// Creates a worker's Firebase Auth account and their users/{uid} profile
/// WITHOUT signing the owner out. Returns the new uid.
abstract class WorkerAccountCreator {
  Future<String> create({
    required String username,
    required String password,
    required String displayName,
  });
}

/// Creates the worker's auth account on [auth] and its users/{uid} profile
/// on [db] (both bound to a secondary app, so the owner stays signed in).
///
/// Recovers an account a previous attempt left behind: when the email is
/// already registered and [password] matches it, the profile is written if
/// missing (or kept if present) instead of failing with "username taken".
Future<String> createWorkerAccount(
  FirebaseAuth auth,
  FirebaseFirestore db, {
  required String username,
  required String password,
  required String displayName,
}) async {
  final email = usernameToEmail(username);
  String uid;
  try {
    final cred = await auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    uid = cred.user!.uid;
  } on FirebaseAuthException catch (e) {
    if (e.code != 'email-already-in-use') rethrow;
    try {
      final cred = await auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      uid = cred.user!.uid;
    } on FirebaseAuthException {
      // Another password: a real, different account owns the name.
      throw e;
    }
  }
  try {
    final ref = db.collection(Paths.users).doc(uid);
    // The rules let a user read their own profile.
    final existing = await ref.get();
    if (existing.exists) return uid;
    // The rules accept this write from the new account only while the
    // username is in settings/app.pendingWorkers.
    await ref.set({
      'role': Role.worker.name,
      'username': normalizeUsername(username),
      'displayName': displayName.trim(),
      'active': true,
    });
    return uid;
  } finally {
    await auth.signOut();
  }
}

/// Production creator: a second FirebaseApp has its own auth session, so the
/// owner's stays untouched. The app is created once and never deleted:
/// deleting it while its Firestore/Auth instances live, then creating it
/// again, crashed the app on Android when adding a second worker.
class SecondaryAppWorkerAccountCreator implements WorkerAccountCreator {
  static const _appName = 'worker-signup';

  @override
  Future<String> create({
    required String username,
    required String password,
    required String displayName,
  }) async {
    final app = Firebase.apps.any((a) => a.name == _appName)
        ? Firebase.app(_appName)
        : await Firebase.initializeApp(
            name: _appName,
            options: Firebase.app().options,
          );
    return createWorkerAccount(
      FirebaseAuth.instanceFor(app: app),
      FirebaseFirestore.instanceFor(app: app),
      username: username,
      password: password,
      displayName: displayName,
    );
  }
}

class AuthService {
  AuthService(
    this._auth,
    this._db,
    this._workerCreator, {
    this.queueTimeout = const Duration(seconds: 15),
  });

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final WorkerAccountCreator _workerCreator;

  /// Offline writes stay queued; after this the UI is told so.
  final Duration queueTimeout;

  static final _usernamePattern = RegExp(r'^[a-z0-9._]+$');

  String _checkedUsername(String raw) {
    final u = normalizeUsername(raw);
    if (u.isEmpty || !_usernamePattern.hasMatch(u)) {
      throw const AuthFailure(S.badUsername);
    }
    return u;
  }

  void _checkPassword(String p) {
    if (p.length < 6) throw const AuthFailure(S.weakPassword);
  }

  AuthFailure _failure(Object e) {
    if (e is AuthFailure) return e;
    if (e is TimeoutException) return const AuthFailure(S.queuedUntilOnline);
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'wrong-password':
        case 'invalid-credential':
        case 'user-not-found':
        case 'invalid-email':
          return const AuthFailure(S.wrongCredentials);
        case 'user-disabled':
          return const AuthFailure(S.accountDisabled);
        case 'email-already-in-use':
          return const AuthFailure(S.usernameTaken);
        case 'weak-password':
          return const AuthFailure(S.weakPassword);
        case 'network-request-failed':
          return const AuthFailure(S.needInternet);
        case 'too-many-requests':
          return const AuthFailure(S.tooManyAttempts);
        case 'operation-not-allowed':
          // Email/Password sign-in is not enabled in the Firebase console.
          return const AuthFailure(S.passwordSignInDisabled);
      }
    }
    if (e is FirebaseException &&
        (e.code == 'unavailable' || e.code == 'deadline-exceeded')) {
      return const AuthFailure(S.needInternet);
    }
    if (e is FirebaseException && e.code == 'permission-denied') {
      // The security rules refused: usually not (or not fully) published.
      return const AuthFailure(S.rulesRejected);
    }
    return const AuthFailure(S.genericAuthError);
  }

  Future<void> signIn(String username, String password) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: usernameToEmail(username),
        password: password,
      );
      final profile = await _db.doc('${Paths.users}/${cred.user!.uid}').get();
      if (profile.data()?['active'] == false) {
        await _auth.signOut();
        throw const AuthFailure(S.accountDisabled);
      }
    } catch (e) {
      throw _failure(e);
    }
  }

  Future<void> signOut() => _auth.signOut();

  /// First launch: the signed-in user becomes the owner. Online only.
  ///
  /// Batch 1 commits settings/app (ownerUid = me) together with the owner's
  /// users doc (the rules check the profile against the settings AFTER the
  /// batch); the first season needs the owner to exist, so it is batch 2.
  Future<void> setupOwner(
    String username,
    String password,
    String displayName,
  ) async {
    final name = _checkedUsername(username);
    _checkPassword(password);
    final display = displayName.trim();
    if (display.isEmpty) throw const AuthFailure(S.fieldRequired);
    try {
      final (uid, created) = await _ownerAccountUid(name, password);

      // Idempotent: an interrupted earlier setup may already have committed
      // batch 1 (settings + owner profile); never repeat it (it would be an
      // update the rules reject), just resume with its season.
      final existing = await _db
          .doc('${Paths.settings}/${Paths.settingsDocId}')
          .get();
      final ownerUid = (existing.data()?['ownerUid'] as String?) ?? '';
      if (ownerUid.isNotEmpty && ownerUid != uid) {
        // The agency already has its owner (e.g. a worker tapped "first
        // time"): the rules would reject the batch. Undo the account this
        // attempt just made so the name stays free for the owner to use.
        await _discardAccount(created);
        throw const AuthFailure(S.alreadySetUp);
      }
      final String seasonId;
      if (ownerUid == uid) {
        seasonId = (existing.data()!['activeSeasonId'] as String?) ?? '';
        if (seasonId.isEmpty) throw const AuthFailure(S.genericAuthError);
      } else {
        seasonId = _db.collection(Paths.seasons).doc().id;
        final b = _db.batch();
        b.set(_db.doc('${Paths.settings}/${Paths.settingsDocId}'), {
          'ownerUid': uid,
          'varieties': AppSettings.defaultVarieties,
          'expenseCategories': AppSettings.defaultExpenseCategories,
          'overdueDays': 10,
          'activeSeasonId': seasonId,
          'pendingWorkers': <String, bool>{},
        });
        b.set(_db.doc('${Paths.users}/$uid'), {
          'role': Role.owner.name,
          'username': name,
          'displayName': display,
          'active': true,
        });
        await b.commit();
      }
      await ensureSeasonExists(uid, seasonId);
    } catch (e) {
      throw _failure(e);
    }
  }

  /// Creates season [seasonId] (named after the current year) when its doc is
  /// missing, e.g. after an interrupted owner setup. Owner only; no-op when
  /// the season exists.
  Future<void> ensureSeasonExists(String uid, String seasonId) async {
    if ((await _db.doc('${Paths.seasons}/$seasonId').get()).exists) return;
    final repo = AgencyRepository(_db, uid, seasonId: seasonId);
    try {
      final now = DateTime.now();
      await repo.createSeason(
        id: seasonId,
        name: S.seasonName(now.year),
        startDate: now,
      );
    } finally {
      repo.dispose();
    }
  }

  /// Creates the owner's auth account; when a previous, interrupted setup
  /// already created it, signs in to it instead. Returns its uid and whether
  /// this call created it.
  Future<(String, bool)> _ownerAccountUid(String name, String password) async {
    final email = usernameToEmail(name);
    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      return (cred.user!.uid, true);
    } on FirebaseAuthException catch (e) {
      if (e.code != 'email-already-in-use') rethrow;
      try {
        final cred = await _auth.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
        return (cred.user!.uid, false);
      } on FirebaseAuthException catch (e2) {
        // Another password: the name belongs to a different account (a
        // worker, or an earlier attempt typed differently), not a login typo.
        if (e2.code == 'wrong-password' || e2.code == 'invalid-credential') {
          throw const AuthFailure(S.usernameTaken);
        }
        rethrow;
      }
    }
  }

  /// Signs out of a setup that cannot go on; deletes the auth account first
  /// when this attempt created it (best effort).
  Future<void> _discardAccount(bool created) async {
    if (created) {
      try {
        await _auth.currentUser?.delete();
      } catch (_) {}
    }
    await _auth.signOut();
  }

  /// Owner only. Order matters: the pending flag must be committed on the
  /// server before the worker signs up (the rules read it), and is removed
  /// again afterwards, also when the creation failed.
  Future<void> createWorker(
    String username,
    String password,
    String displayName,
  ) async {
    final name = _checkedUsername(username);
    _checkPassword(password);
    final display = displayName.trim();
    if (display.isEmpty) throw const AuthFailure(S.fieldRequired);
    final owner = _auth.currentUser;
    if (owner == null) throw const AuthFailure(S.notSignedIn);

    final repo = AgencyRepository(_db, owner.uid, seasonId: '');
    Object? failure;
    try {
      try {
        await repo.setWorkerPending(name, true).timeout(queueTimeout);
      } catch (e) {
        // Offline (timeout): the opening write is still queued and would
        // reach the server later, leaving the signup window open. Queue the
        // closing write behind it; the queue keeps their order. The account
        // is not created, now or later: the owner must retry online.
        failure = e is TimeoutException ? const AuthFailure(S.needInternet) : e;
      }
      if (failure == null) {
        try {
          await _workerCreator.create(
            username: name,
            password: password,
            displayName: display,
          );
        } catch (e) {
          failure = e;
        }
      }
      // Always issued; awaited (with the timeout) only to report on it.
      final close = repo.setWorkerPending(name, false);
      try {
        await close.timeout(queueTimeout);
      } catch (e) {
        failure ??= e;
        unawaited(close.then((_) {}, onError: (_) {}));
      }
    } finally {
      repo.dispose();
    }
    if (failure != null) throw _failure(failure);
  }

  /// Owner only. The account itself stays; the rules treat an inactive user
  /// as having no access.
  Future<void> deactivateWorker(String uid) async {
    try {
      await _db
          .doc('${Paths.users}/$uid')
          .update({'active': false})
          .timeout(queueTimeout);
    } catch (e) {
      throw _failure(e);
    }
  }
}
