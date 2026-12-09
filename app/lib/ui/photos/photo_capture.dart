// Voucher photos: compression (pure Dart, off the UI thread), the picker and
// the note + date dialog that follows a capture.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../widgets/date_field.dart';

/// Firestore rule: photoData.jpeg must be smaller than this.
const maxPhotoBytes = 900 * 1024;

const _uploadSide = 1280;
const _thumbSide = 240;

/// Even at the lowest quality the image does not fit.
class PhotoTooLarge implements Exception {
  const PhotoTooLarge();
  @override
  String toString() => 'PhotoTooLarge';
}

/// The bytes could not be decoded as an image.
class PhotoUnreadable implements Exception {
  const PhotoUnreadable();
  @override
  String toString() => 'PhotoUnreadable';
}

img.Image _decode(Uint8List raw) {
  final decoded = img.decodeImage(raw);
  if (decoded == null) throw const PhotoUnreadable();
  return img.bakeOrientation(decoded);
}

/// Longest side at most [side] (never enlarged).
img.Image _fit(img.Image im, int side) {
  if (im.width <= side && im.height <= side) return im;
  return im.width >= im.height
      ? img.copyResize(
          im,
          width: side,
          interpolation: img.Interpolation.average,
        )
      : img.copyResize(
          im,
          height: side,
          interpolation: img.Interpolation.average,
        );
}

Uint8List _compress((Uint8List, int) args) {
  final im = _fit(_decode(args.$1), _uploadSide);
  for (var q = 70; q >= 30; q -= 10) {
    final out = img.encodeJpg(im, quality: q);
    if (out.length < args.$2) return out;
  }
  throw const PhotoTooLarge();
}

Uint8List _thumb(Uint8List raw) =>
    img.encodeJpg(_fit(_decode(raw), _thumbSide), quality: 60);

/// JPEG with longest side 1280 px, quality 70, lowered by 10 (down to 30) until
/// it is smaller than [maxBytes]; otherwise [PhotoTooLarge].
Future<Uint8List> compressForUpload(
  Uint8List raw, {
  int maxBytes = maxPhotoBytes,
}) => compute(_compress, (raw, maxBytes));

/// JPEG thumbnail, longest side 240 px, quality 60.
Future<Uint8List> makeThumb(Uint8List raw) => compute(_thumb, raw);

typedef PhotoPicker = Future<Uint8List?> Function(ImageSource source);

Future<Uint8List?> _pickWithImagePicker(ImageSource source) async {
  final file = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2560,
    maxHeight: 2560,
  );
  return file?.readAsBytes();
}

/// Overridable so tests need no camera.
final photoPickerProvider = Provider<PhotoPicker>((_) => _pickWithImagePicker);

class _NoteAndDate {
  const _NoteAndDate(this.note, this.date);
  final String note;
  final DateTime date;
}

Future<_NoteAndDate?> _askNoteAndDate(BuildContext context) =>
    showDialog<_NoteAndDate>(
      context: context,
      builder: (_) => const _NoteDateDialog(),
    );

class _NoteDateDialog extends StatefulWidget {
  const _NoteDateDialog();

  @override
  State<_NoteDateDialog> createState() => _NoteDateDialogState();
}

class _NoteDateDialogState extends State<_NoteDateDialog> {
  final _note = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('photoNote'),
          controller: _note,
          decoration: const InputDecoration(labelText: S.photoNoteField),
        ),
        const SizedBox(height: 12),
        DateField(
          label: S.dateField,
          value: _date,
          onChanged: (d) => setState(() => _date = d),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text(S.cancel),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.of(context).pop(_NoteAndDate(_note.text.trim(), _date)),
        child: const Text(S.save),
      ),
    ],
  );
}

/// Source choice, capture, note + date, then one offline-first batch write.
Future<void> addPhotoFlow(
  BuildContext context,
  WidgetRef ref, {
  required PhotoPartyType partyType,
  required String partyId,
  String? movementId,
}) async {
  // Everything taken from context/ref happens here, before any await: the
  // widget may be gone by the time the compression ends, the photo must not.
  final messenger = ScaffoldMessenger.of(context);
  final repo = ref.read(repoProvider);
  final picker = ref.read(photoPickerProvider);
  void fail(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  final source = await askPhotoSource(context);
  if (source == null || !context.mounted) return;
  if (repo == null) {
    fail(S.writeFailed(S.notSignedIn));
    return;
  }
  await _captureAndSave(
    context,
    picker,
    fail,
    repo,
    source,
    partyType: partyType,
    partyId: partyId,
    movementId: movementId,
  );
}

/// Camera or gallery, from a bottom sheet; null when dismissed.
Future<ImageSource?> askPhotoSource(BuildContext context) =>
    showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text(S.takePhoto),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text(S.pickFromGallery),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );

/// A picked photo, already compressed, waiting to be saved.
class PendingPhoto {
  const PendingPhoto(this.jpeg, this.thumb);
  final Uint8List jpeg;
  final Uint8List thumb;
}

/// Picks and compresses a photo without saving it (for a party that does not
/// exist yet). Errors are shown with [fail]; null when nothing was picked.
Future<PendingPhoto?> pickPendingPhoto(
  BuildContext context,
  PhotoPicker picker,
  void Function(String) fail,
) async {
  final source = await askPhotoSource(context);
  if (source == null || !context.mounted) return null;
  try {
    final raw = await picker(source);
    if (raw == null) return null;
    final jpeg = await compressForUpload(raw);
    return PendingPhoto(jpeg, await makeThumb(jpeg));
  } on PhotoTooLarge {
    fail(S.photoTooLarge);
  } on PhotoUnreadable {
    fail(S.photoUnreadable);
  } catch (e) {
    fail(S.writeFailed(describeWriteError(e)));
  }
  return null;
}

Future<void> _captureAndSave(
  BuildContext context,
  PhotoPicker picker,
  void Function(String) fail,
  AgencyRepository repo,
  ImageSource source, {
  required PhotoPartyType partyType,
  required String partyId,
  String? movementId,
}) async {
  final Uint8List? raw;
  try {
    raw = await picker(source);
  } catch (e) {
    fail(S.writeFailed(describeWriteError(e)));
    return;
  }
  if (raw == null || !context.mounted) return;

  final meta = await _askNoteAndDate(context);
  if (meta == null) return;

  try {
    final jpeg = await compressForUpload(raw);
    final thumb = await makeThumb(jpeg);
    await repo.addPhoto(
      partyType: partyType,
      partyId: partyId,
      movementId: movementId,
      note: meta.note,
      date: meta.date,
      jpeg: jpeg,
      thumb: thumb,
    );
  } on PhotoTooLarge {
    fail(S.photoTooLarge);
  } on PhotoUnreadable {
    fail(S.photoUnreadable);
  } catch (e) {
    fail(S.writeFailed(describeWriteError(e)));
  }
}
