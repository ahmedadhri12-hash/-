import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../boxes/boxes_screen.dart' show buyerNames;
import '../format.dart';
import '../widgets/box_color.dart';
import '../widgets/number_field.dart';
import '../widgets/picker_field.dart';
import 'movement_actions.dart';
import 'net_card.dart';

/// New مخطر, or (with [editId]) a correction of an existing one. Only the owner
/// sees and writes the price (owner-only `movementPrices`).
class DeliveryFormScreen extends ConsumerStatefulWidget {
  const DeliveryFormScreen({super.key, this.editId, this.farmerId});

  final String? editId;
  final String? farmerId;

  @override
  ConsumerState<DeliveryFormScreen> createState() => _DeliveryFormScreenState();
}

class _DeliveryFormScreenState extends ConsumerState<DeliveryFormScreen> {
  final _boxes = TextEditingController();
  final _ownBoxes = TextEditingController();
  final _tare = TextEditingController();
  final _gross = TextEditingController();
  final _price = TextEditingController();
  String? _farmerId;
  String? _factoryId;

  /// Whose goods: null means the box owner [_factoryId].
  String? _saleBuyerId;
  String? _variety;
  bool _varietyTouched = false;
  bool _initialized = false;
  bool _priceTouched = false;

  /// The box owner was picked by hand: picking a farmer no longer changes it.
  bool _factoryTouched = false;
  bool _showErrors = false;
  bool _saving = false;

  bool get _editing => widget.editId != null;

  @override
  void dispose() {
    _boxes.dispose();
    _ownBoxes.dispose();
    _tare.dispose();
    _gross.dispose();
    _price.dispose();
    super.dispose();
  }

  void _rebuild([_]) => setState(() {});

  int? get _boxCount => parseCount(_boxes.text);

  /// Empty = none of the boxes are the agency's.
  int? get _ownBoxCount =>
      _ownBoxes.text.trim().isEmpty ? 0 : parseCount(_ownBoxes.text);
  bool get _ownBoxesOk =>
      _ownBoxCount != null &&
      (_boxCount == null || _ownBoxCount! <= _boxCount!);
  int? get _tareGrams {
    final g = parseKgToGrams(_tare.text);
    return g == null || g <= 0 ? null : g;
  }

  int? get _grossGrams {
    final g = parseKgToGrams(_gross.text);
    return g == null || g <= 0 ? null : g;
  }

  /// Null until boxes, tare and gross are all valid numbers.
  int? get _rawNet {
    final b = _boxCount, t = _tareGrams, g = _grossGrams;
    return b == null || t == null || g == null ? null : g - b * t;
  }

  /// Net must be positive: zero (or negative) is blocked with [S.negativeNet].
  bool get _negative => _rawNet != null && _rawNet! <= 0;

  /// Price the farmer got last time (owner only; the map is empty otherwise).
  int? _lastPriceFor(
    String farmerId,
    List<Movement> movements,
    Map<String, DeliveryPrice> prices,
  ) {
    final ds =
        movements
            .where(
              (m) =>
                  !m.isCancelled &&
                  m.kind == MovementKind.delivery &&
                  m.farmerId == farmerId &&
                  prices.containsKey(m.id),
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return ds.isEmpty ? null : prices[ds.first.id]!.buyPriceMillimesPerKg;
  }

  /// The farmer's agreed grades and prices (empty when none).
  Map<String, int> _agreedOf(String? farmerId) =>
      (ref.read(farmersProvider).value ?? const <Farmer>[])
          .where((f) => f.id == farmerId)
          .firstOrNull
          ?.agreedPrices ??
      const {};

  /// The price agreed with [farmerId] for [variety], else his last price.
  int? _suggestedPrice(
    String farmerId,
    String? variety,
    List<Movement> movements,
    Map<String, DeliveryPrice> prices,
  ) {
    final agreed = _agreedOf(farmerId)[variety] ?? 0;
    return agreed > 0 ? agreed : _lastPriceFor(farmerId, movements, prices);
  }

  /// A farmer with a single agreed grade brings that grade.
  void _autoVariety(String farmerId) {
    final g = _agreedOf(farmerId);
    if (g.length == 1 && !_varietyTouched) _variety = g.keys.single;
  }

  void _pickFarmer(
    String id,
    List<Movement> movements,
    Map<String, DeliveryPrice> prices,
  ) {
    setState(() {
      _farmerId = id;
      if (!_editing && !_factoryTouched) _autoFactory(id, movements);
      if (!_editing) _autoVariety(id);
      if (!_editing && !_priceTouched) {
        final p = _suggestedPrice(id, _variety, movements, prices);
        _price.text = p == null ? '' : dinarsText(p);
      }
    });
  }

  void _pickVariety(
    String v,
    List<Movement> movements,
    Map<String, DeliveryPrice> prices,
  ) {
    setState(() {
      _variety = v;
      _varietyTouched = true;
      final f = _farmerId;
      // A new delivery, or one still without a price (recorded by a worker).
      if (f != null && !_priceTouched && (!_editing || _price.text.isEmpty)) {
        final agreed = _agreedOf(f)[v] ?? 0;
        if (agreed > 0) {
          _price.text = dinarsText(agreed);
        } else if (!_editing) {
          final p = _lastPriceFor(f, movements, prices);
          _price.text = p == null ? '' : dinarsText(p);
        }
      }
    });
  }

  /// The box owner becomes the factory whose boxes the farmer holds most.
  void _autoFactory(String farmerId, List<Movement> movements) {
    final buyers = ref.read(buyersProvider).value ?? const <Buyer>[];
    final pick = likelyBoxOwner(farmerBoxesByOwner(farmerId, movements), [
      for (final b in boxOwnerBuyers(buyers, movements)) b.id,
    ]);
    if (pick != null) _factoryId = pick;
  }

  void _init({
    required List<Movement> movements,
    required List<Buyer> buyers,
    required Map<String, DeliveryPrice> prices,
    Movement? existing,
  }) {
    _initialized = true;
    if (existing != null) {
      _farmerId = existing.farmerId;
      _factoryId = existing.buyerId;
      _saleBuyerId = existing.saleBuyerId;
      _variety = existing.variety;
      _boxes.text = '${existing.boxCount}';
      if (existing.ownBoxCount > 0) _ownBoxes.text = '${existing.ownBoxCount}';
      if (existing.tareGrams != null) {
        _tare.text = kgText(existing.tareGrams!);
      }
      if (existing.grossGrams != null) {
        _gross.text = kgText(existing.grossGrams!);
      }
      final p = prices[existing.id];
      if (p != null) {
        _price.text = dinarsText(p.buyPriceMillimesPerKg);
      } else if (existing.farmerId != null) {
        // Not priced yet: offer the agreed price for this grade.
        final agreed = _agreedOf(existing.farmerId)[existing.variety] ?? 0;
        if (agreed > 0) _price.text = dinarsText(agreed);
      }
      return;
    }
    _factoryId = lastUsedFactoryId(movements, buyers);
    final withTare =
        movements
            .where(
              (m) =>
                  !m.isCancelled &&
                  m.kind == MovementKind.delivery &&
                  m.tareGrams != null,
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    if (withTare.isNotEmpty) _tare.text = kgText(withTare.first.tareGrams!);
    final f = widget.farmerId;
    if (f != null) {
      _farmerId = f;
      _autoFactory(f, movements);
      _autoVariety(f);
      final p = _suggestedPrice(f, _variety, movements, prices);
      if (p != null) _price.text = dinarsText(p);
    }
  }

  bool get _valid =>
      _farmerId != null &&
      _factoryId != null &&
      _variety != null &&
      _boxCount != null &&
      _ownBoxesOk &&
      _tareGrams != null &&
      _grossGrams != null &&
      !_negative &&
      (_price.text.trim().isEmpty || parseNumber(_price.text) != null);

  Future<void> _save(bool isOwner, Movement? existing) async {
    if (_saving) return;
    setState(() => _showErrors = true);
    if (!_valid) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      final tare = _tareGrams!, gross = _grossGrams!, boxes = _boxCount!;
      final m = Movement(
        id: existing?.id ?? '',
        kind: MovementKind.delivery,
        date: existing?.date ?? DateTime.now(),
        seasonId: existing?.seasonId ?? repo.seasonId,
        farmerId: _farmerId,
        buyerId: _factoryId,
        saleBuyerId: _saleBuyerId == _factoryId ? null : _saleBuyerId,
        boxCount: boxes,
        ownBoxCount: _ownBoxCount!,
        tareGrams: tare,
        grossGrams: gross,
        variety: _variety,
        truck: existing?.truck,
        varietyLines: existing?.varietyLines,
        note: existing?.note ?? '',
        createdBy: existing?.createdBy ?? repo.uid,
      );
      final priceDinars = isOwner ? parseNumber(_price.text) : null;
      final price = priceDinars == null ? null : dinarsToMillimes(priceDinars);
      if (existing == null) {
        // One batch: movement and (owner only) its price in movementPrices.
        await repo.addMovement(
          m,
          price: price == null
              ? null
              : DeliveryPrice(movementId: '', buyPriceMillimesPerKg: price),
        );
      } else {
        await repo.updateMovement(m);
        final old = ref.read(deliveryPricesProvider).value?[existing.id];
        if (price != null && price != old?.buyPriceMillimesPerKg) {
          await repo.setPrice(
            existing.id,
            DeliveryPrice(
              movementId: existing.id,
              buyPriceMillimesPerKg: price,
            ),
          );
        }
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
    context.canPop() ? context.pop() : context.go('/');
  }

  String? _numErr(String text, int? parsed) => !_showErrors || parsed != null
      ? null
      : text.trim().isEmpty
      ? S.fieldRequired
      : S.numberBad;

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(isOwnerProvider);
    final farmersA = ref.watch(farmersProvider);
    final buyersA = ref.watch(buyersProvider);
    final movementsA = ref.watch(movementsProvider);
    final pricesA = ref.watch(deliveryPricesProvider);
    final settingsA = ref.watch(settingsProvider);
    final uid = ref.watch(sessionProvider.select((s) => s.user?.uid)) ?? '';
    final title = Text(_editing ? S.editDelivery : S.newDelivery);
    final ready =
        farmersA.hasValue &&
        buyersA.hasValue &&
        movementsA.hasValue &&
        pricesA.hasValue &&
        settingsA.hasValue;
    final movements = movementsA.value ?? const <Movement>[];
    final existing = _editing
        ? movements.where((m) => m.id == widget.editId).firstOrNull
        : null;
    if (!ready || (_editing && existing == null)) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (existing != null &&
        (existing.kind != MovementKind.delivery ||
            !canModifyMovement(
              existing,
              isOwner: isOwner,
              uid: uid,
              now: DateTime.now(),
            ))) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const Center(child: Text(S.movementNotAllowed)),
      );
    }
    final prices = pricesA.requireValue;
    if (!_initialized) {
      _init(
        movements: movements,
        buyers: buyersA.requireValue,
        prices: prices,
        existing: existing,
      );
    }

    final farmers = [...farmersA.requireValue]
      ..sort((a, b) => a.number.compareTo(b.number));
    final factories = boxOwnerBuyers(buyersA.requireValue, movements);
    final farmer = farmers.where((f) => f.id == _farmerId).firstOrNull;
    final factory = factories.where((b) => b.id == _factoryId).firstOrNull;
    final varieties = {
      ...settingsA.requireValue.activeVarieties,
      ?_variety,
    }.toList();
    final net = _rawNet;

    // Whose boxes the farmer holds (this delivery itself left out when
    // editing), and a warning when the delivery does not match them.
    final names = buyerNames(buyersA.requireValue);
    final held = _farmerId == null
        ? const <String, int>{}
        : farmerBoxesByOwner(
            _farmerId!,
            movements.where((m) => m.id != widget.editId),
          );
    String? boxWarning;
    final fromFactory = (_boxCount ?? 0) - (_ownBoxCount ?? 0);
    if (farmer != null && factory != null && fromFactory > 0) {
      final has = held[factory.id] ?? 0;
      final name = boxOwnerLabel(factory);
      if (has == 0) {
        boxWarning = S.notHisBoxes(name);
      } else if (fromFactory > has) {
        boxWarning = S.moreThanHeld(has, name);
      }
    }

    String? pickErr(Object? v) =>
        _showErrors && v == null ? S.fieldRequired : null;

    return Scaffold(
      appBar: AppBar(title: title),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerField<Farmer>(
              key: const Key('farmerPicker'),
              label: S.farmerField,
              items: farmers,
              labelOf: (f) => S.farmerPick(f.number, f.name),
              value: farmer,
              searchable: true,
              errorText: pickErr(farmer),
              onChanged: (f) => _pickFarmer(f.id, movements, prices),
            ),
            if (farmer != null)
              _holdingsView(held, names, buyersA.requireValue),
            const SizedBox(height: 12),
            PickerField<Buyer>(
              key: const Key('factoryPicker'),
              label: S.boxOwner,
              items: factories,
              labelOf: boxOwnerLabel,
              value: factory,
              errorText: pickErr(factory),
              onChanged: (b) => setState(() {
                _factoryId = b.id;
                _factoryTouched = true;
              }),
            ),
            const SizedBox(height: 12),
            PickerField<Buyer>(
              key: const Key('saleBuyerPicker'),
              label: S.saleBuyerField,
              items: buyersA.requireValue,
              labelOf: (b) => b.name,
              value: buyersA.requireValue
                  .where((b) => b.id == (_saleBuyerId ?? _factoryId))
                  .firstOrNull,
              onChanged: (b) => setState(() => _saleBuyerId = b.id),
            ),
            const SizedBox(height: 12),
            NumberField(
              key: const Key('boxes'),
              controller: _boxes,
              label: S.boxCountField,
              decimal: false,
              onChanged: _rebuild,
              errorText: _numErr(_boxes.text, _boxCount),
            ),
            if ((ref.watch(sessionProvider).settings?.ownBoxes ?? 0) > 0 ||
                _ownBoxes.text.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              NumberField(
                key: const Key('ownBoxes'),
                controller: _ownBoxes,
                label: S.ownBoxCountField,
                decimal: false,
                onChanged: _rebuild,
                errorText: !_showErrors || _ownBoxesOk
                    ? null
                    : _ownBoxCount == null
                    ? S.numberBad
                    : S.ownBoxesTooMany,
              ),
            ],
            if (boxWarning != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  boxWarning,
                  key: const Key('boxOwnerWarning'),
                  style: const TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.negative,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            NumberField(
              key: const Key('tare'),
              controller: _tare,
              label: S.tareKg,
              onChanged: _rebuild,
              errorText: _numErr(_tare.text, _tareGrams),
            ),
            const SizedBox(height: 12),
            NumberField(
              key: const Key('gross'),
              controller: _gross,
              label: S.grossKg,
              onChanged: _rebuild,
              errorText: _numErr(_gross.text, _grossGrams),
            ),
            const SizedBox(height: 12),
            PickerField<String>(
              key: const Key('varietyPicker'),
              label: S.varietyField,
              items: varieties,
              labelOf: (v) => v,
              value: _variety,
              errorText: pickErr(_variety),
              onChanged: (v) => _pickVariety(v, movements, prices),
            ),
            if ((_agreedOf(_farmerId)[_variety] ?? 0) case final a when a > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${S.agreedPriceShort} ${formatMoney(a)}',
                  key: const Key('agreedHint'),
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            const SizedBox(height: 12),
            NetCard(
              gross: _grossGrams,
              boxes: _boxCount,
              tare: _tareGrams,
              net: net,
            ),
            if (_negative)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  S.negativeNet,
                  style: TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.negative,
                  ),
                ),
              ),
            if (isOwner) ...[
              const SizedBox(height: 12),
              NumberField(
                key: const Key('price'),
                controller: _price,
                label: S.buyPriceField,
                onChanged: (_) => setState(() => _priceTouched = true),
                errorText:
                    _showErrors &&
                        _price.text.trim().isNotEmpty &&
                        parseNumber(_price.text) == null
                    ? S.numberBad
                    : null,
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving || _negative
                  ? null
                  : () => _save(isOwner, existing),
              child: const Text(S.save),
            ),
          ],
        ),
      ),
    );
  }

  /// "عندو: 30 صندوق متاع معمل الواحة · أخضر، ..." under the farmer picker.
  Widget _holdingsView(
    Map<String, int> held,
    Map<String, String> names,
    List<Buyer> buyers,
  ) {
    String label(String owner) {
      final b = buyers.where((x) => x.id == owner).firstOrNull;
      return b == null ? (names[owner] ?? '') : boxOwnerLabel(b);
    }

    const style = TextStyle(fontFamily: appFontFamily, fontSize: 15);
    final owners = held.keys.toList()
      ..sort((a, b) => held[b]!.compareTo(held[a]!));
    return Container(
      key: const Key('farmerHoldings'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.date.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: owners.isEmpty
          ? const Text(S.farmerHoldsNone, style: style)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.farmerHolds,
                  style: style.copyWith(fontWeight: FontWeight.w700),
                ),
                for (final o in owners)
                  Row(
                    children: [
                      if (buyers.any((b) => b.id == o)) ...[
                        BoxColorDot(
                          buyers.firstWhere((b) => b.id == o).boxColor,
                          size: 14,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          S.heldOf(held[o]!, label(o)),
                          key: ValueKey('held:$o'),
                          style: style,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}
