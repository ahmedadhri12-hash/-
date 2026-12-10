// ESC/POS bytes for a thermal printer: the voucher goes as a picture (the
// printers have no Arabic font), in strips of raster rows (GS v 0).
import 'dart:typed_data';

/// [rgba] holds [width] × [height] pixels, 4 bytes each. A pixel prints
/// (black) when it is opaque enough and dark. The printer is reset first and
/// the paper fed after so the voucher can be torn off.
List<int> escPosRaster({
  required int width,
  required int height,
  required Uint8List rgba,
  int stripRows = 128,
}) {
  final widthBytes = (width + 7) ~/ 8;
  final out = <int>[0x1B, 0x40]; // ESC @: reset
  for (var top = 0; top < height; top += stripRows) {
    final rows = (height - top) < stripRows ? height - top : stripRows;
    out.addAll([
      0x1D, 0x76, 0x30, 0x00, // GS v 0, normal size
      widthBytes & 0xFF, widthBytes >> 8,
      rows & 0xFF, rows >> 8,
    ]);
    for (var y = top; y < top + rows; y++) {
      for (var bx = 0; bx < widthBytes; bx++) {
        var byte = 0;
        for (var bit = 0; bit < 8; bit++) {
          final x = bx * 8 + bit;
          if (x >= width) continue;
          final i = (y * width + x) * 4;
          final a = rgba[i + 3];
          final lum =
              (rgba[i] * 299 + rgba[i + 1] * 587 + rgba[i + 2] * 114) ~/ 1000;
          // Transparent counts as white paper.
          final dark = a > 127 && lum < 160;
          if (dark) byte |= 0x80 >> bit;
        }
        out.add(byte);
      }
    }
  }
  out.addAll([0x1B, 0x64, 0x04]); // ESC d 4: feed four lines
  return out;
}
