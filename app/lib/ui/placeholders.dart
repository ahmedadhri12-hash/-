// Route placeholders until the real screens land in later tasks.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import '../domain/models.dart';
import '../strings.dart';
import 'movements/movement_actions.dart';

class HomePlaceholder extends ConsumerWidget {
  const HomePlaceholder({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.appTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: S.settingsTitle,
            onPressed: () => context.go('/settings'),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: S.signOut,
            onPressed: () => ref.read(authServiceProvider).signOut(),
          ),
        ],
      ),
      body: ListView(
        children: [
          ListTile(
            title: Text(session.user?.displayName ?? ''),
            subtitle: Text(session.isOwner ? S.roleOwner : S.roleWorker),
          ),
          ListTile(
            title: const Text(S.farmersTitle),
            onTap: () => context.go('/farmers'),
          ),
          ListTile(
            title: const Text(S.buyersTitle),
            onTap: () => context.go('/buyers'),
          ),
          // Money screens exist for the owner only.
          if (session.isOwner)
            Card(
              child: ListTile(
                title: const Text(S.moneySection),
                onTap: () => context.go('/money/expenses'),
              ),
            ),
          if (session.isOwner)
            ListTile(
              title: const Text(S.newExpense),
              onTap: () => context.push('/money/expenses/new'),
            ),
          ListTile(
            title: const Text(S.newDelivery),
            onTap: () => context.push('/delivery/new'),
          ),
          ListTile(
            title: const Text(S.newTruck),
            onTap: () => context.push('/truck/new'),
          ),
          if (session.isOwner)
            ListTile(
              title: const Text(S.pendingTitle),
              onTap: () => context.push('/pending'),
            ),
          for (final k in const [
            MovementKind.factoryBoxesIn,
            MovementKind.factoryBoxesReturn,
            MovementKind.farmerBoxesOut,
            MovementKind.farmerEmptyReturn,
            MovementKind.boxesLost,
          ])
            ListTile(
              title: Text(kindLabel(k)),
              onTap: () => context.push('/boxes/new?kind=${k.name}'),
            ),
        ],
      ),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
