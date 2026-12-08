import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/accounts.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';
import '../widgets/call_button.dart';
import '../widgets/stat_card.dart';
import 'buyers_list_screen.dart';

/// Buyer file. Workers see trucks with boxes and agency weight only; the
/// account and per-truck sale values are owner-only.
class BuyerFileScreen extends ConsumerWidget {
  const BuyerFileScreen({super.key, required this.buyerId, this.photosSlot});

  final String buyerId;

  /// Task 12 inserts the PhotoStrip here.
  final Widget? photosSlot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buyers = ref.watch(buyersProvider).value ?? const <Buyer>[];
    final buyer = buyers.where((b) => b.id == buyerId).firstOrNull;
    if (buyer == null) {
      return Scaffold(
        appBar: AppBar(title: const Text(S.buyersTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final isOwner = ref.watch(isOwnerProvider);
    final movements = ref.watch(movementsProvider).value ?? const <Movement>[];
    final trucks =
        movements
            .where(
              (m) =>
                  !m.isCancelled &&
                  m.kind == MovementKind.shipment &&
                  m.buyerId == buyerId,
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final prices = isOwner
        ? ref.watch(shipmentPricesProvider).value ??
              const <String, ShipmentPrice>{}
        : const <String, ShipmentPrice>{};
    final payments = isOwner
        ? ref.watch(paymentsProvider).value ?? const <Payment>[]
        : const <Payment>[];

    const muted = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w400,
      color: AppColors.muted,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(buyer.name),
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/buyers'),
        ),
        actions: [
          if (isOwner)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: S.edit,
              onPressed: () => context.push('/buyers/$buyerId/edit'),
            ),
          CallButton(phone: buyer.phone),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SectionCard(
            title: buyerTypeLabel(buyer.type),
            children: [
              if (buyer.phone.isNotEmpty)
                LabelValueRow(label: S.phone, value: buyer.phone),
              if (buyer.address.isNotEmpty)
                LabelValueRow(label: S.address, value: buyer.address),
            ],
          ),
          SectionCard(
            title: S.trucksTitle,
            children: [
              if (trucks.isEmpty)
                const Text(S.noTrucks, style: muted)
              else
                for (final t in trucks) ...[
                  LabelValueRow(
                    label:
                        '${formatDayMonth(t.date)} · ${t.truck?.plate ?? ''}',
                    value: [
                      S.boxesCount(t.boxCount),
                      if (t.netGrams != null) formatKg(t.netGrams!),
                    ].join(' · '),
                  ),
                  if (isOwner) _TruckSale(prices[t.id]),
                  const Divider(height: 12),
                ],
            ],
          ),
          if (isOwner) _AccountCard(buyerId, movements, prices, payments),
          ?photosSlot,
        ],
      ),
    );
  }
}

class _TruckSale extends StatelessWidget {
  const _TruckSale(this.price);

  final ShipmentPrice? price;

  @override
  Widget build(BuildContext context) {
    final p = price;
    if (p == null || p.saleLines.isEmpty) {
      return const Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          S.awaitingFactoryWeight,
          style: TextStyle(fontSize: 14, color: AppColors.muted),
        ),
      );
    }
    return LabelValueRow(
      label: '${S.factoryWeight}: ${formatKg(p.factoryWeightGrams)}',
      value: formatMoney(saleValueMillimes(p)),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard(this.buyerId, this.movements, this.prices, this.payments);

  final String buyerId;
  final List<Movement> movements;
  final Map<String, ShipmentPrice> prices;
  final List<Payment> payments;

  @override
  Widget build(BuildContext context) {
    final a = buyerAccount(buyerId, movements, prices, payments);
    final owes = a.owesMeMillimes;
    return SectionCard(
      title: S.accountTitle,
      children: [
        LabelValueRow(label: S.factoryWeight, value: formatKg(a.factoryGrams)),
        LabelValueRow(label: S.saleValue, value: formatMoney(a.saleMillimes)),
        LabelValueRow(
          label: S.buyerPaid,
          value: formatMoney(a.paidMillimes),
          valueColor: AppColors.positive,
        ),
        LabelValueRow(
          label: S.owesMe,
          value: formatMoney(owes),
          valueColor: owes > 0 ? AppColors.negative : AppColors.positive,
        ),
      ],
    );
  }
}
