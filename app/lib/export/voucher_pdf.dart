// Printable vouchers (بونو): a title, (label, value) rows and a footer note,
// on A5 or A4 (or two A5 copies on one A4 sheet) for a normal printer, or on
// a receipt roll for a thermal printer. Each voucher ends with signatures.
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../strings.dart';

/// A5 or A4 sheet, two A5 copies side by side on an A4 sheet, or the
/// printable width of a 58 / 80 mm thermal roll.
enum VoucherPaper {
  a5,
  a4,
  a5Twice,
  roll58,
  roll80;

  /// A paper sheet (for a normal printer or a PDF), not a thermal roll.
  bool get isSheet => this == a5 || this == a4 || this == a5Twice;
}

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
  VoucherPaper.a4 => PdfPageFormat.a4.copyWith(
    marginLeft: 40,
    marginRight: 40,
    marginTop: 40,
    marginBottom: 40,
  ),
  VoucherPaper.a5Twice => PdfPageFormat.a4.landscape.copyWith(
    marginLeft: 20,
    marginRight: 20,
    marginTop: 20,
    marginBottom: 20,
  ),
  VoucherPaper.a5 => PdfPageFormat.a5.copyWith(
    marginLeft: 24,
    marginRight: 24,
    marginTop: 20,
    marginBottom: 20,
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
/// (label, value) record or a [VoucherTable] — then [footer] and a space for
/// each of [signers] to sign. A5 and A4 run onto more pages when long; two
/// copies on A4 are shrunk to fit; a roll is as long as needed.
///
/// [agencySignature] (a transparent PNG, "Ma signature") is drawn in the
/// space of the [agencySigner] line; every other line stays empty.
Future<Uint8List> buildVoucherPdf({
  required String title,
  required String subtitle,
  required List<Object> rows,
  String? footer,
  List<String> signers = const [],
  VoucherPaper paper = VoucherPaper.a5,
  Uint8List? agencySignature,
  String agencySigner = S.signAgency,
}) async {
  final signed = agencySignature != null && agencySignature.isNotEmpty;
  final small = paper == VoucherPaper.roll58;
  final plainGap = small ? 28.0 : 30.0;
  if (!signed) {
    return (await _voucher(
      title,
      subtitle,
      rows,
      footer,
      signers,
      paper,
      null,
      agencySigner,
      plainGap,
    )).$1;
  }
  // With a signature the space above the lines grows so it reads at a
  // natural size, unless that pushes a sheet voucher onto one more page:
  // then it keeps the usual space.
  final tall = await _voucher(
    title,
    subtitle,
    rows,
    footer,
    signers,
    paper,
    agencySignature,
    agencySigner,
    small ? 32.0 : 40.0,
  );
  if (!paper.isSheet || paper == VoucherPaper.a5Twice || tall.$2 == 1) {
    return tall.$1;
  }
  final usual = await _voucher(
    title,
    subtitle,
    rows,
    footer,
    signers,
    paper,
    agencySignature,
    agencySigner,
    plainGap,
  );
  return usual.$2 < tall.$2 ? usual.$1 : tall.$1;
}

/// The voucher and its page count, with [signGap] above the signature lines.
Future<(Uint8List, int)> _voucher(
  String title,
  String subtitle,
  List<Object> rows,
  String? footer,
  List<String> signers,
  VoucherPaper paper,
  Uint8List? agencySignature,
  String agencySigner,
  double signGap,
) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Cairo-Bold.ttf'),
  );
  final small = paper == VoucherPaper.roll58;
  final base = small ? 9.5 : (paper == VoucherPaper.a4 ? 12.5 : 11.0);
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  final signature = agencySignature == null || agencySignature.isEmpty
      ? null
      : pw.MemoryImage(agencySignature);
  // The signature sits on the line, as tall as the gap above it and never
  // wider than most of its column.
  pw.Widget signSpace(String signer) {
    if (signature == null || signer != agencySigner) {
      return pw.SizedBox(height: signGap);
    }
    return pw.SizedBox(
      height: signGap,
      child: pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6),
        child: pw.Image(
          signature,
          fit: pw.BoxFit.contain,
          alignment: pw.Alignment.bottomCenter,
        ),
      ),
    );
  }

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
    if (!paper.isSheet) {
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
    pw.Divider(thickness: 1.2, height: 10),
    for (final r in rows) ...item(r),
    pw.Divider(thickness: 1.2, height: 10),
    if (footer != null)
      pw.Text(
        footer,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(fontSize: base - 0.5),
      ),
    if (signers.isEmpty)
      pw.SizedBox(height: small ? 18 : 30)
    else
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final s in signers)
              pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 4),
                  child: pw.Column(
                    children: [
                      pw.Text(
                        s,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          fontSize: base - 1,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      signSpace(s),
                      pw.Divider(thickness: 0.6, height: 2),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    pw.SizedBox(height: small ? 12 : 0),
  ];
  if (paper == VoucherPaper.a5Twice) {
    final f = _format(paper);
    const gap = 24.0;
    final width = (f.availableWidth - gap) / 2;
    // A5 is half of A4: each copy is laid out at its own width, then shrunk
    // if it is too tall for the half sheet.
    pw.Widget copy() => pw.SizedBox(
      width: width,
      height: f.availableHeight,
      child: pw.FittedBox(
        fit: pw.BoxFit.scaleDown,
        alignment: pw.Alignment.topCenter,
        child: pw.SizedBox(
          width: width,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            mainAxisSize: pw.MainAxisSize.min,
            children: children,
          ),
        ),
      ),
    );
    doc.addPage(
      pw.Page(
        pageFormat: f,
        textDirection: pw.TextDirection.rtl,
        build: (_) => pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            copy(),
            pw.SizedBox(
              width: gap,
              height: f.availableHeight,
              child: pw.Center(
                child: pw.Container(
                  width: 0.5,
                  height: f.availableHeight,
                  color: PdfColors.grey500,
                ),
              ),
            ),
            copy(),
          ],
        ),
      ),
    );
  } else if (paper.isSheet) {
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
  final bytes = await doc.save();
  return (bytes, doc.document.pdfPageList.pages.length);
}
