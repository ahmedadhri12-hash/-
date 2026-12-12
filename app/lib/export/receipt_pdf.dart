// Voucher for one delivery (بونو مخطر): an RTL PDF in Cairo, printed or
// shared on WhatsApp. The text is
// produced by the pure [receiptLines] so it can be tested without parsing PDF
// content streams.
import 'dart:typed_data';

import '../domain/models.dart';
import '../domain/units.dart';
import '../strings.dart';
import 'voucher_pdf.dart';

String _fullDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Money of a delivery by grade: its net, the price per kg (the delivery's
/// price, else the one agreed with the farmer; 0 when none) and its value.
typedef GradeMoney = ({String grade, int net, int price, int value});

List<GradeMoney> receiptMoney({
  required Farmer f,
  required Movement m,
  DeliveryPrice? price,
}) => [
  for (final e in m.netByVariety().entries)
    () {
      final p = price?.priceFor(e.key) ?? f.agreedPrices[e.key] ?? 0;
      return (
        grade: e.key,
        net: e.value,
        price: p,
        value: valueMillimes(grams: e.value, priceMillimesPerKg: p),
      );
    }(),
];

/// (label, value) rows of the receipt. The first row is the agency name as a
/// title (empty value). Price and value appear only when [includeMoney] and a
/// price exists; a cancelled movement is tagged ملغي. A delivery weighed in
/// batches lists each weighing, then the totals.
List<(String, String)> receiptLines({
  required Farmer f,
  required Movement m,
  DeliveryPrice? price,
  required bool includeMoney,
  String agencyName = S.appTitle,
  int? deliveryIndex,
  bool listWeighings = true,
  bool moneyRows = true,
}) {
  final net = m.netGrams;
  final ws = m.weighings ?? const <Weighing>[];
  final money = includeMoney ? receiptMoney(f: f, m: m, price: price) : null;
  final priced = money != null && money.any((g) => g.price > 0);
  return [
    (agencyName, ''),
    if (m.isCancelled) (S.receiptStatus, S.cancelledTag),
    if (deliveryIndex != null) (S.receiptDelivery, '$deliveryIndex'),
    (S.farmerNumber, '${f.number}'),
    (S.name, f.name),
    (S.dateField, _fullDate(m.date)),
    if (ws.length > 1) ...[
      for (var i = 0; listWeighings && i < ws.length; i++) ...[
        voucherDivider,
        ('${S.weighingN(i + 1)} · ${ws[i].variety}', ''),
        (S.receiptBoxes, '${ws[i].boxCount}'),
        (S.receiptGross, formatKg(ws[i].grossGrams)),
        (S.receiptTare, formatKg(ws[i].tareGrams)),
        if (ws[i].netGrams != null) (S.receiptNet, formatKg(ws[i].netGrams!)),
      ],
      voucherDivider,
      (S.receiptTotal, ''),
      (S.receiptBoxes, '${m.boxCount}'),
      if (m.grossGrams != null) (S.receiptGross, formatKg(m.grossGrams!)),
      if (net != null) (S.receiptNet, formatKg(net)),
      if (!priced)
        for (final e in m.netByVariety().entries)
          ('${S.receiptNet} ${e.key}', formatKg(e.value)),
    ] else ...[
      (S.receiptBoxes, '${m.boxCount}'),
      if (m.grossGrams != null) (S.receiptGross, formatKg(m.grossGrams!)),
      if (m.tareGrams != null) (S.receiptTare, formatKg(m.tareGrams!)),
      if (net != null) (S.receiptNet, formatKg(net)),
      if (m.variety != null && m.variety!.isNotEmpty)
        (S.receiptVariety, m.variety!),
    ],
    // Each grade: its net, the price of a kg and its money; then the total.
    if (priced && moneyRows) ...[
      voucherDivider,
      for (final g in money) ...[
        if (g.grade.isNotEmpty) (g.grade, ''),
        ('${S.receiptNet} ${g.grade}'.trim(), formatKg(g.net)),
        (
          S.receiptPriceOf(g.grade).trim(),
          g.price > 0 ? formatMoney(g.price) : '—',
        ),
        (
          S.receiptMoneyOf(g.grade).trim(),
          g.price > 0 ? formatMoney(g.value) : '—',
        ),
      ],
      voucherDivider,
      (S.receiptTotalMoney, formatMoney(money.fold(0, (t, g) => t + g.value))),
    ],
  ];
}

/// The delivery voucher (بونو مخطر) the farmer keeps until he is paid.
Future<Uint8List> buildDeliveryReceipt({
  required Farmer f,
  required Movement m,
  DeliveryPrice? price,
  required bool includeMoney,
  String agencyName = S.appTitle,
  int? deliveryIndex,
  VoucherPaper paper = VoucherPaper.a5,
  Uint8List? agencySignature,
}) {
  final ws = m.weighings ?? const <Weighing>[];
  final table = ws.length > 1;
  final lines = receiptLines(
    f: f,
    m: m,
    price: price,
    includeMoney: includeMoney,
    agencyName: agencyName,
    deliveryIndex: deliveryIndex,
    listWeighings: !table,
    moneyRows: false,
  );
  // The weighings go as a table right before the totals heading.
  // The delivery number goes in the heading, big: «المخطر عدد 3».
  final money = includeMoney ? receiptMoney(f: f, m: m, price: price) : null;
  final priced = money != null && money.any((g) => g.price > 0);
  final rows = <Object>[
    for (final l in lines.skip(1))
      if (l.$1 != S.receiptDelivery) l,
    // The money as a table: grade, net, price of a kg, money; then the total.
    if (priced) ...[
      VoucherTable(
        headers: const [
          S.receiptVariety,
          S.receiptNet,
          S.receiptPricePerKg,
          S.receiptMoney,
        ],
        rows: [
          for (final g in money)
            [
              g.grade.isEmpty ? '—' : g.grade,
              formatKg(g.net),
              g.price > 0 ? formatMoney(g.price) : '—',
              g.price > 0 ? formatMoney(g.value) : '—',
            ],
        ],
      ),
      (S.receiptTotalMoney, formatMoney(money.fold(0, (t, g) => t + g.value))),
    ],
  ];
  if (table) {
    final at = rows.indexOf((S.receiptTotal, ''));
    rows.insert(
      at < 0 ? rows.length : at,
      VoucherTable(
        headers: const [
          S.weighingShort,
          S.receiptVariety,
          S.receiptBoxesShort,
          S.receiptGross,
          S.receiptTare,
          S.receiptNet,
        ],
        rows: [
          for (var i = 0; i < ws.length; i++)
            [
              S.weighingN(i + 1),
              ws[i].variety,
              '${ws[i].boxCount}',
              formatKg(ws[i].grossGrams),
              formatKg(ws[i].tareGrams),
              ws[i].netGrams == null ? '—' : formatKg(ws[i].netGrams!),
            ],
        ],
      ),
    );
  }
  return buildVoucherPdf(
    title: lines.first.$1,
    subtitle: deliveryIndex == null
        ? S.deliveryVoucher
        : '${S.deliveryVoucher} · ${S.deliveryNumberN(deliveryIndex)}',
    rows: rows,
    footer: S.receiptKeepNote,
    signers: const [S.signAgency, S.signFarmer],
    paper: paper,
    agencySignature: agencySignature,
  );
}
