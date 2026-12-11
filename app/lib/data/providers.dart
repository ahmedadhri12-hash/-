// Riverpod wiring: Firebase handles, session state (who is signed in, owner or
// worker) and the repository. Owner-only data providers never subscribe when
// the user is not the owner: a worker listening to payments/expenses/prices
// would be denied by the security rules.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/box_balances.dart';
import '../domain/models.dart';
import '../domain/staff.dart';
import '../strings.dart';
import 'auth_service.dart';
import 'firestore_paths.dart';
import 'repositories.dart';

final firebaseAuthProvider = Provider<FirebaseAuth>(
  (_) => FirebaseAuth.instance,
);
final firestoreProvider = Provider<FirebaseFirestore>(
  (_) => FirebaseFirestore.instance,
);
final workerAccountCreatorProvider = Provider<WorkerAccountCreator>(
  (_) => SecondaryAppWorkerAccountCreator(),
);

final authServiceProvider = Provider<AuthService>(
  (ref) => AuthService(
    ref.watch(firebaseAuthProvider),
    ref.watch(firestoreProvider),
    ref.watch(workerAccountCreatorProvider),
  ),
);

/// Shared so the app-level write-error listener can show SnackBars.
final scaffoldMessengerKeyProvider =
    Provider<GlobalKey<ScaffoldMessengerState>>(
      (_) => GlobalKey<ScaffoldMessengerState>(),
    );

/// The Firebase Auth user (null = signed out).
final authUserProvider = StreamProvider<User?>(
  (ref) => ref.watch(firebaseAuthProvider).authStateChanges(),
);

final _uidProvider = Provider<String?>(
  (ref) => ref.watch(authUserProvider).value?.uid,
);

/// settings/app. A missing doc reads as `ownerUid == ''` (not set up yet).
/// Readable by any signed-in user, so only listened to when signed in.
final settingsProvider = StreamProvider<AppSettings>((ref) {
  final uid = ref.watch(_uidProvider);
  if (uid == null) return Stream.value(const AppSettings());
  final repo = AgencyRepository(
    ref.watch(firestoreProvider),
    uid,
    seasonId: '',
  );
  ref.onDispose(repo.dispose);
  return repo.settings();
});

/// users/{uid} of the signed-in user (null: signed out or no profile).
final currentUserProvider = StreamProvider<AppUser?>((ref) {
  final uid = ref.watch(_uidProvider);
  if (uid == null) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .doc('${Paths.users}/$uid')
      .snapshots()
      .map(
        (d) => d.exists ? AppUser.fromMap({...d.data()!, 'uid': uid}) : null,
      );
});

/// True while the owner setup call runs. Its first batch shows up locally
/// (latency compensation) before the server has accepted it; reporting the
/// session as ready then would leave the setup screen mid-call (hiding a
/// later rejection), race seasonGuardProvider for the first season, and start
/// listeners the rules deny until the owner exists on the server.
class OwnerSetupBusy extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool busy) => state = busy;
}

final ownerSetupBusyProvider = NotifierProvider<OwnerSetupBusy, bool>(
  OwnerSetupBusy.new,
);

enum SessionStatus { loading, signedOut, needsSetup, ready }

class Session {
  final SessionStatus status;
  final AppUser? user;
  final AppSettings? settings;
  const Session(this.status, {this.user, this.settings});

  bool get isOwner => status == SessionStatus.ready && user?.role == Role.owner;
  bool get isChief => status == SessionStatus.ready && user?.role == Role.chief;
}

final sessionProvider = Provider<Session>((ref) {
  final auth = ref.watch(authUserProvider);
  if (!auth.hasValue) {
    return Session(
      auth.hasError ? SessionStatus.signedOut : SessionStatus.loading,
    );
  }
  if (auth.value == null) return const Session(SessionStatus.signedOut);
  // Keeps the setup screen (see redirectFor) until the setup is done.
  if (ref.watch(ownerSetupBusyProvider)) {
    return const Session(SessionStatus.loading);
  }

  final settings = ref.watch(settingsProvider);
  if (settings.hasError) return const Session(SessionStatus.signedOut);
  if (!settings.hasValue) return const Session(SessionStatus.loading);
  if (settings.requireValue.ownerUid.isEmpty) {
    return const Session(SessionStatus.needsSetup);
  }

  final user = ref.watch(currentUserProvider);
  if (user.hasError) return const Session(SessionStatus.signedOut);
  if (!user.hasValue) return const Session(SessionStatus.loading);
  final u = user.requireValue;
  // No profile, or deactivated: nothing to do in the app.
  if (u == null || !u.active) return const Session(SessionStatus.signedOut);
  return Session(SessionStatus.ready, user: u, settings: settings.requireValue);
});

final isOwnerProvider = Provider<bool>(
  (ref) => ref.watch(sessionProvider.select((s) => s.isOwner)),
);

/// Owner or chief: may mark the staff's attendance.
final canMarkAttendanceProvider = Provider<bool>(
  (ref) => ref.watch(sessionProvider.select((s) => s.isOwner || s.isChief)),
);

/// Null until the session is ready. Rebuilt only when the user or the active
/// season changes, not on every settings edit.
final repoProvider = Provider<AgencyRepository?>((ref) {
  final key = ref.watch(
    sessionProvider.select(
      (s) => s.status == SessionStatus.ready
          ? (s.user!.uid, s.settings!.activeSeasonId)
          : null,
    ),
  );
  if (key == null) return null;
  final repo = AgencyRepository(
    ref.watch(firestoreProvider),
    key.$1,
    seasonId: key.$2,
  );
  ref.onDispose(repo.dispose);
  return repo;
});

/// Owner only: recreates the active season doc when it is missing (a setup
/// that was interrupted between its two batches). Offline or rejected: ignored,
/// retried on the next app start.
final seasonGuardProvider = FutureProvider<void>((ref) async {
  final key = ref.watch(
    sessionProvider.select(
      (s) => s.isOwner && s.settings!.activeSeasonId.isNotEmpty
          ? (s.user!.uid, s.settings!.activeSeasonId)
          : null,
    ),
  );
  if (key == null) return;
  try {
    await ref.read(authServiceProvider).ensureSeasonExists(key.$1, key.$2);
  } catch (_) {}
});

/// The active season doc (null while unknown or missing). Readable by any
/// signed-in user.
final activeSeasonProvider = StreamProvider<Season?>((ref) {
  final id = ref.watch(
    sessionProvider.select((s) => s.settings?.activeSeasonId ?? ''),
  );
  if (id.isEmpty) return Stream.value(null);
  return ref
      .watch(firestoreProvider)
      .doc('${Paths.seasons}/$id')
      .snapshots()
      .map((d) {
        final data = d.data();
        final start = data?['startDate'];
        if (data == null || start is! Timestamp) return null;
        return Season(
          id: id,
          name: (data['name'] as String?) ?? '',
          startDate: start.toDate(),
        );
      });
});

/// Every season, oldest first (readable by any signed-in user).
final seasonsProvider = StreamProvider<List<Season>>((ref) {
  final repo = ref.watch(repoProvider);
  return repo == null ? Stream.value(const <Season>[]) : repo.seasons();
});

/// The first season that starts AFTER the active one (null when the active
/// one is the latest). Seasons starting on or before the active start are
/// never "next". The season chip covers `[start, next.start)`.
final nextSeasonProvider = Provider<Season?>((ref) {
  final active = ref.watch(activeSeasonProvider).value;
  if (active == null) return null;
  final seasons = ref.watch(seasonsProvider).value ?? const <Season>[];
  for (final s in seasons) {
    if (s.id != active.id && s.startDate.isAfter(active.startDate)) return s;
  }
  return null;
});

/// Failures of write batches, for the app-level SnackBar.
final writeErrorsProvider = StreamProvider<Object>(
  (ref) => ref.watch(repoProvider)?.writeErrors ?? const Stream.empty(),
);

// ------------------------------------------------------ operational streams

StreamProvider<T> _operational<T>(
  T empty,
  Stream<T> Function(AgencyRepository r) stream,
) => StreamProvider<T>((ref) {
  final repo = ref.watch(repoProvider);
  return repo == null ? Stream.value(empty) : stream(repo);
});

final farmersProvider = _operational<List<Farmer>>(
  const [],
  (r) => r.farmers(),
);
final buyersProvider = _operational<List<Buyer>>(const [], (r) => r.buyers());

/// Ids of the person buyers: their sales move no boxes. Null while the
/// buyers load: until then a person's sale cannot be told from a factory's,
/// so box balances must wait.
final personBuyerIdsProvider = Provider<Set<String>?>((ref) {
  final buyers = ref.watch(buyersProvider);
  return buyers.hasValue ? personBuyerIdsOf(buyers.requireValue) : null;
});
final numberOwnersProvider = _operational<Map<int, String>>(
  const {},
  (r) => r.numberOwners(),
);
final movementsProvider = _operational<List<Movement>>(
  const [],
  (r) => r.movements(),
);

// --------------------------------------------------------- owner-only streams

StreamProvider<T> _ownerOnly<T>(
  T empty,
  Stream<T> Function(AgencyRepository r) stream,
) => StreamProvider<T>((ref) {
  final repo = ref.watch(repoProvider);
  if (!ref.watch(isOwnerProvider) || repo == null) return Stream.value(empty);
  return stream(repo);
});

final paymentsProvider = _ownerOnly<List<Payment>>(
  const [],
  (r) => r.payments(),
);
final expensesProvider = _ownerOnly<List<Expense>>(
  const [],
  (r) => r.expenses(),
);
final deliveryPricesProvider = _ownerOnly<Map<String, DeliveryPrice>>(
  const {},
  (r) => r.deliveryPrices(),
);
final shipmentPricesProvider = _ownerOnly<Map<String, ShipmentPrice>>(
  const {},
  (r) => r.shipmentPrices(),
);

final staffProvider = _operational<List<Staff>>(const [], (r) => r.staff());

/// Shifts: owner and chief only (the rules refuse plain workers).
final attendanceProvider = StreamProvider<List<Attendance>>((ref) {
  final repo = ref.watch(repoProvider);
  if (!ref.watch(canMarkAttendanceProvider) || repo == null) {
    return Stream.value(const []);
  }
  return repo.attendance();
});

final advancesProvider = _ownerOnly<List<Advance>>(
  const [],
  (r) => r.advances(),
);
final buyerPricesProvider = _ownerOnly<Map<String, Map<String, int>>>(
  const {},
  (r) => r.buyerPrices(),
);
final staffRatesProvider = _ownerOnly<Map<String, int>>(
  const {},
  (r) => r.staffRates(),
);

/// The worker accounts (owner only: workers cannot list users).
final workersProvider = StreamProvider<List<AppUser>>((ref) {
  if (!ref.watch(isOwnerProvider)) return Stream.value(const []);
  return ref
      .watch(firestoreProvider)
      .collection(Paths.users)
      .where('role', whereIn: [Role.worker.name, Role.chief.name])
      .snapshots()
      .map(
        (s) =>
            s.docs
                .map((d) => AppUser.fromMap({...d.data(), 'uid': d.id}))
                .toList()
              ..sort((a, b) => a.displayName.compareTo(b.displayName)),
      );
});

/// Arabic reason shown after "ما تسجّلش:".
String describeWriteError(Object e) {
  if (e is FirebaseException) {
    if (e.code == 'permission-denied') return S.permissionDenied;
    return e.message ?? e.code;
  }
  return e.toString();
}

/// Photo thumbnails of one party (or truck), newest first. A worker's query
/// carries `createdBy == uid` (the rules deny it otherwise).
final photosProvider =
    StreamProvider.family<List<PhotoThumb>, (PhotoPartyType, String, String?)>((
      ref,
      key,
    ) {
      final repo = ref.watch(repoProvider);
      if (repo == null) return Stream.value(const []);
      return repo.photos(
        key.$1,
        key.$2,
        movementId: key.$3,
        // Box photos are shared with every staff member.
        ownOnly:
            !ref.watch(isOwnerProvider) &&
            key.$1 != PhotoPartyType.buyerBoxes,
      );
    });
