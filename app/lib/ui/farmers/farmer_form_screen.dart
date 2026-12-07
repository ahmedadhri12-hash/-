import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';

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

class FarmerFormScreen extends ConsumerStatefulWidget {
  const FarmerFormScreen({super.key});

  @override
  ConsumerState<FarmerFormScreen> createState() => _FarmerFormScreenState();
}

class _FarmerFormScreenState extends ConsumerState<FarmerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _prefilled = false;
  bool _saving = false;
  int? _rejectedNumber;

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  int? _parsedNumber(String? v) {
    final d = parseNumber(v ?? '');
    return d == null || d != d.truncate() || d < 1 ? null : d.toInt();
  }

  String? _validateNumber(String? v) {
    final n = _parsedNumber(v);
    if (n == null) return S.numberInvalid;
    final owners = ref.read(numberOwnersProvider).value ?? const <int, String>{};
    final farmers = ref.read(farmersProvider).value ?? const <Farmer>[];
    if (n == _rejectedNumber ||
        owners.containsKey(n) ||
        farmers.any((f) => f.number == n)) {
      return S.numberTaken;
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      final id = await repo.addFarmer(
        number: _parsedNumber(_number.text)!,
        name: _name.text.trim(),
        phone: _phone.text.trim(),
      );
      if (mounted) context.pushReplacement('/farmers/$id');
    } on DuplicateFarmerNumber catch (e) {
      _rejectedNumber = e.number;
      if (mounted) {
        setState(() => _saving = false);
        _formKey.currentState!.validate();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final farmersAsync = ref.watch(farmersProvider);
    final ownersAsync = ref.watch(numberOwnersProvider);
    // Prefill once, when both lists have loaded (not with an empty first frame).
    if (!_prefilled && farmersAsync.hasValue && ownersAsync.hasValue) {
      _number.text = suggestNextNumber(
        farmersAsync.requireValue,
        ownersAsync.requireValue.keys,
      ).toString();
      _prefilled = true;
    }
    return Scaffold(
      appBar: AppBar(title: const Text(S.addFarmer)),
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
