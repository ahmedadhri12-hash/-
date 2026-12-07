import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import 'buyers_list_screen.dart';

class BuyerFormScreen extends ConsumerStatefulWidget {
  const BuyerFormScreen({super.key});

  @override
  ConsumerState<BuyerFormScreen> createState() => _BuyerFormScreenState();
}

class _BuyerFormScreenState extends ConsumerState<BuyerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  BuyerType _type = BuyerType.factory;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    final id = await repo.addBuyer(
      Buyer(
        id: '',
        type: _type,
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        address: _address.text.trim(),
      ),
    );
    if (mounted) context.pushReplacement('/buyers/$id');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(S.addBuyer)),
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
            validator: (v) =>
                (v ?? '').trim().isEmpty ? S.fieldRequired : null,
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
