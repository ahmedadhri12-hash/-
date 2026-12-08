import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/firestore_paths.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';
import '../widgets/stat_card.dart';
import 'photo_capture.dart';

/// Horizontal strip of a party's (or truck's) voucher photos: thumbnails only,
/// newest first, plus the add button. Cancelled photos stay, greyed and tagged.
class PhotoStrip extends ConsumerWidget {
  const PhotoStrip({
    super.key,
    required this.partyType,
    required this.partyId,
    this.movementId,
  });

  final PhotoPartyType partyType;
  final String partyId;
  final String? movementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photos =
        ref.watch(photosProvider((partyType, partyId, movementId))).value ??
        const <PhotoThumb>[];
    final isOwner = ref.watch(isOwnerProvider);
    return SectionCard(
      title: S.photosTitle,
      children: [
        if (photos.isEmpty)
          const Text(
            S.noPhotos,
            style: TextStyle(
              fontFamily: appFontFamily,
              fontSize: 16,
              color: AppColors.muted,
            ),
          )
        else
          SizedBox(
            height: 150,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final p in photos)
                  _Thumb(item: p, canCancel: isOwner && !p.photo.isCancelled),
              ],
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.add_a_photo),
          label: const Text(S.addPhoto),
          onPressed: () => addPhotoFlow(
            context,
            ref,
            partyType: partyType,
            partyId: partyId,
            movementId: movementId,
          ),
        ),
      ],
    );
  }
}

class _Thumb extends ConsumerWidget {
  const _Thumb({required this.item, required this.canCancel});

  final PhotoThumb item;
  final bool canCancel;

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: const Text(S.confirmCancelPhoto),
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
    if (!ok || !context.mounted) return;
    try {
      await ref.read(repoProvider)?.cancel(Paths.photos, item.photo.id, 1);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.writeFailed(describeWriteError(e)))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = item.photo;
    final cancelled = p.isCancelled;
    Widget image = Image.memory(
      item.thumb,
      key: ValueKey('photo_${p.id}'),
      width: 130,
      height: 100,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox(
        height: 100,
        width: 100,
        child: Icon(Icons.broken_image),
      ),
    );
    if (cancelled) {
      image = Opacity(
        key: ValueKey('photoGrey_${p.id}'),
        opacity: 0.35,
        child: image,
      );
    }
    const small = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 13,
      color: AppColors.muted,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: InkWell(
        onTap: () => context.push('/photos/${p.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(6), child: image),
            Text(formatDayMonth(p.date), style: small),
            if (cancelled)
              const Text(
                S.photoCancelledTag,
                style: TextStyle(
                  fontFamily: appFontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.negative,
                ),
              ),
            if (canCancel)
              InkWell(
                key: ValueKey('cancelPhoto_${p.id}'),
                onTap: () => _cancel(context, ref),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    S.cancelPhoto,
                    style: TextStyle(
                      fontFamily: appFontFamily,
                      fontSize: 13,
                      color: AppColors.negative,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
