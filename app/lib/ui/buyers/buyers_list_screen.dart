import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';

String buyerTypeLabel(BuyerType t) =>
    t == BuyerType.factory ? S.buyerFactory : S.buyerPerson;

class BuyersListScreen extends ConsumerWidget {
  const BuyersListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buyers = [...(ref.watch(buyersProvider).value ?? const <Buyer>[])]
      ..sort((a, b) => a.name.compareTo(b.name));
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.buyersTitle),
        leading: IconButton(
          icon: const Icon(Icons.home),
          onPressed: () => context.go('/'),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/buyers/new'),
        icon: const Icon(Icons.add),
        label: const Text(S.addBuyer),
      ),
      body: buyers.isEmpty
          ? const Center(child: Text(S.noBuyers))
          : ListView.builder(
              itemCount: buyers.length,
              itemBuilder: (_, i) {
                final b = buyers[i];
                return Card(
                  child: ListTile(
                    title: Text(
                      b.name,
                      style: const TextStyle(
                        fontFamily: appFontFamily,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      buyerTypeLabel(b.type),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: AppColors.muted,
                      ),
                    ),
                    onTap: () => context.push('/buyers/${b.id}'),
                  ),
                );
              },
            ),
    );
  }
}
