import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/accounts.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../export/export_actions.dart';
import '../format.dart';
import '../money/money_actions.dart';
import '../movements/movement_actions.dart';
import '../boxes/boxes_screen.dart' show buyerNames;
import '../widgets/box_color.dart';
import '../widgets/call_button.dart';
import '../widgets/money_text.dart';
import '../widgets/stat_card.dart';

/// Farmer file (mockup screen 3). Workers see boxes and weights only; every
/// money widget sits behind [isOwnerProvider] and its data comes from
/// owner-only providers.
class FarmerFileScreen extends ConsumerWidget {
  const FarmerFileScreen({super.key, required this.farmerId, this.photosSlot});

  final String farmerId;

  /// The photos section (the app passes a PhotoStrip).
  final Widget? photosSlot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final farmers = ref.watch(farmersProvider).value ?? const <Farmer>[];
    final farmer = farmers.where((f) => f.id == farmerId).firstOrNull;
    if (farmer == null) {
      return Scaffold(
        appBar: AppBar(title: const Text(S.farmersTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final isOwner = ref.watch(isOwnerProvider);
    final movements = ref.watch(movementsProvider).value ?? const <Movement>[];
    final boxes = farmerBoxBalance(farmerId, movements);
    final owed = farmerOwnBoxesOwed(farmerId, movements);
    // Whose boxes he holds, most first.
    final held = farmerBoxesByOwner(farmerId, movements);
    final heldOwners = held.keys.toList()
      ..sort((a, b) => held[b]!.compareTo(held[a]!));
    final allBuyers = ref.watch(buyersProvider).value ?? const <Buyer>[];
    final names = buyerNames(allBuyers);
    final colorOf = {for (final b in allBuyers) b.id: b.boxColor};
    String ownerLabel(String o) {
      final b = allBuyers.where((x) => x.id == o).firstOrNull;
      return b == null ? (names[o] ?? '') : boxOwnerLabel(b);
    }

    final deliveries =
        movements
            .where(
              (m) => m.kind == MovementKind.delivery && m.farmerId == farmerId,
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final boxMovements =
        movements
            .where(
              (m) =>
                  m.farmerId == farmerId &&
                  m.kind != MovementKind.delivery &&
                  m.kind != MovementKind.shipment,
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final prices = isOwner
        ? ref.watch(deliveryPricesProvider).value ??
              const <String, DeliveryPrice>{}
        : const <String, DeliveryPrice>{};
    final payments = isOwner
        ? ref.watch(paymentsProvider).value ?? const <Payment>[]
        : const <Payment>[];
    final deliveryPaid = isOwner
        ? deliveryPaidMillimes(movements, prices, payments)
        : const <String, int>{};

    return Scaffold(
      appBar: AppBar(
        title: Text(S.farmerHeader(farmer.number, farmer.name)),
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/farmers'),
        ),
        actions: [
          if (isOwner)
            ExcelExportButton(
              sources: farmerExportSources,
              onPressed: () => exportFarmerExcel(context, ref, farmer),
            ),
          if (isOwner)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: S.edit,
              onPressed: () => context.push('/farmers/$farmerId/edit'),
            ),
          CallButton(phone: farmer.phone),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (farmer.agreedPrices.isNotEmpty)
            SectionCard(
              key: const Key('farmerGrades'),
              title: S.farmerGradesTitle,
              children: [
                for (final e in farmer.agreedPrices.entries)
                  LabelValueRow(
                    key: Key('agreed:${e.key}'),
                    label: e.key,
                    value: e.value > 0
                        ? S.pricePerKg(formatMoney(e.value))
                        : S.noAgreedPrice,
                    valueColor: e.value > 0 ? AppColors.ink : AppColors.muted,
                  ),
              ],
            ),
          SectionCard(
            title: S.boxesTitle,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  StatCard(value: '${boxes.taken}', label: S.boxesTaken),
                  StatCard(
                    value: '${boxes.stillHeld}',
                    label: S.boxesHeld,
                    color: boxes.stillHeld > 0
                        ? AppColors.negative
                        : AppColors.ink,
                  ),
                ],
              ),
              if (owed != 0) ...[
                const Divider(height: 20),
                LabelValueRow(
                  key: const Key('farmerBoxesOwed'),
                  label: S.farmerBoxesOwedTitle,
                  value: S.boxesCount(owed),
                  valueColor: AppColors.negative,
                ),
                const Text(
                  S.farmerBoxesOwedNote,
                  style: TextStyle(color: AppColors.muted),
                ),
              ],
              if (held.isNotEmpty) ...[
                const Divider(height: 20),
                const Text(
                  S.heldByOwnerTitle,
                  style: TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 15,
                    color: AppColors.muted,
                  ),
                ),
                for (final o in heldOwners)
                  Padding(
                    key: ValueKey('heldBy:$o'),
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        BoxColorDot(colorOf[o] ?? '', size: 16),
                        if ((colorOf[o] ?? '').isNotEmpty)
                          const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            ownerLabel(o),
                            style: const TextStyle(
                              fontFamily: appFontFamily,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(
                          S.boxesCount(held[o]!),
                          style: const TextStyle(
                            fontFamily: appFontFamily,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () =>
                        context.push('/delivery/new?farmerId=$farmerId'),
                    child: const Text(S.recordDelivery),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => context.push(
                      '/boxes/new?kind=${MovementKind.farmerBoxesOut.name}&farmerId=$farmerId',
                    ),
                    child: const Text(S.kindFarmerBoxesOut),
                  ),
                ),
              ],
            ),
          ),
          if (isOwner)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: FilledButton(
                onPressed: () =>
                    context.push('/money/payments/new?party=$farmerId'),
                child: const Text(S.payFarmer),
              ),
            ),
          SectionCard(
            title: S.deliveriesTitle,
            children: [
              if (deliveries.isEmpty)
                const Text(S.noDeliveries, style: _muted)
              else
                for (var i = 0; i < deliveries.length; i++)
                  _DeliveryLines(
                    index: i + 1,
                    movement: deliveries[i],
                    isOwner: isOwner,
                    price: prices[deliveries[i].id],
                    paid: deliveryPaid[deliveries[i].id] ?? 0,
                  ),
            ],
          ),
          SectionCard(
            title: S.boxMovementsTitle,
            children: [
              if (boxMovements.isEmpty)
                const Text(S.noBoxMovements, style: _muted)
              else
                for (final m in boxMovements) BoxMovementTile(movement: m),
            ],
          ),
          if (isOwner) _AccountCard(farmerId, movements, prices, payments),
          if (isOwner) _PaymentsCard(farmerId, payments),
          ?photosSlot,
        ],
      ),
    );
  }
}

const _muted = TextStyle(
  fontFamily: appFontFamily,
  fontSize: 16,
  fontWeight: FontWeight.w400,
  color: AppColors.muted,
);

class _DeliveryLines extends StatelessWidget {
  const _DeliveryLines({
    required this.index,
    required this.movement,
    required this.isOwner,
    required this.price,
    this.paid = 0,
  });

  /// Owner: what the farmer was paid on this delivery.
  final int paid;
  final int index;
  final Movement movement;
  final bool isOwner;
  final DeliveryPrice? price;

  @override
  Widget build(BuildContext context) {
    final net = movement.netGrams;
    final value = price?.valueOf(movement);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: LabelValueRow(
                label:
                    '${S.deliveryN(index)} · ${formatDayMonth(movement.date)}',
                value: movement.isCancelled
                    ? S.cancelledTag
                    : net == null
                    ? ''
                    : S.netLabel(formatKg(net)),
                valueColor: movement.isCancelled
                    ? AppColors.negative
                    : AppColors.ink,
              ),
            ),
            MovementActions(movement: movement),
          ],
        ),
        if (isOwner && !movement.isCancelled)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                price == null
                    ? S.noPriceYet
                    : movement.varieties.length > 1
                    ? [
                        for (final v in movement.varieties)
                          '$v ${formatMoney(price!.priceFor(v))}',
                      ].join(' · ')
                    : S.pricePerKg(formatMoney(price!.buyPriceMillimesPerKg)),
                style: _muted,
              ),
              if (value != null)
                MoneyText(
                  value,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        if (isOwner && !movement.isCancelled && value != null && value > 0)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(
              paid >= value
                  ? S.farmerPaid
                  : S.leftToPay(formatMoney(value - paid)),
              key: Key('deliveryPaid:${movement.id}'),
              style: TextStyle(
                fontFamily: appFontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: paid >= value ? AppColors.positive : AppColors.negative,
              ),
            ),
          ),
        const Divider(height: 12),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard(this.farmerId, this.movements, this.prices, this.payments);

  final String farmerId;
  final List<Movement> movements;
  final Map<String, DeliveryPrice> prices;
  final List<Payment> payments;

  @override
  Widget build(BuildContext context) {
    final a = farmerAccount(farmerId, movements, prices, payments);
    final owed = a.owedByMeMillimes;
    return SectionCard(
      title: S.accountTitle,
      children: [
        LabelValueRow(
          label: S.accountTotal,
          value: formatMoney(a.valueMillimes),
        ),
        LabelValueRow(
          label: S.accountPaid,
          value: formatMoney(a.paidMillimes),
          valueColor: AppColors.positive,
        ),
        LabelValueRow(
          label: S.iOweHim,
          value: formatMoney(owed),
          valueColor: owed > 0 ? AppColors.negative : AppColors.positive,
        ),
      ],
    );
  }
}

class _PaymentsCard extends StatelessWidget {
  const _PaymentsCard(this.farmerId, this.payments);

  final String farmerId;
  final List<Payment> payments;

  @override
  Widget build(BuildContext context) {
    final mine = payments.where((p) => p.partyId == farmerId).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    if (mine.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      title: S.paymentsTitle,
      children: [for (final p in mine) PaymentTile(payment: p)],
    );
  }
}
