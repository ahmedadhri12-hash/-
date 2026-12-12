import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'data/firestore_paths.dart';
import 'data/providers.dart';
import 'domain/models.dart';
import 'strings.dart';
import 'theme.dart';
import 'ui/export/export_screen.dart';
import 'ui/auth/login_screen.dart';
import 'ui/auth/owner_setup_screen.dart';
import 'ui/boxes/boxes_screen.dart';
import 'ui/buyers/buyer_file_screen.dart';
import 'ui/buyers/buyer_form_screen.dart';
import 'ui/buyers/buyers_list_screen.dart';
import 'ui/farmers/farmer_file_screen.dart';
import 'ui/farmers/farmer_form_screen.dart';
import 'ui/farmers/farmers_list_screen.dart';
import 'ui/home/home_screen.dart';
import 'ui/home/home_shell.dart';
import 'ui/money/expense_form_screen.dart';
import 'ui/money/expenses_screen.dart';
import 'ui/money/money_history_screen.dart';
import 'ui/money/payment_form_screen.dart';
import 'ui/movements/box_movement_form_screen.dart';
import 'ui/movements/delivery_form_screen.dart';
import 'ui/movements/movement_history_screen.dart';
import 'ui/movements/pending_lists_screen.dart';
import 'ui/movements/truck_completion_screen.dart';
import 'ui/movements/truck_form_screen.dart';
import 'ui/photos/photo_strip.dart';
import 'ui/photos/photo_viewer_screen.dart';
import 'ui/settings/settings_screen.dart';
import 'ui/settings/signature_screen.dart';
import 'ui/splash_screen.dart';
import 'ui/staff/attendance_screen.dart';
import 'ui/staff/staff_screen.dart';

/// Root widget. Takes a [GoRouter] so it is testable without Firebase.
class DateAgencyApp extends StatelessWidget {
  const DateAgencyApp({
    super.key,
    required this.router,
    this.shell,
    this.scaffoldMessengerKey,
  });

  final GoRouter router;

  /// Wraps the routed content (app-level listeners live here).
  final Widget Function(Widget child)? shell;
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: S.appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: const Locale('ar', 'TN'),
      supportedLocales: const [Locale('ar', 'TN'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      scaffoldMessengerKey: scaffoldMessengerKey,
      routerConfig: router,
      builder: (context, child) {
        final content = Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
        return shell == null ? content : shell!(content);
      },
    );
  }
}

/// The real app: router driven by the auth session.
class AgencyApp extends ConsumerWidget {
  const AgencyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DateAgencyApp(
      router: ref.watch(routerProvider),
      scaffoldMessengerKey: ref.watch(scaffoldMessengerKeyProvider),
      shell: (child) => AppListeners(child: child),
    );
  }
}

/// App-level reactions: write failures become a SnackBar; a worker who got
/// deactivated is signed out.
class AppListeners extends ConsumerWidget {
  const AppListeners({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(seasonGuardProvider);
    ref.listen(writeErrorsProvider, (_, next) {
      next.whenData((e) {
        ref
            .read(scaffoldMessengerKeyProvider)
            .currentState
            ?.showSnackBar(
              SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
            );
      });
    });
    ref.listen(currentUserProvider, (_, next) {
      final u = next.value;
      if (u != null && !u.active) ref.read(authServiceProvider).signOut();
    });
    return child;
  }
}

/// Where the session says the user must be, or null to stay. Pure so the
/// role rules are testable.
String? redirectFor(Session session, String location) {
  bool isAuthPage(String l) => l == '/login' || l == '/setup';
  switch (session.status) {
    case SessionStatus.loading:
      // Keep the login/setup form (and its in-flight call) on screen.
      return isAuthPage(location) || location == '/splash' ? null : '/splash';
    case SessionStatus.signedOut:
      return isAuthPage(location) ? null : '/login';
    case SessionStatus.needsSetup:
      return location == '/setup' ? null : '/setup';
    case SessionStatus.ready:
      if (isAuthPage(location) || location == '/splash') return '/';
      // Workers have no money screens.
      final money = location == '/money' || location.startsWith('/money/');
      // Editing farmer/buyer details (and farmer numbers) is the owner's.
      final edit = RegExp(r'^/(farmers|buyers)/[^/]+/edit$').hasMatch(location);
      // Movement history is the owner's.
      final history = RegExp(r'^/movements/[^/]+/history$').hasMatch(location);
      // Completing a truck (factory weight, prices) and the pending lists are
      // the owner's.
      final ownerOnly =
          RegExp(r'^/truck/[^/]+/complete$').hasMatch(location) ||
          location == '/pending' ||
          location == '/settings/signature';
      return (money || edit || history || ownerOnly) && !session.isOwner
          ? '/'
          : null;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);
  final router = GoRouter(
    refreshListenable: refresh,
    redirect: (_, state) =>
        redirectFor(ref.read(sessionProvider), state.uri.path),
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/setup', builder: (_, _) => const OwnerSetupScreen()),
      // The four main tabs share a bottom navigation bar; their detail and
      // form screens are pushed above it.
      ShellRoute(
        builder: (_, state, child) =>
            HomeShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
          GoRoute(
            path: '/farmers',
            builder: (_, _) => const FarmersListScreen(),
          ),
          GoRoute(path: '/buyers', builder: (_, _) => const BuyersListScreen()),
          GoRoute(path: '/boxes', builder: (_, _) => const BoxesScreen()),
        ],
      ),
      GoRoute(
        path: '/money/payments/new',
        builder: (_, st) => PaymentFormScreen(
          partyId: st.uri.queryParameters['party'],
          editId: st.uri.queryParameters['edit'],
        ),
      ),
      GoRoute(
        path: '/money/payments/:id/history',
        builder: (_, st) => MoneyHistoryScreen(
          collection: Paths.payments,
          docId: st.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/money/expenses',
        builder: (_, _) => const ExpensesScreen(),
      ),
      GoRoute(
        path: '/money/expenses/new',
        builder: (_, st) =>
            ExpenseFormScreen(editId: st.uri.queryParameters['edit']),
      ),
      GoRoute(
        path: '/money/expenses/:id/history',
        builder: (_, st) => MoneyHistoryScreen(
          collection: Paths.expenses,
          docId: st.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/farmers/new',
        builder: (_, _) => const FarmerFormScreen(),
      ),
      GoRoute(
        path: '/farmers/:id/edit',
        builder: (_, st) => FarmerFormScreen(farmerId: st.pathParameters['id']),
      ),
      GoRoute(
        path: '/farmers/:id',
        builder: (_, st) => FarmerFileScreen(
          farmerId: st.pathParameters['id']!,
          photosSlot: PhotoStrip(
            partyType: PhotoPartyType.farmer,
            partyId: st.pathParameters['id']!,
          ),
        ),
      ),
      GoRoute(path: '/buyers/new', builder: (_, _) => const BuyerFormScreen()),
      GoRoute(
        path: '/buyers/:id/edit',
        builder: (_, st) => BuyerFormScreen(buyerId: st.pathParameters['id']),
      ),
      GoRoute(
        path: '/buyers/:id',
        builder: (_, st) => BuyerFileScreen(
          buyerId: st.pathParameters['id']!,
          boxPhotosSlot: PhotoStrip(
            key: const Key('boxPhotos'),
            partyType: PhotoPartyType.buyerBoxes,
            partyId: st.pathParameters['id']!,
            title: S.boxPhotosTitle,
            ownerAddsOnly: true,
          ),
          photosSlot: PhotoStrip(
            partyType: PhotoPartyType.buyer,
            partyId: st.pathParameters['id']!,
          ),
        ),
      ),
      GoRoute(
        path: '/delivery/new',
        builder: (_, st) => DeliveryFormScreen(
          editId: st.uri.queryParameters['edit'],
          farmerId: st.uri.queryParameters['farmerId'],
        ),
      ),
      GoRoute(
        path: '/boxes/new',
        builder: (_, st) => BoxMovementFormScreen(
          kind:
              MovementKind.values.asNameMap()[st.uri.queryParameters['kind']] ??
              MovementKind.factoryBoxesIn,
          editId: st.uri.queryParameters['edit'],
          farmerId: st.uri.queryParameters['farmerId'],
        ),
      ),
      GoRoute(
        path: '/truck/new',
        builder: (_, st) =>
            TruckFormScreen(editId: st.uri.queryParameters['edit']),
      ),
      GoRoute(
        path: '/truck/:id/complete',
        builder: (_, st) =>
            TruckCompletionScreen(truckId: st.pathParameters['id']!),
      ),
      GoRoute(
        path: '/photos/:id',
        builder: (_, st) =>
            PhotoViewerScreen(photoId: st.pathParameters['id']!),
      ),
      GoRoute(path: '/pending', builder: (_, _) => const PendingListsScreen()),
      GoRoute(path: '/attendance', builder: (_, _) => const AttendanceScreen()),
      GoRoute(path: '/staff', builder: (_, _) => const StaffScreen()),
      GoRoute(
        path: '/movements/:id/history',
        builder: (_, st) =>
            MovementHistoryScreen(movementId: st.pathParameters['id']!),
      ),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(
        path: '/settings/signature',
        builder: (_, _) => const SignatureScreen(),
      ),
      GoRoute(path: '/export', builder: (_, _) => const ExportScreen()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
