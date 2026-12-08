import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';

typedef _Loaded = ({Photo? photo, Uint8List? jpeg});

/// Loaded only when a photo is opened: photoData/{id} is never read by lists.
final _photoProvider = FutureProvider.autoDispose.family<_Loaded, String>((
  ref,
  id,
) async {
  final repo = ref.watch(repoProvider);
  if (repo == null) return (photo: null, jpeg: null);
  final results = await Future.wait([repo.photo(id), repo.photoJpeg(id)]);
  return (photo: results[0] as Photo?, jpeg: results[1] as Uint8List?);
});

const _style = TextStyle(
  fontFamily: appFontFamily,
  fontSize: 16,
  color: AppColors.ink,
);

class PhotoViewerScreen extends ConsumerWidget {
  const PhotoViewerScreen({super.key, required this.photoId});

  final String photoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(_photoProvider(photoId));
    return Scaffold(
      appBar: AppBar(title: const Text(S.photosTitle)),
      body: loaded.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text(S.photoUnavailable)),
        data: (d) {
          final jpeg = d.jpeg;
          if (jpeg == null || jpeg.isEmpty) {
            return const Center(child: Text(S.photoUnavailable));
          }
          final p = d.photo;
          return Column(
            children: [
              Expanded(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(
                      jpeg,
                      key: const Key('photoFull'),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              if (p != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(
                        '${formatDayMonth(p.date)}/${p.date.year}',
                        style: _style,
                      ),
                      if (p.note.isNotEmpty) Text(p.note, style: _style),
                      if (p.isCancelled)
                        const Text(S.photoCancelledTag, style: _style),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
