import 'package:date_agency/app.dart';
import 'package:date_agency/strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('app shell is RTL Arabic with palm-green theme', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => Scaffold(
            body: Column(children: [Text(S.appTitle), const TextField()]),
          )),
      ],
    );
    await tester.pumpWidget(DateAgencyApp(router: router));
    await tester.pumpAndSettle();

    final ctx = tester.element(find.byType(Scaffold));
    expect(Directionality.of(ctx), TextDirection.rtl);
    expect(Theme.of(ctx).colorScheme.primary, const Color(0xFF2F5D3A));
    expect(find.text('وكالة التمور'), findsOneWidget);
    expect(Theme.of(ctx).textTheme.bodyMedium!.fontFamily, 'Cairo');

    final style = tester.widget<EditableText>(find.byType(EditableText)).style;
    expect(style.fontSize, 20);
    expect(style.fontWeight, FontWeight.w700);
    expect(style.fontFamily, 'Cairo');
  });
}
