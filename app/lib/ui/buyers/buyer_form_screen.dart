import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../photos/photo_capture.dart';
import '../widgets/box_color.dart';
import '../widgets/number_field.dart';
import 'buyers_list_screen.dart';

/// New buyer, or (with [buyerId], owner only) edit.
class BuyerFormScreen extends ConsumerStatefulWidget {
  const BuyerFormScreen({super.key, this.buyerId});

  final String? buyerId;

  @override
  ConsumerState<BuyerFormScreen> createState() => _BuyerFormScreenState();
}

class _BuyerFormScreenState extends ConsumerState<BuyerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _boxes = TextEditingController();
  final _boxNote = TextEditingController();
  String _boxColor = '';
  PendingPhoto? _photo;
  BuyerType _type = BuyerType.factory;
  bool _saving = false;
  bool _showBoxError = false;
  bool _prefilled = false;

  bool get _editing => widget.buyerId != null;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _boxes.dispose();
    _boxNote.dispose();
    super.dispose();
  }

  /// Boxes he brought: empty is fine (none), otherwise a whole number ≥ 1.
  String? get _boxError {
    final t = _boxes.text.trim();
    if (t.isEmpty || _editing) return null;
    final n = parseCount(t);
    return n == null || n < 1 ? S.boxCountInvalid : null;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _showBoxError = true);
    final formOk = _formKey.currentState!.validate();
    if (!formOk || _boxError != null) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    String? goTo;
    try {
      final id = widget.buyerId;
      final buyer = Buyer(
        id: id ?? '',
        type: _type,
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        boxColor: _boxColor,
        boxNote: _boxNote.text.trim(),
      );
      if (id == null) {
        final newId = await repo.addBuyer(buyer);
        goTo = '/buyers/$newId';
        // The buyer exists now: a failed extra must not keep us on the form
        // (saving again would make a second buyer).
        try {
          final now = DateTime.now();
          final n = parseCount(_boxes.text.trim());
          if (n != null && n > 0) {
            await repo.addMovement(
              Movement(
                id: '',
                kind: MovementKind.factoryBoxesIn,
                date: now,
                seasonId: repo.seasonId,
                buyerId: newId,
                boxCount: n,
                createdBy: repo.uid,
              ),
            );
          }
          final photo = _photo;
          if (photo != null) {
            await repo.addPhoto(
              partyType: PhotoPartyType.buyerBoxes,
              partyId: newId,
              note: '',
              date: now,
              jpeg: photo.jpeg,
              thumb: photo.thumb,
            );
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
            );
          }
        }
      } else {
        await repo.updateBuyer(buyer);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
        );
      }
      goTo = null;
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

  @override
  Widget build(BuildContext context) {
    final buyers = ref.watch(buyersProvider);
    if (_editing && !_prefilled && buyers.hasValue) {
      final b = buyers.requireValue
          .where((b) => b.id == widget.buyerId)
          .firstOrNull;
      if (b != null) {
        _type = b.type;
        _name.text = b.name;
        _phone.text = b.phone;
        _address.text = b.address;
        _prefilled = true;
      }
    }
    return _scaffold();
  }

  Future<void> _pickPhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    final p = await pickPendingPhoto(
      context,
      ref.read(photoPickerProvider),
      (t) => messenger.showSnackBar(SnackBar(content: Text(t))),
    );
    if (p != null && mounted) setState(() => _photo = p);
  }

  /// New buyer only: boxes he brought, how they look, and a photo (owner).
  List<Widget> _boxesPart() {
    final isOwner = ref.watch(isOwnerProvider);
    final text = Theme.of(context).textTheme;
    return [
      const SizedBox(height: 20),
      Text(S.buyerBoxesTitle, style: text.titleMedium),
      const SizedBox(height: 4),
      Text(S.buyerBoxesFormNote, style: text.bodySmall),
      const SizedBox(height: 12),
      NumberField(
        key: const Key('buyerBoxesIn'),
        controller: _boxes,
        label: S.boxesBroughtField,
        decimal: false,
        errorText: _showBoxError ? _boxError : null,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      const Text(S.boxColorLabel),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          ChoiceChip(
            key: const ValueKey('boxColor:'),
            label: const Text(S.noColor),
            selected: _boxColor.isEmpty,
            onSelected: (_) => setState(() => _boxColor = ''),
          ),
          for (final e in boxColors.entries)
            ChoiceChip(
              key: ValueKey('boxColor:${e.key}'),
              avatar: BoxColorDot(e.key),
              label: Text(e.value.$1),
              selected: _boxColor == e.key,
              onSelected: (_) => setState(() => _boxColor = e.key),
            ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('boxNoteField'),
        controller: _boxNote,
        maxLines: 3,
        minLines: 1,
        decoration: const InputDecoration(labelText: S.boxNoteLabel),
      ),
      if (isOwner) ...[
        const SizedBox(height: 12),
        if (_photo case final p?)
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  p.thumb,
                  key: const Key('pendingBoxPhoto'),
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                key: const Key('removeBoxPhoto'),
                onPressed: () => setState(() => _photo = null),
                icon: const Icon(Icons.close),
                label: const Text(S.remove),
              ),
            ],
          )
        else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('addBoxPhoto'),
              onPressed: _pickPhoto,
              icon: const Icon(Icons.photo_camera),
              label: const Text(S.addBoxPhoto),
            ),
          ),
      ],
    ];
  }

  Widget _scaffold() => Scaffold(
    appBar: AppBar(title: Text(_editing ? S.editBuyer : S.addBuyer)),
    body: Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<BuyerType>(
            segments: [
              for (final t in BuyerType.values)
                ButtonSegment(value: t, label: Text(buyerTypeLabel(t))),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: S.name),
            validator: (v) => (v ?? '').trim().isEmpty ? S.fieldRequired : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: S.phone),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _address,
            decoration: const InputDecoration(labelText: S.address),
          ),
          if (!_editing) ..._boxesPart(),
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
