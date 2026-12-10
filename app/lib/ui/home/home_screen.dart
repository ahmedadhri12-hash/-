import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/accounts.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../boxes/boxes_screen.dart';
import '../widgets/box_color.dart';
import 'home_search.dart';
import '../export/export_actions.dart';
import '../widgets/stat_card.dart';

enum _Period { today, week, month, season }

String _periodLabel(_Period p) => switch (p) {
  _Period.today => S.periodToday,
  _Period.week => S.periodWeek,
  _Period.month => S.periodMonth,
  _Period.season => S.periodSeason,
};

String _signedMoney(int millimes) =>
    millimes > 0 ? '+${formatMoney(millimes)}' : formatMoney(millimes);

Color _signColor(int millimes) => millimes > 0
    ? AppColors.positive
    : millimes < 0
    ? AppColors.negative
    : AppColors.ink;

/// Home dashboard. Owner: boxes, dates, money, alerts and the four quick
/// buttons. Worker: boxes and dates only, with the three operational buttons;
/// no money is ever read or shown.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  _Period _period = _Period.season;

  DateRange _range(DateTime now, Season? season) => switch (_period) {
    _Period.today => DateRange.today(now: now),
    _Period.week => DateRange.thisWeek(now: now),
    _Period.month => DateRange.thisMonth(now: now),
    // Until the season doc is known, everything counts.
    _Period.season => DateRange.season(
      season ?? Season(id: '', name: '', startDate: DateTime(2000)),
      ref.watch(nextSeasonProvider),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(isOwnerProvider);
    final movements = ref.watch(movementsProvider).value ?? const <Movement>[];
    final names = buyerNames(ref.watch(buyersProvider).value ?? const []);
    final season = ref.watch(activeSeasonProvider).value;
    final range = _range(DateTime.now(), season);

    // Boxes and dates need movements only (no prices, no money). Box
    // balances wait for the buyers (person sales move no boxes).
    final personIds = ref.watch(personBuyerIdsProvider);
    final summary = summarize(
      movements: movements,
      prices: const {},
      shipmentPrices: const {},
      payments: const [],
      expenses: const [],
      range: range,
      personBuyerIds: personIds ?? const {},
    );
    final upTo = movements.where((m) => !m.date.isAfter(range.to)).toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              agencyNameOf(ref.watch(sessionProvider).settings),
              overflow: TextOverflow.ellipsis,
            ),
            if (season != null && season.name.isNotEmpty)
              Text(
                season.name,
                style: const TextStyle(
                  fontFamily: appFontFamily,
                  fontSize: 12,
                  color: Colors.white70,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: S.settingsTitle,
            onPressed: () => context.push('/settings'),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: S.signOut,
            onPressed: () => ref.read(authServiceProvider).signOut(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          const HomeSearch(),
          _PeriodChips(
            selected: _period,
            onSelected: (p) => setState(() => _period = p),
          ),
          _datesCard(summary, upTo, range, isOwner),
          if (personIds == null)
            const Padding(
              key: Key('boxesLoading'),
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            _boxesCard(summary, names, upTo),
          if (isOwner) OwnerSections(range: range, movements: movements),
          _buttons(context, isOwner),
        ],
      ),
    );
  }

  Widget _boxesCard(
    Summary summary,
    Map<String, String> names,
    List<Movement> upTo,
  ) {
    final owners = summary.boxes.keys.toList()
      ..sort((a, b) => (names[a] ?? '').compareTo(names[b] ?? ''));
    final agency = agencyBoxesOf(ref, upTo);
    Widget figure(
      Key key,
      String value,
      String label,
      Color tint, {
      Color color = AppColors.ink,
    }) => Expanded(
      child: Container(
        key: key,
        color: tint,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          children: [
            Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontFamily: appFontFamily,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                height: 1.2,
                color: color,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: appFontFamily,
                fontSize: 13,
                height: 1.3,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
    return _Section(
      title: S.boxesTitle,
      onTap: () => context.push('/boxes'),
      trailing: const Icon(Icons.chevron_right, color: AppColors.muted),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                figure(
                  const Key('boxesWithFarmers'),
                  '${summary.totalWithFarmers}',
                  S.withFarmers,
                  gradeTints[1],
                ),
                figure(
                  const Key('boxesEmpty'),
                  '${summary.totalEmptyInAgency}',
                  S.emptyInAgency,
                  gradeTints[2],
                ),
                figure(
                  const Key('boxesFull'),
                  '${summary.totalFullInAgency}',
                  S.fullInAgency,
                  gradeTints[0],
                ),
                figure(
                  const Key('boxesOwed'),
                  '${summary.totalOwedToFactories}',
                  S.owedToFactories,
                  gradeTints[3],
                  color: AppColors.negative,
                ),
              ],
            ),
          ),
        ),
        if (agency != null) ...[
          const SizedBox(height: 8),
          AgencyBoxRows(balance: agency),
        ],
        const SizedBox(height: 12),
        if (owners.isEmpty)
          const Text(S.noFactoryBoxes)
        else
          _ownersTable(owners, names, summary),
      ],
    );
  }

  /// One row per box owner: whose boxes are where. Always shown, so the
  /// owner sees at a glance which factory the remaining boxes belong to.
  Widget _ownersTable(
    List<String> owners,
    Map<String, String> names,
    Summary summary,
  ) {
    final colors = buyerBoxColors(ref.watch(buyersProvider).value ?? const []);
    const head = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 12,
      height: 1.2,
      color: AppColors.muted,
    );
    const cell = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    Widget num(int n, {Color color = AppColors.ink, Key? key}) => Expanded(
      flex: 2,
      child: Text(
        '$n',
        key: key,
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        style: cell.copyWith(color: n == 0 ? AppColors.muted : color),
      ),
    );
    Widget h(String t) => Expanded(
      flex: 2,
      child: Text(t, textAlign: TextAlign.center, style: head),
    );
    return Column(
      key: const Key('boxOwnersTable'),
      children: [
        Row(
          children: [
            const Expanded(flex: 4, child: Text(S.boxOwnerCol, style: head)),
            h(S.withFarmers),
            h(S.emptyInAgency),
            h(S.fullInAgency),
            h(S.owedCol),
          ],
        ),
        for (final (i, o) in owners.indexed)
          Container(
            key: ValueKey('boxOwner:$o'),
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: gradeTints[i % gradeTints.length],
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Row(
                    children: [
                      BoxColorDot(colors[o] ?? '', size: 14),
                      if (boxColorName(colors[o] ?? '').isNotEmpty)
                        const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          names[o] ?? '',
                          style: cell.copyWith(fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ),
                num(summary.boxes[o]!.withFarmers),
                num(summary.boxes[o]!.emptyInAgency),
                num(summary.boxes[o]!.fullInAgency),
                num(
                  summary.boxes[o]!.owedToFactory,
                  color: AppColors.negative,
                  key: ValueKey('owed:$o'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _datesCard(
    Summary summary,
    List<Movement> upTo,
    DateRange range,
    bool isOwner,
  ) {
    final flow = datesFlowByVariety(upTo, range);
    final prices = isOwner
        ? datesPricesByVariety(
            upTo,
            range,
            ref.watch(deliveryPricesProvider).value ?? const {},
            ref.watch(shipmentPricesProvider).value ?? const {},
          )
        : const <String, VarietyPrices>{};
    final order = ref.watch(sessionProvider).settings?.varieties ?? const [];
    int rank(String v) {
      final i = order.indexOf(v);
      return i < 0 ? order.length : i;
    }

    final grades = flow.keys.toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
    final unlined = unlinedShipmentGrams(upTo);
    const priceHead = TextStyle(fontSize: 12, color: AppColors.muted);
    const priceText = TextStyle(fontSize: 14, color: Colors.black87);
    const priceLabel = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: Colors.black87,
    );
    // Numbers are laid out left to right so a minus stays in front.
    Widget cell(
      String text, {
      TextStyle? style,
      int flex = 2,
      bool start = false,
      bool number = false,
    }) => Expanded(
      flex: flex,
      child: Text(
        text,
        style: style,
        textAlign: start ? TextAlign.start : TextAlign.center,
        textDirection: number ? TextDirection.ltr : null,
      ),
    );
    Widget priceRow(String label, String price, String qty, TextStyle style) =>
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(
            children: [
              cell(label, style: priceLabel, start: true),
              cell(price, style: style, flex: 3, number: price != ''),
              cell(qty, style: style, flex: 3),
            ],
          ),
        );
    String priceNumber(int millimes) {
      final m = formatMoney(millimes);
      return m.substring(0, m.length - ' د'.length);
    }

    List<Widget> priceGroup(String label, List<PriceLine> lines) => [
      for (final (i, l) in lines.indexed)
        priceRow(
          i == 0 ? label : '',
          priceNumber(l.priceMillimesPerKg),
          formatKg(l.grams),
          priceText,
        ),
    ];
    Widget priceTable(VarietyPrices p) => Container(
      key: const Key('priceTable'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.only(top: 4),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Colors.black12)),
      ),
      child: Column(
        children: [
          priceRow('', S.priceCol, S.qtyCol, priceHead),
          if (p.buy.isNotEmpty) ...priceGroup(S.boughtAt, p.buy),
          if (p.sell.isNotEmpty) ...priceGroup(S.soldAt, p.sell),
        ],
      ),
    );

    final maxLeft = grades.fold<int>(
      0,
      (m, g) => flow[g]!.leftGrams > m ? flow[g]!.leftGrams : m,
    );
    const small = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 13,
      color: AppColors.ink,
    );
    Widget flowFigure(String label, int grams) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label ', style: small),
        Text(
          formatKgNumber(grams),
          textDirection: TextDirection.ltr,
          style: small.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
    Widget gradeRow(String g) {
      final f = flow[g]!;
      final left = f.leftGrams;
      return Container(
        key: ValueKey('variety:$g'),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: gradeTint(g, order),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(
                    g,
                    style: const TextStyle(
                      fontFamily: appFontFamily,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text('${S.datesLeftCol} ', style: small),
                Text(
                  formatKgNumber(left),
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                    color: left < 0 ? AppColors.negative : AppColors.ink,
                  ),
                ),
                const Text(' كغ', style: small),
              ],
            ),
            const SizedBox(height: 6),
            // How much of the stock this grade is.
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                height: 8,
                color: Colors.white.withValues(alpha: 0.7),
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: maxLeft <= 0 || left <= 0 ? 0 : left / maxLeft,
                  child: Container(color: AppColors.date),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 18,
              children: [
                flowFigure(S.datesIn, f.inGrams),
                flowFigure(S.datesOut, f.outGrams),
              ],
            ),
            if ((prices[g]?.buy.isNotEmpty ?? false) ||
                (prices[g]?.sell.isNotEmpty ?? false))
              priceTable(prices[g]!),
          ],
        ),
      );
    }

    Widget total(Key key, String label, int grams) => Expanded(
      child: Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: small.copyWith(color: AppColors.muted)),
          Text(
            formatKg(grams),
            style: const TextStyle(
              fontFamily: appFontFamily,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            S.datesHeroTitle,
            style: TextStyle(
              fontFamily: appFontFamily,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              total(const Key('datesIn'), S.datesIn, summary.datesInGrams),
              total(const Key('datesOut'), S.datesOut, summary.datesOutGrams),
            ],
          ),
          if (grades.isNotEmpty)
            Column(
              key: const Key('varietyTable'),
              children: [for (final g in grades) gradeRow(g)],
            ),
          // Trucks without variety lines are not in the table; say by how
          // much its "out" and "left" are off instead of guessing.
          if (unlined != 0)
            KeyedSubtree(
              key: const Key('unlinedTrucks'),
              child: LabelValueRow(
                label: S.unlinedTrucks,
                value: formatKg(unlined),
                valueColor: AppColors.muted,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buttons(BuildContext context, bool isOwner) {
    final items = isOwner
        ? [
            (S.homeNewDelivery, () => context.push('/delivery/new'), true),
            (S.homeNewTruck, () => context.push('/truck/new'), true),
            (
              S.homeNewExpense,
              () => context.push('/money/expenses/new'),
              false,
            ),
            (S.homePayment, () => _pickPayment(context), false),
            (S.homeStaff, () => context.push('/staff'), false),
          ]
        : [
            (S.homeDeliveryShort, () => context.push('/delivery/new'), true),
            (S.homeNewTruck, () => context.push('/truck/new'), true),
            (S.homeBoxes, () => showBoxKindSheet(context), true),
            if (ref.watch(sessionProvider).isChief)
              (S.homeAttendance, () => context.push('/attendance'), true),
          ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, onTap, primary) in items)
            SizedBox(
              width: (MediaQuery.sizeOf(context).width - 32) / 2,
              child: primary
                  ? FilledButton(onPressed: onTap, child: Text(label))
                  : FilledButton.tonal(onPressed: onTap, child: Text(label)),
            ),
        ],
      ),
    );
  }

  /// A payment needs its party: ask which side, then pick it from the list
  /// (the party's file has the payment button).
  Future<void> _pickPayment(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              S.pickPaymentKind,
              style: TextStyle(
                fontFamily: appFontFamily,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ListTile(
            title: const Text(S.payFarmer),
            onTap: () {
              Navigator.of(ctx).pop();
              context.go('/farmers');
            },
          ),
          ListTile(
            title: const Text(S.factoryPaidMe),
            onTap: () {
              Navigator.of(ctx).pop();
              context.go('/buyers');
            },
          ),
        ],
      ),
    ),
  );
}

/// A home section: a title on the page background, no card around it, so
/// only the dates stand out as a surface.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.children,
    this.onTap,
    this.trailing,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

class _PeriodChips extends StatelessWidget {
  const _PeriodChips({required this.selected, required this.onSelected});

  final _Period selected;
  final ValueChanged<_Period> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Wrap(
      spacing: 8,
      children: [
        for (final p in _Period.values)
          ChoiceChip(
            label: Text(_periodLabel(p)),
            selected: p == selected,
            onSelected: (_) => onSelected(p),
          ),
      ],
    ),
  );
}

/// Owner only: money and alerts. Everything money-related is watched here so
/// the worker home never touches an owner-only provider.
class OwnerSections extends ConsumerWidget {
  const OwnerSections({
    super.key,
    required this.range,
    required this.movements,
  });

  final DateRange range;
  final List<Movement> movements;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pricesA = ref.watch(deliveryPricesProvider);
    final salesA = ref.watch(shipmentPricesProvider);
    final paymentsA = ref.watch(paymentsProvider);
    final expensesA = ref.watch(expensesProvider);
    final personIds = ref.watch(personBuyerIdsProvider);
    if (personIds == null ||
        !pricesA.hasValue ||
        !salesA.hasValue ||
        !paymentsA.hasValue ||
        !expensesA.hasValue) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final prices = pricesA.requireValue;
    final sales = salesA.requireValue;
    final summary = summarize(
      movements: movements,
      prices: prices,
      shipmentPrices: sales,
      payments: paymentsA.requireValue,
      expenses: expensesA.requireValue,
      range: range,
      personBuyerIds: personIds,
    );

    final overdueDays =
        ref.watch(sessionProvider.select((s) => s.settings?.overdueDays)) ?? 10;
    final overdue = overdueFarmers(movements, DateTime.now(), overdueDays);
    final active = movements.where((m) => !m.isCancelled);
    final pendingDeliveries = active
        .where(
          (m) => m.kind == MovementKind.delivery && !prices.containsKey(m.id),
        )
        .length;
    final waitingBuyer = active
        .where((m) => m.kind == MovementKind.delivery && m.waitingBuyer)
        .length;
    final pendingTrucks = active
        .where(
          (m) =>
              m.kind == MovementKind.shipment &&
              (sales[m.id]?.saleLines.isEmpty ?? true),
        )
        .length;

    final unpriced = summary.unpricedDeliveryIds.length;
    final noSale = summary.awaitingFactoryWeightIds.length;
    const note = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.accent,
    );

    return Column(
      children: [
        _Section(
          title: S.moneySection,
          children: [
            KeyedSubtree(
              key: const Key('moneyReceived'),
              child: LabelValueRow(
                label: S.received,
                value: formatMoney(summary.receivedMillimes),
                valueColor: AppColors.positive,
              ),
            ),
            KeyedSubtree(
              key: const Key('moneyOwedToMe'),
              child: LabelValueRow(
                label: S.factoriesOweMe,
                value: formatMoney(summary.owedToMeMillimes),
                valueColor: AppColors.positive,
              ),
            ),
            KeyedSubtree(
              key: const Key('moneyPaidOut'),
              child: LabelValueRow(
                label: S.paidOut,
                value: formatMoney(summary.paidOutMillimes),
              ),
            ),
            KeyedSubtree(
              key: const Key('moneyIOwe'),
              child: LabelValueRow(
                label: S.iOweFarmers,
                value: formatMoney(summary.iOweMillimes),
                valueColor: AppColors.negative,
              ),
            ),
            InkWell(
              key: const Key('moneyExpenses'),
              onTap: () => context.push('/money/expenses'),
              child: LabelValueRow(
                label: S.expensesTitle,
                value: formatMoney(summary.expensesMillimes),
              ),
            ),
            KeyedSubtree(
              key: const Key('moneyProfit'),
              child: LabelValueRow(
                label: S.approxProfit,
                value: _signedMoney(summary.profitMillimes),
                valueColor: _signColor(summary.profitMillimes),
              ),
            ),
            // The profit is only approximate until these are priced.
            if (unpriced > 0 || noSale > 0)
              InkWell(
                onTap: () => context.push('/pending'),
                child: Wrap(
                  spacing: 12,
                  children: [
                    if (unpriced > 0)
                      Text(S.unpricedDeliveries(unpriced), style: note),
                    if (noSale > 0)
                      Text(S.trucksWithoutSale(noSale), style: note),
                  ],
                ),
              ),
          ],
        ),
        if (overdue.isNotEmpty ||
            pendingDeliveries > 0 ||
            pendingTrucks > 0 ||
            waitingBuyer > 0)
          _Section(
            title: S.alertsTitle,
            children: [
              if (overdue.isNotEmpty)
                _AlertLine(S.overdueFarmers(overdue.length, overdueDays)),
              if (pendingDeliveries > 0)
                _AlertLine(
                  S.pendingDeliveriesAlert(pendingDeliveries),
                  onTap: () => context.push('/pending'),
                ),
              if (waitingBuyer > 0)
                _AlertLine(
                  S.waitingBuyerAlert(waitingBuyer),
                  onTap: () => context.push('/pending'),
                ),
              if (pendingTrucks > 0)
                _AlertLine(
                  S.pendingTrucksAlert(pendingTrucks),
                  onTap: () => context.push('/pending'),
                ),
            ],
          ),
      ],
    );
  }
}

class _AlertLine extends StatelessWidget {
  const _AlertLine(this.text, {this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: appFontFamily,
          fontSize: 16,
          color: AppColors.negative,
        ),
      ),
    ),
  );
}
