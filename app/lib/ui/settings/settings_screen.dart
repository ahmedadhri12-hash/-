import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/auth_service.dart';
import '../../data/providers.dart';
import '../../data/signature_store.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';

import 'package:go_router/go_router.dart';

import '../format.dart';
import '../founder_credit.dart';
import '../widgets/date_field.dart';
import 'signature_screen.dart';

/// Settings. The owner gets seasons, agency name, overdue days, the pickers'
/// lists and workers; everyone gets About and sign out.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(isOwnerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(S.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (isOwner) ...const [
            _SeasonSection(),
            _AgencySection(),
            _SignatureSection(),
            _ListSection.varieties(),
            _ListSection.categories(),
            WorkersSection(),
          ],
          const _AboutSection(),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.logout),
            label: const Text(S.signOut),
            onPressed: () => ref.read(authServiceProvider).signOut(),
          ),
        ],
      ),
    );
  }
}

TextStyle? _sectionTitle(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w800);

void _saveFailed(BuildContext context, Object e) {
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(S.writeFailed(describeWriteError(e)))));
}

AppSettings _settings(WidgetRef ref) =>
    ref.watch(sessionProvider.select((s) => s.settings)) ?? const AppSettings();

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.aboutSection, style: _sectionTitle(context)),
          const SizedBox(height: 12),
          const FounderCredit(),
        ],
      ),
    ),
  );
}

class _SeasonSection extends ConsumerWidget {
  const _SeasonSection();

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    final picked = await showDialog<(String, DateTime)>(
      context: context,
      builder: (_) => _NewSeasonDialog(
        activeStart: ref.read(activeSeasonProvider).value?.startDate,
      ),
    );
    if (picked == null || !context.mounted) return;
    final (name, startDate) = picked;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.startNewSeason),
        content: Text(
          S.startSeasonConfirm(
            name,
            '${formatDayMonth(startDate)}/${startDate.year}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(S.startNewSeason),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await repo.startSeason(name: name, startDate: startDate);
    } catch (e) {
      if (context.mounted) _saveFailed(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final season = ref.watch(activeSeasonProvider).value;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(S.seasonSection, style: _sectionTitle(context)),
            if (season != null && season.name.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(S.currentSeason),
                subtitle: Text(
                  '${season.name} · '
                  '${formatDayMonth(season.startDate)}/${season.startDate.year}',
                ),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => _start(context, ref),
              child: const Text(S.startNewSeason),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('fullExport'),
              icon: const Icon(Icons.download),
              label: const Text(S.fullExport),
              onPressed: () => context.push('/export'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewSeasonDialog extends StatefulWidget {
  const _NewSeasonDialog({this.activeStart});

  /// Start of the active season: the new one must start after it, otherwise
  /// the season ranges would overlap.
  final DateTime? activeStart;

  @override
  State<_NewSeasonDialog> createState() => _NewSeasonDialogState();
}

class _NewSeasonDialogState extends State<_NewSeasonDialog> {
  final _name = TextEditingController(text: S.seasonName(DateTime.now().year));
  DateTime _start = DateTime.now();
  bool _showError = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _tooEarly {
    final a = widget.activeStart;
    if (a == null) return false;
    final day = DateTime(_start.year, _start.month, _start.day);
    return !day.isAfter(DateTime(a.year, a.month, a.day));
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty || _tooEarly) {
      setState(() => _showError = true);
      return;
    }
    Navigator.pop(context, (
      name,
      DateTime(_start.year, _start.month, _start.day),
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text(S.startNewSeason),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('seasonName'),
            controller: _name,
            decoration: InputDecoration(
              labelText: S.seasonNameLabel,
              errorText: _showError ? S.fieldRequired : null,
            ),
          ),
          const SizedBox(height: 12),
          DateField(
            label: S.seasonStartLabel,
            value: _start,
            onChanged: (d) => setState(() => _start = d),
          ),
          if (_showError && _tooEarly)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                S.seasonStartTooEarly(
                  '${formatDayMonth(widget.activeStart!)}/'
                  '${widget.activeStart!.year}',
                ),
                key: const Key('seasonStartError'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text(S.cancel),
      ),
      FilledButton(onPressed: _submit, child: const Text(S.save)),
    ],
  );
}

/// A text field with its own save button.
class _SaveRow extends StatefulWidget {
  const _SaveRow({
    required this.fieldKey,
    required this.saveKey,
    required this.label,
    required this.initial,
    required this.onSave,
    this.numeric = false,
    this.validate,
  });

  final Key fieldKey;
  final Key saveKey;
  final String label;
  final String initial;
  final bool numeric;

  /// Error text, or null when [value] is fine.
  final String? Function(String value)? validate;
  final Future<void> Function(String value) onSave;

  @override
  State<_SaveRow> createState() => _SaveRowState();
}

class _SaveRowState extends State<_SaveRow> {
  late final _c = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final err = widget.validate?.call(_c.text.trim());
    setState(() => _error = err);
    if (err != null) return;
    try {
      await widget.onSave(_c.text.trim());
    } catch (e) {
      if (mounted) _saveFailed(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            key: widget.fieldKey,
            controller: _c,
            keyboardType: widget.numeric ? TextInputType.number : null,
            inputFormatters: widget.numeric
                ? [FilteringTextInputFormatter.digitsOnly]
                : null,
            decoration: InputDecoration(
              labelText: widget.label,
              errorText: _error,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: FilledButton(
            key: widget.saveKey,
            onPressed: _save,
            child: const Text(S.save),
          ),
        ),
      ],
    ),
  );
}

/// "Ma signature": the owner's signature on vouchers printed from this phone.
class _SignatureSection extends ConsumerWidget {
  const _SignatureSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final png = ref.watch(savedSignatureProvider).value;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (png != null) ...[
              SignatureOnVoucher(png: png),
              const SizedBox(height: 8),
            ],
            FilledButton.tonalIcon(
              key: const Key('maSignature'),
              icon: const Icon(Icons.draw),
              label: const Text(S.signatureTitle),
              onPressed: () => context.push('/settings/signature'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AgencySection extends ConsumerWidget {
  const _AgencySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = _settings(ref);
    final repo = ref.read(repoProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SaveRow(
              fieldKey: const Key('agencyName'),
              saveKey: const Key('saveAgencyName'),
              label: S.agencyNameLabel,
              initial: settings.agencyName,
              onSave: (v) => repo!.setAgencyName(v),
            ),
            _SaveRow(
              fieldKey: const Key('overdueDays'),
              saveKey: const Key('saveOverdueDays'),
              label: S.overdueDaysLabel,
              initial: '${settings.overdueDays}',
              numeric: true,
              validate: (v) =>
                  (int.tryParse(v) ?? 0) >= 1 ? null : S.overdueDaysInvalid,
              onSave: (v) => repo!.setOverdueDays(int.parse(v)),
            ),
            _SaveRow(
              fieldKey: const Key('ownBoxes'),
              saveKey: const Key('saveOwnBoxes'),
              label: S.ownBoxesLabel,
              initial: '${settings.ownBoxes}',
              numeric: true,
              validate: (v) =>
                  (int.tryParse(v.trim()) ?? -1) >= 0 ? null : S.numberBad,
              onSave: (v) => repo!.setOwnBoxes(int.parse(v.trim())),
            ),
            _SaveRow(
              fieldKey: const Key('dayHours'),
              saveKey: const Key('saveDayHours'),
              label: S.dayHoursLabel,
              initial: '${settings.dayHours}',
              numeric: true,
              validate: (v) {
                final n = int.tryParse(v.trim()) ?? 0;
                return n >= 1 && n <= 24 ? null : S.dayHoursInvalid;
              },
              onSave: (v) => repo!.setDayHours(int.parse(v.trim())),
            ),
          ],
        ),
      ),
    );
  }
}

/// Varieties or expense categories: add only; hide/show instead of removing.
class _ListSection extends ConsumerWidget {
  const _ListSection.varieties()
    : title = S.varietiesSection,
      keySuffix = 'Variety';
  const _ListSection.categories()
    : title = S.expenseCategoriesSection,
      keySuffix = 'Category';

  final String title;
  final String keySuffix;

  bool get _isVariety => keySuffix == 'Variety';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = _settings(ref);
    final repo = ref.read(repoProvider);
    final items = _isVariety ? settings.varieties : settings.expenseCategories;
    final hidden = _isVariety
        ? settings.hiddenVarieties
        : settings.hiddenExpenseCategories;

    Future<void> run(Future<void> Function() write) async {
      try {
        await write();
      } catch (e) {
        if (context.mounted) _saveFailed(context, e);
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: _sectionTitle(context)),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  item,
                  style: hidden.contains(item)
                      ? const TextStyle(color: AppColors.muted)
                      : null,
                ),
                subtitle: hidden.contains(item)
                    ? const Text(S.hiddenItem)
                    : null,
                trailing: TextButton(
                  key: Key('toggle$keySuffix-$item'),
                  onPressed: () => run(
                    () => _isVariety
                        ? repo!.setVarietyHidden(
                            item,
                            hidden: !hidden.contains(item),
                          )
                        : repo!.setExpenseCategoryHidden(
                            item,
                            hidden: !hidden.contains(item),
                          ),
                  ),
                  child: Text(hidden.contains(item) ? S.showItem : S.hideItem),
                ),
              ),
            _AddItemRow(
              fieldKey: Key('new$keySuffix'),
              addKey: Key('add$keySuffix'),
              onAdd: (v) => run(
                () => _isVariety
                    ? repo!.addVariety(v)
                    : repo!.addExpenseCategory(v),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddItemRow extends StatefulWidget {
  const _AddItemRow({
    required this.fieldKey,
    required this.addKey,
    required this.onAdd,
  });

  final Key fieldKey;
  final Key addKey;
  final Future<void> Function(String value) onAdd;

  @override
  State<_AddItemRow> createState() => _AddItemRowState();
}

class _AddItemRowState extends State<_AddItemRow> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final v = _c.text.trim();
    if (v.isEmpty) return;
    _c.clear();
    await widget.onAdd(v);
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          key: widget.fieldKey,
          controller: _c,
          decoration: const InputDecoration(labelText: S.newItemLabel),
        ),
      ),
      const SizedBox(width: 8),
      FilledButton(
        key: widget.addKey,
        onPressed: _add,
        child: const Text(S.addItem),
      ),
    ],
  );
}

class WorkersSection extends ConsumerWidget {
  const WorkersSection({super.key});

  Future<void> _deactivate(
    BuildContext context,
    WidgetRef ref,
    AppUser w,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(w.displayName),
        content: const Text(S.deactivateWorkerConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(S.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(S.deactivateWorker),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(authServiceProvider).deactivateWorker(w.uid);
    } on AuthFailure catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workers = ref.watch(workersProvider).value ?? const <AppUser>[];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              S.workersSection,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (workers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(S.noWorkers),
              ),
            for (final w in workers)
              ListTile(
                title: Text(w.displayName),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      w.active
                          ? w.username
                          : '${w.username} · ${S.workerInactive}',
                    ),
                    if (w.active)
                      FilterChip(
                        key: ValueKey('chief:${w.uid}'),
                        label: const Text(S.chiefRole),
                        selected: w.role == Role.chief,
                        onSelected: (on) =>
                            ref.read(repoProvider)?.setChief(w.uid, on),
                      ),
                  ],
                ),
                trailing: w.active
                    ? TextButton(
                        onPressed: () => _deactivate(context, ref, w),
                        child: const Text(
                          S.deactivateWorker,
                          style: TextStyle(color: AppColors.negative),
                        ),
                      )
                    : null,
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const _AddWorkerDialog(),
              ),
              child: const Text(S.addWorker),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddWorkerDialog extends ConsumerStatefulWidget {
  const _AddWorkerDialog();

  @override
  ConsumerState<_AddWorkerDialog> createState() => _AddWorkerDialogState();
}

class _AddWorkerDialogState extends ConsumerState<_AddWorkerDialog> {
  final _displayName = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _displayName.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authServiceProvider)
          .createWorker(_username.text, _password.text, _displayName.text);
      if (mounted) Navigator.pop(context);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(S.addWorker),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _displayName,
              decoration: const InputDecoration(labelText: S.displayName),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _username,
              decoration: const InputDecoration(labelText: S.username),
              autocorrect: false,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              decoration: const InputDecoration(labelText: S.password),
              obscureText: true,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text(S.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text(S.save),
        ),
      ],
    );
  }
}
