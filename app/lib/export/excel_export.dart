// Excel (xlsx) exports of accounts and the season. They contain money, so the
// UI offers them to the owner only. Sheets are RTL; money columns are numbers
// in dinars (3 decimals) and weights are numbers in kg. Cancelled rows stay
// listed with a status column and are excluded from every total.
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart' show compute;

import '../domain/accounts.dart';
import '../domain/models.dart';
import '../domain/units.dart';
import '../strings.dart';

final _moneyStyle = CellStyle(
  numberFormat: NumFormat.custom(formatCode: '0.000'),
);
final _kgStyle = CellStyle(numberFormat: NumFormat.custom(formatCode: '0.0##'));
final _headStyle = CellStyle(bold: true);

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _status(bool cancelled) => cancelled ? S.cancelledTag : S.activeTag;

/// A new workbook whose first sheet is [first]; more via [Workbook.sheet].
class _Workbook {
  _Workbook(String first) : _x = Excel.createExcel() {
    final def = _x.getDefaultSheet()!;
    _x.rename(def, first);
  }

  final Excel _x;

  Sheet sheet(String name) => _x[name];

  /// The excel package only writes `rightToLeft` for sheets that already exist
  /// in a saved file, so encode once, mark every sheet RTL on the re-read
  /// workbook and encode again.
  Uint8List bytes() {
    final once = Excel.decodeBytes(_x.encode()!);
    for (final name in once.tables.keys) {
      once[name].isRTL = true;
    }
    return Uint8List.fromList(once.encode()!);
  }
}

class _Money {
  const _Money(this.millimes);
  final int millimes;
}

class _Kg {
  const _Kg(this.grams);
  final int grams;
}

/// Appends a row; [_Money] / [_Kg] become styled numbers, others text/int.
void _row(Sheet s, List<Object?> cells, {bool header = false}) {
  final r = s.maxRows;
  for (var c = 0; c < cells.length; c++) {
    final v = cells[c];
    final cell = s.cell(
      CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r),
    );
    switch (v) {
      case null:
        break;
      case _Money(:final millimes):
        cell.value = DoubleCellValue(millimes / 1000);
        cell.cellStyle = _moneyStyle;
      case _Kg(:final grams):
        cell.value = DoubleCellValue(grams / 1000);
        cell.cellStyle = _kgStyle;
      case int():
        cell.value = IntCellValue(v);
      case String():
        cell.value = TextCellValue(v);
      default:
        cell.value = TextCellValue(v.toString());
    }
    if (header) cell.cellStyle = _headStyle;
  }
}

void _paymentsSheet(Sheet s, Iterable<Payment> payments) {
  _row(s, [
    S.colDate,
    S.colDirection,
    S.colAmount,
    S.colNote,
    S.colStatus,
  ], header: true);
  final sorted = payments.toList()..sort((a, b) => a.date.compareTo(b.date));
  for (final p in sorted) {
    _row(s, [
      _date(p.date),
      p.direction == PaymentDirection.fromBuyer
          ? S.paymentFromBuyer
          : S.paymentToFarmer,
      _Money(p.amountMillimes),
      p.note,
      _status(p.isCancelled),
    ]);
  }
}

Future<Uint8List> exportFarmerAccount({
  required Farmer farmer,
  required Iterable<Movement> movements,
  required Map<String, DeliveryPrice> prices,
  required Iterable<Payment> payments,
}) async {
  final wb = _Workbook(S.sheetAccount);
  final deliveries =
      movements
          .where(
            (m) => m.kind == MovementKind.delivery && m.farmerId == farmer.id,
          )
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  final mine = payments
      .where(
        (p) =>
            p.direction == PaymentDirection.toFarmer && p.partyId == farmer.id,
      )
      .toList();

  final acc = farmerAccount(farmer.id, movements, prices, payments);
  final summary = wb.sheet(S.sheetAccount);
  _row(summary, [S.farmerNumber, S.name], header: true);
  _row(summary, [farmer.number, farmer.name]);
  _row(summary, [
    S.colNetKg,
    S.colTotalValue,
    S.colPaid,
    S.iOweHim,
  ], header: true);
  _row(summary, [
    _Kg(acc.netGrams),
    _Money(acc.valueMillimes),
    _Money(acc.paidMillimes),
    _Money(acc.owedByMeMillimes),
  ]);

  final d = wb.sheet(S.sheetDeliveries);
  _row(d, [
    S.colDate,
    S.receiptBoxes,
    S.colGrossKg,
    S.colTareKg,
    S.colNetKg,
    S.receiptVariety,
    S.colPricePerKg,
    S.colValue,
    S.colStatus,
  ], header: true);
  for (final m in deliveries) {
    final p = prices[m.id];
    final ws = m.weighings ?? const <Weighing>[];
    if (ws.length > 1) {
      // One row per weighing, each at its grade's price.
      for (final w in ws) {
        final net = w.netGrams;
        _row(d, [
          _date(m.date),
          w.boxCount,
          _Kg(w.grossGrams),
          _Kg(w.tareGrams),
          net == null ? null : _Kg(net),
          w.variety,
          p == null ? null : _Money(p.priceFor(w.variety)),
          p == null || net == null
              ? null
              : _Money(
                  valueMillimes(
                    grams: net,
                    priceMillimesPerKg: p.priceFor(w.variety),
                  ),
                ),
          _status(m.isCancelled),
        ]);
      }
      continue;
    }
    final net = m.netGrams;
    _row(d, [
      _date(m.date),
      m.boxCount,
      m.grossGrams == null ? null : _Kg(m.grossGrams!),
      m.tareGrams == null ? null : _Kg(m.tareGrams!),
      net == null ? null : _Kg(net),
      m.variety ?? '',
      p == null ? null : _Money(p.buyPriceMillimesPerKg),
      p == null || net == null
          ? null
          : _Money(
              valueMillimes(
                grams: net,
                priceMillimesPerKg: p.buyPriceMillimesPerKg,
              ),
            ),
      _status(m.isCancelled),
    ]);
  }
  _paymentsSheet(wb.sheet(S.sheetPayments), mine);
  return wb.bytes();
}

Future<Uint8List> exportBuyerAccount({
  required Buyer buyer,
  required Iterable<Movement> movements,
  required Map<String, ShipmentPrice> prices,
  required Iterable<Payment> payments,
}) async {
  final wb = _Workbook(S.sheetAccount);
  final trucks =
      movements
          .where(
            (m) => m.kind == MovementKind.shipment && m.buyerId == buyer.id,
          )
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  final mine = payments
      .where(
        (p) =>
            p.direction == PaymentDirection.fromBuyer && p.partyId == buyer.id,
      )
      .toList();

  final acc = buyerAccount(buyer.id, movements, prices, payments);
  final summary = wb.sheet(S.sheetAccount);
  _row(summary, [S.name, S.colType], header: true);
  _row(summary, [
    buyer.name,
    buyer.type == BuyerType.factory ? S.buyerFactory : S.buyerPerson,
  ]);
  _row(summary, [
    S.colFactoryKg,
    S.colSaleValue,
    S.colPaid,
    S.owesMe,
  ], header: true);
  _row(summary, [
    _Kg(acc.factoryGrams),
    _Money(acc.saleMillimes),
    _Money(acc.paidMillimes),
    _Money(acc.owesMeMillimes),
  ]);

  final t = wb.sheet(S.sheetTrucks);
  _row(t, [
    S.colDate,
    S.colPlate,
    S.colDriver,
    S.receiptBoxes,
    S.colAgencyNetKg,
    S.colFactoryKg,
    S.colSaleValue,
    S.colStatus,
  ], header: true);
  for (final m in trucks) {
    final p = prices[m.id];
    final net = m.netGrams;
    _row(t, [
      _date(m.date),
      m.truck?.plate ?? '',
      m.truck?.driverName ?? '',
      m.boxCount,
      net == null ? null : _Kg(net),
      p == null ? null : _Kg(p.factoryWeightGrams),
      p == null ? null : _Money(saleValueMillimes(p)),
      _status(m.isCancelled),
    ]);
  }
  _paymentsSheet(wb.sheet(S.sheetPayments), mine);
  return wb.bytes();
}

class _SeasonArgs {
  _SeasonArgs(
    this.farmers,
    this.buyers,
    this.movements,
    this.deliveryPrices,
    this.shipmentPrices,
    this.payments,
    this.expenses,
  );
  final List<Farmer> farmers;
  final List<Buyer> buyers;
  final List<Movement> movements;
  final Map<String, DeliveryPrice> deliveryPrices;
  final Map<String, ShipmentPrice> shipmentPrices;
  final List<Payment> payments;
  final List<Expense> expenses;
}

Uint8List _buildSeason(_SeasonArgs a) {
  final wb = _Workbook(S.farmersTitle);
  final fs = wb.sheet(S.farmersTitle);
  _row(fs, [
    S.farmerNumber,
    S.name,
    S.phone,
    S.colNetKg,
    S.colTotalValue,
    S.colPaid,
    S.iOweHim,
  ], header: true);
  final farmers = [...a.farmers]..sort((x, y) => x.number.compareTo(y.number));
  for (final f in farmers) {
    final acc = farmerAccount(f.id, a.movements, a.deliveryPrices, a.payments);
    _row(fs, [
      f.number,
      f.name,
      f.phone,
      _Kg(acc.netGrams),
      _Money(acc.valueMillimes),
      _Money(acc.paidMillimes),
      _Money(acc.owedByMeMillimes),
    ]);
  }

  final bs = wb.sheet(S.buyersTitle);
  _row(bs, [
    S.name,
    S.colType,
    S.phone,
    S.colFactoryKg,
    S.colSaleValue,
    S.colPaid,
    S.owesMe,
  ], header: true);
  for (final b in a.buyers) {
    final acc = buyerAccount(b.id, a.movements, a.shipmentPrices, a.payments);
    _row(bs, [
      b.name,
      b.type == BuyerType.factory ? S.buyerFactory : S.buyerPerson,
      b.phone,
      _Kg(acc.factoryGrams),
      _Money(acc.saleMillimes),
      _Money(acc.paidMillimes),
      _Money(acc.owesMeMillimes),
    ]);
  }

  final es = wb.sheet(S.expensesTitle);
  _row(es, [
    S.colDate,
    S.colCategory,
    S.colAmount,
    S.colNote,
    S.colPlate,
    S.colStatus,
  ], header: true);
  final plates = {
    for (final m in a.movements)
      if (m.kind == MovementKind.shipment) m.id: m.truck?.plate ?? '',
  };
  final expenses = [...a.expenses]..sort((x, y) => x.date.compareTo(y.date));
  for (final e in expenses) {
    _row(es, [
      _date(e.date),
      e.category,
      _Money(e.amountMillimes),
      e.note,
      plates[e.truckMovementId] ?? '',
      _status(e.isCancelled),
    ]);
  }
  return wb.bytes();
}

/// Whole-season workbook: الفلاحة (per farmer), المشترين (per buyer) and
/// المصاريف. Built off the UI isolate since it can be large.
Future<Uint8List> exportSeason({
  required List<Farmer> farmers,
  required List<Buyer> buyers,
  required List<Movement> movements,
  required Map<String, DeliveryPrice> deliveryPrices,
  required Map<String, ShipmentPrice> shipmentPrices,
  required List<Payment> payments,
  required List<Expense> expenses,
}) => compute(
  _buildSeason,
  _SeasonArgs(
    farmers,
    buyers,
    movements,
    deliveryPrices,
    shipmentPrices,
    payments,
    expenses,
  ),
);
