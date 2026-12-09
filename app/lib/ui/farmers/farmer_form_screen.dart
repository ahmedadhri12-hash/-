import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../format.dart';
import '../widgets/box_color.dart';
import '../widgets/number_field.dart';
import '../widgets/picker_field.dart';

/// Next free number: max over existing farmers and ever-used numbers, plus 1.
int suggestNextNumber(Iterable<Farmer> farmers, Iterable<int> taken) {
  var max = 0;
  for (final f in farmers) {
    max = math.max(max, f.number);
  }
  for (final n in taken) {
    max = math.max(max, n);
  }
  return max + 1;
}

/// One "boxes he took" line on the new-farmer form: a count and whose boxes.
class _BoxLine {
  final count = TextEditingController();
  String? owner;
}

/// One grade line: the grade he brings and the agreed buy price (dinars/kg).
class _GradeLine {
  _GradeLine([this.variety, String price = '']) {
    this.price.text = price;
  }
  String? variety;
  final price = TextEditingController();
}

/// New farmer, or (with [farmerId], owner only) edit name, phone and number.
class FarmerFormScreen extends ConsumerStatefulWidget {
  const FarmerFormScreen({super.key, this.farmerId});

  final String? farmerId;

  @override
  ConsumerState<FarmerFormScreen> createState() => _FarmerFormScreenState();
}

class _FarmerFormScreenState extends ConsumerState<FarmerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _lines = [_BoxLine()];
  final _grades = [_GradeLine()];
  bool _prefilled = false;
  bool _saving = false;
  bool _showLineErrors = false;
  int? _rejectedNumber;

  bool get _editing => widget.farmerId != null;

  @override
  void initState() {
    super.initState();
    _number.addListener(() => _rejectedNumber = null);
  }

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _phone.dispose();
    for (final l in _lines) {
      l.count.dispose();
    }
    for (final g in _grades) {
      g.price.dispose();
    }
    super.dispose();
  }

  int? _parsedNumber(String? v) {
    final d = parseNumber(v ?? '');
    return d == null || d != d.truncate() || d < 1 ? null : d.toInt();
  }

  String? _validateNumber(String? v) {
    final n = _parsedNumber(v);
    if (n == null) return S.numberInvalid;
    final owners =
        ref.read(numberOwnersProvider).value ?? const <int, String>{};
    final farmers = ref.read(farmersProvider).value ?? const <Farmer>[];
    final self = widget.farmerId;
    final holder = owners[n];
    if (n == _rejectedNumber ||
        (holder != null && holder != self) ||
        farmers.any((f) => f.number == n && f.id != self)) {
      return S.numberTaken;
    }
    return null;
  }

  /// Error for a line's count, or null. An empty line (no count, no owner)
  /// is fine and simply skipped.
  String? _countError(_BoxLine l) {
    final t = l.count.text.trim();
    if (t.isEmpty) return l.owner == null ? null : S.fieldRequired;
    final n = parseCount(t);
    return n == null || n < 1 ? S.boxCountInvalid : null;
  }

  String? _ownerError(_BoxLine l) =>
      l.count.text.trim().isNotEmpty && l.owner == null
      ? S.fieldRequired
      : null;

  bool get _linesValid =>
      (_editing ||
          _lines.every(
            (l) => _countError(l) == null && _ownerError(l) == null,
          )) &&
      _grades.every(
        (g) => _gradePriceError(g) == null && _gradeVarietyError(g) == null,
      );

  String? _gradePriceError(_GradeLine g) {
    final t = g.price.text.trim();
    if (t.isEmpty) return null;
    final d = parseNumber(t);
    return d == null || d <= 0 ? S.priceInvalid : null;
  }

  String? _gradeVarietyError(_GradeLine g) =>
      g.variety == null && g.price.text.trim().isNotEmpty
      ? S.fieldRequired
      : null;

  /// Grade -> agreed millimes/kg (0 when no price), duplicates merged.
  Map<String, int> get _agreed => {
    for (final g in _grades)
      if (g.variety != null)
        g.variety!: switch (parseNumber(g.price.text.trim())) {
          final d? when d > 0 => dinarsToMillimes(d),
          _ => 0,
        },
  };

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _showLineErrors = true);
    final formOk = _formKey.currentState!.validate();
    if (!formOk || !_linesValid) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    String? goTo;
    try {
      final number = _parsedNumber(_number.text)!;
      final name = _name.text.trim();
      final phone = _phone.text.trim();
      final id = widget.farmerId;
      if (id == null) {
        final newId = await repo.addFarmer(
          number: number,
          name: name,
          phone: phone,
          agreedPrices: _agreed,
        );
        goTo = '/farmers/$newId';
        // The farmer exists now: a failed box line must not keep us on the
        // form (saving again would make a second farmer).
        try {
          final now = DateTime.now();
          for (final l in _lines) {
            final n = parseCount(l.count.text.trim());
            if (n == null || n < 1 || l.owner == null) continue;
            await repo.addMovement(
              Movement(
                id: '',
                kind: MovementKind.farmerBoxesOut,
                date: now,
                seasonId: repo.seasonId,
                farmerId: newId,
                buyerId: l.owner,
                boxCount: n,
                createdBy: repo.uid,
              ),
            );
          }
        } catch (e) {
          _showError(e);
        }
      } else {
        final old = ref
            .read(farmersProvider)
            .value
            ?.where((f) => f.id == id)
            .firstOrNull;
        if (old == null || old.name != name || old.phone != phone) {
          await repo.updateFarmer(id, name: name, phone: phone);
        }
        if (old == null || old.number != number) {
          await repo.changeFarmerNumber(id, number);
        }
        final agreed = _agreed;
        if (old == null || !_sameGrades(old.agreedPrices, agreed)) {
          await repo.setFarmerGrades(id, agreed);
        }
      }
    } on DuplicateFarmerNumber catch (e) {
      _rejectedNumber = e.number;
      _formKey.currentState?.validate();
      goTo = null;
      if (mounted) setState(() => _saving = false);
      return;
    } catch (e) {
      _showError(e);
      if (mounted) setState(() => _saving = false);
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (goTo != null) {
      context.pushReplacement(goTo);
    } else {
      context.pop();
    }
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
    );
  }

  static bool _sameGrades(Map<String, int> a, Map<String, int> b) =>
      a.length == b.length &&
      a.entries.every((e) => b[e.key] == e.value) &&
      a.keys.join('|') == b.keys.join('|');

  List<Widget> _gradeLines() {
    final settings = ref.watch(settingsProvider).value;
    final varieties = {
      ...?settings?.activeVarieties,
      for (final g in _grades) ?g.variety,
    }.toList();
    return [
      const SizedBox(height: 20),
      Text(S.farmerGradesTitle, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(S.farmerGradesNote, style: Theme.of(context).textTheme.bodySmall),
      for (final (i, g) in _grades.indexed) ...[
        const SizedBox(height: 12),
        Row(
          key: Key('gradeLine:$i'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: PickerField<String>(
                key: Key('gradeVariety:$i'),
                label: S.varietyField,
                items: varieties,
                labelOf: (v) => v,
                value: g.variety,
                errorText: _showLineErrors ? _gradeVarietyError(g) : null,
                onChanged: (v) => setState(() => g.variety = v),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 130,
              child: NumberField(
                key: Key('gradePrice:$i'),
                controller: g.price,
                label: S.priceShort,
                suffixText: S.perKgUnit,
                errorText: _showLineErrors ? _gradePriceError(g) : null,
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (_grades.length > 1)
              IconButton(
                key: Key('removeGrade:$i'),
                tooltip: S.remove,
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _grades.removeAt(i).price.dispose();
                }),
              ),
          ],
        ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const Key('addGradeLine'),
          onPressed: () => setState(() => _grades.add(_GradeLine())),
          icon: const Icon(Icons.add),
          label: const Text(S.addGradeLine),
        ),
      ),
    ];
  }

  List<Widget> _boxLines() {
    final buyers = ref.watch(buyersProvider).value ?? const <Buyer>[];
    final owners = [
      const Buyer(
        id: agencyBoxOwner,
        type: BuyerType.factory,
        name: S.agencyBoxes,
      ),
      ...boxOwnerBuyers(
        buyers,
        ref.watch(movementsProvider).value ?? const <Movement>[],
      ),
    ];
    return [
      const SizedBox(height: 20),
      Text(S.boxesTakenTitle, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(S.boxesTakenNote, style: Theme.of(context).textTheme.bodySmall),
      for (final (i, l) in _lines.indexed) ...[
        const SizedBox(height: 12),
        Row(
          key: Key('boxLine:$i'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              child: NumberField(
                key: Key('lineCount:$i'),
                controller: l.count,
                label: S.lineCount,
                decimal: false,
                errorText: _showLineErrors ? _countError(l) : null,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PickerField<Buyer>(
                key: Key('lineOwner:$i'),
                label: S.boxOwner,
                items: owners,
                labelOf: boxOwnerLabel,
                value: owners.where((b) => b.id == l.owner).firstOrNull,
                errorText: _showLineErrors ? _ownerError(l) : null,
                onChanged: (b) => setState(() => l.owner = b.id),
              ),
            ),
            if (_lines.length > 1)
              IconButton(
                key: Key('removeLine:$i'),
                tooltip: S.remove,
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _lines.removeAt(i).count.dispose();
                }),
              ),
          ],
        ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const Key('addBoxLine'),
          onPressed: () => setState(() => _lines.add(_BoxLine())),
          icon: const Icon(Icons.add),
          label: const Text(S.addOwnerLine),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final farmersAsync = ref.watch(farmersProvider);
    final ownersAsync = ref.watch(numberOwnersProvider);
    // Prefill once, when both lists have loaded (not with an empty first frame).
    if (!_prefilled && farmersAsync.hasValue && ownersAsync.hasValue) {
      if (_editing) {
        final f = farmersAsync.requireValue
            .where((f) => f.id == widget.farmerId)
            .firstOrNull;
        if (f != null) {
          _number.text = '${f.number}';
          _name.text = f.name;
          _phone.text = f.phone;
          if (f.agreedPrices.isNotEmpty) {
            for (final g in _grades) {
              g.price.dispose();
            }
            _grades
              ..clear()
              ..addAll([
                for (final e in f.agreedPrices.entries)
                  _GradeLine(e.key, e.value > 0 ? dinarsText(e.value) : ''),
              ]);
          }
          _prefilled = true;
        }
      } else {
        _number.text = suggestNextNumber(
          farmersAsync.requireValue,
          ownersAsync.requireValue.keys,
        ).toString();
        _prefilled = true;
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? S.editFarmer : S.addFarmer)),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _number,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: S.farmerNumber),
              validator: _validateNumber,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: S.name),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? S.fieldRequired : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: S.phone),
            ),
            ..._gradeLines(),
            if (!_editing) ..._boxLines(),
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
