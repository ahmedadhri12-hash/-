// Shared bits of movement entry: kind labels, who may change a movement, the
// per-row تصليح / إلغاء / السجل menu, and last-used defaults for the forms.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/firestore_paths.dart';
import '../../data/providers.dart';
import '../../domain/box_balances.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../export/export_actions.dart';
import '../format.dart';

String kindLabel(MovementKind k) => switch (k) {
  MovementKind.factoryBoxesIn => S.kindFactoryBoxesIn,
  MovementKind.factoryBoxesReturn => S.kindFactoryBoxesReturn,
  MovementKind.farmerBoxesOut => S.kindFarmerBoxesOut,
  MovementKind.farmerEmptyReturn => S.kindFarmerEmptyReturn,
  MovementKind.boxesLost => S.kindBoxesLost,
  MovementKind.delivery => S.kindDelivery,
  MovementKind.shipment => S.kindShipment,
};

/// Calendar day in Tunisia (UTC+1, no DST), matching the security rules.
(int, int, int) tunisiaDay(DateTime d) {
  final t = d.toUtc().add(const Duration(hours: 1));
  return (t.year, t.month, t.day);
}

/// Owner: any active movement. Worker: own movements created on the same
/// Tunisia day, by the server createdAt like the rules (date only while
/// createdAt is still pending).
bool canModifyMovement(
  Movement m, {
  required bool isOwner,
  required String uid,
  required DateTime now,
}) {
  if (m.isCancelled) return false;
  if (isOwner) return true;
  return m.createdBy == uid &&
      tunisiaDay(m.createdAt ?? m.date) == tunisiaDay(now);
}

/// Most recently used factory (box owner) among the movements, or null.
String? lastUsedFactoryId(
  Iterable<Movement> movements,
  Iterable<Buyer> buyers,
) {
  final factories = {for (final b in boxOwnerBuyers(buyers, movements)) b.id};
  final used =
      movements
          .where((m) => !m.isCancelled && factories.contains(m.buyerId))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
  return used.firstOrNull?.buyerId;
}

String editLocation(Movement m) => switch (m.kind) {
  MovementKind.delivery => '/delivery/new?edit=${m.id}',
  MovementKind.shipment => '/truck/new?edit=${m.id}',
  _ => '/boxes/new?kind=${m.kind.name}&edit=${m.id}',
};

/// Menu with تصليح / إلغاء (when permitted) and السجل (owner). Renders nothing
/// when no action is available.
class MovementActions extends ConsumerWidget {
  const MovementActions({super.key, required this.movement});

  final Movement movement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(isOwnerProvider);
    final uid = ref.watch(sessionProvider.select((s) => s.user?.uid)) ?? '';
    final canModify = canModifyMovement(
      movement,
      isOwner: isOwner,
      uid: uid,
      now: DateTime.now(),
    );
    final canShare = movement.kind != MovementKind.boxesLost;
    if (!canModify && !isOwner && !canShare) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (v) async {
        switch (v) {
          case 'fix':
            context.push(editLocation(movement));
          case 'cancel':
            if (await _confirm(context) && context.mounted) {
              await _cancel(context, ref);
            }
          case 'history':
            context.push('/movements/${movement.id}/history');
          case 'receipt':
            await switch (movement.kind) {
              MovementKind.delivery => shareDeliveryReceipt(
                context,
                ref,
                movement,
              ),
              MovementKind.shipment => shareTruckInvoice(
                context,
                ref,
                movement,
              ),
              _ => shareBoxVoucher(context, ref, movement),
            };
        }
      },
      itemBuilder: (_) => [
        if (canModify) const PopupMenuItem(value: 'fix', child: Text(S.fix)),
        if (canModify)
          const PopupMenuItem(value: 'cancel', child: Text(S.cancel)),
        if (canShare)
          const PopupMenuItem(value: 'receipt', child: Text(S.shareReceipt)),
        if (isOwner)
          const PopupMenuItem(value: 'history', child: Text(S.historyAction)),
      ],
    );
  }

  Future<bool> _confirm(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: const Text(S.confirmCancelMovement),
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
      await repo.cancel(Paths.movements, movement.id, movement.version);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
        );
      }
    }
  }
}

/// One box movement row: kind, count, date; cancelled ones stay listed (struck
/// through, tagged) but are excluded from the balances elsewhere.
class BoxMovementTile extends StatelessWidget {
  const BoxMovementTile({super.key, required this.movement});

  final Movement movement;

  @override
  Widget build(BuildContext context) {
    final m = movement;
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              '${kindLabel(m.kind)} · ${S.boxesCount(m.boxCount)} · ${formatDayMonth(m.date)}'
              '${m.isCancelled ? ' · ${S.cancelledTag}' : ''}',
              style: TextStyle(
                fontFamily: appFontFamily,
                fontSize: 16,
                color: m.isCancelled ? AppColors.muted : AppColors.ink,
                decoration: m.isCancelled ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ),
        MovementActions(movement: m),
      ],
    );
  }
}
