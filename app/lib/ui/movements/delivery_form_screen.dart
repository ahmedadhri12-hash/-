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
import '../widgets/stat_card.dart';
import 'movement_actions.dart';
import 'net_card.dart';

/// One weighing line of the form: boxes on the scale, tare per box, gross
/// and grade.
class _Line {
  _Line({String tare = '', this.variety})
    : tare = TextEditingController(text: tare);
  final boxes = TextEditingController();
  final TextEditingController tare;
  final gross = TextEditingController();
  String? variety;

  int? get boxCount => parseCount(boxes.text);
  int? get tareGrams {
    final g = parseKgToGrams(tare.text);
    return g == null || g <= 0 ? null : g;
  }

  int? get grossGrams {
    final g = parseKgToGrams(gross.text);
    return g == null || g <= 0 ? null : g;
  }

  /// Null until boxes, tare and gross are all valid numbers.
  int? get rawNet {
    final b = boxCount, t = tareGrams, g = grossGrams;
    return b == null || t == null || g == null ? null : g - b * t;
  }

  bool get negative => rawNet != null && rawNet! <= 0;

  void dispose() {
    boxes.dispose();
    tare.dispose();
    gross.dispose();
  }
}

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
  /// The weighings; one for a delivery weighed at once.
  final _lines = <_Line>[_Line()];
  final _ownBoxes = TextEditingController();

  /// Price of the first weighing's grade (the delivery's price).
  final _price = TextEditingController();

  /// Prices of the other grades when weighings differ in grade.
  final _extraPrices = <String, TextEditingController>{};
  String? _farmerId;
  String? _factoryId;

  /// Whose goods: null means the box owner [_factoryId].
  String? _saleBuyerId;
  String? get _variety => _lines.first.variety;
  set _variety(String? v) => _lines.first.variety = v;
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
    for (final l in _lines) {
      l.dispose();
    }
    _ownBoxes.dispose();
    _price.dispose();
    for (final c in _extraPrices.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _rebuild([_]) => setState(() {});

  /// Total boxes over the weighings; null while one is not a number.
  int? get _boxCount {
    var t = 0;
    for (final l in _lines) {
      final b = l.boxCount;
      if (b == null) return null;
      t += b;
    }
    return t;
  }

  /// Empty = none of the boxes are the agency's.
  int? get _ownBoxCount =>
      _ownBoxes.text.trim().isEmpty ? 0 : parseCount(_ownBoxes.text);
  bool get _ownBoxesOk =>
      _ownBoxCount != null &&
      (_boxCount == null || _ownBoxCount! <= _boxCount!);

  /// Sum of the weighings' nets; null until every weighing is complete.
  int? get _rawNet {
    var t = 0;
    for (final l in _lines) {
      final n = l.rawNet;
      if (n == null) return null;
      t += n;
    }
    return t;
  }

  /// Every weighing's net must be positive: zero (or negative) is blocked
  /// with [S.negativeNet].
  bool get _negative => _lines.any((l) => l.negative);

  /// Grades of the later weighings that differ from the first one's.
  List<String> get _extraVarieties => {
    for (final l in _lines.skip(1))
      if (l.variety != null && l.variety != _variety) l.variety!,
  }.toList();

  /// Makes a price field for each extra grade (prefilled with the agreed
  /// price) and drops those no longer used.
  void _syncExtraPrices() {
    final want = _extraVarieties.toSet();
    for (final v in _extraPrices.keys.toList()) {
      if (!want.contains(v)) _extraPrices.remove(v)!.dispose();
    }
    for (final v in want) {
      if (_extraPrices.containsKey(v)) continue;
      final agreed = _farmerId == null ? 0 : (_agreedOf(_farmerId)[v] ?? 0);
      _extraPrices[v] = TextEditingController(
        text: agreed > 0 ? dinarsText(agreed) : '',
      );
    }
  }

  /// The price fields: all empty, or all filled with numbers.
  bool get _anyPrice =>
      _price.text.trim().isNotEmpty ||
      _extraPrices.values.any((c) => c.text.trim().isNotEmpty);
  String? _priceErr(TextEditingController c) {
    if (!_showErrors) return null;
    if (c.text.trim().isEmpty) return _anyPrice ? S.fieldRequired : null;
    return parseNumber(c.text) == null ? S.numberBad : null;
  }

  bool get _pricesOk =>
      _priceErrNow(_price) && _extraPrices.values.every(_priceErrNow);
  bool _priceErrNow(TextEditingController c) =>
      c.text.trim().isEmpty ? !_anyPrice : parseNumber(c.text) != null;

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
        for (final c in _extraPrices.values) {
          c.dispose();
        }
        _extraPrices.clear();
        _syncExtraPrices();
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
      _syncExtraPrices();
    });
  }

  /// A later weighing's grade.
  void _pickLineVariety(int i, String v) {
    setState(() {
      _lines[i].variety = v;
      _syncExtraPrices();
    });
  }

  /// A new weighing starts with the last one's tare and grade.
  void _addLine() {
    final last = _lines.last;
    setState(
      () => _lines.add(_Line(tare: last.tare.text, variety: last.variety)),
    );
  }

  void _removeLine(int i) {
    setState(() {
      _lines.removeAt(i).dispose();
      _syncExtraPrices();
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
      final ws = existing.weighings ?? const <Weighing>[];
      if (ws.length > 1) {
        _lines.removeAt(0).dispose();
        for (final w in ws) {
          _lines.add(
            _Line(tare: kgText(w.tareGrams), variety: w.variety)
              ..boxes.text = '${w.boxCount}'
              ..gross.text = kgText(w.grossGrams),
          );
        }
      } else {
        final line = _lines.first..variety = existing.variety;
        line.boxes.text = '${existing.boxCount}';
        if (existing.tareGrams != null) {
          line.tare.text = kgText(existing.tareGrams!);
        }
        if (existing.grossGrams != null) {
          line.gross.text = kgText(existing.grossGrams!);
        }
      }
      if (existing.ownBoxCount > 0) _ownBoxes.text = '${existing.ownBoxCount}';
      _syncExtraPrices();
      final p = prices[existing.id];
      if (p != null) {
        _price.text = dinarsText(p.buyPriceMillimesPerKg);
        p.varietyPrices.forEach((v, price) {
          _extraPrices[v]?.text = dinarsText(price);
        });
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
                  (m.tareGrams != null || (m.weighings ?? []).isNotEmpty),
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    if (withTare.isNotEmpty) {
      final m = withTare.first;
      _lines.first.tare.text = kgText(
        m.tareGrams ?? m.weighings!.last.tareGrams,
      );
    }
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
      _lines.every(
        (l) =>
            l.variety != null &&
            l.boxCount != null &&
            l.tareGrams != null &&
            l.grossGrams != null,
      ) &&
      _ownBoxesOk &&
      !_negative &&
      _pricesOk;

  Future<void> _save(bool isOwner, Movement? existing) async {
    if (_saving) return;
    setState(() => _showErrors = true);
    if (!_valid) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      final multi = _lines.length > 1;
      final first = _lines.first;
      final m = Movement(
        id: existing?.id ?? '',
        kind: MovementKind.delivery,
        date: existing?.date ?? DateTime.now(),
        seasonId: existing?.seasonId ?? repo.seasonId,
        farmerId: _farmerId,
        buyerId: _factoryId,
        saleBuyerId: _saleBuyerId == _factoryId ? null : _saleBuyerId,
        boxCount: _boxCount!,
        ownBoxCount: _ownBoxCount!,
        tareGrams: multi ? null : first.tareGrams,
        grossGrams: _lines.fold<int>(0, (t, l) => t + l.grossGrams!),
        variety: _variety,
        truck: existing?.truck,
        varietyLines: existing?.varietyLines,
        weighings: multi
            ? [
                for (final l in _lines)
                  Weighing(
                    boxCount: l.boxCount!,
                    tareGrams: l.tareGrams!,
                    grossGrams: l.grossGrams!,
                    variety: l.variety!,
                  ),
              ]
            : null,
        note: existing?.note ?? '',
        createdBy: existing?.createdBy ?? repo.uid,
      );
      final priceDinars = isOwner ? parseNumber(_price.text) : null;
      final main = priceDinars == null ? null : dinarsToMillimes(priceDinars);
      DeliveryPrice? priceFor(String id) => main == null
          ? null
          : DeliveryPrice(
              movementId: id,
              buyPriceMillimesPerKg: main,
              varietyPrices: _extraPrices.isEmpty
                  ? const {}
                  : {
                      _variety!: main,
                      for (final e in _extraPrices.entries)
                        e.key: dinarsToMillimes(parseNumber(e.value.text)!),
                    },
            );
      if (existing == null) {
        // One batch: movement and (owner only) its price in movementPrices.
        await repo.addMovement(m, price: priceFor(''));
      } else {
        await repo.updateMovement(m);
        final old = ref.read(deliveryPricesProvider).value?[existing.id];
        final price = priceFor(existing.id);
        if (price != null && price != old) {
          await repo.setPrice(existing.id, price);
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
            for (var i = 0; i < _lines.length; i++) _lineView(i, varieties),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('addWeighing'),
                onPressed: _addLine,
                icon: const Icon(Icons.add),
                label: const Text(S.addWeighing),
              ),
            ),
            if (_lines.length == 1)
              const Text(
                S.weighingsNote,
                style: TextStyle(color: AppColors.muted),
              ),
            const SizedBox(height: 12),
            if (_lines.length == 1)
              NetCard(
                gross: _lines.first.grossGrams,
                boxes: _lines.first.boxCount,
                tare: _lines.first.tareGrams,
                net: net,
              )
            else
              _totalsView(net),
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
            if (isOwner) ...[
              const SizedBox(height: 12),
              NumberField(
                key: const Key('price'),
                controller: _price,
                label: _extraPrices.isEmpty || _variety == null
                    ? S.buyPriceField
                    : S.varietyPriceField(_variety!),
                onChanged: (_) => setState(() => _priceTouched = true),
                errorText: _priceErr(_price),
              ),
              for (final e in _extraPrices.entries) ...[
                const SizedBox(height: 12),
                NumberField(
                  key: Key('price:${e.key}'),
                  controller: e.value,
                  label: S.varietyPriceField(e.key),
                  onChanged: _rebuild,
                  errorText: _priceErr(e.value),
                ),
              ],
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

  /// One weighing: boxes, tare, gross, grade, and its net when there are
  /// several. The first keeps the single-weighing keys.
  Widget _lineView(int i, List<String> varieties) {
    final l = _lines[i];
    final multi = _lines.length > 1;
    Key k(String name) => i == 0 ? Key(name) : Key('$name:$i');
    final agreed = _agreedOf(_farmerId)[l.variety] ?? 0;
    final fields = <Widget>[
      NumberField(
        key: k('boxes'),
        controller: l.boxes,
        label: S.boxCountField,
        decimal: false,
        onChanged: _rebuild,
        errorText: _numErr(l.boxes.text, l.boxCount),
      ),
      const SizedBox(height: 12),
      NumberField(
        key: k('tare'),
        controller: l.tare,
        label: S.tareKg,
        onChanged: _rebuild,
        errorText: _numErr(l.tare.text, l.tareGrams),
      ),
      const SizedBox(height: 12),
      NumberField(
        key: k('gross'),
        controller: l.gross,
        label: S.grossKg,
        onChanged: _rebuild,
        errorText: _numErr(l.gross.text, l.grossGrams),
      ),
      const SizedBox(height: 12),
      PickerField<String>(
        key: i == 0 ? const Key('varietyPicker') : Key('variety:$i'),
        label: S.varietyField,
        items: {...varieties, ?l.variety}.toList(),
        labelOf: (v) => v,
        value: l.variety,
        errorText: _showErrors && l.variety == null ? S.fieldRequired : null,
        onChanged: (v) => i == 0
            ? _pickVariety(
                v,
                ref.read(movementsProvider).value ?? const [],
                ref.read(deliveryPricesProvider).value ?? const {},
              )
            : _pickLineVariety(i, v),
      ),
      if (agreed > 0)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '${S.agreedPriceShort} ${formatMoney(agreed)}',
            key: k('agreedHint'),
            style: const TextStyle(color: AppColors.muted),
          ),
        ),
    ];
    if (!multi) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [const SizedBox(height: 12), ...fields],
      );
    }
    final net = l.rawNet;
    return Card(
      key: Key('weighing:$i'),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    S.weighingN(i + 1),
                    style: const TextStyle(
                      fontFamily: appFontFamily,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (i > 0)
                  IconButton(
                    key: Key('removeWeighing:$i'),
                    tooltip: S.remove,
                    onPressed: () => _removeLine(i),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            ...fields,
            if (l.grossGrams != null && net != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  S.weighingLine(
                    formatKg(l.grossGrams!),
                    net <= 0 ? '—' : formatKg(net),
                  ),
                  key: Key('weighingNet:$i'),
                  style: TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: net <= 0 ? AppColors.negative : AppColors.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Totals of several weighings: boxes, gross and net.
  Widget _totalsView(int? net) {
    final boxes = _boxCount;
    final gross = _lines.every((l) => l.grossGrams != null)
        ? _lines.fold<int>(0, (t, l) => t + l.grossGrams!)
        : null;
    return Card(
      key: const Key('weighingTotals'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            StatCard(
              value: net == null || net <= 0 ? '—' : formatKg(net),
              label: S.netShort,
              color: net != null && net <= 0
                  ? AppColors.negative
                  : AppColors.primary,
            ),
            if (boxes != null && gross != null)
              Text(
                S.weighingTotals(boxes, formatKg(gross)),
                style: const TextStyle(
                  fontFamily: appFontFamily,
                  fontSize: 16,
                  color: AppColors.muted,
                ),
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
