import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../strings.dart';

/// Bottom navigation around the four main tabs, for both roles.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  static const _tabs = [
    ('/', Icons.home, S.navHome),
    ('/farmers', Icons.agriculture, S.farmersTitle),
    ('/buyers', Icons.factory, S.buyersTitle),
    ('/boxes', Icons.inventory_2, S.boxesTitle),
  ];

  @override
  Widget build(BuildContext context) {
    final index = _tabs.indexWhere((t) => t.$1 == location);
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index < 0 ? 0 : index,
        onDestinationSelected: (i) => context.go(_tabs[i].$1),
        destinations: [
          for (final t in _tabs)
            NavigationDestination(icon: Icon(t.$2), label: t.$3),
        ],
      ),
    );
  }
}
