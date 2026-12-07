import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/auth_service.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';

/// Settings. Only the workers section exists so far (owner only); the other
/// sections arrive with later tasks.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(isOwnerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(S.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [if (isOwner) const WorkersSection()],
      ),
    );
  }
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
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (workers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(S.noWorkers),
              ),
            for (final w in workers)
              ListTile(
                title: Text(w.displayName),
                subtitle: Text(
                  w.active ? w.username : '${w.username} · ${S.workerInactive}',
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
