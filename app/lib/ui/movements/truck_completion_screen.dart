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
import '../photos/photo_strip.dart';
import '../widgets/call_button.dart';
import '../widgets/number_field.dart';
import '../widgets/picker_field.dart';
import '../widgets/stat_card.dart';

String _dinarsText(int millimes) =>
    millimes % 1000 == 0 ? '${millimes ~/ 1000}' : (millimes / 1000).toString();

class _SaleRow {
  _SaleRow({this.variety = allVarieties, String kg = '', String price = ''})
    : kg = TextEditingController(text: kg),
      price = TextEditingController(text: price);

  String variety;
  final TextEditingController kg;
  final TextEditingController price;

  int? get grams {
    final g = parseKgToGrams(kg.text);
    return g == null || g <= 0 ? null : g;
  }

  int? get priceMillimes {
    final d = parseNumber(price.text);
    return d == null || d <= 0 ? null : dinarsToMillimes(d);
  }
}

/// Step 2 of a truck (owner only): the factory's weight and the sale price,
/// as one line per variety (a single line `الكل` = one price for everything).
/// Written to the owner-only price doc, never to the movement.
class TruckCompletionScreen extends ConsumerStatefulWidget {
  const TruckCompletionScreen({super.key, required this.truckId});

  final String truckId;

  @override
  ConsumerState<TruckCompletionScreen> createState() =>
      _TruckCompletionScreenState();
}

class _TruckCompletionScreenState extends ConsumerState<TruckCompletionScreen> {
  final _rows = <_SaleRow>[];
  bool _initialized = false;
  bool _showErrors = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final r in _rows) {
      r.kg.dispose();
      r.price.dispose();
    }
    super.dispose();
  }

  void _rebuild([_]) => setState(() {});

  int get _totalGrams => _rows.fold(0, (s, r) => s + (r.grams ?? 0));

  bool get _valid =>
      _rows.isNotEmpty &&
      _rows.every((r) => r.grams != null && r.priceMillimes != null);

  void _init(ShipmentPrice? existing) {
    _initialized = true;
    final lines = existing?.saleLines ?? const <SaleLine>[];
    if (lines.isEmpty) {
      _rows.add(_SaleRow());
      return;
    }
    for (final l in lines) {
      _rows.add(
        _SaleRow(
          variety: l.variety,
          kg: kgText(l.factoryGrams),
          price: _dinarsText(l.priceMillimesPerKg),
        ),
      );
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _showErrors = true);
    if (!_valid) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      await repo.setPrice(
        widget.truckId,
        ShipmentPrice(
          movementId: widget.truckId,
          factoryWeightGrams: _totalGrams,
          saleLines: [
            for (final r in _rows)
              SaleLine(
                variety: r.variety,
                factoryGrams: r.grams!,
                priceMillimesPerKg: r.priceMillimes!,
              ),
          ],
        ),
      );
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
    context.canPop() ? context.pop() : context.go('/pending');
  }

  String? _err(String text, Object? parsed) => !_showErrors || parsed != null
      ? null
      : text.trim().isEmpty
      ? S.fieldRequired
      : S.numberBad;

  @override
  Widget build(BuildContext context) {
    final movementsA = ref.watch(movementsProvider);
    final buyersA = ref.watch(buyersProvider);
    final pricesA = ref.watch(shipmentPricesProvider);
    final settingsA = ref.watch(settingsProvider);
    final expensesA = ref.watch(expensesProvider);
    final truck = (movementsA.value ?? const <Movement>[])
        .where((m) => m.id == widget.truckId && m.kind == MovementKind.shipment)
        .firstOrNull;
    final title = const Text(S.completeTruck);
    if (!movementsA.hasValue ||
        !buyersA.hasValue ||
        !pricesA.hasValue ||
        !settingsA.hasValue ||
        !expensesA.hasValue ||
        truck == null) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (truck.isCancelled) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const Center(child: Text(S.movementNotAllowed)),
      );
    }
    if (!_initialized) _init(pricesA.requireValue[truck.id]);

    final buyer = buyersA.requireValue
        .where((b) => b.id == truck.buyerId)
        .firstOrNull;
    final agencyNet = truck.netGrams;
    final diff = agencyNet == null ? null : _totalGrams - agencyNet;
    final varieties = {
      allVarieties,
      ...settingsA.requireValue.activeVarieties,
      for (final r in _rows) r.variety,
    }.toList();

    return Scaffold(
      appBar: AppBar(
        title: title,
        actions: [CallButton(phone: truck.truck?.driverPhone ?? '')],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    LabelValueRow(
                      label: buyer?.name ?? '',
                      value: truck.truck?.plate ?? '',
                    ),
                    LabelValueRow(
                      label: S.boxCountField,
                      value: '${truck.boxCount}',
                    ),
                    LabelValueRow(
                      label: S.agencyNet,
                      value: agencyNet == null ? '—' : formatKg(agencyNet),
                    ),
                    // Saved sale minus the expenses linked to this truck; only
                    // once a sale is saved (same rule as the buyer file).
                    if (pricesA.requireValue[truck.id]?.saleLines.isNotEmpty ??
                        false)
                      LabelValueRow(
                        label: S.afterLabour,
                        value: formatMoney(
                          truckNetAfterLabourMillimes(
                            truck.id,
                            pricesA.requireValue,
                            expensesA.requireValue,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            for (var i = 0; i < _rows.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: PickerField<String>(
                        key: Key('lineVariety$i'),
                        label: S.varietyField,
                        items: varieties,
                        labelOf: (v) => v,
                        value: _rows[i].variety,
                        onChanged: (v) => setState(() => _rows[i].variety = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: NumberField(
                        key: Key('lineKg$i'),
                        controller: _rows[i].kg,
                        label: S.factoryKgField,
                        onChanged: _rebuild,
                        errorText: _err(_rows[i].kg.text, _rows[i].grams),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: NumberField(
                        key: Key('linePrice$i'),
                        controller: _rows[i].price,
                        label: S.buyPriceField,
                        onChanged: _rebuild,
                        errorText: _err(
                          _rows[i].price.text,
                          _rows[i].priceMillimes,
                        ),
                      ),
                    ),
                    if (_rows.length > 1)
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          final r = _rows.removeAt(i);
                          r.kg.dispose();
                          r.price.dispose();
                        }),
                      ),
                  ],
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text(S.addVarietyLine),
                onPressed: () => setState(() => _rows.add(_SaleRow())),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    StatCard(
                      value: formatKg(_totalGrams),
                      label: S.factoryTotal,
                      color: AppColors.primary,
                    ),
                    if (diff != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: LabelValueRow(
                          label: S.weightDifference,
                          // Left-to-right mark keeps the minus sign in front.
                          value: '‎${formatKg(diff)}',
                          valueColor: diff < 0
                              ? AppColors.negative
                              : AppColors.positive,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            PhotoStrip(
              partyType: PhotoPartyType.truck,
              partyId: widget.truckId,
              movementId: widget.truckId,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text(S.save),
            ),
          ],
        ),
      ),
    );
  }
}
