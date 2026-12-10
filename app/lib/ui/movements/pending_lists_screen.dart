import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';
import '../widgets/stat_card.dart';

/// Owner only: active مخاطر still without a buy price, and active trucks still
/// without a factory weight. Tapping opens the form that fills the gap.
class PendingListsScreen extends ConsumerWidget {
  const PendingListsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final movementsA = ref.watch(movementsProvider);
    final farmersA = ref.watch(farmersProvider);
    final buyersA = ref.watch(buyersProvider);
    final dPricesA = ref.watch(deliveryPricesProvider);
    final sPricesA = ref.watch(shipmentPricesProvider);
    if (!movementsA.hasValue ||
        !farmersA.hasValue ||
        !buyersA.hasValue ||
        !dPricesA.hasValue ||
        !sPricesA.hasValue) {
      return Scaffold(
        appBar: AppBar(title: const Text(S.pendingTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final farmers = {for (final f in farmersA.requireValue) f.id: f};
    final buyers = {for (final b in buyersA.requireValue) b.id: b};
    final dPrices = dPricesA.requireValue;
    final sPrices = sPricesA.requireValue;
    final active = movementsA.requireValue.where((m) => !m.isCancelled);
    final deliveries =
        active
            .where(
              (m) =>
                  m.kind == MovementKind.delivery && !dPrices.containsKey(m.id),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final waiting =
        active
            .where((m) => m.kind == MovementKind.delivery && m.waitingBuyer)
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final trucks =
        active
            .where(
              (m) =>
                  m.kind == MovementKind.shipment &&
                  (sPrices[m.id]?.saleLines.isEmpty ?? true),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));

    const muted = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 16,
      color: AppColors.muted,
    );

    return Scaffold(
      appBar: AppBar(title: const Text(S.pendingTitle)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SectionCard(
            title: S.pendingDeliveries,
            children: [
              if (deliveries.isEmpty)
                const Text(S.nothingPending, style: muted),
              for (final m in deliveries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    farmers[m.farmerId] == null
                        ? ''
                        : S.farmerPick(
                            farmers[m.farmerId]!.number,
                            farmers[m.farmerId]!.name,
                          ),
                  ),
                  subtitle: Text(
                    [
                      formatDayMonth(m.date),
                      if (m.netGrams != null) formatKg(m.netGrams!),
                      ...m.varieties,
                    ].join(' · '),
                  ),
                  onTap: () => context.push('/delivery/new?edit=${m.id}'),
                ),
            ],
          ),
          SectionCard(
            key: const Key('waitingBuyerList'),
            title: S.waitingBuyerDeliveries,
            children: [
              if (waiting.isEmpty) const Text(S.nothingPending, style: muted),
              for (final m in waiting)
                ListTile(
                  key: Key('waiting:${m.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    farmers[m.farmerId] == null
                        ? ''
                        : S.farmerPick(
                            farmers[m.farmerId]!.number,
                            farmers[m.farmerId]!.name,
                          ),
                  ),
                  subtitle: Text(
                    [
                      formatDayMonth(m.date),
                      for (final p in m.parts)
                        if (p.waitingBuyer && p.netGrams != null)
                          '${formatKg(p.netGrams!)} ${p.variety ?? ''}'.trim(),
                    ].join(' · '),
                  ),
                  onTap: () => context.push('/delivery/new?edit=${m.id}'),
                ),
            ],
          ),
          SectionCard(
            title: S.pendingTrucks,
            children: [
              if (trucks.isEmpty) const Text(S.nothingPending, style: muted),
              for (final m in trucks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    [
                      buyers[m.buyerId]?.name ?? '',
                      m.truck?.plate ?? '',
                    ].where((s) => s.isNotEmpty).join(' · '),
                  ),
                  subtitle: Text(
                    [
                      formatDayMonth(m.date),
                      if (m.netGrams != null) formatKg(m.netGrams!),
                    ].join(' · '),
                  ),
                  onTap: () => context.push('/truck/${m.id}/complete'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
