import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';
import 'theme.dart';

/// Root widget. Takes a [GoRouter] so it is testable without Firebase.
class DateAgencyApp extends StatelessWidget {
  const DateAgencyApp({super.key, required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: S.appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: const Locale('ar', 'TN'),
      supportedLocales: const [Locale('ar', 'TN'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
