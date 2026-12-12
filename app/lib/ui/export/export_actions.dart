// UI glue for receipts and Excel exports: asks (owner) whether the receipt
// carries the price, builds the file locally and hands it to the share sheet.
// Failures show a SnackBar in the same style as write failures.
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/signature_store.dart';
import '../../domain/accounts.dart';
import '../../domain/models.dart';
import '../../export/excel_export.dart';
import '../../export/movement_vouchers.dart';
import '../../export/receipt_pdf.dart';
import '../../export/report_pdf.dart';
import '../../export/share_file.dart';
import '../../strings.dart';
import 'print_actions.dart';

void _fail(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(S.exportFailed(describeWriteError(e)))),
  );
}

/// The owner-set agency name, or the app's default.
String agencyNameOf(AppSettings? settings) {
  final name = settings?.agencyName.trim() ?? '';
  return name.isEmpty ? S.appTitle : name;
}

/// [name] without the characters file systems refuse (a buyer or season
/// name may contain `/`, `:` ...).
String safeFileName(String name) =>
    name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

/// The data each Excel export reads. An export starts only once every source
/// has a value: before that the file would silently miss rows.
typedef ExportSources = List<ProviderListenable<AsyncValue<Object?>>>;

final ExportSources farmerExportSources = [
  movementsProvider,
  deliveryPricesProvider,
  paymentsProvider,
];

final ExportSources buyerExportSources = [
  movementsProvider,
  shipmentPricesProvider,
  paymentsProvider,
];

final ExportSources seasonExportSources = [
  farmersProvider,
  buyersProvider,
  movementsProvider,
  deliveryPricesProvider,
  shipmentPricesProvider,
  paymentsProvider,
  expensesProvider,
];

/// Watches [sources] (keeping them loaded) and tells whether all have a value.
bool exportReady(WidgetRef ref, ExportSources sources) =>
    sources.every((p) => ref.watch(p).hasValue);

/// Guard inside the export itself: false (with a SnackBar) while loading.
bool _readyOrSay(BuildContext context, WidgetRef ref, ExportSources sources) {
  if (sources.every((p) => ref.read(p).hasValue)) return true;
  ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text(S.exportLoading)));
  return false;
}

String _stamp(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

/// Owner: choice مع السوم / بلا سوم (null = dismissed). Worker: never money.
Future<bool?> _askIncludeMoney(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (ctx) => SimpleDialog(
    title: const Text(S.receiptPickTitle),
    children: [
      SimpleDialogOption(
        onPressed: () => Navigator.of(ctx).pop(true),
        child: const Text(S.receiptWithPrice),
      ),
      SimpleDialogOption(
        onPressed: () => Navigator.of(ctx).pop(false),
        child: const Text(S.receiptWithoutPrice),
      ),
    ],
  ),
);

/// Receipt PDF of one delivery, printed or shared. With money, the owner's
/// voucher uses the delivery's prices; a worker (who cannot read them) gets
/// the prices agreed with the farmer. The choice is not asked when there is
/// no price to show.
Future<void> shareDeliveryReceipt(
  BuildContext context,
  WidgetRef ref,
  Movement m,
) async {
  final isOwner = ref.read(isOwnerProvider);
  final farmers = ref.read(farmersProvider).value ?? const <Farmer>[];
  final farmer = farmers.where((f) => f.id == m.farmerId).firstOrNull;
  if (farmer == null) return;
  var includeMoney = false;
  if (isOwner || farmer.agreedPrices.values.any((p) => p > 0)) {
    final choice = await _askIncludeMoney(context);
    if (choice == null || !context.mounted) return;
    includeMoney = choice;
  }
  try {
    final prices = includeMoney && isOwner
        ? ref.read(deliveryPricesProvider).value
        : null;
    final price = prices == null ? null : prices[m.id];
    final all = [
      for (final x in ref.read(movementsProvider).value ?? const <Movement>[])
        if (x.kind == MovementKind.delivery && x.farmerId == farmer.id) x,
    ]..sort((a, b) => a.date.compareTo(b.date));
    final index = all.indexWhere((x) => x.id == m.id);
    final agency = agencyNameOf(ref.read(sessionProvider).settings);
    final signature = await agencySignatureFor(ref);
    if (!context.mounted) return;
    await outputVoucher(
      context,
      ref,
      build: (paper) => buildDeliveryReceipt(
        f: farmer,
        m: m,
        price: price,
        includeMoney: includeMoney,
        agencyName: agency,
        deliveryIndex: index < 0 ? null : index + 1,
        paper: paper,
        agencySignature: signature,
      ),
      fileName: safeFileName('receipt-${farmer.number}-${_stamp(m.date)}.pdf'),
    );
  } catch (e) {
    if (context.mounted) _fail(context, e);
  }
}

/// Truck invoice: seller, buyer, the weight of each grade, boxes; with money
/// (owner, once the sale is entered) the price of a kg and totals. Who signs
/// beside the agency owner (driver or client) is asked every time.
Future<void> shareTruckInvoice(
  BuildContext context,
  WidgetRef ref,
  Movement m,
) async {
  final isOwner = ref.read(isOwnerProvider);
  final sale = isOwner
      ? (ref.read(shipmentPricesProvider).value ?? const {})[m.id]
      : null;
  var includeMoney = false;
  if (sale != null && sale.saleLines.isNotEmpty) {
    final choice = await _askIncludeMoney(context);
    if (choice == null || !context.mounted) return;
    includeMoney = choice;
  }
  final signer = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text(S.truckSignerTitle),
      children: [
        for (final (k, label) in const [
          ('signDriver', S.signDriver),
          ('signClient', S.signClient),
        ])
          SimpleDialogOption(
            key: Key(k),
            onPressed: () => Navigator.of(ctx).pop(label),
            child: Text(label),
          ),
      ],
    ),
  );
  if (signer == null || !context.mounted) return;
  try {
    final buyers = ref.read(buyersProvider).value ?? const <Buyer>[];
    final buyer = buyers.where((b) => b.id == m.buyerId).firstOrNull;
    final agency = agencyNameOf(ref.read(sessionProvider).settings);
    final signature = await agencySignatureFor(ref);
    if (!context.mounted) return;
    await outputVoucher(
      context,
      ref,
      build: (paper) => buildTruckInvoice(
        m: m,
        sellerName: agency,
        buyerName: buyer?.name ?? '',
        signer: signer,
        sale: includeMoney ? sale : null,
        paper: paper,
        agencySignature: signature,
      ),
      fileName: safeFileName(
        'truck-${buyer?.name ?? ''}-${_stamp(m.date)}.pdf',
      ),
    );
  } catch (e) {
    if (context.mounted) _fail(context, e);
  }
}

/// Box voucher: a farmer takes boxes (or gets his own back), brings empties
/// back, or a buyer brings or takes back his boxes.
Future<void> shareBoxVoucher(
  BuildContext context,
  WidgetRef ref,
  Movement m,
) async {
  try {
    final buyers = ref.read(buyersProvider).value ?? const <Buyer>[];
    final farmers = ref.read(farmersProvider).value ?? const <Farmer>[];
    final agency = agencyNameOf(ref.read(sessionProvider).settings);
    final buyer = buyers.where((b) => b.id == m.buyerId).firstOrNull;
    final String partyLabel, partyName, signer, subtitle;
    if (m.farmerId != null) {
      final f = farmers.where((f) => f.id == m.farmerId).firstOrNull;
      partyLabel = S.farmerField;
      partyName = f == null ? '' : S.farmerPick(f.number, f.name);
      signer = S.signFarmer;
    } else {
      partyLabel = S.invoiceBuyerField;
      partyName = buyer?.name ?? '';
      signer = buyer?.type == BuyerType.person ? S.signClient : S.signFactory;
    }
    subtitle = m.buyerId == farmerBoxOwner
        ? S.giveBackFarmerBoxesTitle
        : '${S.boxVoucher} · ${switch (m.kind) {
            MovementKind.factoryBoxesIn => S.kindFactoryBoxesIn,
            MovementKind.factoryBoxesReturn => S.kindFactoryBoxesReturn,
            MovementKind.farmerBoxesOut => S.kindFarmerBoxesOut,
            MovementKind.farmerEmptyReturn => S.kindFarmerEmptyReturn,
            _ => '',
          }}';
    final signature = await agencySignatureFor(ref);
    if (!context.mounted) return;
    await outputVoucher(
      context,
      ref,
      build: (paper) => buildBoxVoucher(
        m: m,
        agencyName: agency,
        subtitle: subtitle,
        partyLabel: partyLabel,
        partyName: partyName,
        signer: signer,
        paper: paper,
        agencySignature: signature,
      ),
      fileName: safeFileName('boxes-${_stamp(m.date)}-${m.id}.pdf'),
    );
  } catch (e) {
    if (context.mounted) _fail(context, e);
  }
}

Future<void> exportFarmerExcel(
  BuildContext context,
  WidgetRef ref,
  Farmer farmer,
) async {
  if (!_readyOrSay(context, ref, farmerExportSources)) return;
  final share = ref.read(shareFileProvider);
  try {
    final bytes = await exportFarmerAccount(
      farmer: farmer,
      movements: ref.read(movementsProvider).requireValue,
      prices: ref.read(deliveryPricesProvider).requireValue,
      payments: ref.read(paymentsProvider).requireValue,
    );
    await share(
      bytes: bytes,
      fileName: safeFileName('farmer-${farmer.number}.xlsx'),
      mimeType: xlsxMime,
    );
  } catch (e) {
    if (context.mounted) _fail(context, e);
  }
}

Future<void> exportBuyerExcel(
  BuildContext context,
  WidgetRef ref,
  Buyer buyer,
) async {
  if (!_readyOrSay(context, ref, buyerExportSources)) return;
  final share = ref.read(shareFileProvider);
  try {
    final bytes = await exportBuyerAccount(
      buyer: buyer,
      movements: ref.read(movementsProvider).requireValue,
      prices: ref.read(shipmentPricesProvider).requireValue,
      payments: ref.read(paymentsProvider).requireValue,
    );
    await share(
      bytes: bytes,
      fileName: safeFileName('buyer-${buyer.name}.xlsx'),
      mimeType: xlsxMime,
    );
  } catch (e) {
    if (context.mounted) _fail(context, e);
  }
}

Future<void> exportSeasonExcel(BuildContext context, WidgetRef ref) async {
  if (!_readyOrSay(context, ref, seasonExportSources)) return;
  final share = ref.read(shareFileProvider);
  final active = ref.read(activeSeasonProvider).value;
  final range = DateRange.season(
    active ?? Season(id: '', name: '', startDate: DateTime(2000)),
    ref.read(nextSeasonProvider),
  );
  try {
    final bytes = await exportSeason(
      farmers: ref.read(farmersProvider).requireValue,
      buyers: ref.read(buyersProvider).requireValue,
      movements: ref.read(movementsProvider).requireValue,
      deliveryPrices: ref.read(deliveryPricesProvider).requireValue,
      shipmentPrices: ref.read(shipmentPricesProvider).requireValue,
      payments: ref.read(paymentsProvider).requireValue,
      // Expenses are flows: only this season's. Farmer/buyer accounts stay
      // all-time (debts and balances carry across seasons).
      expenses: [
        for (final e in ref.read(expensesProvider).requireValue)
          if (range.contains(e.date)) e,
      ],
    );
    final season = ref.read(activeSeasonProvider).value?.name ?? 'season';
    await share(
      bytes: bytes,
      fileName: safeFileName('$season.xlsx'),
      mimeType: xlsxMime,
    );
  } catch (e) {
    if (context.mounted) _fail(context, e);
  }
}

/// The full export the owner asked for: the season workbook (as it always
/// was, expenses limited to [range]) or the summary report PDF over [range].
/// Returns the file's bytes and name.
Future<(Uint8List, String)> buildFullExport(
  WidgetRef ref, {
  required bool pdf,
  required DateRange range,
}) async {
  final season = ref.read(activeSeasonProvider).value?.name ?? 'season';
  final farmers = ref.read(farmersProvider).requireValue;
  final buyers = ref.read(buyersProvider).requireValue;
  final movements = ref.read(movementsProvider).requireValue;
  final deliveryPrices = ref.read(deliveryPricesProvider).requireValue;
  final shipmentPrices = ref.read(shipmentPricesProvider).requireValue;
  final payments = ref.read(paymentsProvider).requireValue;
  final expenses = ref.read(expensesProvider).requireValue;
  if (!pdf) {
    final bytes = await exportSeason(
      farmers: farmers,
      buyers: buyers,
      movements: movements,
      deliveryPrices: deliveryPrices,
      shipmentPrices: shipmentPrices,
      payments: payments,
      expenses: [
        for (final e in expenses)
          if (range.contains(e.date)) e,
      ],
    );
    return (bytes, safeFileName('$season.xlsx'));
  }
  final bytes = await buildReportPdf(
    agencyName: agencyNameOf(ref.read(sessionProvider).settings),
    seasonName: season,
    range: range,
    content: reportContent(
      farmers: farmers,
      buyers: buyers,
      movements: movements,
      deliveryPrices: deliveryPrices,
      shipmentPrices: shipmentPrices,
      payments: payments,
      expenses: expenses,
      range: range,
    ),
  );
  return (bytes, safeFileName('$season-report.pdf'));
}

/// App-bar button for the owner-only Excel exports; disabled until every one
/// of [sources] has loaded.
class ExcelExportButton extends ConsumerWidget {
  const ExcelExportButton({
    super.key,
    required this.sources,
    required this.onPressed,
  });

  final ExportSources sources;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = exportReady(ref, sources);
    return IconButton(
      icon: const Icon(Icons.table_chart),
      tooltip: ready ? S.exportExcel : S.exportLoading,
      onPressed: ready ? onPressed : null,
    );
  }
}
