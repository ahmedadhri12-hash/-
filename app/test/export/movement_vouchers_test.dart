import 'package:date_agency/domain/models.dart';
import 'package:date_agency/export/movement_vouchers.dart';
import 'package:date_agency/export/voucher_pdf.dart';
import 'package:date_agency/strings.dart';
import 'package:flutter_test/flutter_test.dart';

Movement _truck() => Movement(
  id: 't1',
  kind: MovementKind.shipment,
  date: DateTime(2026, 11, 6),
  seasonId: 's1',
  buyerId: 'b1',
  boxCount: 19,
  grossGrams: 1038000,
  truck: const Truck(plate: '123 تونس 4567', driverName: 'صالح'),
  varietyLines: const [
    VarietyLine(variety: 'دقلة النور', agencyNetGrams: 500000),
    VarietyLine(variety: 'مجبودة', agencyNetGrams: 500000),
  ],
  weighings: const [
    Weighing(
      boxCount: 10,
      tareGrams: 2000,
      grossGrams: 520000,
      variety: 'دقلة النور',
    ),
    Weighing(
      boxCount: 9,
      tareGrams: 2000,
      grossGrams: 518000,
      variety: 'مجبودة',
    ),
  ],
  createdBy: 'u1',
);

String _text(List<(String, String)> l) =>
    l.map((r) => '${r.$1} ${r.$2}').join('\n');

void main() {
  test('truck invoice without money: agency net of each grade', () {
    final lines = truckLines(_truck());
    expect(lines.map((l) => (l.grade, l.grams, l.price)), [
      ('دقلة النور', 500000, null),
      ('مجبودة', 500000, null),
    ]);
    final t = _text(
      truckInvoiceLines(m: _truck(), sellerName: 'وكالة', buyerName: 'معمل'),
    );
    expect(t, contains('${S.sellerField} وكالة'));
    expect(t, contains('${S.invoiceBuyerField} معمل'));
    expect(t, contains('${S.receiptBoxes} 19'));
    expect(t, contains('${S.truckTotalWeight} 1000 كغ'));
    expect(t, isNot(contains(S.truckTotalMoney)));
    expect(t, isNot(contains(S.weighingShort)));
  });

  test('truck invoice with money: factory weight, price of a kg, totals', () {
    const sale = ShipmentPrice(
      movementId: 't1',
      factoryWeightGrams: 990000,
      saleLines: [
        SaleLine(
          variety: 'دقلة النور',
          factoryGrams: 495000,
          priceMillimesPerKg: 4000,
        ),
        SaleLine(
          variety: 'مجبودة',
          factoryGrams: 495000,
          priceMillimesPerKg: 1500,
        ),
      ],
    );
    final lines = truckLines(_truck(), sale: sale);
    expect(lines.map((l) => l.value), [1980000, 742500]);
    final t = _text(
      truckInvoiceLines(
        m: _truck(),
        sellerName: 'وكالة',
        buyerName: 'معمل',
        sale: sale,
      ),
    );
    expect(t, contains('${S.truckTotalWeight} 990 كغ'));
    expect(t, contains('${S.truckTotalMoney} 2722.500'));
  });

  test('box voucher rows', () {
    final m = Movement(
      id: 'b1',
      kind: MovementKind.farmerBoxesOut,
      date: DateTime(2026, 11, 6),
      seasonId: 's1',
      farmerId: 'f1',
      buyerId: 'F',
      boxCount: 40,
      createdBy: 'u1',
    );
    final t = _text(
      boxVoucherLines(
        m: m,
        partyLabel: S.farmerField,
        partyName: '12 — علي',
        ownerName: 'معمل الواحة',
      ),
    );
    expect(t, contains('${S.farmerField} 12 — علي'));
    expect(t, contains('${S.boxOwner} معمل الواحة'));
    expect(t, contains('${S.receiptBoxes} 40'));
  });

  testWidgets('both are PDFs, on a sheet and on a roll', (tester) async {
    for (final p in [VoucherPaper.a5, VoucherPaper.roll58]) {
      final a = await tester.runAsync(
        () => buildTruckInvoice(
          m: _truck(),
          sellerName: 'وكالة',
          buyerName: 'معمل',
          signer: S.signDriver,
          paper: p,
        ),
      );
      expect(String.fromCharCodes(a!.sublist(0, 5)), '%PDF-');
    }
  });
}
