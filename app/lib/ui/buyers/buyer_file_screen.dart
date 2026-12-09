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
import '../widgets/box_color.dart';
import '../widgets/call_button.dart';
import '../widgets/number_field.dart';
import '../widgets/stat_card.dart';
import 'buyers_list_screen.dart';

/// Buyer file. Workers see trucks with boxes and agency weight only; the
/// account and per-truck sale values are owner-only.
class BuyerFileScreen extends ConsumerWidget {
  const BuyerFileScreen({
    super.key,
    required this.buyerId,
    this.photosSlot,
    this.boxPhotosSlot,
  });

  final String buyerId;

  /// The photos section (the app passes a PhotoStrip).
  final Widget? photosSlot;

  /// Photos of this buyer's boxes (the app passes a PhotoStrip).
  final Widget? boxPhotosSlot;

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
    final boxMovements =
        buyer.type == BuyerType.factory ||
            boxBringerIds(movements).contains(buyerId)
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
          _GradesCard(buyer: buyer, isOwner: isOwner, movements: movements),
          _BoxesCard(buyer: buyer, isOwner: isOwner, movements: movements),
          ?boxPhotosSlot,
          if (isOwner) _FarmersCard(buyerId: buyerId, movements: movements),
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
          if (buyer.type == BuyerType.factory || boxMovements.isNotEmpty)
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

/// The grades this buyer takes. The owner also sees, per grade, the agreed
/// price and the last price the buyer actually paid, and edits both lists.
class _GradesCard extends ConsumerWidget {
  const _GradesCard({
    required this.buyer,
    required this.isOwner,
    required this.movements,
  });

  final Buyer buyer;
  final bool isOwner;
  final List<Movement> movements;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order =
        ref.watch(settingsProvider).value?.varieties ?? const <String>[];
    final agreed = isOwner
        ? (ref.watch(buyerPricesProvider).value ??
                  const <String, Map<String, int>>{})[buyer.id] ??
              const <String, int>{}
        : const <String, int>{};
    final last = isOwner
        ? lastSalePricesFor(
            buyer.id,
            movements,
            ref.watch(shipmentPricesProvider).value ?? const {},
          )
        : const <String, int>{};
    int rank(String v) {
      final i = order.indexOf(v);
      return i < 0 ? order.length : i;
    }

    final sent = sentGramsByVariety(buyer.id, movements);
    final grades = {
      ...buyer.varieties,
      ...agreed.keys,
      ...last.keys,
      ...buyer.needGrams.keys,
    }.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
    const head = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 13,
      color: AppColors.muted,
    );
    const cell = TextStyle(fontFamily: appFontFamily, fontSize: 16);
    String price(int? m) {
      if (m == null || m <= 0) return '—';
      final t = formatMoney(m);
      return t.substring(0, t.length - ' د'.length);
    }

    return SectionCard(
      title: S.buyerGradesTitle,
      children: [
        if (grades.isEmpty)
          Text(
            isOwner ? S.buyerGradesEmptyOwner : S.buyerGradesEmpty,
            style: head.copyWith(fontSize: 15),
          )
        else ...[
          if (isOwner)
            const Row(
              children: [
                Expanded(flex: 3, child: Text(S.varietyField, style: head)),
                Expanded(
                  flex: 3,
                  child: Text(
                    S.agreedPrice,
                    style: head,
                    textAlign: TextAlign.center,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    S.lastPrice,
                    style: head,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          for (final g in grades)
            Container(
              key: ValueKey('buyerGrade:$g'),
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: gradeTint(g, order),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          g,
                          style: cell.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (isOwner) ...[
                        Expanded(
                          flex: 3,
                          child: Text(
                            price(agreed[g]),
                            key: ValueKey('agreed:$g'),
                            textAlign: TextAlign.center,
                            style: cell.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            price(last[g]),
                            key: ValueKey('last:$g'),
                            textAlign: TextAlign.center,
                            style: cell,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if ((buyer.needGrams[g] ?? 0) > 0) ...[
                    const SizedBox(height: 6),
                    _NeedLine(
                      grade: g,
                      need: buyer.needGrams[g]!,
                      sent: sent[g] ?? 0,
                    ),
                  ],
                ],
              ),
            ),
          if (isOwner)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(S.pricePerKgNote, style: head),
            ),
        ],
        if (isOwner)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const Key('editBuyerGrades'),
              icon: const Icon(Icons.tune),
              label: const Text(S.editBuyerGrades),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _GradesDialog(buyer: buyer, agreed: agreed),
              ),
            ),
          ),
      ],
    );
  }
}

class _GradesDialog extends ConsumerStatefulWidget {
  const _GradesDialog({required this.buyer, required this.agreed});

  final Buyer buyer;
  final Map<String, int> agreed;

  @override
  ConsumerState<_GradesDialog> createState() => _GradesDialogState();
}

class _GradesDialogState extends ConsumerState<_GradesDialog> {
  late final Set<String> _picked = {
    ...widget.buyer.varieties,
    ...widget.agreed.keys,
    ...widget.buyer.needGrams.keys,
  };
  final _price = <String, TextEditingController>{};
  final _need = <String, TextEditingController>{};
  bool _showErrors = false;

  TextEditingController _needCtl(String g) => _need.putIfAbsent(
    g,
    () => TextEditingController(
      text: (widget.buyer.needGrams[g] ?? 0) > 0
          ? kgText(widget.buyer.needGrams[g]!)
          : '',
    ),
  );

  bool _badNeed(String g) {
    final t = _needCtl(g).text.trim();
    if (t.isEmpty) return false;
    final v = parseNumber(t);
    return v == null || v <= 0;
  }

  TextEditingController _ctl(String g) => _price.putIfAbsent(
    g,
    () => TextEditingController(
      text: (widget.agreed[g] ?? 0) > 0 ? dinarsText(widget.agreed[g]!) : '',
    ),
  );

  @override
  void dispose() {
    for (final c in [..._price.values, ..._need.values]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _bad(String g) {
    final t = _ctl(g).text.trim();
    if (t.isEmpty) return false;
    final v = parseNumber(t);
    return v == null || v <= 0;
  }

  Future<void> _save(List<String> all) async {
    setState(() => _showErrors = true);
    if (_picked.any(_bad) || _picked.any(_badNeed)) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    final picked = [
      for (final g in all)
        if (_picked.contains(g)) g,
    ];
    final prices = <String, int>{
      for (final g in picked)
        if (_ctl(g).text.trim().isNotEmpty)
          g: dinarsToMillimes(parseNumber(_ctl(g).text)!),
    };
    if (!_sameList(picked, widget.buyer.varieties)) {
      await repo.setBuyerVarieties(widget.buyer.id, picked);
    }
    final needs = <String, int>{
      for (final g in picked)
        if (_needCtl(g).text.trim().isNotEmpty)
          g: kgToGrams(parseNumber(_needCtl(g).text)!),
    };
    if (!_sameMap(needs, widget.buyer.needGrams)) {
      await repo.setBuyerNeeds(widget.buyer.id, needs);
    }
    if (!_sameMap(prices, widget.agreed)) {
      await repo.setBuyerPrices(widget.buyer.id, prices);
    }
    if (mounted) Navigator.of(context).pop();
  }

  static bool _sameList(List<String> a, List<String> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  static bool _sameMap(Map<String, int> a, Map<String, int> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider).value;
    final all = {
      ...?settings?.activeVarieties,
      ...widget.buyer.varieties,
      ...widget.agreed.keys,
      ...widget.buyer.needGrams.keys,
    }.toList();
    return AlertDialog(
      title: Text('${S.buyerGradesTitle} · ${widget.buyer.name}'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final g in all) ...[
              CheckboxListTile(
                key: ValueKey('pickGrade:$g'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(g),
                value: _picked.contains(g),
                onChanged: (v) => setState(
                  () => v == true ? _picked.add(g) : _picked.remove(g),
                ),
              ),
              if (_picked.contains(g))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: NumberField(
                          key: ValueKey('gradePrice:$g'),
                          controller: _ctl(g),
                          label: S.agreedPriceField,
                          errorText: _showErrors && _bad(g)
                              ? S.numberBad
                              : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: NumberField(
                          key: ValueKey('gradeNeed:$g'),
                          controller: _needCtl(g),
                          label: S.needField,
                          errorText: _showErrors && _badNeed(g)
                              ? S.numberBad
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const Text(
              S.buyerGradesNote,
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(S.cancel),
        ),
        FilledButton(
          key: const Key('saveBuyerGrades'),
          onPressed: () => _save(all),
          child: const Text(S.save),
        ),
      ],
    );
  }
}

/// How this buyer's boxes look (colour + note, everyone sees it) and, for a
/// factory, where its boxes are: brought, given back, left full on trucks,
/// still with farmers / in the agency, and what the agency still owes.
class _BoxesCard extends StatelessWidget {
  const _BoxesCard({
    required this.buyer,
    required this.isOwner,
    required this.movements,
  });

  final Buyer buyer;
  final bool isOwner;
  final List<Movement> movements;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 15,
      color: AppColors.muted,
    );
    final colorName = boxColorName(buyer.boxColor);
    final hasSpec = colorName.isNotEmpty || buyer.boxNote.isNotEmpty;
    final b =
        buyer.type == BuyerType.factory ||
            boxBringerIds(movements).contains(buyer.id)
        ? boxBalancesByFactory(movements, personBuyerIds: const {})[buyer.id] ??
              FactoryBoxBalance()
        : null;
    return SectionCard(
      title: S.buyerBoxesTitle,
      children: [
        if (!hasSpec)
          const Text(S.boxSpecEmpty, style: muted)
        else
          Container(
            key: const Key('boxSpec'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.date.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (colorName.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: BoxColorDot(buyer.boxColor, size: 26),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (colorName.isNotEmpty)
                        Text(
                          colorName,
                          key: const Key('boxColorName'),
                          style: const TextStyle(
                            fontFamily: appFontFamily,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (buyer.boxNote.isNotEmpty)
                        Text(
                          buyer.boxNote,
                          key: const Key('boxNote'),
                          style: const TextStyle(
                            fontFamily: appFontFamily,
                            fontSize: 16,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (isOwner)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const Key('editBoxSpec'),
              icon: const Icon(Icons.palette_outlined),
              label: const Text(S.editBoxSpec),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _BoxSpecDialog(buyer: buyer),
              ),
            ),
          ),
        if (b != null) ...[
          const Divider(height: 20),
          _count('boxesIn', S.boxesBroughtIn, b.broughtIn),
          _count('boxesBack', S.boxesReturnedToFactory, b.returnedToFactory),
          _count('boxesShipped', S.boxesShippedFull, b.shippedFull),
          _count('boxesFarmers', S.withFarmers, b.withFarmers),
          _count('boxesEmpty', S.emptyInAgency, b.emptyInAgency),
          _count('boxesFull', S.fullInAgency, b.fullInAgency),
          if (b.lost != 0) _count('boxesLost', S.boxesLostTotal, b.lost),
          _count(
            'boxesOwed',
            S.boxesStillOwed,
            b.owedToFactory,
            color: b.owedToFactory > 0 ? AppColors.negative : null,
          ),
        ],
      ],
    );
  }

  Widget _count(String key, String label, int n, {Color? color}) =>
      KeyedSubtree(
        key: ValueKey(key),
        child: LabelValueRow(
          label: label,
          value: S.boxesCount(n),
          valueColor: color ?? AppColors.ink,
        ),
      );
}

class _BoxSpecDialog extends ConsumerStatefulWidget {
  const _BoxSpecDialog({required this.buyer});

  final Buyer buyer;

  @override
  ConsumerState<_BoxSpecDialog> createState() => _BoxSpecDialogState();
}

class _BoxSpecDialogState extends ConsumerState<_BoxSpecDialog> {
  late String _color = widget.buyer.boxColor;
  late final _note = TextEditingController(text: widget.buyer.boxNote);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    if (_color != widget.buyer.boxColor ||
        _note.text.trim() != widget.buyer.boxNote) {
      await repo.setBuyerBoxSpec(
        widget.buyer.id,
        color: _color,
        note: _note.text,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${S.buyerBoxesTitle} · ${widget.buyer.name}'),
    content: SizedBox(
      width: double.maxFinite,
      child: ListView(
        shrinkWrap: true,
        children: [
          const Text(S.boxColorLabel),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                key: const ValueKey('boxColor:'),
                label: const Text(S.noColor),
                selected: _color.isEmpty,
                onSelected: (_) => setState(() => _color = ''),
              ),
              for (final e in boxColors.entries)
                ChoiceChip(
                  key: ValueKey('boxColor:${e.key}'),
                  avatar: BoxColorDot(e.key),
                  label: Text(e.value.$1),
                  selected: _color == e.key,
                  onSelected: (_) => setState(() => _color = e.key),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('boxNoteField'),
            controller: _note,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(labelText: S.boxNoteLabel),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text(S.cancel),
      ),
      FilledButton(
        key: const Key('saveBoxSpec'),
        onPressed: _save,
        child: const Text(S.save),
      ),
    ],
  );
}

/// "حاجتو 5000 كغ · بعثتلو 3200 · باقي 1800" with a bar of what was sent.
class _NeedLine extends StatelessWidget {
  const _NeedLine({
    required this.grade,
    required this.need,
    required this.sent,
  });

  final String grade;
  final int need;
  final int sent;

  @override
  Widget build(BuildContext context) {
    final left = need - sent;
    const small = TextStyle(fontFamily: appFontFamily, fontSize: 14);
    return Column(
      key: ValueKey('need:$grade'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            style: small,
            children: [
              TextSpan(text: S.needWants(formatKg(need))),
              TextSpan(text: ' · ${S.needSent(formatKg(sent))} · '),
              TextSpan(
                text: left > 0 ? S.needLeft(formatKg(left)) : S.needDone,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: left > 0 ? AppColors.date : AppColors.primary,
                ),
              ),
            ],
          ),
          key: ValueKey('needText:$grade'),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (sent / need).clamp(0.0, 1.0),
            minHeight: 6,
            color: AppColors.date,
            backgroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}

/// Owner only: farmers whose dates went to this buyer, oldest first, with
/// kg, value and whether what they were paid covers it.
class _FarmersCard extends ConsumerWidget {
  const _FarmersCard({required this.buyerId, required this.movements});

  final String buyerId;
  final List<Movement> movements;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prices =
        ref.watch(deliveryPricesProvider).value ??
        const <String, DeliveryPrice>{};
    final payments = ref.watch(paymentsProvider).value ?? const <Payment>[];
    final farmers = {
      for (final f in ref.watch(farmersProvider).value ?? const <Farmer>[])
        f.id: f,
    };
    final lines = buyerFarmers(buyerId, movements, prices, payments);
    const muted = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 13,
      color: AppColors.muted,
    );
    return SectionCard(
      key: const Key('buyerFarmers'),
      title: S.buyerFarmersTitle,
      children: [
        if (lines.isEmpty)
          const Text(S.buyerFarmersEmpty, style: muted)
        else
          const Text(S.buyerFarmersNote, style: muted),
        for (final (i, l) in lines.indexed) ...[
          if (i > 0) const Divider(height: 12),
          InkWell(
            key: Key('buyerFarmer:${l.farmerId}'),
            onTap: () => context.push('/farmers/${l.farmerId}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Text('${i + 1}.', style: muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          switch (farmers[l.farmerId]) {
                            final f? => S.farmerHeader(f.number, f.name),
                            null => '—',
                          },
                          style: const TextStyle(
                            fontFamily: appFontFamily,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${formatDayMonth(l.firstDate)} · '
                          '${formatKg(l.netGrams)} · '
                          '${formatMoney(l.valueMillimes)}',
                          style: muted,
                        ),
                        if (l.unpriced > 0)
                          const Text(
                            S.farmerUnpriced,
                            style: TextStyle(
                              fontFamily: appFontFamily,
                              fontSize: 13,
                              color: AppColors.negative,
                            ),
                          ),
                      ],
                    ),
                  ),
                  _status(l),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _status(BuyerFarmerLine l) {
    if (l.isPaid) {
      return Chip(
        key: Key('paid:${l.farmerId}'),
        avatar: const Icon(Icons.check, size: 16, color: AppColors.positive),
        label: const Text(S.farmerPaid),
        backgroundColor: AppColors.positive.withValues(alpha: 0.12),
        side: BorderSide.none,
      );
    }
    return Column(
      key: Key('left:${l.farmerId}'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          S.leftToPay(formatMoney(l.leftMillimes)),
          style: const TextStyle(
            fontFamily: appFontFamily,
            fontWeight: FontWeight.w600,
            color: AppColors.negative,
          ),
        ),
        if (l.paidMillimes > 0)
          Text(
            S.paidPart(formatMoney(l.paidMillimes)),
            style: const TextStyle(
              fontFamily: appFontFamily,
              fontSize: 12,
              color: AppColors.muted,
            ),
          ),
      ],
    );
  }
}
