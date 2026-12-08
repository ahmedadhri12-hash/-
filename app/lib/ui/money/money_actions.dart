// Rows of payments and expenses with the owner's تصليح / إلغاء / السجل menu.
// Money is owner-only: these widgets are only built inside owner branches.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/firestore_paths.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';

/// تصليح / إلغاء (while active) / السجل for one payment or expense. Editing
/// and cancelling are versioned writes; nothing is deleted.
class MoneyMenu extends ConsumerWidget {
  const MoneyMenu({
    super.key,
    required this.collection,
    required this.id,
    required this.cancelled,
    required this.fixLocation,
  });

  final String collection;
  final String id;
  final bool cancelled;
  final String fixLocation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (v) async {
        switch (v) {
          case 'fix':
            context.push(fixLocation);
          case 'cancel':
            if (await _confirm(context) && context.mounted) {
              await _cancel(context, ref);
            }
          case 'history':
            context.push('/money/$collection/$id/history');
        }
      },
      itemBuilder: (_) => [
        if (!cancelled) ...const [
          PopupMenuItem(value: 'fix', child: Text(S.fix)),
          PopupMenuItem(value: 'cancel', child: Text(S.cancel)),
        ],
        const PopupMenuItem(value: 'history', child: Text(S.historyAction)),
      ],
    );
  }

  Future<bool> _confirm(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: const Text(S.confirmCancelMoney),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(S.no),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text(S.yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(repoProvider);
    if (repo == null) return;
    try {
      // The new version is the stored one + 1; the models carry no version.
      await repo.cancel(collection, id, 0);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
        );
      }
    }
  }
}

/// Title, optional subtitle and amount on one row; cancelled rows stay listed,
/// struck through and tagged.
class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.rowKey,
    required this.title,
    required this.subtitle,
    required this.amountMillimes,
    required this.cancelled,
    required this.menu,
  });

  final Key rowKey;
  final String title;
  final String subtitle;
  final int amountMillimes;
  final bool cancelled;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
    final color = cancelled ? AppColors.muted : AppColors.ink;
    final decoration = cancelled ? TextDecoration.lineThrough : null;
    return Row(
      key: rowKey,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$title${cancelled ? ' · ${S.cancelledTag}' : ''}',
                  style: TextStyle(
                    fontFamily: appFontFamily,
                    fontSize: 16,
                    color: color,
                    decoration: decoration,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontFamily: appFontFamily,
                      fontSize: 14,
                      color: AppColors.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Text(
          formatMoney(amountMillimes),
          style: TextStyle(
            fontFamily: appFontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: color,
            decoration: decoration,
          ),
        ),
        menu,
      ],
    );
  }
}

class PaymentTile extends StatelessWidget {
  const PaymentTile({super.key, required this.payment});

  final Payment payment;

  @override
  Widget build(BuildContext context) {
    final p = payment;
    return _MoneyRow(
      rowKey: const Key('paymentRow'),
      title: formatDayMonth(p.date),
      subtitle: p.note,
      amountMillimes: p.amountMillimes,
      cancelled: p.isCancelled,
      menu: MoneyMenu(
        collection: Paths.payments,
        id: p.id,
        cancelled: p.isCancelled,
        fixLocation: '/money/payments/new?edit=${p.id}',
      ),
    );
  }
}

class ExpenseTile extends StatelessWidget {
  const ExpenseTile({super.key, required this.expense, this.truckPlate});

  final Expense expense;

  /// Plate of the linked truck, when there is one.
  final String? truckPlate;

  @override
  Widget build(BuildContext context) {
    final e = expense;
    return _MoneyRow(
      rowKey: const Key('expenseRow'),
      title: '${e.category} · ${formatDayMonth(e.date)}',
      subtitle: [
        if (truckPlate != null) '${S.kindShipment}: $truckPlate',
        if (e.note.isNotEmpty) e.note,
      ].join(' · '),
      amountMillimes: e.amountMillimes,
      cancelled: e.isCancelled,
      menu: MoneyMenu(
        collection: Paths.expenses,
        id: e.id,
        cancelled: e.isCancelled,
        fixLocation: '/money/expenses/new?edit=${e.id}',
      ),
    );
  }
}
