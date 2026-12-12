// Vouchers for a truck (فاتورة شاحنة) and for boxes going in or out
// (بونو صناديق). Like the delivery voucher, rows are built by pure functions
// so tests can read them without parsing the PDF.
import 'dart:typed_data';

import '../domain/models.dart';
import '../domain/units.dart';
import '../strings.dart';
import 'voucher_pdf.dart';

String _fullDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// One grade on the truck invoice: its weight and, with money, its price of a
/// kg and line total.
typedef TruckLine = ({String grade, int grams, int? price, int? value});

/// Grades on the truck. With [sale] (owner, money chosen) the factory's
/// weights and prices; otherwise the agency's nets by grade. The weighings
/// themselves are never listed.
List<TruckLine> truckLines(Movement m, {ShipmentPrice? sale}) {
  final priced = sale?.saleLines ?? const <SaleLine>[];
  if (priced.isNotEmpty) {
    return [
      for (final l in priced)
        (
          grade: l.variety,
          grams: l.factoryGrams,
          price: l.priceMillimesPerKg,
          value: valueMillimes(
            grams: l.factoryGrams,
            priceMillimesPerKg: l.priceMillimesPerKg,
          ),
        ),
    ];
  }
  final lines = m.varietyLines ?? const <VarietyLine>[];
  if (lines.isNotEmpty) {
    return [
      for (final l in lines)
        (grade: l.variety, grams: l.agencyNetGrams, price: null, value: null),
    ];
  }
  final net = m.netGrams;
  return [
    if (net != null)
      (grade: m.variety ?? '', grams: net, price: null, value: null),
  ];
}

/// (label, value) rows of the truck invoice, after the title.
List<(String, String)> truckInvoiceLines({
  required Movement m,
  required String sellerName,
  required String buyerName,
  ShipmentPrice? sale,
}) {
  final t = m.truck;
  final lines = truckLines(m, sale: sale);
  final money = lines.any((l) => l.price != null);
  final total = lines.fold<int>(0, (s, l) => s + l.grams);
  return [
    if (m.isCancelled) (S.receiptStatus, S.cancelledTag),
    (S.sellerField, sellerName),
    (S.invoiceBuyerField, buyerName),
    (S.dateField, _fullDate(m.date)),
    if (t != null && t.plate.isNotEmpty) (S.plateField, t.plate),
    if (t != null && t.driverName.isNotEmpty)
      (
        S.driverNameField,
        [t.driverName, t.driverPhone].where((x) => x.isNotEmpty).join(' · '),
      ),
    voucherDivider,
    (S.receiptBoxes, '${m.boxCount}'),
    (S.truckTotalWeight, formatKg(total)),
    if (money)
      (
        S.truckTotalMoney,
        formatMoney(lines.fold<int>(0, (s, l) => s + (l.value ?? 0))),
      ),
  ];
}

Future<Uint8List> buildTruckInvoice({
  required Movement m,
  required String sellerName,
  required String buyerName,
  required String signer,
  ShipmentPrice? sale,
  VoucherPaper paper = VoucherPaper.a5,
  Uint8List? agencySignature,
}) {
  final lines = truckLines(m, sale: sale);
  final money = lines.any((l) => l.price != null);
  final head = truckInvoiceLines(
    m: m,
    sellerName: sellerName,
    buyerName: buyerName,
    sale: sale,
  );
  final at = head.indexOf(voucherDivider) + 1;
  return buildVoucherPdf(
    title: sellerName,
    subtitle: S.truckInvoice,
    rows: [
      ...head.take(at),
      VoucherTable(
        headers: [
          S.receiptVariety,
          S.truckWeight,
          if (money) ...[S.receiptPricePerKg, S.truckLineTotal],
        ],
        rows: [
          for (final l in lines)
            [
              l.grade.isEmpty ? S.noGrade : l.grade,
              formatKg(l.grams),
              if (money) ...[
                formatMoney(l.price ?? 0),
                formatMoney(l.value ?? 0),
              ],
            ],
        ],
      ),
      ...head.skip(at),
    ],
    signers: [S.signAgency, signer],
    paper: paper,
    agencySignature: agencySignature,
  );
}

/// (label, value) rows of a box voucher: who, when, whose boxes, how many.
List<(String, String)> boxVoucherLines({
  required Movement m,
  required String partyLabel,
  required String partyName,
  String? ownerName,
}) => [
  if (m.isCancelled) (S.receiptStatus, S.cancelledTag),
  (partyLabel, partyName),
  (S.dateField, _fullDate(m.date)),
  if (ownerName != null) (S.boxOwner, ownerName),
  (S.receiptBoxes, '${m.boxCount}'),
  if (m.note.trim().isNotEmpty) (S.noteField, m.note.trim()),
];

Future<Uint8List> buildBoxVoucher({
  required Movement m,
  required String agencyName,
  required String subtitle,
  required String partyLabel,
  required String partyName,
  required String signer,
  String? ownerName,
  VoucherPaper paper = VoucherPaper.a5,
  Uint8List? agencySignature,
}) => buildVoucherPdf(
  title: agencyName,
  subtitle: subtitle,
  rows: boxVoucherLines(
    m: m,
    partyLabel: partyLabel,
    partyName: partyName,
    ownerName: ownerName,
  ),
  signers: [S.signAgency, signer],
  paper: paper,
  agencySignature: agencySignature,
);
