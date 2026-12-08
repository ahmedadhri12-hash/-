import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../format.dart';
import '../../theme.dart';
import '../widgets/date_field.dart';
import '../widgets/number_field.dart';
import '../widgets/picker_field.dart';

// Picker sentinels (not real categories / truck ids).
const _addCategoryItem = '\u0000add';
const _noTruckItem = '';

/// Plate and date of a truck, for pickers and rows.
String truckLabel(Movement t, Iterable<Buyer> buyers) {
  final buyer = buyers.where((b) => b.id == t.buyerId).firstOrNull;
  return [
    formatDayMonth(t.date),
    t.truck?.plate ?? '',
    buyer?.name ?? '',
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// An expense: category (settings list, new ones are added to the settings),
/// amount, date, note and an optional truck it belongs to. With [editId] it
/// corrects a saved expense (new version). Owner only.
class ExpenseFormScreen extends ConsumerStatefulWidget {
  const ExpenseFormScreen({super.key, this.editId});

  final String? editId;

  @override
  ConsumerState<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends ConsumerState<ExpenseFormScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  String? _category;
  String _truckId = _noTruckItem;
  bool _initialized = false;
  bool _showErrors = false;
  bool _saving = false;

  bool get _editing => widget.editId != null;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _millimes {
    final m = parseDinarsToMillimes(_amount.text);
    return m == null || m <= 0 ? null : m;
  }

  String? get _amountError {
    if (!_showErrors || _millimes != null) return null;
    final t = _amount.text.trim();
    if (t.isEmpty) return S.fieldRequired;
    return parseDinarsToMillimes(t) == null
        ? S.numberBad
        : S.amountMustBePositive;
  }

  void _snack(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
    );
  }

  Future<void> _addCategory() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NewCategoryDialog(),
    );
    if (name == null || name.isEmpty) return;
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    try {
      await repo.addExpenseCategory(name);
    } catch (e) {
      _snack(e);
      return;
    }
    if (mounted) setState(() => _category = name);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _showErrors = true);
    final amount = _millimes;
    final repo = ref.read(repoProvider);
    if (amount == null || _category == null || repo == null) return;
    setState(() => _saving = true);
    final expense = Expense(
      id: widget.editId ?? '',
      category: _category!,
      amountMillimes: amount,
      date: _date,
      note: _note.text.trim(),
      truckMovementId: _truckId == _noTruckItem ? null : _truckId,
      seasonId: '',
    );
    try {
      if (_editing) {
        await repo.updateExpense(expense);
      } else {
        await repo.addExpense(expense);
      }
    } catch (e) {
      _snack(e);
      if (mounted) setState(() => _saving = false);
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    context.canPop() ? context.pop() : context.go('/money/expenses');
  }

  @override
  Widget build(BuildContext context) {
    final settingsA = ref.watch(settingsProvider);
    final expensesA = ref.watch(expensesProvider);
    final movementsA = ref.watch(movementsProvider);
    final buyersA = ref.watch(buyersProvider);
    final title = Text(_editing ? S.editExpense : S.newExpense);
    final existing = _editing
        ? (expensesA.value ?? const <Expense>[])
              .where((e) => e.id == widget.editId)
              .firstOrNull
        : null;
    if (!settingsA.hasValue ||
        (_editing && (existing == null || existing.isCancelled))) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: Center(
          child: _editing && expensesA.hasValue && settingsA.hasValue
              ? const Text(S.movementNotAllowed)
              : const CircularProgressIndicator(),
        ),
      );
    }
    if (!_initialized) {
      _initialized = true;
      if (existing != null) {
        _category = existing.category;
        _amount.text = dinarsText(existing.amountMillimes);
        _note.text = existing.note;
        _date = existing.date;
        _truckId = existing.truckMovementId ?? _noTruckItem;
      }
    }
    final categories = {
      ...settingsA.requireValue.activeExpenseCategories,
      ?_category,
    }.toList();
    final buyers = buyersA.value ?? const <Buyer>[];
    final trucks =
        (movementsA.value ?? const <Movement>[])
            .where(
              (m) =>
                  m.kind == MovementKind.shipment &&
                  (!m.isCancelled || m.id == _truckId),
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final recent = [
      ...trucks.take(20),
      ...trucks.skip(20).where((t) => t.id == _truckId),
    ];
    String truckName(String id) => id == _noTruckItem
        ? S.noTruckLink
        : truckLabel(recent.firstWhere((t) => t.id == id), buyers);

    return Scaffold(
      appBar: AppBar(title: title),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerField<String>(
              key: const Key('category'),
              label: S.expenseCategory,
              items: [...categories, _addCategoryItem],
              labelOf: (c) => c == _addCategoryItem ? S.addCategory : c,
              value: _category,
              errorText: _showErrors && _category == null
                  ? S.fieldRequired
                  : null,
              onChanged: (c) {
                if (c == _addCategoryItem) {
                  _addCategory();
                } else {
                  setState(() => _category = c);
                }
              },
            ),
            const SizedBox(height: 12),
            NumberField(
              key: const Key('amount'),
              controller: _amount,
              label: S.amountField,
              errorText: _amountError,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            DateField(
              key: const Key('date'),
              label: S.dateField,
              value: _date,
              onChanged: (d) => setState(() => _date = d),
            ),
            const SizedBox(height: 12),
            PickerField<String>(
              key: const Key('truck'),
              label: S.truckLinkField,
              items: [_noTruckItem, ...recent.map((t) => t.id)],
              labelOf: truckName,
              value: _truckId,
              onChanged: (id) => setState(() => _truckId = id),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('note'),
              controller: _note,
              style: inputTextStyle,
              decoration: const InputDecoration(labelText: S.noteField),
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

class _NewCategoryDialog extends StatefulWidget {
  const _NewCategoryDialog();

  @override
  State<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends State<_NewCategoryDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text(S.addCategory),
    content: TextField(
      key: const Key('newCategory'),
      controller: _name,
      autofocus: true,
      style: inputTextStyle,
      decoration: const InputDecoration(labelText: S.newCategoryField),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text(S.cancel),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(_name.text.trim()),
        child: const Text(S.save),
      ),
    ],
  );
}
