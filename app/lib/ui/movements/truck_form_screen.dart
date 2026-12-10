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
import '../widgets/stat_card.dart';
import 'movement_actions.dart';
import 'net_card.dart';

/// One weighing while loading the truck: grade, boxes, tare per box, gross.
class _Weigh {
  _Weigh({this.variety, String boxes = '', String tare = '', String gross = ''})
    : boxes = TextEditingController(text: boxes),
      tare = TextEditingController(text: tare),
      gross = TextEditingController(text: gross);

  String? variety;
  final TextEditingController boxes;
  final TextEditingController tare;
  final TextEditingController gross;

  void dispose() {
    boxes.dispose();
    tare.dispose();
    gross.dispose();
  }
}

/// Step 1 of a truck (worker or owner): who it goes to, plate, driver, then
/// the loading in weighings (grade, boxes, tare per box, gross), as many as
/// it takes to fill the truck, with the totals and the net of each grade. No money here: the sale (factory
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
  final _weighs = <_Weigh>[_Weigh()];
  String? _buyerId;
  bool _isPerson = false;
  bool _initialized = false;
  bool _showErrors = false;
  bool _saving = false;

  bool get _editing => widget.editId != null;

  @override
  void dispose() {
    for (final c in [_plate, _driverName, _driverPhone]) {
      c.dispose();
    }
    for (final w in _weighs) {
      w.dispose();
    }
    super.dispose();
  }

  void _rebuild([_]) => setState(() {});

  /// Whole number; a factory needs at least 1, a person may have 0 (empty = 0).
  int? _boxesOf(_Weigh w) {
    final t = w.boxes.text.trim();
    if (t.isEmpty) return _isPerson ? 0 : null;
    final d = parseNumber(t);
    if (d == null || d != d.truncate()) return null;
    final n = d.toInt();
    return n == 0 && !_isPerson ? null : n;
  }

  /// Positive; with no boxes the tare is irrelevant and may stay empty (0).
  int? _tareOf(_Weigh w) {
    final g = parseKgToGrams(w.tare.text);
    if (g != null && g > 0) return g;
    return _boxesOf(w) == 0 &&
            (g == null && w.tare.text.trim().isEmpty || g == 0)
        ? 0
        : null;
  }

  int? _grossOf(_Weigh w) {
    final g = parseKgToGrams(w.gross.text);
    return g == null || g <= 0 ? null : g;
  }

  int? _netOf(_Weigh w) {
    final b = _boxesOf(w), t = _tareOf(w), g = _grossOf(w);
    return b == null || t == null || g == null ? null : g - b * t;
  }

  int? _sum(int? Function(_Weigh) f) {
    var total = 0;
    for (final w in _weighs) {
      final v = f(w);
      if (v == null) return null;
      total += v;
    }
    return total;
  }

  int? get _boxCount => _sum(_boxesOf);
  int? get _grossGrams => _sum(_grossOf);
  int? get _rawNet => _sum(_netOf);

  bool get _negative => _weighs.any((w) {
    final n = _netOf(w);
    return n != null && n <= 0;
  });

  /// Grades: on every weighing, or on none (a truck of one unknown grade).
  bool get _gradesOk =>
      _weighs.every((w) => w.variety != null) ||
      _weighs.every((w) => w.variety == null);

  bool get _weighsOk => _weighs.every(
    (w) => _boxesOf(w) != null && _tareOf(w) != null && _grossOf(w) != null,
  );

  /// Net of each grade, in loading order.
  Map<String, int> get _netByGrade {
    final out = <String, int>{};
    for (final w in _weighs) {
      final n = _netOf(w);
      if (w.variety == null || n == null) continue;
      out[w.variety!] = (out[w.variety!] ?? 0) + n;
    }
    return out;
  }

  /// A factory truck needs its plate; a person's may have none.
  bool get _plateOk => _isPerson || _plate.text.trim().isNotEmpty;

  bool get _valid =>
      _buyerId != null && _plateOk && _weighsOk && !_negative && _gradesOk;

  void _init(Movement? existing) {
    _initialized = true;
    if (existing == null) return;
    _buyerId = existing.buyerId;
    _plate.text = existing.truck?.plate ?? '';
    _driverName.text = existing.truck?.driverName ?? '';
    _driverPhone.text = existing.truck?.driverPhone ?? '';
    _weighs.removeLast().dispose();
    final ws = existing.weighings;
    if (ws != null && ws.isNotEmpty) {
      for (final w in ws) {
        _weighs.add(
          _Weigh(
            variety: w.variety.isEmpty ? null : w.variety,
            boxes: '${w.boxCount}',
            tare: w.tareGrams > 0 ? kgText(w.tareGrams) : '',
            gross: kgText(w.grossGrams),
          ),
        );
      }
      return;
    }
    // A truck saved before weighings: one weighing, or one per grade line
    // when it had several (boxes shared by net, the remainder on the last).
    final lines = existing.varietyLines ?? const <VarietyLine>[];
    final tare = existing.tareGrams ?? 0;
    if (lines.length <= 1) {
      _weighs.add(
        _Weigh(
          variety: lines.firstOrNull?.variety,
          boxes: '${existing.boxCount}',
          tare: tare > 0 ? kgText(tare) : '',
          gross: existing.grossGrams == null
              ? ''
              : kgText(existing.grossGrams!),
        ),
      );
      return;
    }
    final total = lines.fold<int>(0, (t, l) => t + l.agencyNetGrams);
    var left = existing.boxCount;
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final boxes = i == lines.length - 1
          ? left
          : total == 0
          ? 0
          : (existing.boxCount * l.agencyNetGrams / total).round();
      left -= boxes;
      _weighs.add(
        _Weigh(
          variety: l.variety,
          boxes: '$boxes',
          tare: tare > 0 ? kgText(tare) : '',
          gross: kgText(l.agencyNetGrams + boxes * tare),
        ),
      );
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
        tareGrams: _weighs.length == 1 ? _tareOf(_weighs.first) : null,
        grossGrams: _grossGrams,
        truck: Truck(
          plate: _plate.text.trim(),
          driverName: _driverName.text.trim(),
          driverPhone: _driverPhone.text.trim(),
        ),
        varietyLines: _weighs.first.variety == null
            ? null
            : [
                for (final e in _netByGrade.entries)
                  VarietyLine(variety: e.key, agencyNetGrams: e.value),
              ],
        weighings: _weighs.length == 1
            ? null
            : [
                for (final w in _weighs)
                  Weighing(
                    boxCount: _boxesOf(w)!,
                    tareGrams: _tareOf(w)!,
                    grossGrams: _grossOf(w)!,
                    variety: w.variety ?? '',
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
      for (final w in _weighs) ?w.variety,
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
            const SizedBox(height: 16),
            for (var i = 0; i < _weighs.length; i++) ...[
              _weighView(i, varieties),
              const SizedBox(height: 12),
            ],
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('addWeighing'),
                icon: const Icon(Icons.add),
                label: const Text(S.addWeighing),
                // The next weighing starts with the same grade and tare.
                onPressed: () => setState(() {
                  final last = _weighs.last;
                  _weighs.add(
                    _Weigh(variety: last.variety, tare: last.tare.text),
                  );
                }),
              ),
            ),
            const SizedBox(height: 8),
            _totalsView(net),
            if (_negative)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  S.negativeNet,
                  style: warnStyle.copyWith(color: AppColors.negative),
                ),
              ),
            if (_showErrors && !_gradesOk)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  S.gradeOnEveryWeighing,
                  style: warnStyle.copyWith(color: AppColors.negative),
                ),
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

  /// One weighing: grade, boxes, tare per box, gross, and its net.
  Widget _weighView(int i, List<String> varieties) {
    final w = _weighs[i];
    final multi = _weighs.length > 1;
    Key k(String name) => i == 0 ? Key(name) : Key('$name:$i');
    final net = _netOf(w);
    final fields = <Widget>[
      PickerField<String>(
        key: k('variety'),
        label: S.varietyField,
        items: varieties,
        labelOf: (v) => v,
        value: w.variety,
        errorText: _showErrors && !_gradesOk && w.variety == null
            ? S.fieldRequired
            : null,
        onChanged: (v) => setState(() => w.variety = v),
      ),
      const SizedBox(height: 12),
      NumberField(
        key: k('boxes'),
        controller: w.boxes,
        label: S.boxCountField,
        decimal: false,
        onChanged: _rebuild,
        errorText: _numErr(w.boxes.text, _boxesOf(w)),
        helperText: _isPerson && i == 0 ? S.personBoxesHint : null,
      ),
      const SizedBox(height: 12),
      NumberField(
        key: k('tare'),
        controller: w.tare,
        label: S.tareKg,
        onChanged: _rebuild,
        errorText: _numErr(w.tare.text, _tareOf(w)),
      ),
      const SizedBox(height: 12),
      NumberField(
        key: k('gross'),
        controller: w.gross,
        label: S.grossKg,
        onChanged: _rebuild,
        errorText: _numErr(w.gross.text, _grossOf(w)),
      ),
    ];
    if (!multi) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...fields,
          const SizedBox(height: 12),
          NetCard(
            gross: _grossOf(w),
            boxes: _boxesOf(w),
            tare: _tareOf(w),
            net: net,
          ),
        ],
      );
    }
    return Card(
      key: k('weighing'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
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
                      color: AppColors.primary,
                    ),
                  ),
                ),
                IconButton(
                  key: k('removeWeighing'),
                  icon: const Icon(Icons.close),
                  onPressed: () =>
                      setState(() => _weighs.removeAt(i).dispose()),
                ),
              ],
            ),
            ...fields,
            if (_grossOf(w) != null && net != null && net > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  S.weighingLine(formatKg(_grossOf(w)!), formatKg(net)),
                  style: const TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 15,
                    color: AppColors.muted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// What is in the truck: boxes, gross, net, and the net of each grade.
  Widget _totalsView(int? net) {
    final boxes = _boxCount;
    final gross = _grossGrams;
    final grades = _netByGrade;
    const style = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 16,
      color: AppColors.muted,
    );
    if (_weighs.length == 1 && grades.length <= 1) {
      return const SizedBox.shrink();
    }
    return Card(
      key: const Key('weighingTotals'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Text(
              S.truckLoadTitle,
              style: style.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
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
                key: const Key('truckTotalBoxes'),
                style: style,
              ),
            for (final e in grades.entries)
              Text(
                '${e.key}: ${formatKg(e.value)}',
                key: Key('gradeNet:${e.key}'),
                style: style.copyWith(fontWeight: FontWeight.w700),
              ),
          ],
        ),
      ),
    );
  }
}
