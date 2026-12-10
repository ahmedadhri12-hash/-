// The owner's summary report (تقرير ملخّص) as an A4 PDF: the period's
// totals, then farmers, buyers, trucks and expenses as tables. Accounts
// (what is owed either way) run up to the end of the period.
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/accounts.dart';
import '../domain/models.dart';
import '../domain/units.dart';
import '../strings.dart';

String _d(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// One table of the report: a title, headers and text rows.
typedef ReportTable = ({
  String title,
  List<String> headers,
  List<List<String>> rows,
});

/// The report's content, kept apart from the PDF so tests can read it.
({List<(String, String)> totals, List<ReportTable> tables}) reportContent({
  required List<Farmer> farmers,
  required List<Buyer> buyers,
  required List<Movement> movements,
  required Map<String, DeliveryPrice> deliveryPrices,
  required Map<String, ShipmentPrice> shipmentPrices,
  required List<Payment> payments,
  required List<Expense> expenses,
  required DateRange range,
}) {
  final upTo = [
    for (final m in movements)
      if (!m.date.isAfter(range.to)) m,
  ];
  final paidUpTo = [
    for (final p in payments)
      if (!p.date.isAfter(range.to)) p,
  ];
  final s = summarize(
    movements: movements,
    prices: deliveryPrices,
    shipmentPrices: shipmentPrices,
    payments: payments,
    expenses: expenses,
    range: range,
    personBuyerIds: {
      for (final b in buyers)
        if (b.type == BuyerType.person) b.id,
    },
  );
  final totals = <(String, String)>[
    (S.datesInKg, formatKg(s.datesInGrams)),
    (S.datesOutKg, formatKg(s.datesOutGrams)),
    (S.received, formatMoney(s.receivedMillimes)),
    (S.factoriesOweMe, formatMoney(s.owedToMeMillimes)),
    (S.paidOut, formatMoney(s.paidOutMillimes)),
    (S.iOweFarmers, formatMoney(s.iOweMillimes)),
    (S.expensesTotal, formatMoney(s.expensesMillimes)),
    (S.approxProfit, formatMoney(s.profitMillimes)),
    (S.boxesWithFarmers, '${s.totalWithFarmers}'),
    (S.boxesEmptyInAgency, '${s.totalEmptyInAgency}'),
  ];

  final fs = [...farmers]..sort((a, b) => a.number.compareTo(b.number));
  final farmerRows = <List<String>>[];
  for (final f in fs) {
    final a = farmerAccount(f.id, upTo, deliveryPrices, paidUpTo);
    if (a.netGrams == 0 && a.paidMillimes == 0) continue;
    farmerRows.add([
      '${f.number}',
      f.name,
      formatKg(a.netGrams),
      formatMoney(a.valueMillimes),
      formatMoney(a.paidMillimes),
      formatMoney(a.owedByMeMillimes),
    ]);
  }
  final buyerRows = <List<String>>[];
  for (final b in buyers) {
    final a = buyerAccount(b.id, upTo, shipmentPrices, paidUpTo);
    if (a.factoryGrams == 0 && a.paidMillimes == 0) continue;
    buyerRows.add([
      b.name,
      formatKg(a.factoryGrams),
      formatMoney(a.saleMillimes),
      formatMoney(a.paidMillimes),
      formatMoney(a.owesMeMillimes),
    ]);
  }
  final names = {for (final b in buyers) b.id: b.name};
  final trucks =
      movements
          .where(
            (m) =>
                m.kind == MovementKind.shipment &&
                !m.isCancelled &&
                range.contains(m.date),
          )
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  final truckRows = [
    for (final m in trucks)
      () {
        final p = shipmentPrices[m.id];
        final net = m.netGrams;
        return [
          _d(m.date),
          names[m.buyerId] ?? '',
          m.truck?.plate ?? '',
          '${m.boxCount}',
          net == null ? '—' : formatKg(net),
          p == null ? '—' : formatKg(p.factoryWeightGrams),
          p == null || p.saleLines.isEmpty
              ? '—'
              : formatMoney(saleValueMillimes(p)),
        ];
      }(),
  ];
  final ex =
      expenses.where((e) => !e.isCancelled && range.contains(e.date)).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  final expenseRows = [
    for (final e in ex)
      [_d(e.date), e.category, formatMoney(e.amountMillimes), e.note],
  ];
  return (
    totals: totals,
    tables: [
      (
        title: S.farmersTitle,
        headers: const [
          S.farmerNumber,
          S.name,
          S.receiptNet,
          S.receiptValue,
          S.colPaid,
          S.iOweHim,
        ],
        rows: farmerRows,
      ),
      (
        title: S.buyersTitle,
        headers: const [
          S.name,
          S.colFactoryKg,
          S.colSaleValue,
          S.colPaid,
          S.owesMe,
        ],
        rows: buyerRows,
      ),
      (
        title: S.sheetTrucks,
        headers: const [
          S.colDate,
          S.invoiceBuyerField,
          S.colPlate,
          S.receiptBoxes,
          S.receiptNet,
          S.colFactoryKg,
          S.colSaleValue,
        ],
        rows: truckRows,
      ),
      (
        title: S.expensesTitle,
        headers: const [S.colDate, S.colCategory, S.colAmount, S.colNote],
        rows: expenseRows,
      ),
    ],
  );
}

Future<Uint8List> buildReportPdf({
  required String agencyName,
  required String seasonName,
  required DateRange range,
  required ({List<(String, String)> totals, List<ReportTable> tables}) content,
}) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Bold.ttf'),
  );
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  const base = 10.0;
  final head = pw.TextStyle(fontSize: base + 3, fontWeight: pw.FontWeight.bold);
  final to = range.to.year >= 9999 ? DateTime.now() : range.to;
  pw.Widget heading(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 12, bottom: 4),
    child: pw.Text(t, style: head),
  );
  pw.Widget table(List<String>? headers, List<List<String>> rows) =>
      pw.TableHelper.fromTextArray(
        // Columns run left to right: reversed so the first reads on the right.
        headers: headers?.reversed.toList(),
        data: [for (final r in rows) r.reversed.toList()],
        headerStyle: pw.TextStyle(
          fontSize: base - 0.5,
          fontWeight: pw.FontWeight.bold,
        ),
        cellStyle: const pw.TextStyle(fontSize: base - 0.5),
        headerAlignment: pw.Alignment.center,
        cellAlignment: pw.Alignment.center,
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.copyWith(
        marginLeft: 32,
        marginRight: 32,
        marginTop: 32,
        marginBottom: 32,
      ),
      textDirection: pw.TextDirection.rtl,
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      footer: (c) => pw.Align(
        alignment: pw.Alignment.center,
        child: pw.Text(
          '${c.pageNumber} / ${c.pagesCount}',
          style: const pw.TextStyle(fontSize: base - 1),
        ),
      ),
      build: (_) => [
        pw.Center(
          child: pw.Text(
            agencyName,
            style: pw.TextStyle(
              fontSize: base + 9,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
        pw.Center(
          child: pw.Text(
            '${S.reportTitle} · $seasonName',
            style: pw.TextStyle(
              fontSize: base + 4,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
        pw.Center(
          child: pw.Text(
            S.reportPeriod(_d(range.from), _d(to)),
            style: const pw.TextStyle(fontSize: base + 1),
          ),
        ),
        pw.Divider(thickness: 1.2),
        heading(S.reportSummary),
        table(
          const ['', ''],
          [
            for (final (k, v) in content.totals) [k, v],
          ],
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 3),
          child: pw.Text(
            S.reportBalancesNote,
            style: const pw.TextStyle(fontSize: base - 1),
          ),
        ),
        for (final t in content.tables) ...[
          heading(t.title),
          if (t.rows.isEmpty)
            pw.Text(S.reportNoRows)
          else
            table(t.headers, t.rows),
        ],
      ],
    ),
  );
  return doc.save();
}
