import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';
import '../photos/photo_strip.dart';
import '../widgets/box_color.dart';
import '../widgets/number_field.dart';
import '../widgets/picker_field.dart';
import 'movement_actions.dart';
import 'net_card.dart';

class _Line {
  _Line({this.variety, String kg = ''}) : kg = TextEditingController(text: kg);

  String? variety;
  final TextEditingController kg;
}

/// Step 1 of a truck (worker or owner): who it goes to, plate, driver, boxes,
/// tare, gross and the agency's own net. No money here: the sale (factory
/// weight and prices) is step 2, owner-only. With [editId] it corrects a
/// saved truck. A factory truck carries only that factory's boxes, so the box
/// owner is the buyer itself. A person brings his own boxes: plate optional,
/// boxes may be 0, and boxes and tare only serve the net (no box balance).
class TruckFormScreen extends ConsumerStatefulWidget {
  const TruckFormScreen({super.key, this.editId});

  final String? editId;

  @override
  ConsumerState<TruckFormScreen> createState() => _TruckFormScreenState();
}

class _TruckFormScreenState extends ConsumerState<TruckFormScreen> {
  final _plate = TextEditingController();
  final _driverName = TextEditingController();
  final _driverPhone = TextEditingController();
  final _boxes = TextEditingController();
  final _tare = TextEditingController();
  final _gross = TextEditingController();
  final _lines = <_Line>[];
  String? _buyerId;
  bool _isPerson = false;
  bool _initialized = false;
  bool _showErrors = false;
  bool _saving = false;

  bool get _editing => widget.editId != null;

  @override
  void dispose() {
    for (final c in [
      _plate,
      _driverName,
      _driverPhone,
      _boxes,
      _tare,
      _gross,
    ]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.kg.dispose();
    }
    super.dispose();
  }

  void _rebuild([_]) => setState(() {});

  /// Whole number; a factory needs at least 1, a person may have 0 (empty = 0).
  int? get _boxCount {
    final t = _boxes.text.trim();
    if (t.isEmpty) return _isPerson ? 0 : null;
    final d = parseNumber(t);
    if (d == null || d != d.truncate()) return null;
    final n = d.toInt();
    return n == 0 && !_isPerson ? null : n;
  }

  /// Positive; with no boxes the tare is irrelevant and may stay empty (0).
  int? get _tareGrams {
    final g = parseKgToGrams(_tare.text);
    if (g != null && g > 0) return g;
    return _boxCount == 0 && (g == null && _tare.text.trim().isEmpty || g == 0)
        ? 0
        : null;
  }

  int? get _grossGrams {
    final g = parseKgToGrams(_gross.text);
    return g == null || g <= 0 ? null : g;
  }

  int? get _rawNet {
    final b = _boxCount, t = _tareGrams, g = _grossGrams;
    return b == null || t == null || g == null ? null : g - b * t;
  }

  bool get _negative => _rawNet != null && _rawNet! <= 0;

  int? _lineGrams(_Line l) {
    final g = parseKgToGrams(l.kg.text);
    return g == null || g <= 0 ? null : g;
  }

  bool get _linesOk {
    if (_lines.isEmpty) return true;
    var sum = 0;
    for (final l in _lines) {
      final g = _lineGrams(l);
      if (l.variety == null || g == null) return false;
      sum += g;
    }
    return sum == _rawNet;
  }

  /// A factory truck needs its plate; a person's may have none.
  bool get _plateOk => _isPerson || _plate.text.trim().isNotEmpty;

  bool get _valid =>
      _buyerId != null &&
      _plateOk &&
      _boxCount != null &&
      _tareGrams != null &&
      _grossGrams != null &&
      !_negative &&
      _linesOk;

  void _init(Movement? existing) {
    _initialized = true;
    if (existing == null) return;
    _buyerId = existing.buyerId;
    _plate.text = existing.truck?.plate ?? '';
    _driverName.text = existing.truck?.driverName ?? '';
    _driverPhone.text = existing.truck?.driverPhone ?? '';
    _boxes.text = '${existing.boxCount}';
    if (existing.tareGrams != null && existing.tareGrams! > 0) {
      _tare.text = kgText(existing.tareGrams!);
    }
    if (existing.grossGrams != null) _gross.text = kgText(existing.grossGrams!);
    for (final l in existing.varietyLines ?? const <VarietyLine>[]) {
      _lines.add(_Line(variety: l.variety, kg: kgText(l.agencyNetGrams)));
    }
  }

  Future<void> _save(Movement? existing) async {
    if (_saving) return;
    setState(() => _showErrors = true);
    if (!_valid) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      final m = Movement(
        id: existing?.id ?? '',
        kind: MovementKind.shipment,
        date: existing?.date ?? DateTime.now(),
        seasonId: existing?.seasonId ?? repo.seasonId,
        buyerId: _buyerId,
        boxCount: _boxCount!,
        tareGrams: _tareGrams,
        grossGrams: _grossGrams,
        truck: Truck(
          plate: _plate.text.trim(),
          driverName: _driverName.text.trim(),
          driverPhone: _driverPhone.text.trim(),
        ),
        varietyLines: _lines.isEmpty
            ? null
            : [
                for (final l in _lines)
                  VarietyLine(
                    variety: l.variety!,
                    agencyNetGrams: _lineGrams(l)!,
                  ),
              ],
        note: existing?.note ?? '',
        createdBy: existing?.createdBy ?? repo.uid,
      );
      if (existing == null) {
        await repo.addMovement(m);
      } else {
        await repo.updateMovement(m);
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
    final buyersA = ref.watch(buyersProvider);
    final movementsA = ref.watch(movementsProvider);
    final settingsA = ref.watch(settingsProvider);
    final uid = ref.watch(sessionProvider.select((s) => s.user?.uid)) ?? '';
    final title = Text(_editing ? S.editTruck : S.newTruck);
    final movements = movementsA.value ?? const <Movement>[];
    final existing = _editing
        ? movements.where((m) => m.id == widget.editId).firstOrNull
        : null;
    if (!buyersA.hasValue ||
        !movementsA.hasValue ||
        !settingsA.hasValue ||
        (_editing && existing == null)) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (existing != null &&
        (existing.kind != MovementKind.shipment ||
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
    if (!_initialized) _init(existing);

    final buyers = [...buyersA.requireValue]
      ..sort((a, b) => a.name.compareTo(b.name));
    final buyer = buyers.where((b) => b.id == _buyerId).firstOrNull;
    _isPerson = buyer?.type == BuyerType.person;
    final varieties = {
      ...settingsA.requireValue.activeVarieties,
      for (final l in _lines) ?l.variety,
    }.toList();
    final net = _rawNet;

    // Warn (never block) when a factory truck takes more full boxes than the
    // agency holds for that factory.
    final boxes = _boxCount;
    final balances = boxBalancesByFactory(
      movements.where((m) => m.id != widget.editId),
      personBuyerIds: personBuyerIdsOf(buyers),
    );
    // Factories, and persons who left boxes here: their full boxes count.
    final ownsBoxes =
        buyer != null &&
        boxOwnerBuyers(buyers, movements).any((b) => b.id == buyer.id);
    final full = ownsBoxes ? (balances[buyer.id]?.fullInAgency ?? 0) : 0;
    // Full boxes in the agency that belong to other factories: they must not
    // leave on this truck.
    final otherFull = [
      for (final b in buyers)
        if (b.id != buyer?.id && (balances[b.id]?.fullInAgency ?? 0) > 0)
          (b, balances[b.id]!.fullInAgency),
    ];
    final exceeds = ownsBoxes && boxes != null && boxes > full;

    String? pickErr(Object? v) =>
        _showErrors && v == null ? S.fieldRequired : null;
    const warnStyle = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );

    return Scaffold(
      appBar: AppBar(title: title),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerField<Buyer>(
              key: const Key('buyerPicker'),
              label: S.buyerField,
              items: buyers,
              labelOf: (b) => b.name,
              value: buyer,
              searchable: true,
              errorText: pickErr(buyer),
              onChanged: (b) => setState(() => _buyerId = b.id),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('plate'),
              controller: _plate,
              style: inputTextStyle,
              onChanged: _rebuild,
              decoration: InputDecoration(
                labelText: S.plateField,
                errorText: _showErrors && !_plateOk ? S.fieldRequired : null,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('driverName'),
              controller: _driverName,
              style: inputTextStyle,
              decoration: const InputDecoration(labelText: S.driverNameField),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('driverPhone'),
              controller: _driverPhone,
              style: inputTextStyle,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: S.driverPhoneField),
            ),
            const SizedBox(height: 12),
            NumberField(
              key: const Key('boxes'),
              controller: _boxes,
              label: S.boxCountField,
              decimal: false,
              onChanged: _rebuild,
              errorText: _numErr(_boxes.text, _boxCount),
              helperText: _isPerson ? S.personBoxesHint : null,
            ),
            if (ownsBoxes)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  S.fullOfFactory(full),
                  key: const Key('fullOfFactory'),
                  style: warnStyle.copyWith(fontWeight: FontWeight.w400),
                ),
              ),
            if (exceeds)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  key: const Key('boxesExceed'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      S.boxesExceedWarning(boxes, full),
                      style: warnStyle.copyWith(color: AppColors.negative),
                    ),
                    if (otherFull.isNotEmpty) ...[
                      Text(
                        S.otherFullBoxes,
                        style: warnStyle.copyWith(
                          fontSize: 14,
                          color: AppColors.negative,
                        ),
                      ),
                      for (final (b, n) in otherFull)
                        Row(
                          children: [
                            BoxColorDot(b.boxColor, size: 14),
                            const SizedBox(width: 6),
                            Text(
                              S.heldOf(n, boxOwnerLabel(b)),
                              key: ValueKey('otherFull:${b.id}'),
                              style: warnStyle.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ],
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
            NetCard(
              gross: _grossGrams,
              boxes: _boxCount,
              tare: _tareGrams,
              net: net,
            ),
            if (_negative)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  S.negativeNet,
                  style: warnStyle.copyWith(color: AppColors.negative),
                ),
              ),
            const SizedBox(height: 16),
            const Text(
              S.varietyLinesTitle,
              style: TextStyle(
                fontFamily: appFontFamily,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            for (var i = 0; i < _lines.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: PickerField<String>(
                        key: Key('lineVariety$i'),
                        label: S.varietyField,
                        items: varieties,
                        labelOf: (v) => v,
                        value: _lines[i].variety,
                        errorText: pickErr(_lines[i].variety),
                        onChanged: (v) => setState(() => _lines[i].variety = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: NumberField(
                        key: Key('lineKg$i'),
                        controller: _lines[i].kg,
                        label: S.netShort,
                        suffixText: S.kgUnit,
                        onChanged: _rebuild,
                        errorText: _numErr(
                          _lines[i].kg.text,
                          _lineGrams(_lines[i]),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _lines.removeAt(i).kg.dispose();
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
                onPressed: () => setState(() => _lines.add(_Line())),
              ),
            ),
            if (_showErrors &&
                _lines.isNotEmpty &&
                net != null &&
                !_negative &&
                _lines.every(
                  (l) => l.variety != null && _lineGrams(l) != null,
                ) &&
                !_linesOk)
              Text(
                S.linesMustEqualNet,
                style: warnStyle.copyWith(color: AppColors.negative),
              ),
            if (_editing)
              PhotoStrip(
                partyType: PhotoPartyType.truck,
                partyId: widget.editId!,
                movementId: widget.editId,
              ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving || _negative ? null : () => _save(existing),
              child: const Text(S.save),
            ),
          ],
        ),
      ),
    );
  }
}
