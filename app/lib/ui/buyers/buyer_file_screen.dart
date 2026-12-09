import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/accounts.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../export/export_actions.dart';
import '../format.dart';
import '../money/money_actions.dart';
import '../movements/movement_actions.dart';
import '../widgets/call_button.dart';
import '../widgets/stat_card.dart';
import 'buyers_list_screen.dart';

/// Buyer file. Workers see trucks with boxes and agency weight only; the
/// account and per-truck sale values are owner-only.
class BuyerFileScreen extends ConsumerWidget {
  const BuyerFileScreen({super.key, required this.buyerId, this.photosSlot});

  final String buyerId;

  /// The photos section (the app passes a PhotoStrip).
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
              (m) => m.kind == MovementKind.shipment && m.buyerId == buyerId,
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    // Box movements owned by this factory (the box owner is the buyer).
    final boxMovements = buyer.type == BuyerType.factory
        ? (movements
              .where(
                (m) =>
                    m.buyerId == buyerId &&
                    m.kind != MovementKind.delivery &&
                    m.kind != MovementKind.shipment,
              )
              .toList()
            ..sort((a, b) => a.date.compareTo(b.date)))
        : const <Movement>[];
    final prices = isOwner
        ? ref.watch(shipmentPricesProvider).value ??
              const <String, ShipmentPrice>{}
        : const <String, ShipmentPrice>{};
    final payments = isOwner
        ? ref.watch(paymentsProvider).value ?? const <Payment>[]
        : const <Payment>[];
    final expenses = isOwner
        ? ref.watch(expensesProvider).value ?? const <Expense>[]
        : const <Expense>[];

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
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/buyers'),
        ),
        actions: [
          if (isOwner)
            ExcelExportButton(
              sources: buyerExportSources,
              onPressed: () => exportBuyerExcel(context, ref, buyer),
            ),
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
          if (isOwner)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: FilledButton(
                onPressed: () =>
                    context.push('/money/payments/new?party=$buyerId'),
                child: const Text(S.factoryPaidMe),
              ),
            ),
          SectionCard(
            title: S.trucksTitle,
            children: [
              if (trucks.isEmpty)
                const Text(S.noTrucks, style: muted)
              else
                for (final t in trucks) ...[
                  _TruckRow(
                    t,
                    isOwner: isOwner,
                    price: prices[t.id],
                    expenses: expenses,
                  ),
                  const Divider(height: 12),
                ],
            ],
          ),
          if (buyer.type == BuyerType.factory)
            SectionCard(
              title: S.boxMovementsTitle,
              children: [
                if (boxMovements.isEmpty)
                  const Text(S.noBoxMovements, style: muted)
                else
                  for (final m in boxMovements) BoxMovementTile(movement: m),
              ],
            ),
          if (isOwner) _AccountCard(buyerId, movements, prices, payments),
          if (isOwner) _PaymentsCard(buyerId, payments),
          ?photosSlot,
        ],
      ),
    );
  }
}

/// One truck: plate, boxes and agency net; owner also sees the sale (tap opens
/// step 2). Cancelled trucks stay listed, tagged, with no sale.
class _TruckRow extends StatelessWidget {
  const _TruckRow(
    this.truck, {
    required this.isOwner,
    required this.price,
    required this.expenses,
  });

  final Movement truck;
  final bool isOwner;
  final ShipmentPrice? price;
  final List<Expense> expenses;

  @override
  Widget build(BuildContext context) {
    final t = truck;
    final cancelled = t.isCancelled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Opacity(
                opacity: cancelled ? 0.6 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        formatDayMonth(t.date),
                        t.truck?.plate ?? '',
                        if (cancelled) S.cancelledTag,
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: const TextStyle(
                        fontFamily: appFontFamily,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      [
                        S.boxesCount(t.boxCount),
                        if (t.netGrams != null) formatKg(t.netGrams!),
                      ].join(' · '),
                      style: const TextStyle(
                        fontFamily: appFontFamily,
                        fontSize: 14,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            MovementActions(movement: t),
          ],
        ),
        if (isOwner && !cancelled)
          InkWell(
            onTap: () => context.push('/truck/${t.id}/complete'),
            child: _TruckSale(price),
          ),
        if (isOwner && !cancelled && (price?.saleLines.isNotEmpty ?? false))
          LabelValueRow(
            label: S.afterLabour,
            value: formatMoney(
              truckNetAfterLabourMillimes(t.id, {t.id: price!}, expenses),
            ),
          ),
      ],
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

class _PaymentsCard extends StatelessWidget {
  const _PaymentsCard(this.buyerId, this.payments);

  final String buyerId;
  final List<Payment> payments;

  @override
  Widget build(BuildContext context) {
    final mine = payments.where((p) => p.partyId == buyerId).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (mine.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      title: S.paymentsTitle,
      children: [for (final p in mine) PaymentTile(payment: p)],
    );
  }
}
