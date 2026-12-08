import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../movements/movement_actions.dart';
import '../widgets/stat_card.dart';

/// The box movements a user can enter, in the order they are offered.
const boxMovementKinds = [
  MovementKind.factoryBoxesIn,
  MovementKind.factoryBoxesReturn,
  MovementKind.farmerBoxesOut,
  MovementKind.farmerEmptyReturn,
  MovementKind.boxesLost,
];

/// Asks which box movement to record, then opens its entry form.
Future<void> showBoxKindSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                S.pickBoxKind,
                style: TextStyle(
                  fontFamily: appFontFamily,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final k in boxMovementKinds)
              ListTile(
                title: Text(kindLabel(k)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push('/boxes/new?kind=${k.name}');
                },
              ),
          ],
        ),
      ),
    );

/// One factory's box balances (counts only, no money).
class FactoryBoxRows extends StatelessWidget {
  const FactoryBoxRows({super.key, required this.name, required this.balance});

  final String name;
  final FactoryBoxBalance balance;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        name,
        style: const TextStyle(
          fontFamily: appFontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      LabelValueRow(label: S.emptyInAgency, value: '${balance.emptyInAgency}'),
      LabelValueRow(label: S.withFarmers, value: '${balance.withFarmers}'),
      LabelValueRow(
        label: S.owedToFactories,
        value: '${balance.owedToFactory}',
        valueColor: AppColors.negative,
      ),
      LabelValueRow(label: S.fullInAgency, value: '${balance.fullInAgency}'),
    ],
  );
}

/// Factory name by buyer id; unknown owners read as an empty name.
Map<String, String> buyerNames(List<Buyer> buyers) => {
  for (final b in buyers) b.id: b.name,
};

/// "الصناديق" tab: balances per factory and the entry to record a movement.
/// Counts only, so owner and worker both see it.
class BoxesScreen extends ConsumerWidget {
  const BoxesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final movements = ref.watch(movementsProvider).value ?? const <Movement>[];
    final names = buyerNames(ref.watch(buyersProvider).value ?? const []);
    final personIds = ref.watch(personBuyerIdsProvider);
    final balances = personIds == null
        ? const <String, FactoryBoxBalance>{}
        : boxBalancesByFactory(movements, personBuyerIds: personIds);
    final owners = balances.keys.toList()
      ..sort((a, b) => (names[a] ?? '').compareTo(names[b] ?? ''));
    return Scaffold(
      appBar: AppBar(title: const Text(S.boxesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addBoxMovement'),
        onPressed: () => showBoxKindSheet(context),
        icon: const Icon(Icons.add),
        label: const Text(S.boxMovementsTitle),
      ),
      body: personIds == null
          ? const Center(child: CircularProgressIndicator())
          : owners.isEmpty
          ? const Center(child: Text(S.noFactoryBoxes))
          : ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                for (final o in owners)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: FactoryBoxRows(
                        name: names[o] ?? '',
                        balance: balances[o]!,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
