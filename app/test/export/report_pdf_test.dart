import 'package:date_agency/domain/accounts.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/export/report_pdf.dart';
import 'package:date_agency/strings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final d = Movement(
    id: 'd1',
    kind: MovementKind.delivery,
    date: DateTime(2026, 11, 5),
    seasonId: 's',
    farmerId: 'f1',
    buyerId: 'b1',
    boxCount: 10,
    tareGrams: 2000,
    grossGrams: 120000,
    variety: 'دقلة',
    createdBy: 'u',
  );
  final t = Movement(
    id: 't1',
    kind: MovementKind.shipment,
    date: DateTime(2026, 11, 20),
    seasonId: 's',
    buyerId: 'b1',
    boxCount: 10,
    tareGrams: 2000,
    grossGrams: 120000,
    truck: const Truck(plate: '12 تونس 34'),
    createdBy: 'u',
  );
  final content = reportContent(
    farmers: const [Farmer(id: 'f1', number: 3, name: 'علي', phone: '')],
    buyers: const [Buyer(id: 'b1', type: BuyerType.factory, name: 'معمل')],
    movements: [d, t],
    deliveryPrices: const {
      'd1': DeliveryPrice(movementId: 'd1', buyPriceMillimesPerKg: 2000),
    },
    shipmentPrices: const {},
    payments: const [],
    expenses: [
      Expense(
        id: 'e1',
        category: 'نقل',
        amountMillimes: 50000,
        date: DateTime(2026, 11, 6),
        seasonId: 's',
      ),
    ],
    range: DateRange(from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 10)),
  );

  test('totals over the period; trucks and expenses of the period only', () {
    final totals = {for (final (k, v) in content.totals) k: v};
    expect(totals[S.datesInKg], '100 كغ');
    expect(totals[S.datesOutKg], '0 كغ');
    expect(totals[S.expensesTotal], '50.000 د');
    final byTitle = {for (final x in content.tables) x.title: x.rows};
    expect(byTitle[S.farmersTitle], [
      ['3', 'علي', '100 كغ', '200.000 د', '0.000 د', '200.000 د'],
    ]);
    expect(byTitle[S.sheetTrucks], isEmpty);
    expect(byTitle[S.expensesTitle]!.single[1], 'نقل');
  });
}
