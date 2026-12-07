import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'strings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Requires google-services.json (added in a later task).
  await Firebase.initializeApp();
  runApp(ProviderScope(child: DateAgencyApp(router: _router)));
}

final _router = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => const Scaffold(body: Center(child: Text(S.appTitle))),
    ),
  ],
);
