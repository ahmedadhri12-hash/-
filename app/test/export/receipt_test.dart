import 'dart:typed_data';

import 'package:date_agency/domain/models.dart';
import 'package:date_agency/export/escpos.dart';
import 'package:date_agency/export/receipt_pdf.dart';
import 'package:date_agency/export/voucher_pdf.dart';
import 'package:date_agency/strings.dart';
import 'package:flutter_test/flutter_test.dart';

const _farmer = Farmer(id: 'f1', number: 12, name: 'علي', phone: '98123456');

Movement _delivery({String status = 'active'}) => Movement(
  id: 'm1',
  kind: MovementKind.delivery,
  date: DateTime(2026, 11, 5),
  seasonId: 's1',
  farmerId: 'f1',
  buyerId: 'b1',
  boxCount: 10,
  tareGrams: 2000,
  grossGrams: 120000,
  variety: 'صنف أول',
  createdBy: 'u1',
  status: status,
);

const _price = DeliveryPrice(movementId: 'm1', buyPriceMillimesPerKg: 2500);

String _text(List<(String, String)> lines) =>
    lines.map((l) => '${l.$1} ${l.$2}').join('\n');

void main() {
  test('money lines only when includeMoney', () {
    final without = _text(
      receiptLines(
        f: _farmer,
        m: _delivery(),
        price: _price,
        includeMoney: false,
        agencyName: 'وكالة',
      ),
    );
    expect(without.contains('2.500'), isFalse);
    expect(without.contains(S.receiptPrice), isFalse);
    expect(without.contains(S.receiptValue), isFalse);
    final withMoney = _text(
      receiptLines(
        f: _farmer,
        m: _delivery(),
        price: _price,
        includeMoney: true,
        agencyName: 'وكالة',
      ),
    );
    expect(withMoney.contains('2.500'), isTrue);
    // net 100 kg x 2.500 = 250.000
    expect(withMoney.contains('250.000'), isTrue);
  });

  test('weights, number, variety and agency name', () {
    final lines = receiptLines(
      f: _farmer,
      m: _delivery(),
      includeMoney: false,
      agencyName: 'وكالة النخلة',
      deliveryIndex: 3,
    );
    final map = {for (final l in lines) l.$1: l.$2};
    expect(lines.first.$1, 'وكالة النخلة');
    expect(map[S.farmerNumber], contains('12'));
    expect(map[S.receiptGross], '120 كغ');
    expect(map[S.receiptTare], '2 كغ');
    expect(map[S.receiptNet], '100 كغ');
    expect(map[S.receiptBoxes], '10');
    expect(map[S.receiptVariety], 'صنف أول');
    expect(map[S.receiptDelivery], '3');
  });

  test('missing price shows no price lines even with includeMoney', () {
    final t = _text(
      receiptLines(
        f: _farmer,
        m: _delivery(),
        includeMoney: true,
        agencyName: 'وكالة',
      ),
    );
    expect(t.contains(S.receiptPrice), isFalse);
  });

  test('cancelled movement shows ملغي', () {
    final t = _text(
      receiptLines(
        f: _farmer,
        m: _delivery(status: 'cancelled'),
        includeMoney: false,
        agencyName: 'وكالة',
      ),
    );
    expect(t.contains(S.cancelledTag), isTrue);
  });

  testWidgets('buildDeliveryReceipt produces a PDF', (tester) async {
    final bytes = await tester.runAsync(
      () => buildDeliveryReceipt(
        f: _farmer,
        m: _delivery(),
        price: _price,
        includeMoney: true,
      ),
    );
    expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
  });

  test('a weighed delivery lists each weighing, totals and grade prices', () {
    final m = Movement(
      id: 'm2',
      kind: MovementKind.delivery,
      date: DateTime(2026, 11, 5),
      seasonId: 's1',
      farmerId: 'f1',
      buyerId: 'b1',
      boxCount: 15,
      grossGrams: 730000,
      variety: 'صنف أول',
      weighings: const [
        Weighing(
          boxCount: 10,
          tareGrams: 2000,
          grossGrams: 520000,
          variety: 'صنف أول',
        ),
        Weighing(
          boxCount: 5,
          tareGrams: 2000,
          grossGrams: 210000,
          variety: 'مجبودة',
        ),
      ],
      createdBy: 'u1',
    );
    const price = DeliveryPrice(
      movementId: 'm2',
      buyPriceMillimesPerKg: 3000,
      varietyPrices: {'صنف أول': 3000, 'مجبودة': 1500},
    );
    final t = _text(
      receiptLines(f: _farmer, m: m, price: price, includeMoney: true),
    );
    expect(t, contains('${S.weighingN(1)} · صنف أول'));
    expect(t, contains('${S.weighingN(2)} · مجبودة'));
    expect(t, contains('${S.receiptNet} صنف أول 500 كغ'));
    expect(t, contains('${S.receiptNet} مجبودة 200 كغ'));
    expect(t, contains('${S.receiptNet} 700 كغ'));
    expect(t, contains('${S.receiptBoxes} 15'));
    expect(t, contains('${S.receiptPriceOf('مجبودة')} 1.500'));
    expect(t, contains('${S.receiptMoneyOf('مجبودة')} 300.000'));
    expect(t, contains('${S.receiptMoneyOf('صنف أول')} 1500.000'));
    // 500 × 3 + 200 × 1.5 = 1800 د
    expect(t, contains('${S.receiptTotalMoney} 1800.000'));
  });

  testWidgets('a thermal-roll voucher is a PDF too', (tester) async {
    final bytes = await tester.runAsync(
      () => buildDeliveryReceipt(
        f: _farmer,
        m: _delivery(),
        includeMoney: false,
        paper: VoucherPaper.roll58,
      ),
    );
    expect(String.fromCharCodes(bytes!.sublist(0, 5)), '%PDF-');
  });

  test('ESC/POS raster: dark pixels become set bits, rows in strips', () {
    // 9 x 2 pixels: first pixel of each row black, the rest white.
    final rgba = Uint8List(9 * 2 * 4);
    for (var i = 0; i < rgba.length; i += 4) {
      rgba[i] = rgba[i + 1] = rgba[i + 2] = 255;
      rgba[i + 3] = 255;
    }
    for (final y in [0, 1]) {
      final i = y * 9 * 4;
      rgba[i] = rgba[i + 1] = rgba[i + 2] = 0;
    }
    final b = escPosRaster(width: 9, height: 2, rgba: rgba, stripRows: 1);
    expect(b.sublist(0, 2), [0x1B, 0x40]);
    // Two strips of one row, each two bytes wide.
    expect(b.sublist(2, 12), [0x1D, 0x76, 0x30, 0, 2, 0, 1, 0, 0x80, 0x00]);
    expect(b.sublist(12, 22), [0x1D, 0x76, 0x30, 0, 2, 0, 1, 0, 0x80, 0x00]);
    expect(b.sublist(22), [0x1B, 0x64, 0x04]);
  });

  test('without a delivery price, the prices agreed with the farmer', () {
    const f = Farmer(
      id: 'f1',
      number: 12,
      name: 'علي',
      phone: '',
      agreedPrices: {'صنف أول': 3000},
    );
    final t = _text(receiptLines(f: f, m: _delivery(), includeMoney: true));
    // 120 - 10 × 2 = 100 كغ at 3 د
    expect(t, contains('${S.receiptPriceOf('صنف أول')} 3.000'));
    expect(t, contains('${S.receiptTotalMoney} 300.000'));
  });
}
