import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../movements/movement_actions.dart';
import '../widgets/box_color.dart';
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
  const FactoryBoxRows({
    super.key,
    required this.name,
    required this.balance,
    this.colorKey = '',
  });

  final String name;
  final FactoryBoxBalance balance;

  /// The owner's box colour (Buyer.boxColor), shown beside the name.
  final String colorKey;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Flexible(
            child: Text(
              name,
              style: const TextStyle(
                fontFamily: appFontFamily,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (boxColorName(colorKey).isNotEmpty) ...[
            const SizedBox(width: 8),
            BoxColorDot(colorKey),
            const SizedBox(width: 4),
            Text(
              boxColorName(colorKey),
              style: const TextStyle(
                fontFamily: appFontFamily,
                fontSize: 14,
                color: AppColors.muted,
              ),
            ),
          ],
        ],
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

/// The agency's own boxes, or null when it has none and never lent any.
AgencyBoxBalance? agencyBoxesOf(WidgetRef ref, Iterable<Movement> movements) {
  final own = ref.watch(sessionProvider).settings?.ownBoxes ?? 0;
  final b = agencyBoxBalance(movements, ownBoxes: own);
  return own == 0 && b.withFarmers == 0 && b.lost == 0 ? null : b;
}

/// The agency's own boxes (counts only), on a light tint.
class AgencyBoxRows extends StatelessWidget {
  const AgencyBoxRows({super.key, required this.balance});

  final AgencyBoxBalance balance;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('agencyBoxes'),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: gradeTints[5],
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          S.agencyBoxes,
          style: TextStyle(
            fontFamily: appFontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        LabelValueRow(label: S.agencyBoxesTotal, value: '${balance.total}'),
        LabelValueRow(label: S.withFarmers, value: '${balance.withFarmers}'),
        LabelValueRow(label: S.agencyBoxesIn, value: '${balance.inAgency}'),
        if (balance.lost != 0)
          LabelValueRow(
            label: S.agencyBoxesLost,
            value: '${balance.lost}',
            valueColor: AppColors.negative,
          ),
      ],
    ),
  );
}

/// Factory name by buyer id; unknown owners read as an empty name.
Map<String, String> buyerNames(List<Buyer> buyers) => {
  agencyBoxOwner: S.agencyBoxes,
  farmerBoxOwner: S.giveBackFarmerBoxes,
  for (final b in buyers) b.id: b.name,
};

/// Box colour key by buyer id.
Map<String, String> buyerBoxColors(List<Buyer> buyers) => {
  for (final b in buyers) b.id: b.boxColor,
};

/// "الصناديق" tab: balances per factory and the entry to record a movement.
/// Counts only, so owner and worker both see it.
class BoxesScreen extends ConsumerWidget {
  const BoxesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final movements = ref.watch(movementsProvider).value ?? const <Movement>[];
    final buyers = ref.watch(buyersProvider).value ?? const <Buyer>[];
    final names = buyerNames(buyers);
    final colors = buyerBoxColors(buyers);
    final personIds = ref.watch(personBuyerIdsProvider);
    final balances = personIds == null
        ? const <String, FactoryBoxBalance>{}
        : boxBalancesByFactory(movements, personBuyerIds: personIds);
    final owners = balances.keys.toList()
      ..sort((a, b) => (names[a] ?? '').compareTo(names[b] ?? ''));
    final agency = agencyBoxesOf(ref, movements);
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
          : owners.isEmpty && agency == null
          ? const Center(child: Text(S.noFactoryBoxes))
          : ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                if (agency != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: AgencyBoxRows(balance: agency),
                    ),
                  ),
                for (final o in owners)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: FactoryBoxRows(
                        name: names[o] ?? '',
                        balance: balances[o]!,
                        colorKey: colors[o] ?? '',
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
