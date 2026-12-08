import 'package:date_agency/domain/models.dart';
import 'package:date_agency/export/receipt_pdf.dart';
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
  variety: 'دقلة نور',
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
    expect(map[S.receiptVariety], 'دقلة نور');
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
}
