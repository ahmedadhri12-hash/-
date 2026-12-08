// WhatsApp receipt for one delivery (مخطر): an A6 RTL PDF in Cairo. The text is
// produced by the pure [receiptLines] so it can be tested without parsing PDF
// content streams.
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/models.dart';
import '../domain/units.dart';
import '../strings.dart';

String _fullDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// (label, value) rows of the receipt. The first row is the agency name as a
/// title (empty value). Price and value appear only when [includeMoney] and a
/// price exists; a cancelled movement is tagged ملغي.
List<(String, String)> receiptLines({
  required Farmer f,
  required Movement m,
  DeliveryPrice? price,
  required bool includeMoney,
  String agencyName = S.appTitle,
  int? deliveryIndex,
}) {
  final net = m.netGrams;
  return [
    (agencyName, ''),
    if (m.isCancelled) (S.receiptStatus, S.cancelledTag),
    if (deliveryIndex != null) (S.receiptDelivery, '$deliveryIndex'),
    (S.farmerNumber, '${f.number}'),
    (S.name, f.name),
    (S.dateField, _fullDate(m.date)),
    (S.receiptBoxes, '${m.boxCount}'),
    if (m.grossGrams != null) (S.receiptGross, formatKg(m.grossGrams!)),
    if (m.tareGrams != null) (S.receiptTare, formatKg(m.tareGrams!)),
    if (net != null) (S.receiptNet, formatKg(net)),
    if (m.variety != null && m.variety!.isNotEmpty)
      (S.receiptVariety, m.variety!),
    if (includeMoney && price != null) ...[
      (S.receiptPrice, formatMoney(price.buyPriceMillimesPerKg)),
      if (net != null)
        (
          S.receiptValue,
          formatMoney(
            valueMillimes(
              grams: net,
              priceMillimesPerKg: price.buyPriceMillimesPerKg,
            ),
          ),
        ),
    ],
  ];
}

Future<Uint8List> buildDeliveryReceipt({
  required Farmer f,
  required Movement m,
  DeliveryPrice? price,
  required bool includeMoney,
  String agencyName = S.appTitle,
  int? deliveryIndex,
}) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Bold.ttf'),
  );
  final lines = receiptLines(
    f: f,
    m: m,
    price: price,
    includeMoney: includeMoney,
    agencyName: agencyName,
    deliveryIndex: deliveryIndex,
  );
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a6,
      margin: const pw.EdgeInsets.all(18),
      textDirection: pw.TextDirection.rtl,
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(
            child: pw.Text(
              lines.first.$1,
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.Divider(),
          for (final (label, value) in lines.skip(1))
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(label, style: const pw.TextStyle(fontSize: 13)),
                  pw.Text(
                    value,
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
  return doc.save();
}
