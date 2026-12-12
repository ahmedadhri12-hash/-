// "Ma signature": the owner adds a photo of their real signature (camera or
// gallery), the app cleans it (paper made transparent, ink darkened, cropped)
// and shows it as it will sit on a voucher before it is saved. Drawing it
// with a finger is the second way.
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/signature_store.dart';
import '../../domain/signature_image.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../photos/photo_capture.dart';

/// The signature as it will look on a voucher: on white paper, above the
/// "إمضاء صاحب الوكالة" line, at the voucher's proportions (column ~150 pt
/// wide, 40 pt high), scaled up for the screen.
class SignatureOnVoucher extends StatelessWidget {
  const SignatureOnVoucher({super.key, required this.png});
  final Uint8List? png;

  @override
  Widget build(BuildContext context) {
    const scale = 1.8;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Center(
        child: SizedBox(
          width: 150 * scale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                S.signAgency,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w700,
                  fontSize: 10 * scale * 0.9,
                ),
              ),
              SizedBox(
                height: 40 * scale,
                child: png == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6 * scale,
                        ),
                        child: Image.memory(
                          png!,
                          key: const Key('signaturePreview'),
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomCenter,
                          gaplessPlayback: true,
                        ),
                      ),
              ),
              const Divider(color: Colors.black87, thickness: 1, height: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class SignatureScreen extends ConsumerWidget {
  const SignatureScreen({super.key});

  Future<void> _fromPhoto(
    BuildContext context,
    WidgetRef ref,
    ImageSource source,
  ) async {
    final raw = await ref.read(photoPickerProvider)(source);
    if (raw == null || !context.mounted) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SignaturePhotoScreen(photo: raw)),
    );
    if (saved == true && context.mounted) _say(context, S.signatureSaved);
  }

  Future<void> _draw(BuildContext context) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const SignatureDrawScreen()),
    );
    if (saved == true && context.mounted) _say(context, S.signatureSaved);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: const Text(S.signatureRemoveConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(S.cancel),
          ),
          FilledButton(
            key: const Key('confirmRemoveSignature'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.negative),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(S.signatureRemove),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(signatureStoreProvider).delete();
    ref.invalidate(savedSignatureProvider);
    if (context.mounted) _say(context, S.signatureRemoved);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedSignatureProvider);
    final png = saved.value;
    final has = png != null;
    return Scaffold(
      appBar: AppBar(title: const Text(S.signatureTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(S.signatureHint, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: has
                ? SignatureOnVoucher(png: png)
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      saved.isLoading ? '' : S.signatureNone,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            key: const Key('signatureCamera'),
            icon: const Icon(Icons.photo_camera),
            label: const Text(S.signatureTakePhoto),
            onPressed: () => _fromPhoto(context, ref, ImageSource.camera),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('signatureGallery'),
            icon: const Icon(Icons.photo_library),
            label: const Text(S.signatureFromGallery),
            onPressed: () => _fromPhoto(context, ref, ImageSource.gallery),
          ),
          const SizedBox(height: 6),
          Text(
            S.signaturePhotoTip,
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            key: const Key('signatureDraw'),
            icon: const Icon(Icons.gesture),
            label: const Text(S.signatureDraw),
            onPressed: () => _draw(context),
          ),
          if (has) ...[
            const Divider(height: 24),
            TextButton.icon(
              key: const Key('signatureRemove'),
              style: TextButton.styleFrom(foregroundColor: AppColors.negative),
              icon: const Icon(Icons.delete_outline),
              label: const Text(S.signatureRemove),
              onPressed: () => _remove(context, ref),
            ),
          ],
        ],
      ),
    );
  }
}

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

Uint8List _clean((Uint8List, double, int) a) => cleanSignaturePhoto(
  a.$1,
  SignatureCleanOptions(strength: a.$2, quarterTurns: a.$3),
);

/// Cleans [photo] off the UI thread. Overridable so screen tests stay fast.
typedef SignatureCleaner = Future<Uint8List> Function(
  Uint8List photo,
  double strength,
  int turns,
);

final signatureCleanerProvider = Provider<SignatureCleaner>(
  (_) =>
      (photo, strength, turns) => compute(_clean, (photo, strength, turns)),
);

/// The cleaned photo on a voucher, with "thin lines" and "rotate" to fix it,
/// then save or take another.
class SignaturePhotoScreen extends ConsumerStatefulWidget {
  const SignaturePhotoScreen({super.key, required this.photo});
  final Uint8List photo;

  @override
  ConsumerState<SignaturePhotoScreen> createState() =>
      _SignaturePhotoScreenState();
}

class _SignaturePhotoScreenState extends ConsumerState<SignaturePhotoScreen> {
  double _strength = 0.5;
  int _turns = 0;
  Uint8List? _png;
  String? _error;
  bool _busy = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _process();
  }

  Future<void> _process() async {
    final run = ++_run;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final png = await ref.read(signatureCleanerProvider)(
        widget.photo,
        _strength,
        _turns,
      );
      if (!mounted || run != _run) return;
      setState(() {
        _png = png;
        _busy = false;
      });
    } on SignatureNotFound {
      if (!mounted || run != _run) return;
      setState(() {
        _png = null;
        _error = S.signatureNotFound;
        _busy = false;
      });
    } catch (_) {
      if (!mounted || run != _run) return;
      setState(() {
        _png = null;
        _error = S.signatureUnreadable;
        _busy = false;
      });
    }
  }

  Future<void> _save() async {
    final png = _png;
    if (png == null) return;
    try {
      await ref.read(signatureStoreProvider).save(png);
      ref.invalidate(savedSignatureProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) _say(context, S.signatureSaveFailed('$e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(S.signatureTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            S.signaturePreviewTitle,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      key: const Key('signatureError'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.negative),
                    ),
                  )
                else
                  SignatureOnVoucher(png: _png),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: CircularProgressIndicator(),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            S.signatureStrength,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Row(
            children: [
              const Text(S.signatureStrengthLess),
              Expanded(
                child: Slider(
                  key: const Key('signatureStrength'),
                  value: _strength,
                  divisions: 10,
                  onChanged: (v) => setState(() => _strength = v),
                  onChangeEnd: (_) => _process(),
                ),
              ),
              const Text(S.signatureStrengthMore),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('signatureRotate'),
              icon: const Icon(Icons.rotate_90_degrees_cw),
              label: const Text(S.signatureRotate),
              onPressed: () {
                _turns = (_turns + 1) % 4;
                _process();
              },
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('signatureRetake'),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text(S.signatureRetake),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const Key('signatureSave'),
                  onPressed: _png == null || _busy ? null : _save,
                  child: const Text(S.save),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ink width on screen, in logical pixels.
const _penWidth = 3.2;
const _inkColor = Color.fromARGB(
  255,
  16, // signatureInk.r
  30, // signatureInk.g
  90, // signatureInk.b
);

/// Finger drawing: strokes on a white pad above a line, saved as a cropped
/// transparent PNG at 3× the screen size.
class SignatureDrawScreen extends ConsumerStatefulWidget {
  const SignatureDrawScreen({super.key});

  @override
  ConsumerState<SignatureDrawScreen> createState() =>
      _SignatureDrawScreenState();
}

class _SignatureDrawScreenState extends ConsumerState<SignatureDrawScreen> {
  final _strokes = <List<Offset>>[];

  bool get _empty => _strokes.every((s) => s.isEmpty);

  Future<void> _save() async {
    if (_empty) {
      _say(context, S.signatureDrawEmpty);
      return;
    }
    try {
      final png = await strokesToPng(_strokes);
      await ref.read(signatureStoreProvider).save(png);
      ref.invalidate(savedSignatureProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) _say(context, S.signatureSaveFailed('$e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(S.signatureDrawTitle)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(S.signatureDrawHint),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 2.2,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.muted),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: GestureDetector(
                    key: const Key('signaturePad'),
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) =>
                        setState(() => _strokes.add([d.localPosition])),
                    onPanUpdate: (d) =>
                        setState(() => _strokes.last.add(d.localPosition)),
                    child: CustomPaint(
                      painter: _PadPainter(_strokes),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('signatureClear'),
                    icon: const Icon(Icons.refresh),
                    label: const Text(S.signatureClear),
                    onPressed: () => setState(_strokes.clear),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const Key('signatureDrawSave'),
                    onPressed: _save,
                    child: const Text(S.save),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

void _paintStrokes(Canvas canvas, List<List<Offset>> strokes, double width) {
  final paint = Paint()
    ..color = _inkColor
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  for (final s in strokes) {
    if (s.isEmpty) continue;
    if (s.length == 1) {
      canvas.drawCircle(s.first, width / 2, paint..style = PaintingStyle.fill);
      paint.style = PaintingStyle.stroke;
      continue;
    }
    // Smoothed through the midpoints of the finger samples.
    final path = Path()..moveTo(s.first.dx, s.first.dy);
    for (var i = 1; i < s.length - 1; i++) {
      final mid = (s[i] + s[i + 1]) / 2;
      path.quadraticBezierTo(s[i].dx, s[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(s.last.dx, s.last.dy);
    canvas.drawPath(path, paint);
  }
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.strokes);
  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * 0.78;
    canvas.drawLine(
      Offset(size.width * 0.06, y),
      Offset(size.width * 0.94, y),
      Paint()
        ..color = const Color(0x55000000)
        ..strokeWidth = 1,
    );
    _paintStrokes(canvas, strokes, _penWidth);
  }

  @override
  bool shouldRepaint(_PadPainter old) => true;
}

/// The strokes cropped to their extent (plus the pen and a small margin) and
/// drawn at 3× on a transparent PNG.
Future<Uint8List> strokesToPng(List<List<Offset>> strokes) async {
  const scale = 3.0;
  final pts = [for (final s in strokes) ...s];
  var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
  for (final p in pts) {
    if (p.dx < minX) minX = p.dx;
    if (p.dx > maxX) maxX = p.dx;
    if (p.dy < minY) minY = p.dy;
    if (p.dy > maxY) maxY = p.dy;
  }
  const pad = _penWidth + 4;
  final w = ((maxX - minX + 2 * pad) * scale).ceil();
  final h = ((maxY - minY + 2 * pad) * scale).ceil();
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)
    ..scale(scale)
    ..translate(pad - minX, pad - minY);
  _paintStrokes(canvas, strokes, _penWidth);
  final image = await rec.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
