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
import '../widgets/date_field.dart';
import '../widgets/number_field.dart';

/// A payment to a farmer (from a farmer file) or received from a buyer (from
/// a buyer file); the direction follows the party. With [editId] it corrects a
/// saved payment (new version). Owner only.
class PaymentFormScreen extends ConsumerStatefulWidget {
  const PaymentFormScreen({super.key, this.partyId, this.editId});

  final String? partyId;
  final String? editId;

  @override
  ConsumerState<PaymentFormScreen> createState() => _PaymentFormScreenState();
}

class _PaymentFormScreenState extends ConsumerState<PaymentFormScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  bool _initialized = false;
  bool _showErrors = false;
  bool _saving = false;

  /// To a farmer: the deliveries ticked, in the order they were ticked.
  final List<String> _picked = [];
  bool _amountTouched = false;

  bool get _editing => widget.editId != null;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _millimes {
    final m = parseDinarsToMillimes(_amount.text);
    return m == null || m <= 0 ? null : m;
  }

  String? get _amountError {
    if (!_showErrors || _millimes != null) return null;
    final t = _amount.text.trim();
    if (t.isEmpty) return S.fieldRequired;
    return parseDinarsToMillimes(t) == null
        ? S.numberBad
        : S.amountMustBePositive;
  }

  void _back(Payment p) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(
        p.direction == PaymentDirection.toFarmer
            ? '/farmers/${p.partyId}'
            : '/buyers/${p.partyId}',
      );
    }
  }

  Future<void> _save(PaymentDirection direction, String partyId) async {
    if (_saving) return;
    setState(() => _showErrors = true);
    final amount = _millimes;
    final repo = ref.read(repoProvider);
    if (amount == null || repo == null) return;
    setState(() => _saving = true);
    final payment = Payment(
      id: widget.editId ?? '',
      direction: direction,
      partyId: partyId,
      amountMillimes: amount,
      date: _date,
      note: _note.text.trim(),
      seasonId: '',
      movementIds: direction == PaymentDirection.toFarmer
          ? List.of(_picked)
          : const [],
    );
    try {
      if (_editing) {
        await repo.updatePayment(payment);
      } else {
        await repo.addPayment(payment);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
        );
        setState(() => _saving = false);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _back(payment);
  }

  /// The farmer's deliveries still not paid (and those of this payment), with
  /// what is left on each without counting this payment.
  List<Widget> _deliveriesPart(String farmerId, Payment? existing) {
    final movements = ref.watch(movementsProvider).value ?? const <Movement>[];
    final prices =
        ref.watch(deliveryPricesProvider).value ??
        const <String, DeliveryPrice>{};
    final payments = [
      for (final p in ref.watch(paymentsProvider).value ?? const <Payment>[])
        if (p.id != existing?.id) p,
    ];
    final buyers = {
      for (final b in ref.watch(buyersProvider).value ?? const <Buyer>[])
        b.id: b.name,
    };
    final paid = deliveryPaidMillimes(movements, prices, payments);
    final left = <String, int>{};
    final rows = [
      for (final m in movements)
        if (!m.isCancelled &&
            m.kind == MovementKind.delivery &&
            m.farmerId == farmerId)
          m,
    ]..sort((a, b) => a.date.compareTo(b.date));
    final shown = [
      for (final m in rows)
        if ((left[m.id] =
                    deliveryValueMillimes(m, prices) - (paid[m.id] ?? 0)) >
                0 ||
            _picked.contains(m.id))
          m,
    ];
    void toggle(String id, bool on) => setState(() {
      on ? _picked.add(id) : _picked.remove(id);
      if (!_amountTouched) {
        final sum = _picked.fold<int>(0, (a, id) => a + (left[id] ?? 0));
        _amount.text = sum > 0 ? dinarsText(sum) : '';
      }
    });
    const muted = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 13,
      color: AppColors.muted,
    );
    return [
      const SizedBox(height: 16),
      const Text(
        S.payWhichDeliveries,
        style: TextStyle(
          fontFamily: appFontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        shown.isEmpty ? S.noUnpaidDeliveries : S.payDeliveriesNote,
        style: muted,
      ),
      for (final m in shown)
        CheckboxListTile(
          key: Key('payDelivery:${m.id}'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _picked.contains(m.id),
          onChanged: (v) => toggle(m.id, v ?? false),
          title: Text(
            [
              formatDayMonth(m.date),
              for (final b in m.saleBuyerIds) ?buyers[b],
              ...m.varieties,
            ].join(' · '),
          ),
          subtitle: Text(
            '${formatKg(m.netGrams ?? 0)} · '
            '${S.leftToPay(formatMoney(left[m.id]! < 0 ? 0 : left[m.id]!))}',
            style: muted,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final farmersA = ref.watch(farmersProvider);
    final buyersA = ref.watch(buyersProvider);
    final paymentsA = ref.watch(paymentsProvider);
    final existing = _editing
        ? (paymentsA.value ?? const <Payment>[])
              .where((p) => p.id == widget.editId)
              .firstOrNull
        : null;
    final partyId = existing?.partyId ?? widget.partyId;
    final farmer = (farmersA.value ?? const <Farmer>[])
        .where((f) => f.id == partyId)
        .firstOrNull;
    final buyer = (buyersA.value ?? const <Buyer>[])
        .where((b) => b.id == partyId)
        .firstOrNull;
    final direction =
        existing?.direction ??
        (farmer != null
            ? PaymentDirection.toFarmer
            : buyer != null
            ? PaymentDirection.fromBuyer
            : null);
    final title = _editing
        ? S.editPayment
        : direction == PaymentDirection.fromBuyer
        ? S.factoryPaidMe
        : S.payFarmer;
    if (partyId == null ||
        direction == null ||
        (_editing && existing == null) ||
        existing?.isCancelled == true) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(
          child: !farmersA.hasValue || !buyersA.hasValue || !paymentsA.hasValue
              ? const CircularProgressIndicator()
              : const Text(S.movementNotAllowed),
        ),
      );
    }
    if (!_initialized) {
      _initialized = true;
      if (existing != null) {
        _amount.text = dinarsText(existing.amountMillimes);
        _note.text = existing.note;
        _date = existing.date;
        _picked.addAll(existing.movementIds);
        _amountTouched = true;
      }
    }
    final partyName = farmer != null
        ? S.farmerHeader(farmer.number, farmer.name)
        : buyer?.name ?? '';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              partyName,
              style: const TextStyle(
                fontFamily: appFontFamily,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            NumberField(
              key: const Key('amount'),
              controller: _amount,
              label: S.amountField,
              errorText: _amountError,
              onChanged: (_) => setState(() => _amountTouched = true),
            ),
            if (direction == PaymentDirection.toFarmer)
              ..._deliveriesPart(partyId, existing),
            const SizedBox(height: 12),
            DateField(
              key: const Key('date'),
              label: S.dateField,
              value: _date,
              onChanged: (d) => setState(() => _date = d),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('note'),
              controller: _note,
              style: inputTextStyle,
              decoration: const InputDecoration(labelText: S.noteField),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : () => _save(direction, partyId),
              child: const Text(S.save),
            ),
          ],
        ),
      ),
    );
  }
}
