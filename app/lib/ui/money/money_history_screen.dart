import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../widgets/stat_card.dart';

final _historyProvider = StreamProvider.autoDispose
    .family<List<HistoryEntry>, (String, String)>((ref, key) {
      final repo = ref.watch(repoProvider);
      if (repo == null || !ref.watch(isOwnerProvider)) {
        return Stream.value(const []);
      }
      return repo.history(key.$1, key.$2);
    });

/// Every version of a payment or expense (owner only; the route redirects
/// workers).
class MoneyHistoryScreen extends ConsumerWidget {
  const MoneyHistoryScreen({
    super.key,
    required this.collection,
    required this.docId,
  });

  final String collection;
  final String docId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(_historyProvider((collection, docId)));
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
    final amount = d['amountMillimes'] as int?;
    final date = d['date'] as DateTime?;
    return SectionCard(
      title: S.versionN(entry.version),
      children: [
        if (d['category'] != null)
          LabelValueRow(label: S.expenseCategory, value: '${d['category']}'),
        if (amount != null)
          LabelValueRow(label: S.amountField, value: formatMoney(amount)),
        if (date != null)
          LabelValueRow(
            label: S.dateField,
            value: '${date.day}/${date.month}/${date.year}',
          ),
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
