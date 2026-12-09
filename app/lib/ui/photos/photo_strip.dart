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
class PhotoStrip extends ConsumerStatefulWidget {
  const PhotoStrip({
    super.key,
    required this.partyType,
    required this.partyId,
    this.movementId,
    this.title = S.photosTitle,
    this.ownerAddsOnly = false,
  });

  final PhotoPartyType partyType;
  final String partyId;
  final String? movementId;
  final String title;

  /// Only the owner gets the add button (box photos).
  final bool ownerAddsOnly;

  @override
  ConsumerState<PhotoStrip> createState() => _PhotoStripState();
}

class _PhotoStripState extends ConsumerState<PhotoStrip> {
  /// A capture/compress/save flow is running: further taps are ignored.
  bool _busy = false;

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await addPhotoFlow(
        context,
        ref,
        partyType: widget.partyType,
        partyId: widget.partyId,
        movementId: widget.movementId,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos =
        ref
            .watch(
              photosProvider((
                widget.partyType,
                widget.partyId,
                widget.movementId,
              )),
            )
            .value ??
        const <PhotoThumb>[];
    final isOwner = ref.watch(isOwnerProvider);
    return SectionCard(
      title: widget.title,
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
        if (isOwner || !widget.ownerAddsOnly) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.add_a_photo),
            label: const Text(S.addPhoto),
            onPressed: _busy ? null : _add,
          ),
        ],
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
