// Printing a voucher (بونو): the phone's print dialog (Wi-Fi or other
// printers), a Bluetooth thermal receipt printer, or sharing the PDF.
// The printer side sits behind [voucherPrinterProvider] so tests fake it.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:printing/printing.dart';

import '../../data/providers.dart' show describeWriteError;
import '../../export/escpos.dart';
import '../../export/share_file.dart';
import '../../export/voucher_pdf.dart';
import '../../strings.dart';

/// A paired Bluetooth printer.
typedef PairedPrinter = ({String name, String mac});

/// The thermal printer last used and its paper.
typedef SavedPrinter = ({String name, String mac, VoucherPaper paper});

abstract class VoucherPrinter {
  /// The phone's print dialog.
  Future<void> printPdf(Uint8List pdf, String name);

  /// Asks for Bluetooth permission when needed (Android 12+).
  Future<bool> bluetoothAllowed();
  Future<bool> bluetoothOn();
  Future<List<PairedPrinter>> paired();

  /// Connects to [mac] and sends [pdf] as a picture.
  Future<bool> printThermal(String mac, Uint8List pdf);
  Future<SavedPrinter?> loadSaved();
  Future<void> save(SavedPrinter p);
}

class SystemVoucherPrinter implements VoucherPrinter {
  @override
  Future<void> printPdf(Uint8List pdf, String name) =>
      Printing.layoutPdf(onLayout: (_) async => pdf, name: name);

  @override
  Future<bool> bluetoothAllowed() =>
      PrintBluetoothThermal.isPermissionBluetoothGranted;

  @override
  Future<bool> bluetoothOn() => PrintBluetoothThermal.bluetoothEnabled;

  @override
  Future<List<PairedPrinter>> paired() async => [
    for (final b in await PrintBluetoothThermal.pairedBluetooths)
      (name: b.name, mac: b.macAdress),
  ];

  @override
  Future<bool> printThermal(String mac, Uint8List pdf) async {
    final bytes = <int>[];
    // 203 dpi: the printers' dot density (8 dots per mm).
    await for (final page in Printing.raster(pdf, dpi: 203.2)) {
      bytes.addAll(
        escPosRaster(width: page.width, height: page.height, rgba: page.pixels),
      );
    }
    if (!await PrintBluetoothThermal.connectionStatus) {
      if (!await PrintBluetoothThermal.connect(macPrinterAddress: mac)) {
        return false;
      }
    }
    return PrintBluetoothThermal.writeBytes(bytes);
  }

  Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/thermal_printer.txt',
  );

  @override
  Future<SavedPrinter?> loadSaved() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final parts = (await f.readAsString()).split('\n');
      if (parts.length < 3) return null;
      return (
        mac: parts[0],
        paper: VoucherPaper.values.byName(parts[1]),
        name: parts[2],
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(SavedPrinter p) async =>
      (await _file()).writeAsString('${p.mac}\n${p.paper.name}\n${p.name}');
}

final voucherPrinterProvider = Provider<VoucherPrinter>(
  (_) => SystemVoucherPrinter(),
);

enum _Way { normal, thermal, changeThermal, share }

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Asks how to output the voucher [build] makes (for a given paper), then
/// prints or shares it as [fileName].
Future<void> outputVoucher(
  BuildContext context,
  WidgetRef ref, {
  required Future<Uint8List> Function(VoucherPaper paper) build,
  required String fileName,
}) async {
  final printer = ref.read(voucherPrinterProvider);
  final share = ref.read(shareFileProvider);
  final saved = await printer.loadSaved();
  if (!context.mounted) return;
  final way = await showModalBottomSheet<_Way>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text(S.printHowTitle)),
          ListTile(
            key: const Key('printNormal'),
            leading: const Icon(Icons.print),
            title: const Text(S.printNormal),
            onTap: () => Navigator.of(ctx).pop(_Way.normal),
          ),
          ListTile(
            key: const Key('printThermal'),
            leading: const Icon(Icons.receipt_long),
            title: const Text(S.printThermal),
            subtitle: saved == null ? null : Text(saved.name),
            onTap: () => Navigator.of(ctx).pop(_Way.thermal),
          ),
          if (saved != null)
            ListTile(
              key: const Key('changePrinter'),
              leading: const Icon(Icons.bluetooth_searching),
              title: const Text(S.changePrinter),
              onTap: () => Navigator.of(ctx).pop(_Way.changeThermal),
            ),
          ListTile(
            key: const Key('sharePdf'),
            leading: const Icon(Icons.share),
            title: const Text(S.shareAsPdf),
            onTap: () => Navigator.of(ctx).pop(_Way.share),
          ),
        ],
      ),
    ),
  );
  if (way == null || !context.mounted) return;
  try {
    switch (way) {
      case _Way.normal:
        await printer.printPdf(await build(VoucherPaper.a5), fileName);
      case _Way.share:
        await share(
          bytes: await build(VoucherPaper.a5),
          fileName: fileName,
          mimeType: pdfMime,
        );
      case _Way.thermal || _Way.changeThermal:
        await _thermal(
          context,
          printer,
          way == _Way.thermal ? saved : null,
          build,
        );
    }
  } catch (e) {
    if (context.mounted) {
      _say(context, S.exportFailed(describeWriteError(e)));
    }
  }
}

Future<void> _thermal(
  BuildContext context,
  VoucherPrinter printer,
  SavedPrinter? saved,
  Future<Uint8List> Function(VoucherPaper paper) build,
) async {
  if (!await printer.bluetoothAllowed()) {
    if (context.mounted) _say(context, S.bluetoothDenied);
    return;
  }
  if (!await printer.bluetoothOn()) {
    if (context.mounted) _say(context, S.bluetoothOff);
    return;
  }
  var target = saved;
  if (target == null) {
    final list = await printer.paired();
    if (!context.mounted) return;
    if (list.isEmpty) {
      _say(context, S.noPairedPrinters);
      return;
    }
    final pick = await showDialog<PairedPrinter>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text(S.pickPrinterTitle),
        children: [
          for (final p in list)
            SimpleDialogOption(
              key: Key('printer:${p.mac}'),
              onPressed: () => Navigator.of(ctx).pop(p),
              child: Text(p.name.isEmpty ? p.mac : p.name),
            ),
        ],
      ),
    );
    if (pick == null || !context.mounted) return;
    final paper = await showDialog<VoucherPaper>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text(S.thermalPaperTitle),
        children: [
          SimpleDialogOption(
            key: const Key('paper58'),
            onPressed: () => Navigator.of(ctx).pop(VoucherPaper.roll58),
            child: const Text(S.paper58),
          ),
          SimpleDialogOption(
            key: const Key('paper80'),
            onPressed: () => Navigator.of(ctx).pop(VoucherPaper.roll80),
            child: const Text(S.paper80),
          ),
        ],
      ),
    );
    if (paper == null) return;
    target = (name: pick.name, mac: pick.mac, paper: paper);
    await printer.save(target);
  }
  final ok = await printer.printThermal(target.mac, await build(target.paper));
  if (context.mounted) _say(context, ok ? S.printed : S.printerConnectFailed);
}
