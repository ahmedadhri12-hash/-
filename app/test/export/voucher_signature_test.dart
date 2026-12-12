import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:date_agency/domain/models.dart';
import 'package:date_agency/domain/signature_image.dart';
import 'package:date_agency/export/movement_vouchers.dart';
import 'package:date_agency/export/receipt_pdf.dart';
import 'package:date_agency/export/voucher_pdf.dart';
import 'package:date_agency/strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A sample ink-only PNG, made the way the app makes one from a photo.
Uint8List sampleSignature() {
  const w = 1000, h = 600;
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(236, 234, 226));
  final ink = img.ColorRgb8(30, 32, 70);
  var px = 260.0, py = 330.0;
  for (var t = 0.0; t < 5.0; t += 0.02) {
    final nx = 260 + t * 95, ny = 330 + 70 * math.sin(t * 3.4) - t * 8;
    img.drawLine(
      im,
      x1: px.round(),
      y1: py.round(),
      x2: nx.round(),
      y2: ny.round(),
      color: ink,
      thickness: 4,
    );
    px = nx;
    py = ny;
  }
  img.drawLine(
    im,
    x1: 240,
    y1: 420,
    x2: 760,
    y2: 400,
    color: ink,
    thickness: 3,
  );
  return cleanSignaturePhoto(img.encodeJpg(im, quality: 92));
}

/// Pictures in the PDF. A transparent PNG is stored as the picture plus its
/// transparency mask, each an /Image; the mask is referenced once by /SMask.
int _images(Uint8List pdf) {
  final t = String.fromCharCodes(pdf);
  final all = RegExp(r'/Subtype\s*/Image').allMatches(t).length;
  final masks = RegExp(r'/SMask\s+\d+').allMatches(t).length;
  return all - masks;
}

Movement _boxes() => Movement(
  id: 'b1',
  kind: MovementKind.farmerBoxesOut,
  date: DateTime(2026, 12, 10),
  seasonId: 's1',
  farmerId: 'f1',
  boxCount: 40,
  createdBy: 'u1',
);

Movement _delivery() => Movement(
  id: 'd1',
  kind: MovementKind.delivery,
  date: DateTime(2026, 12, 10),
  seasonId: 's1',
  farmerId: 'f1',
  buyerId: 'b1',
  boxCount: 25,
  tareGrams: 2000,
  grossGrams: 550000,
  variety: 'دقلة النور',
  createdBy: 'u1',
);

const _farmer = Farmer(id: 'f1', number: 9, name: 'مفتاح');

Future<Uint8List> _boxVoucher(Uint8List? sig, VoucherPaper paper) =>
    buildBoxVoucher(
      m: _boxes(),
      agencyName: 'وكالة النخيل الذهبي للتمور',
      subtitle: '${S.boxVoucher} · ${S.kindFarmerBoxesOut}',
      partyLabel: S.farmerField,
      partyName: S.farmerPick(9, 'مفتاح'),
      signer: S.signFarmer,
      paper: paper,
      agencySignature: sig,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no signature saved: the voucher has no picture, as before', () async {
    final pdf = await _boxVoucher(null, VoucherPaper.a5);
    expect(_images(pdf), 0);
  });

  test('the owner\'s signature is drawn once, on the agency line', () async {
    final sig = sampleSignature();
    for (final paper in [
      VoucherPaper.a5,
      VoucherPaper.a4,
      VoucherPaper.roll58,
      VoucherPaper.roll80,
    ]) {
      final pdf = await _boxVoucher(sig, paper);
      expect(_images(pdf), 1, reason: paper.name);
    }
  });

  test('delivery receipt and truck invoice carry it too', () async {
    final sig = sampleSignature();
    final receipt = await buildDeliveryReceipt(
      f: _farmer,
      m: _delivery(),
      includeMoney: false,
      agencySignature: sig,
    );
    expect(_images(receipt), 1);
    final truck = await buildTruckInvoice(
      m: Movement(
        id: 't1',
        kind: MovementKind.shipment,
        date: DateTime(2026, 12, 10),
        seasonId: 's1',
        buyerId: 'b1',
        boxCount: 19,
        grossGrams: 1038000,
        truck: const Truck(plate: '312 تونس 4410', driverName: 'صالح'),
        varietyLines: const [
          VarietyLine(variety: 'دقلة النور', agencyNetGrams: 1000000),
        ],
        createdBy: 'u1',
      ),
      sellerName: 'وكالة النخيل الذهبي للتمور',
      buyerName: 'معمل الريحان للتصدير',
      signer: S.signDriver,
      agencySignature: sig,
    );
    expect(_images(truck), 1);
  });

  test('the signature keeps an A5 voucher on one page', () async {
    final pdf = String.fromCharCodes(
      await _boxVoucher(sampleSignature(), VoucherPaper.a5),
    );
    expect(RegExp(r'/Type\s*/Page[^s]').allMatches(pdf).length, 1);
  });

  test(
    'a signature never adds a page, whatever the voucher\'s length',
    () async {
      int pages(Uint8List pdf) =>
          RegExp(r'/Type\s*/Page[^s]')
              .allMatches(String.fromCharCodes(pdf))
              .length;
      final sig = sampleSignature();
      for (final paper in [VoucherPaper.a5, VoucherPaper.a4]) {
        for (var n = 8; n <= 40; n++) {
          Future<Uint8List> make(Uint8List? s) => buildVoucherPdf(
            title: 'وكالة',
            subtitle: S.boxVoucher,
            rows: [for (var i = 0; i < n; i++) ('سطر $i', '$i')],
            footer: S.receiptKeepNote,
            signers: const [S.signAgency, S.signFarmer],
            paper: paper,
            agencySignature: s,
          );
          expect(
            pages(await make(sig)),
            pages(await make(null)),
            reason: '${paper.name}, $n rows',
          );
        }
      }
    },
  );

  // Writes sample PDFs for a visual check: PREVIEW_DIR=/some/dir flutter test.
  test('previews', () async {
    final dir = Platform.environment['PREVIEW_DIR'];
    if (dir == null) return;
    final sig = sampleSignature();
    File('$dir/signature.png').writeAsBytesSync(sig);
    File('$dir/boxes-a5.pdf')
        .writeAsBytesSync(await _boxVoucher(sig, VoucherPaper.a5));
    File('$dir/boxes-a5-twice.pdf')
        .writeAsBytesSync(await _boxVoucher(sig, VoucherPaper.a5Twice));
    File('$dir/boxes-roll58.pdf')
        .writeAsBytesSync(await _boxVoucher(sig, VoucherPaper.roll58));
    File('$dir/boxes-a5-nosig.pdf')
        .writeAsBytesSync(await _boxVoucher(null, VoucherPaper.a5));
    File('$dir/receipt-a5.pdf').writeAsBytesSync(
      await buildDeliveryReceipt(
        f: _farmer,
        m: _delivery(),
        includeMoney: false,
        agencyName: 'وكالة النخيل الذهبي للتمور',
        deliveryIndex: 1,
        agencySignature: sig,
      ),
    );
  });
}
