import 'package:date_agency/domain/models.dart';
import 'package:date_agency/export/excel_export.dart';
import 'package:date_agency/strings.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

const _farmer = Farmer(id: 'f1', number: 12, name: 'علي');
const _factory = Buyer(id: 'b1', type: BuyerType.factory, name: 'معمل الواحة');

Movement _delivery(String id, {String status = 'active', int gross = 120000}) =>
    Movement(
      id: id,
      kind: MovementKind.delivery,
      date: DateTime(2026, 11, 5),
      seasonId: 's1',
      farmerId: 'f1',
      buyerId: 'b1',
      boxCount: 10,
      tareGrams: 2000,
      grossGrams: gross,
      variety: 'دقلة نور',
      createdBy: 'u1',
      status: status,
    );

final _truck = Movement(
  id: 't1',
  kind: MovementKind.shipment,
  date: DateTime(2026, 11, 6),
  seasonId: 's1',
  buyerId: 'b1',
  boxCount: 20,
  tareGrams: 2000,
  grossGrams: 300000,
  truck: const Truck(plate: '123 تونس 4567', driverName: 'سالم'),
  createdBy: 'u1',
);

final _payment = Payment(
  id: 'p1',
  direction: PaymentDirection.toFarmer,
  partyId: 'f1',
  amountMillimes: 100000,
  date: DateTime(2026, 11, 7),
  seasonId: 's1',
);

final _expense = Expense(
  id: 'e1',
  category: 'كراء',
  amountMillimes: 50500,
  date: DateTime(2026, 11, 8),
  seasonId: 's1',
);

Excel _decode(List<int> bytes) => Excel.decodeBytes(bytes);

/// Numeric cell values of a row (whole numbers decode as ints).
List<num> _nums(Iterable<Data?> row) => [
  for (final c in row)
    switch (c?.value) {
      IntCellValue(:final value) => value,
      DoubleCellValue(:final value) => value,
      _ => null,
    },
].whereType<num>().toList();

List<num> _sheetNums(Sheet s) => [
  for (var r = 0; r < s.maxRows; r++) ..._nums(s.row(r)),
];

List<String> _headers(Sheet s) =>
    s.row(0).map((c) => c?.value?.toString() ?? '').toList();

void main() {
  test('season export has the three sheets with header rows and RTL', () async {
    final bytes = await exportSeason(
      farmers: const [_farmer],
      buyers: const [_factory],
      movements: [_delivery('m1'), _truck],
      deliveryPrices: const {
        'm1': DeliveryPrice(movementId: 'm1', buyPriceMillimesPerKg: 2500),
      },
      shipmentPrices: const {
        't1': ShipmentPrice(
          movementId: 't1',
          factoryWeightGrams: 250000,
          saleLines: [
            SaleLine(
              variety: 'دقلة نور',
              factoryGrams: 250000,
              priceMillimesPerKg: 3000,
            ),
          ],
        ),
      },
      payments: [_payment],
      expenses: [_expense],
    );
    final x = _decode(bytes);
    expect(
      x.tables.keys,
      containsAll([S.farmersTitle, S.buyersTitle, S.expensesTitle]),
    );
    for (final name in [S.farmersTitle, S.buyersTitle, S.expensesTitle]) {
      final s = x.tables[name]!;
      expect(s.isRTL, isTrue);
      expect(_headers(s).where((h) => h.isNotEmpty), isNotEmpty);
      expect(s.maxRows, greaterThanOrEqualTo(2));
    }
    // farmer row: value = 100 kg x 2.5 = 250 د, paid 100, owed 150
    final f = x.tables[S.farmersTitle]!;
    expect(_nums(f.row(1)), containsAll([250, 100, 150]));
    // expense amount in dinars
    final e = x.tables[S.expensesTitle]!;
    expect(_nums(e.row(1)), contains(50.5));
  });

  test('farmer account: cancelled listed but excluded from totals', () async {
    final bytes = await exportFarmerAccount(
      farmer: _farmer,
      movements: [
        _delivery('m1'),
        _delivery('m2', status: 'cancelled'),
      ],
      prices: const {
        'm1': DeliveryPrice(movementId: 'm1', buyPriceMillimesPerKg: 2500),
        'm2': DeliveryPrice(movementId: 'm2', buyPriceMillimesPerKg: 2500),
      },
      payments: [_payment],
    );
    final x = _decode(bytes);
    final d = x.tables[S.sheetDeliveries]!;
    expect(d.isRTL, isTrue);
    expect(d.maxRows, 3); // header + 2 listed
    final statuses = [
      1,
      2,
    ].map((r) => d.row(r).last?.value.toString()).toList();
    expect(statuses, [S.activeTag, S.cancelledTag]);
    final a = x.tables[S.sheetAccount]!;
    final doubles = _sheetNums(a);
    expect(doubles, containsAll([250, 100, 150]));
    expect(doubles.contains(500), isFalse);
  });

  test('buyer account sheets', () async {
    final bytes = await exportBuyerAccount(
      buyer: _factory,
      movements: [_truck],
      prices: const {
        't1': ShipmentPrice(
          movementId: 't1',
          factoryWeightGrams: 250000,
          saleLines: [
            SaleLine(
              variety: 'دقلة نور',
              factoryGrams: 250000,
              priceMillimesPerKg: 3000,
            ),
          ],
        ),
      },
      payments: [
        Payment(
          id: 'p2',
          direction: PaymentDirection.fromBuyer,
          partyId: 'b1',
          amountMillimes: 200000,
          date: DateTime(2026, 11, 9),
          seasonId: 's1',
        ),
      ],
    );
    final x = _decode(bytes);
    expect(
      x.tables.keys,
      containsAll([S.sheetTrucks, S.sheetPayments, S.sheetAccount]),
    );
    expect(x.tables[S.sheetTrucks]!.isRTL, isTrue);
    final a = x.tables[S.sheetAccount]!;
    final doubles = _sheetNums(a);
    expect(doubles, containsAll([750, 200, 550]));
  });
}
