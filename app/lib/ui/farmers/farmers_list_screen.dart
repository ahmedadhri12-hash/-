import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';

/// Search: the typed number matches a farmer number exactly; otherwise (or
/// also) the text is a substring of the name.
List<Farmer> searchFarmers(List<Farmer> all, String query) {
  final q = query.trim();
  final parsed = parseNumber(q);
  final number = parsed?.toInt();
  final exact = parsed != null && number == parsed;
  final out = q.isEmpty
      ? [...all]
      : all
            .where(
              (f) => (exact && f.number == number) || f.name.contains(q),
            )
            .toList();
  out.sort((a, b) => a.number.compareTo(b.number));
  return out;
}

class FarmersListScreen extends ConsumerStatefulWidget {
  const FarmersListScreen({super.key});

  @override
  ConsumerState<FarmersListScreen> createState() => _FarmersListScreenState();
}

class _FarmersListScreenState extends ConsumerState<FarmersListScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final farmers = ref.watch(farmersProvider).value ?? const <Farmer>[];
    final owners = ref.watch(numberOwnersProvider).value ?? const <int, String>{};
    final shown = searchFarmers(farmers, _query);
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.farmersTitle),
        leading: IconButton(
          icon: const Icon(Icons.home),
          onPressed: () => context.go('/'),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/farmers/new'),
        icon: const Icon(Icons.add),
        label: const Text(S.addFarmer),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                hintText: S.searchFarmers,
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: Text(S.noFarmers))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final f = shown[i];
                      final owner = owners[f.number];
                      final duplicate = owner != null && owner != f.id;
                      return Card(
                        child: ListTile(
                          title: Text(
                            S.farmerHeader(f.number, f.name),
                            style: const TextStyle(
                              fontFamily: appFontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: f.phone.isEmpty
                              ? null
                              : Text(
                                  f.phone,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w400,
                                    color: AppColors.muted,
                                  ),
                                ),
                          trailing: duplicate
                              ? const Chip(
                                  label: Text(S.duplicateNumber),
                                  backgroundColor: AppColors.negative,
                                  labelStyle: TextStyle(color: Colors.white),
                                )
                              : null,
                          onTap: () => context.push('/farmers/${f.id}'),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
