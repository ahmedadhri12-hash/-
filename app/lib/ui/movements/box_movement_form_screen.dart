import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../widgets/box_color.dart';
import '../widgets/number_field.dart';
import '../widgets/picker_field.dart';
import 'movement_actions.dart';

const _boxKinds = {
  MovementKind.factoryBoxesIn,
  MovementKind.factoryBoxesReturn,
  MovementKind.farmerBoxesOut,
  MovementKind.farmerEmptyReturn,
  MovementKind.boxesLost,
};

/// Farmer is part of the movement for the kinds below; lost boxes are the ones
/// a farmer holds (the balances subtract them from "with farmers").
bool kindNeedsFarmer(MovementKind k) =>
    k == MovementKind.farmerBoxesOut ||
    k == MovementKind.farmerEmptyReturn ||
    k == MovementKind.boxesLost;

/// Box movement of [kind] (one of the five box kinds), or a correction of one
/// with [editId]. The box owner (factory) is always recorded.
class BoxMovementFormScreen extends ConsumerStatefulWidget {
  const BoxMovementFormScreen({
    super.key,
    required this.kind,
    this.editId,
    this.farmerId,
  });

  final MovementKind kind;
  final String? editId;
  final String? farmerId;

  @override
  ConsumerState<BoxMovementFormScreen> createState() =>
      _BoxMovementFormScreenState();
}

class _BoxMovementFormScreenState extends ConsumerState<BoxMovementFormScreen> {
  final _boxes = TextEditingController();
  final _note = TextEditingController();
  String? _farmerId;
  String? _factoryId;
  bool _initialized = false;
  bool _showErrors = false;
  bool _saving = false;

  bool get _editing => widget.editId != null;
  bool get _needsFarmer => kindNeedsFarmer(widget.kind);
  bool get _noteRequired => widget.kind == MovementKind.boxesLost;

  @override
  void dispose() {
    _boxes.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _valid =>
      parseCount(_boxes.text) != null &&
      _factoryId != null &&
      (!_needsFarmer || _farmerId != null) &&
      (!_noteRequired || _note.text.trim().isNotEmpty);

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
        kind: widget.kind,
        date: existing?.date ?? DateTime.now(),
        seasonId: existing?.seasonId ?? repo.seasonId,
        farmerId: _needsFarmer ? _farmerId : null,
        buyerId: _factoryId,
        boxCount: parseCount(_boxes.text)!,
        note: _note.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(isOwnerProvider);
    final farmersA = ref.watch(farmersProvider);
    final buyersA = ref.watch(buyersProvider);
    final movementsA = ref.watch(movementsProvider);
    final uid = ref.watch(sessionProvider.select((s) => s.user?.uid)) ?? '';
    final title = Text(kindLabel(widget.kind));
    final movements = movementsA.value ?? const <Movement>[];
    final existing = _editing
        ? movements.where((m) => m.id == widget.editId).firstOrNull
        : null;
    if (!farmersA.hasValue ||
        !buyersA.hasValue ||
        !movementsA.hasValue ||
        (_editing && existing == null)) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (!_boxKinds.contains(widget.kind) ||
        (existing != null &&
            (existing.kind != widget.kind ||
                !canModifyMovement(
                  existing,
                  isOwner: isOwner,
                  uid: uid,
                  now: DateTime.now(),
                )))) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const Center(child: Text(S.movementNotAllowed)),
      );
    }
    if (!_initialized) {
      _initialized = true;
      if (existing != null) {
        _farmerId = existing.farmerId;
        _factoryId = existing.buyerId;
        _boxes.text = '${existing.boxCount}';
        _note.text = existing.note;
      } else {
        _farmerId = widget.farmerId;
        _factoryId = lastUsedFactoryId(movements, buyersA.requireValue);
      }
    }
    final farmers = [...farmersA.requireValue]
      ..sort((a, b) => a.number.compareTo(b.number));
    final factories = [
      // The agency's own boxes go to and come back from farmers only.
      if (_needsFarmer)
        const Buyer(
          id: agencyBoxOwner,
          type: BuyerType.factory,
          name: S.agencyBoxes,
        ),
      // His own boxes, brought with dates, go back to him.
      if (widget.kind == MovementKind.farmerBoxesOut)
        const Buyer(
          id: farmerBoxOwner,
          type: BuyerType.factory,
          name: S.giveBackFarmerBoxes,
        ),
      // Anyone may bring boxes; only box owners take them back or lend them.
      ...(widget.kind == MovementKind.factoryBoxesIn
          ? buyersA.requireValue
          : boxOwnerBuyers(buyersA.requireValue, movements)),
    ];
    final farmer = farmers.where((f) => f.id == _farmerId).firstOrNull;
    final factory = factories.where((b) => b.id == _factoryId).firstOrNull;
    String? pickErr(Object? v) =>
        _showErrors && v == null ? S.fieldRequired : null;

    return Scaffold(
      appBar: AppBar(title: title),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_needsFarmer) ...[
              PickerField<Farmer>(
                key: const Key('farmerPicker'),
                label: S.farmerField,
                items: farmers,
                labelOf: (f) => S.farmerPick(f.number, f.name),
                value: farmer,
                searchable: true,
                errorText: pickErr(farmer),
                onChanged: (f) => setState(() => _farmerId = f.id),
              ),
              const SizedBox(height: 12),
            ],
            PickerField<Buyer>(
              key: const Key('factoryPicker'),
              label: S.boxOwner,
              items: factories,
              labelOf: boxOwnerLabel,
              value: factory,
              errorText: pickErr(factory),
              onChanged: (b) => setState(() => _factoryId = b.id),
            ),
            const SizedBox(height: 12),
            NumberField(
              key: const Key('boxes'),
              controller: _boxes,
              label: S.boxCountField,
              decimal: false,
              errorText: _showErrors && parseCount(_boxes.text) == null
                  ? (_boxes.text.trim().isEmpty ? S.fieldRequired : S.numberBad)
                  : null,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('note'),
              controller: _note,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: S.noteField,
                errorText:
                    _showErrors && _noteRequired && _note.text.trim().isEmpty
                    ? S.noteRequired
                    : null,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : () => _save(existing),
              child: const Text(S.save),
            ),
          ],
        ),
      ),
    );
  }
}
