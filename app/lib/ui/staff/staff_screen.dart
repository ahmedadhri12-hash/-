import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/accounts.dart';
import '../../domain/models.dart' show Expense;
import '../../domain/staff.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';
import '../widgets/number_field.dart';
import '../widgets/stat_card.dart';

enum _Period { week, month, lastMonth }

DateRange _rangeOf(_Period p, DateTime now) => switch (p) {
  _Period.week => DateRange.thisWeek(now: now),
  _Period.month => DateRange.thisMonth(now: now),
  _Period.lastMonth => DateRange.thisMonth(
    now: DateTime(now.year, now.month - 1, 1),
  ),
};

/// Owner: the permanent workers, their day rate and their pay for a period
/// (worked time × day rate, minus advances).
class StaffScreen extends ConsumerStatefulWidget {
  const StaffScreen({super.key});

  @override
  ConsumerState<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends ConsumerState<StaffScreen> {
  _Period _period = _Period.month;

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(isOwnerProvider)) {
      return Scaffold(
        appBar: AppBar(title: const Text(S.staffTitle)),
        body: const Center(child: Text(S.movementNotAllowed)),
      );
    }
    final staff =
        (ref.watch(staffProvider).value ?? const <Staff>[])
            .where((s) => !s.isCancelled)
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    final shifts = ref.watch(attendanceProvider).value ?? const [];
    final advances = ref.watch(advancesProvider).value ?? const [];
    final rates = ref.watch(staffRatesProvider).value ?? const {};
    final expenses = ref.watch(expensesProvider).value ?? const <Expense>[];
    final dayHours = ref.watch(sessionProvider).settings?.dayHours ?? 8;
    final now = DateTime.now();
    final range = _rangeOf(_period, now);
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.staffTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.how_to_reg),
            tooltip: S.attendanceTitle,
            onPressed: () => context.push('/attendance'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addStaff'),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => const _StaffDialog(),
        ),
        icon: const Icon(Icons.person_add),
        label: const Text(S.addStaff),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (p, label) in [
                  (_Period.week, S.periodWeek),
                  (_Period.month, S.periodMonth),
                  (_Period.lastMonth, S.lastMonth),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _period == p,
                    onSelected: (_) => setState(() => _period = p),
                  ),
              ],
            ),
          ),
          if (staff.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(S.noStaff, textAlign: TextAlign.center),
            ),
          for (final s in staff)
            _StaffCard(
              staff: s,
              rate: rates[s.id],
              pay: staffPay(
                s.id,
                attendance: shifts,
                advances: advances,
                range: range,
                dayRateMillimes: rates[s.id] ?? 0,
                dayMinutes: dayHours * 60,
              ),
              unpaid: staffUnpaid(
                s.id,
                attendance: shifts,
                advances: advances,
                expenses: expenses,
                dayRateMillimes: rates[s.id] ?? 0,
                dayMinutes: dayHours * 60,
                now: now,
              ),
            ),
        ],
      ),
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({
    required this.staff,
    required this.rate,
    required this.pay,
    required this.unpaid,
  });

  final Staff staff;
  final int? rate;
  final StaffPay pay;
  final StaffUnpaid unpaid;

  @override
  Widget build(BuildContext context) => Card(
    key: ValueKey('staffCard:${staff.id}'),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  staff.name,
                  style: const TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit),
                tooltip: S.editStaff,
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _StaffDialog(staff: staff, rate: rate),
                ),
              ),
            ],
          ),
          Text(
            rate == null || rate == 0
                ? S.noDayRate
                : S.dayRateText(formatMoney(rate!)),
            style: TextStyle(
              color: rate == null || rate == 0
                  ? AppColors.negative
                  : AppColors.muted,
            ),
          ),
          const SizedBox(height: 6),
          LabelValueRow(label: S.daysWorked, value: '${pay.days}'),
          LabelValueRow(
            label: S.hoursWorked,
            value: formatDuration(pay.minutes),
          ),
          LabelValueRow(
            label: S.grossPay,
            value: formatMoney(pay.grossMillimes),
          ),
          LabelValueRow(
            label: S.advancesTaken,
            value: formatMoney(pay.advancesMillimes),
          ),
          KeyedSubtree(
            key: ValueKey('net:${staff.id}'),
            child: LabelValueRow(
              label: S.netPay,
              value: formatMoney(pay.netMillimes),
              valueColor: AppColors.primary,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: ValueKey('advance:${staff.id}'),
              icon: const Icon(Icons.payments_outlined),
              label: const Text(S.addAdvance),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _AdvanceDialog(staff: staff),
              ),
            ),
          ),
          const Divider(),
          _UnpaidSection(staff: staff, unpaid: unpaid),
        ],
      ),
    ),
  );
}

/// New worker, or (with [staff]) his name, phone and day rate.
class _StaffDialog extends ConsumerStatefulWidget {
  const _StaffDialog({this.staff, this.rate});

  final Staff? staff;
  final int? rate;

  @override
  ConsumerState<_StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends ConsumerState<_StaffDialog> {
  late final _name = TextEditingController(text: widget.staff?.name ?? '');
  late final _phone = TextEditingController(text: widget.staff?.phone ?? '');
  late final _rate = TextEditingController(
    text: widget.rate == null || widget.rate == 0
        ? ''
        : dinarsText(widget.rate!),
  );
  bool _showErrors = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _rate.dispose();
    super.dispose();
  }

  double? get _rateValue =>
      _rate.text.trim().isEmpty ? null : parseNumber(_rate.text);

  Future<void> _save() async {
    setState(() => _showErrors = true);
    if (_name.text.trim().isEmpty) return;
    if (_rate.text.trim().isNotEmpty && _rateValue == null) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    final old = widget.staff;
    final id = old == null
        ? await repo.addStaff(name: _name.text, phone: _phone.text)
        : old.id;
    if (old != null &&
        (old.name != _name.text.trim() || old.phone != _phone.text.trim())) {
      await repo.updateStaff(
        Staff(id: old.id, name: _name.text, phone: _phone.text),
      );
    }
    final r = _rateValue;
    if (r != null && dinarsToMillimes(r) != widget.rate) {
      await repo.setStaffRate(id, dinarsToMillimes(r));
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.staff == null ? S.addStaff : S.editStaff),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('staffName'),
            controller: _name,
            decoration: InputDecoration(
              labelText: S.name,
              errorText: _showErrors && _name.text.trim().isEmpty
                  ? S.fieldRequired
                  : null,
            ),
          ),
          TextField(
            key: const Key('staffPhone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: S.phone),
          ),
          NumberField(
            key: const Key('staffRate'),
            controller: _rate,
            label: S.dayRate,
            errorText:
                _showErrors &&
                    _rate.text.trim().isNotEmpty &&
                    _rateValue == null
                ? S.numberBad
                : null,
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
        key: const Key('saveStaff'),
        onPressed: _save,
        child: const Text(S.save),
      ),
    ],
  );
}

class _AdvanceDialog extends ConsumerStatefulWidget {
  const _AdvanceDialog({required this.staff});

  final Staff staff;

  @override
  ConsumerState<_AdvanceDialog> createState() => _AdvanceDialogState();
}

class _AdvanceDialogState extends ConsumerState<_AdvanceDialog> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  bool _showErrors = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = parseNumber(_amount.text);
    return AlertDialog(
      title: Text('${S.addAdvance} · ${widget.staff.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          NumberField(
            key: const Key('advanceAmount'),
            controller: _amount,
            label: S.amountDinars,
            onChanged: (_) => setState(() {}),
            errorText: _showErrors && (v == null || v <= 0)
                ? S.numberBad
                : null,
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: S.noteField),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(S.cancel),
        ),
        FilledButton(
          key: const Key('saveAdvance'),
          onPressed: () {
            final v = parseNumber(_amount.text);
            setState(() => _showErrors = true);
            if (v == null || v <= 0) return;
            ref
                .read(repoProvider)
                ?.addAdvance(
                  staffName: widget.staff.name,
                  Advance(
                    id: '',
                    staffId: widget.staff.id,
                    amountMillimes: dinarsToMillimes(v),
                    date: DateTime.now(),
                    note: _note.text.trim(),
                  ),
                );
            Navigator.of(context).pop();
          },
          child: const Text(S.save),
        ),
      ],
    );
  }
}

/// What the worker is owed since his last pay, and the «خلّصت» button that
/// records it as an expense.
class _UnpaidSection extends ConsumerWidget {
  const _UnpaidSection({required this.staff, required this.unpaid});

  final Staff staff;
  final StaffUnpaid unpaid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final since = unpaid.since;
    final net = unpaid.pay.netMillimes;
    final String? blocked = unpaid.openShift
        ? S.payOpenShift
        : net > 0
        ? null
        : unpaid.pay.advancesMillimes > 0
        ? S.payAdvancesCover
        : S.payNothing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          since == null ? S.unpaidTitle : S.unpaidSince(formatDayMonth(since)),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        LabelValueRow(label: S.daysWorked, value: '${unpaid.pay.days}'),
        LabelValueRow(
          label: S.advancesTaken,
          value: formatMoney(unpaid.pay.advancesMillimes),
        ),
        KeyedSubtree(
          key: ValueKey('unpaid:${staff.id}'),
          child: LabelValueRow(
            label: S.netPay,
            value: formatMoney(net),
            valueColor: net < 0 ? AppColors.negative : AppColors.primary,
          ),
        ),
        if (blocked != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              blocked,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton.icon(
            key: ValueKey('pay:${staff.id}'),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text(S.payStaff),
            onPressed: blocked != null ? null : () => _pay(context, ref),
          ),
        ),
      ],
    );
  }

  Future<void> _pay(BuildContext context, WidgetRef ref) async {
    final net = unpaid.pay.netMillimes;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.payConfirm(staff.name, formatMoney(net))),
        content: const Text(S.payConfirmNote),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(S.cancel),
          ),
          FilledButton(
            key: const Key('confirmPay'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(S.payStaff),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    final settings = ref.read(sessionProvider).settings;
    if (settings != null &&
        !settings.expenseCategories.contains(staffPayCategory)) {
      unawaited(repo.addExpenseCategory(staffPayCategory));
    }
    final now = DateTime.now();
    final since = unpaid.since;
    final period = since == null
        ? formatDayMonth(now)
        : '${formatDayMonth(since)} – ${formatDayMonth(now)}';
    await repo.payStaff(
      staffId: staff.id,
      amountMillimes: net,
      paidUntil: now,
      note: S.payNote(staff.name, period),
    );
  }
}
