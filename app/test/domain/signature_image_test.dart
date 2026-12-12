import 'dart:math' as math;
import 'dart:typed_data';

import 'package:date_agency/domain/signature_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A phone photo of a signature: off-white paper lit unevenly (a shadow in one
/// corner), a dark table along the left edge, a wavy pen stroke with a dot,
/// and a speck of dust far away.
Uint8List _photo({bool withInk = true}) {
  const w = 1200, h = 900;
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      // Paper 235 at the top-left, 165 in the shadowed bottom-right.
      final shade = 235 - 70 * (x / w) * (y / h);
      final v = x < 60 ? 45 : shade.round();
      im.setPixelRgb(x, y, v, v - 3, v - 10);
    }
  }
  if (withInk) {
    final ink = img.ColorRgb8(40, 40, 60);
    var px = 300.0, py = 450.0;
    for (var t = 0.0; t < 6.0; t += 0.02) {
      final nx = 300 + t * 100, ny = 450 + 80 * math.sin(t * 3);
      img.drawLine(
        im,
        x1: px.round(),
        y1: py.round(),
        x2: nx.round(),
        y2: ny.round(),
        color: ink,
        thickness: 5,
      );
      px = nx;
      py = ny;
    }
    img.fillCircle(im, x: 620, y: 330, radius: 6, color: ink);
  }
  // Dust far from the signature.
  img.fillCircle(
    im,
    x: 1100,
    y: 80,
    radius: 2,
    color: img.ColorRgb8(120, 120, 120),
  );
  return img.encodeJpg(im, quality: 90);
}

void main() {
  test('paper becomes transparent, ink stays, cropped to the signature', () {
    final png = cleanSignaturePhoto(_photo());
    final out = img.decodePng(png)!;
    expect(out.numChannels, 4);
    // Stroke spans x 300..900 (600 px) and y 330..530: cropped close to it.
    expect(out.width, inInclusiveRange(600, 700));
    expect(out.height, inInclusiveRange(190, 280));
    var opaque = 0, clear = 0;
    for (final p in out) {
      if (p.a > 200) {
        opaque++;
        expect(
          (p.r, p.g, p.b),
          (signatureInk.r, signatureInk.g, signatureInk.b),
        );
      } else if (p.a == 0) {
        clear++;
      }
    }
    expect(opaque, greaterThan(2000));
    expect(clear, greaterThan(opaque));
    // Corners are paper, so fully transparent.
    expect(out.getPixel(0, 0).a, 0);
    expect(out.getPixel(out.width - 1, out.height - 1).a, 0);
  });

  test('a photo with no signature is refused', () {
    expect(
      () => cleanSignaturePhoto(_photo(withInk: false)),
      throwsA(isA<SignatureNotFound>()),
    );
  });

  test('bytes that are not an image are refused', () {
    expect(
      () => cleanSignaturePhoto(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<SignatureUnreadable>()),
    );
  });

  test('a quarter turn swaps width and height', () {
    final a = img.decodePng(cleanSignaturePhoto(_photo()))!;
    final b = img.decodePng(
      cleanSignaturePhoto(
        _photo(),
        const SignatureCleanOptions(quarterTurns: 1),
      ),
    )!;
    expect((b.width - a.height).abs(), lessThan(8));
    expect((b.height - a.width).abs(), lessThan(8));
  });
}
