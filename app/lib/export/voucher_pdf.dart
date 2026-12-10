// Printable vouchers (بونو): a title, (label, value) rows and a footer note,
// on A5 for a normal printer or on a receipt roll for a thermal printer.
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// A5 sheet, or the printable width of a 58 / 80 mm thermal roll.
enum VoucherPaper { a5, roll58, roll80 }

/// A table inside a voucher (one line per weighing, per box line ...). On a
/// thermal roll, too narrow for columns, each line becomes a small section.
class VoucherTable {
  const VoucherTable({required this.headers, required this.rows});
  final List<String> headers;
  final List<List<String>> rows;
}

/// A row with this label draws a line between sections.
const voucherDivider = ('—', '');

/// A row whose value is empty and label is not [voucherDivider]: a section
/// heading.
bool isVoucherHeading((String, String) r) =>
    r.$2.isEmpty && r != voucherDivider;

PdfPageFormat _format(VoucherPaper p) => switch (p) {
  VoucherPaper.a5 => PdfPageFormat.a5.copyWith(
    marginLeft: 28,
    marginRight: 28,
    marginTop: 28,
    marginBottom: 28,
  ),
  // Printable widths: 48 mm (384 dots) and 72 mm (576 dots) at 203 dpi.
  VoucherPaper.roll58 => const PdfPageFormat(
    48 * PdfPageFormat.mm,
    double.infinity,
    marginAll: 1 * PdfPageFormat.mm,
  ),
  VoucherPaper.roll80 => const PdfPageFormat(
    72 * PdfPageFormat.mm,
    double.infinity,
    marginAll: 1.5 * PdfPageFormat.mm,
  ),
};

/// [title] (agency name), [subtitle] (kind of voucher), the rows — each a
/// (label, value) record or a [VoucherTable] — then [footer] and a space to
/// sign. A5 runs onto more pages when long; a roll is as long as needed.
Future<Uint8List> buildVoucherPdf({
  required String title,
  required String subtitle,
  required List<Object> rows,
  String? footer,
  VoucherPaper paper = VoucherPaper.a5,
}) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Bold.ttf'),
  );
  final small = paper == VoucherPaper.roll58;
  final base = small ? 9.5 : 11.0;
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  pw.Widget row((String, String) r) {
    if (r == voucherDivider) return pw.Divider(thickness: 0.7, height: 8);
    if (isVoucherHeading(r)) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(top: 4, bottom: 1),
        child: pw.Text(
          r.$1,
          style: pw.TextStyle(
            fontSize: base + 1,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      );
    }
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 0.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Text(r.$1, style: pw.TextStyle(fontSize: base)),
          ),
          pw.SizedBox(width: 6),
          pw.Text(
            r.$2,
            style: pw.TextStyle(
              fontSize: base + 1,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  List<pw.Widget> item(Object r) {
    if (r is (String, String)) return [row(r)];
    final t = r as VoucherTable;
    if (paper != VoucherPaper.a5) {
      return [
        for (final line in t.rows) ...[
          row(voucherDivider),
          row((line.first, '')),
          for (var i = 1; i < line.length && i < t.headers.length; i++)
            row((t.headers[i], line[i])),
        ],
        row(voucherDivider),
      ];
    }
    return [
      pw.SizedBox(height: 4),
      pw.TableHelper.fromTextArray(
        // The table lays columns left to right: reversed so the first
        // column reads on the right.
        headers: t.headers.reversed.toList(),
        data: [for (final r in t.rows) r.reversed.toList()],
        headerStyle: pw.TextStyle(
          fontSize: base - 1,
          fontWeight: pw.FontWeight.bold,
        ),
        cellStyle: pw.TextStyle(fontSize: base - 1),
        headerAlignment: pw.Alignment.center,
        cellAlignment: pw.Alignment.center,
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      ),
      pw.SizedBox(height: 4),
    ];
  }

  final children = <pw.Widget>[
    pw.Center(
      child: pw.Text(
        title,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(fontSize: base + 7, fontWeight: pw.FontWeight.bold),
      ),
    ),
    pw.Center(
      child: pw.Text(
        subtitle,
        style: pw.TextStyle(fontSize: base + 2, fontWeight: pw.FontWeight.bold),
      ),
    ),
    pw.Divider(thickness: 1.2),
    for (final r in rows) ...item(r),
    pw.Divider(thickness: 1.2),
    if (footer != null)
      pw.Text(
        footer,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(fontSize: base - 0.5),
      ),
    pw.SizedBox(height: small ? 18 : 30),
  ];
  if (paper == VoucherPaper.a5) {
    doc.addPage(
      pw.MultiPage(
        pageFormat: _format(paper),
        textDirection: pw.TextDirection.rtl,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        build: (_) => children,
      ),
    );
  } else {
    doc.addPage(
      pw.Page(
        pageFormat: _format(paper),
        textDirection: pw.TextDirection.rtl,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
  return doc.save();
}
