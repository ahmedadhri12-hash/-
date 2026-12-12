// The agency owner's signature for vouchers: a photo of the real signature
// on paper is turned into a clean ink-only PNG (paper made transparent,
// strokes darkened, cropped tight). Pure Dart, run off the UI thread.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The photo could not be decoded as an image.
class SignatureUnreadable implements Exception {
  const SignatureUnreadable();
  @override
  String toString() => 'SignatureUnreadable';
}

/// No ink stroke was found in the photo.
class SignatureNotFound implements Exception {
  const SignatureNotFound();
  @override
  String toString() => 'SignatureNotFound';
}

/// Ink colour of the saved signature: a dark pen blue, still black enough for
/// a thermal printer.
const signatureInk = (r: 16, g: 30, b: 90);

/// Longest side of the photo while it is analysed.
const _workSide = 1400;

/// Longest side of the saved PNG.
const _outSide = 900;

/// Options the owner can change on the preview.
class SignatureCleanOptions {
  const SignatureCleanOptions({this.strength = 0.5, this.quarterTurns = 0});

  /// 0 keeps only the darkest strokes, 1 also keeps faint ones.
  final double strength;

  /// Clockwise quarter turns applied before cleaning.
  final int quarterTurns;
}

/// [photo] (JPEG/PNG, any size) to a transparent PNG of the ink alone,
/// cropped to the signature with a small margin. Throws [SignatureUnreadable]
/// or [SignatureNotFound].
Uint8List cleanSignaturePhoto(
  Uint8List photo, [
  SignatureCleanOptions options = const SignatureCleanOptions(),
]) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(photo);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) throw const SignatureUnreadable();
  var im = img.bakeOrientation(decoded);
  final turns = options.quarterTurns % 4;
  if (turns != 0) im = img.copyRotate(im, angle: 90 * turns);
  if (im.width > _workSide || im.height > _workSide) {
    im = im.width >= im.height
        ? img.copyResize(
            im,
            width: _workSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            im,
            height: _workSide,
            interpolation: img.Interpolation.average,
          );
  }
  final w = im.width, h = im.height;

  // Luminance of every pixel (0..255).
  final lum = Float32List(w * h);
  for (final p in im) {
    lum[p.y * w + p.x] =
        (0.299 * p.rNormalized +
            0.587 * p.gNormalized +
            0.114 * p.bNormalized) *
        255;
  }

  // Paper brightness around each pixel, so shadows and uneven light do not
  // read as ink: a heavily blurred small copy of the photo, scaled back up.
  final bg = _background(lum, w, h);

  // Darkness relative to the paper: 0 = paper, 1 = black.
  final dark = Float32List(w * h);
  for (var i = 0; i < dark.length; i++) {
    final b = math.max(bg[i], 1.0);
    dark[i] = (1 - lum[i] / b).clamp(0.0, 1.0);
  }

  // Ink threshold: Otsu on the darkness histogram, kept in a sane band, then
  // moved by the owner's strength setting.
  final otsu = _otsu(dark).clamp(0.12, 0.45);
  final s = options.strength.clamp(0.0, 1.0);
  final threshold = (otsu * (1.5 - s)).clamp(0.06, 0.6);

  final ink = Uint8List(w * h);
  for (var i = 0; i < ink.length; i++) {
    if (dark[i] >= threshold) ink[i] = 1;
  }

  // Keep the strokes: drop specks and anything touching the photo's edge
  // (table, paper edge, finger, shadow).
  final keep = _strokes(ink, w, h);
  if (keep == null) throw const SignatureNotFound();
  final (minX, minY, maxX, maxY) = keep.box;

  final bw = maxX - minX + 1, bh = maxY - minY + 1;
  final margin = (math.max(bw, bh) * 0.04).round() + 2;
  final x0 = math.max(0, minX - margin), y0 = math.max(0, minY - margin);
  final x1 = math.min(w - 1, maxX + margin),
      y1 = math.min(h - 1, maxY + margin);

  var out = img.Image(width: x1 - x0 + 1, height: y1 - y0 + 1, numChannels: 4);
  // Soft edge: full ink from 1.6× the threshold, fading to nothing at 0.7×.
  final lo = threshold * 0.7, hi = threshold * 1.6;
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      final i = y * w + x;
      var a = 0.0;
      if (keep.mask[i] == 1 || _nearKept(keep.mask, w, h, x, y)) {
        a = ((dark[i] - lo) / (hi - lo)).clamp(0.0, 1.0);
      }
      out.setPixelRgba(
        x - x0,
        y - y0,
        signatureInk.r,
        signatureInk.g,
        signatureInk.b,
        (a * 255).round(),
      );
    }
  }
  if (out.width > _outSide || out.height > _outSide) {
    out = out.width >= out.height
        ? img.copyResize(
            out,
            width: _outSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            out,
            height: _outSide,
            interpolation: img.Interpolation.average,
          );
  }
  return img.encodePng(out);
}

/// Paper brightness: the photo shrunk to ~1/24, its brightest neighbourhood
/// taken (ink is thin, paper is everywhere), blurred, then read back
/// bilinearly at full size.
Float32List _background(Float32List lum, int w, int h) {
  const cell = 24;
  final sw = math.max(1, (w / cell).ceil()),
      sh = math.max(1, (h / cell).ceil());
  final small = Float32List(sw * sh);
  for (var cy = 0; cy < sh; cy++) {
    for (var cx = 0; cx < sw; cx++) {
      // 90th percentile of the cell: robust against both ink and noise.
      final vals = <double>[];
      for (var y = cy * cell; y < math.min(h, (cy + 1) * cell); y += 2) {
        for (var x = cx * cell; x < math.min(w, (cx + 1) * cell); x += 2) {
          vals.add(lum[y * w + x]);
        }
      }
      vals.sort();
      small[cy * sw + cx] = vals.isEmpty
          ? 255
          : vals[((vals.length - 1) * 0.9).round()];
    }
  }
  // Max filter (3×3) so a cell full of ink takes its neighbours' paper, then
  // a box blur.
  final maxed = Float32List(sw * sh);
  for (var y = 0; y < sh; y++) {
    for (var x = 0; x < sw; x++) {
      var m = 0.0;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final yy = (y + dy).clamp(0, sh - 1), xx = (x + dx).clamp(0, sw - 1);
          m = math.max(m, small[yy * sw + xx]);
        }
      }
      maxed[y * sw + x] = m;
    }
  }
  final blur = Float32List(sw * sh);
  for (var y = 0; y < sh; y++) {
    for (var x = 0; x < sw; x++) {
      var t = 0.0;
      var n = 0;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final yy = y + dy, xx = x + dx;
          if (yy < 0 || yy >= sh || xx < 0 || xx >= sw) continue;
          t += maxed[yy * sw + xx];
          n++;
        }
      }
      blur[y * sw + x] = t / n;
    }
  }
  final out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    final fy = ((y + 0.5) / cell - 0.5).clamp(0.0, sh - 1.0);
    final y0 = fy.floor(), y1 = math.min(sh - 1, y0 + 1);
    final ty = fy - y0;
    for (var x = 0; x < w; x++) {
      final fx = ((x + 0.5) / cell - 0.5).clamp(0.0, sw - 1.0);
      final x0 = fx.floor(), x1 = math.min(sw - 1, x0 + 1);
      final tx = fx - x0;
      final top = blur[y0 * sw + x0] * (1 - tx) + blur[y0 * sw + x1] * tx;
      final bot = blur[y1 * sw + x0] * (1 - tx) + blur[y1 * sw + x1] * tx;
      out[y * w + x] = top * (1 - ty) + bot * ty;
    }
  }
  return out;
}

/// Otsu's threshold of values in 0..1.
double _otsu(Float32List v) {
  const bins = 128;
  final hist = List<int>.filled(bins, 0);
  for (final x in v) {
    hist[(x * (bins - 1)).round()]++;
  }
  final total = v.length;
  var sum = 0.0;
  for (var i = 0; i < bins; i++) {
    sum += i * hist[i];
  }
  var sumB = 0.0, wB = 0, best = 0.0, at = 0;
  for (var i = 0; i < bins; i++) {
    wB += hist[i];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += i * hist[i];
    final mB = sumB / wB, mF = (sum - sumB) / wF;
    final between = wB * wF * (mB - mF) * (mB - mF);
    if (between > best) {
      best = between;
      at = i;
    }
  }
  return (at + 0.5) / (bins - 1);
}

typedef _Kept = ({Uint8List mask, (int, int, int, int) box});

/// Connected ink areas (8-neighbour). Keeps the ones that do not touch the
/// edge and are not specks next to the largest stroke; null if none is left.
_Kept? _strokes(Uint8List ink, int w, int h) {
  final label = Int32List(w * h);
  final sizes = <int>[0];
  final boxes = <(int, int, int, int)>[(0, 0, 0, 0)];
  final edge = <bool>[false];
  final stack = <int>[];
  for (var start = 0; start < ink.length; start++) {
    if (ink[start] == 0 || label[start] != 0) continue;
    final id = sizes.length;
    var size = 0, touches = false;
    var minX = w, minY = h, maxX = 0, maxY = 0;
    label[start] = id;
    stack.add(start);
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final x = i % w, y = i ~/ w;
      size++;
      if (x == 0 || y == 0 || x == w - 1 || y == h - 1) touches = true;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          if (xx < 0 || xx >= w) continue;
          final j = yy * w + xx;
          if (ink[j] == 1 && label[j] == 0) {
            label[j] = id;
            stack.add(j);
          }
        }
      }
    }
    sizes.add(size);
    boxes.add((minX, minY, maxX, maxY));
    edge.add(touches);
  }
  var largest = 0;
  for (var id = 1; id < sizes.length; id++) {
    if (!edge[id]) largest = math.max(largest, sizes[id]);
  }
  // A real signature has at least one stroke longer than a few dots.
  final minLargest = math.max(40, (w * h * 0.0002).round());
  if (largest < minLargest) return null;
  // Specks: tiny areas far smaller than the main stroke. Dots of letters stay.
  final minSize = math.max(6, (largest * 0.004).round());
  final keepIds = <int>{
    for (var id = 1; id < sizes.length; id++)
      if (!edge[id] && sizes[id] >= minSize) id,
  };
  // Drop isolated dots far away from everything else (dust on the paper):
  // keep an area only if its box is near the main strokes' box.
  var main = boxes[sizes.indexOf(largest)];
  for (final id in keepIds) {
    if (sizes[id] >= largest * 0.05) main = _union(main, boxes[id]);
  }
  final reach = math.max(main.$3 - main.$1, main.$4 - main.$2) * 0.35 + 8;
  keepIds.removeWhere((id) => _gap(main, boxes[id]) > reach);

  final mask = Uint8List(w * h);
  var minX = w, minY = h, maxX = 0, maxY = 0;
  for (var i = 0; i < label.length; i++) {
    if (!keepIds.contains(label[i])) continue;
    mask[i] = 1;
    final x = i % w, y = i ~/ w;
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
  }
  return (mask: mask, box: (minX, minY, maxX, maxY));
}

(int, int, int, int) _union((int, int, int, int) a, (int, int, int, int) b) => (
  math.min(a.$1, b.$1),
  math.min(a.$2, b.$2),
  math.max(a.$3, b.$3),
  math.max(a.$4, b.$4),
);

/// Distance between two boxes (0 when they overlap).
double _gap((int, int, int, int) a, (int, int, int, int) b) {
  final dx = math.max(0, math.max(a.$1 - b.$3, b.$1 - a.$3));
  final dy = math.max(0, math.max(a.$2 - b.$4, b.$2 - a.$4));
  return math.sqrt((dx * dx + dy * dy).toDouble());
}

/// A pixel right beside a kept stroke: its soft edge is kept too.
bool _nearKept(Uint8List mask, int w, int h, int x, int y) {
  for (var dy = -1; dy <= 1; dy++) {
    final yy = y + dy;
    if (yy < 0 || yy >= h) continue;
    for (var dx = -1; dx <= 1; dx++) {
      final xx = x + dx;
      if (xx < 0 || xx >= w) continue;
      if (mask[yy * w + xx] == 1) return true;
    }
  }
  return false;
}
