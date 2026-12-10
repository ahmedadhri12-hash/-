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
}) {
  final net = m.netGrams;
  final ws = m.weighings ?? const <Weighing>[];
  final money = includeMoney && price != null;
  final value = money ? price.valueOf(m) : null;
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
      for (final e in m.netByVariety().entries)
        ('${S.receiptNet} ${e.key}', formatKg(e.value)),
      if (money)
        for (final v in m.varieties)
          (S.receiptVarietyPrice(v), formatMoney(price.priceFor(v))),
    ] else ...[
      (S.receiptBoxes, '${m.boxCount}'),
      if (m.grossGrams != null) (S.receiptGross, formatKg(m.grossGrams!)),
      if (m.tareGrams != null) (S.receiptTare, formatKg(m.tareGrams!)),
      if (net != null) (S.receiptNet, formatKg(net)),
      if (m.variety != null && m.variety!.isNotEmpty)
        (S.receiptVariety, m.variety!),
      if (money) (S.receiptPrice, formatMoney(price.buyPriceMillimesPerKg)),
    ],
    if (value != null) (S.receiptValue, formatMoney(value)),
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
  );
  // The weighings go as a table right before the totals heading.
  // The delivery number goes in the heading, big: «المخطر عدد 3».
  final rows = <Object>[
    for (final l in lines.skip(1))
      if (l.$1 != S.receiptDelivery) l,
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
  );
}
