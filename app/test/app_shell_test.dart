import 'package:date_agency/app.dart';
import 'package:date_agency/strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('app shell is RTL Arabic with palm-green theme', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => Scaffold(body: Text(S.appTitle))),
      ],
    );
    await tester.pumpWidget(DateAgencyApp(router: router));
    await tester.pumpAndSettle();

    final ctx = tester.element(find.byType(Scaffold));
    expect(Directionality.of(ctx), TextDirection.rtl);
    expect(Theme.of(ctx).colorScheme.primary, const Color(0xFF2F5D3A));
    expect(find.text('وكالة التمور'), findsOneWidget);
  });
}
