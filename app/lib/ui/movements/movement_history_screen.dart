import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/firestore_paths.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../widgets/stat_card.dart';
import 'movement_actions.dart';

final _historyProvider = StreamProvider.autoDispose
    .family<List<HistoryEntry>, String>((ref, id) {
      final repo = ref.watch(repoProvider);
      if (repo == null || !ref.watch(isOwnerProvider)) {
        return Stream.value(const []);
      }
      return repo.history(Paths.movements, id);
    });

/// Every version of a movement (owner only; the route redirects workers).
class MovementHistoryScreen extends ConsumerWidget {
  const MovementHistoryScreen({super.key, required this.movementId});

  final String movementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(_historyProvider(movementId));
    return Scaffold(
      appBar: AppBar(title: const Text(S.historyTitle)),
      body: entries.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(describeWriteError(e))),
        data: (list) => list.isEmpty
            ? const Center(child: Text(S.noHistory))
            : ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [for (final e in list) _VersionCard(e)],
              ),
      ),
    );
  }
}

class _VersionCard extends StatelessWidget {
  const _VersionCard(this.entry);

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final d = entry.data;
    final kind = MovementKind.values.asNameMap()[d['kind']];
    final gross = d['grossGrams'] as int?;
    final tare = d['tareGrams'] as int?;
    final at = entry.at;
    return SectionCard(
      title: S.versionN(entry.version),
      children: [
        if (at != null)
          LabelValueRow(
            label: '${at.day}/${at.month}/${at.year}',
            value:
                '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
          ),
        if (kind != null)
          LabelValueRow(label: kindLabel(kind), value: '${d['boxCount']}'),
        if (gross != null)
          LabelValueRow(label: S.grossKg, value: formatKg(gross)),
        if (tare != null) LabelValueRow(label: S.tareKg, value: formatKg(tare)),
        if (d['variety'] != null)
          LabelValueRow(label: S.varietyField, value: '${d['variety']}'),
        if ((d['note'] as String?)?.isNotEmpty ?? false)
          LabelValueRow(label: S.noteField, value: '${d['note']}'),
        if (d['status'] == 'cancelled')
          const Text(
            S.cancelledTag,
            style: TextStyle(
              fontFamily: appFontFamily,
              fontWeight: FontWeight.w700,
              color: AppColors.negative,
            ),
          ),
      ],
    );
  }
}
