import 'dart:async';
import 'dart:typed_data';

import 'package:date_agency/data/providers.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/ui/export/export_actions.dart';
import 'package:date_agency/export/share_file.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:date_agency/export/voucher_pdf.dart';
import 'package:date_agency/ui/export/print_actions.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

class _Shared {
  Uint8List? bytes;
  String? fileName;
  String? mime;
  int count = 0;

  Future<void> call({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    this.bytes = bytes;
    this.fileName = fileName;
    mime = mimeType;
    count++;
  }
}

Future<(FakeFirebaseFirestore, String, String)> _seeded({
  Map<String, int> agreed = const {},
}) async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final farmerId = await repo.addFarmer(
    number: 17,
    name: 'محمد',
    phone: '',
    agreedPrices: agreed,
  );
  final buyerId = await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.factory, name: 'معمل الواحة'),
  );
  await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.delivery,
      date: DateTime(2026, 12, 5),
      seasonId: 's1',
      farmerId: farmerId,
      buyerId: buyerId,
      boxCount: 25,
      tareGrams: 2000,
      grossGrams: 550000,
      variety: 'صنف أول',
      createdBy: 'owner1',
    ),
    price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2500),
  );
  return (db, farmerId, buyerId);
}

/// Lets real async work (asset loading, file generation) finish.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 100 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('worker shares a receipt straight away, without a money choice', (
    tester,
  ) async {
    final (db, farmerId, _) = await _seeded();
    final shared = _Shared();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/$farmerId',
      overrides: [
        shareFileProvider.overrideWithValue(shared.call),
        voucherPrinterProvider.overrideWithValue(_FakePrinter()),
      ],
    );
    expect(find.byIcon(Icons.table_chart), findsNothing);
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    expect(find.text(S.historyAction), findsNothing);
    await tester.tap(find.text(S.shareReceipt));
    await tester.pump();
    await _until(
      tester,
      () => find.byKey(const Key('sharePdf')).evaluate().isNotEmpty,
    );
    expect(find.text(S.receiptWithPrice), findsNothing);
    await tester.tap(find.byKey(const Key('sharePdf')));
    await tester.pump();
    await _until(tester, () => shared.count > 0);
    expect(shared.mime, pdfMime);
    expect(shared.fileName, endsWith('.pdf'));
    expect(String.fromCharCodes(shared.bytes!.sublist(0, 5)), '%PDF-');
  });

  testWidgets('worker may print the farmer\'s agreed prices on the voucher', (
    tester,
  ) async {
    final (db, farmerId, _) = await _seeded(agreed: {'صنف أول': 3000});
    final shared = _Shared();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/$farmerId',
      overrides: [
        shareFileProvider.overrideWithValue(shared.call),
        voucherPrinterProvider.overrideWithValue(_FakePrinter()),
      ],
    );
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.shareReceipt));
    await tester.pumpAndSettle();
    expect(find.text(S.receiptWithPrice), findsOneWidget);
    await tester.tap(find.text(S.receiptWithPrice));
    await tester.pump();
    await _until(
      tester,
      () => find.byKey(const Key('sharePdf')).evaluate().isNotEmpty,
    );
    await tester.tap(find.byKey(const Key('sharePdf')));
    await tester.pump();
    await _until(tester, () => shared.count > 0);
    expect(String.fromCharCodes(shared.bytes!.sublist(0, 5)), '%PDF-');
  });

  testWidgets('owner chooses with or without price before sharing', (
    tester,
  ) async {
    final (db, farmerId, _) = await _seeded();
    final shared = _Shared();
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/farmers/$farmerId',
      overrides: [
        shareFileProvider.overrideWithValue(shared.call),
        voucherPrinterProvider.overrideWithValue(_FakePrinter()),
      ],
    );
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.shareReceipt));
    await tester.pumpAndSettle();
    expect(find.text(S.receiptWithPrice), findsOneWidget);
    expect(find.text(S.receiptWithoutPrice), findsOneWidget);
    await tester.tap(find.text(S.receiptWithoutPrice));
    await tester.pump();
    await _until(
      tester,
      () => find.byKey(const Key('sharePdf')).evaluate().isNotEmpty,
    );
    await tester.tap(find.byKey(const Key('sharePdf')));
    await tester.pump();
    await _until(tester, () => shared.count > 0);
    expect(shared.count, 1);
    expect(shared.mime, pdfMime);
  });

  testWidgets('paper size is remembered; the PDF can be kept in Download', (
    tester,
  ) async {
    final (db, farmerId, _) = await _seeded();
    final printer = _FakePrinter();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/$farmerId',
      overrides: [voucherPrinterProvider.overrideWithValue(printer)],
    );
    Future<void> open() async {
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.shareReceipt));
      await tester.pump();
      await _until(
        tester,
        () => find.byKey(const Key('saveDownload')).evaluate().isNotEmpty,
      );
    }

    await open();
    await tester.tap(find.byKey(const Key('sheet:a5Twice')));
    await tester.pump();
    expect(printer.sheet, VoucherPaper.a5Twice);
    await tester.tap(find.byKey(const Key('saveDownload')));
    await tester.pump();
    await _until(tester, () => printer.downloaded.isNotEmpty);
    expect(printer.downloaded.single.$1, endsWith('.pdf'));
    expect(
      String.fromCharCodes(printer.downloaded.single.$2.sublist(0, 5)),
      '%PDF-',
    );
    expect(find.textContaining('Download/'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await open();
    final chip = tester.widget<ChoiceChip>(
      find.byKey(const Key('sheet:a5Twice')),
    );
    expect(chip.selected, isTrue);
  });

  testWidgets('thermal: pick the paired printer and paper once, then print', (
    tester,
  ) async {
    final (db, farmerId, _) = await _seeded();
    final printer = _FakePrinter();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/farmers/$farmerId',
      overrides: [voucherPrinterProvider.overrideWithValue(printer)],
    );
    Future<void> open() async {
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.shareReceipt));
      await tester.pump();
      await _until(
        tester,
        () => find.byKey(const Key('printThermal')).evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const Key('printThermal')));
      await tester.pump();
    }

    await open();
    await _until(
      tester,
      () => find.byKey(const Key('printer:AA')).evaluate().isNotEmpty,
    );
    await tester.tap(find.byKey(const Key('printer:AA')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('paper58')));
    await tester.pump();
    await _until(tester, () => printer.printed.isNotEmpty);
    expect(printer.saved, (
      name: 'طابعة',
      mac: 'AA',
      paper: VoucherPaper.roll58,
    ));
    expect(printer.printed.single.$1, 'AA');
    expect(
      String.fromCharCodes(printer.printed.single.$2.sublist(0, 5)),
      '%PDF-',
    );
    expect(find.text(S.printed), findsOneWidget);

    // Next time it goes straight to the saved printer.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await open();
    await _until(tester, () => printer.printed.length == 2);
    expect(find.byKey(const Key('paper58')), findsNothing);
  });

  testWidgets('owner exports farmer and buyer accounts to xlsx', (
    tester,
  ) async {
    final (db, farmerId, buyerId) = await _seeded();
    final shared = _Shared();
    final overrides = [shareFileProvider.overrideWithValue(shared.call)];
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/farmers/$farmerId',
      overrides: overrides,
    );
    await tester.tap(find.byIcon(Icons.table_chart));
    await _until(tester, () => shared.count > 0);
    expect(shared.mime, xlsxMime);
    expect(shared.fileName, endsWith('.xlsx'));

    final c = await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/buyers/$buyerId',
      overrides: overrides,
    );
    expect(c, isNotNull);
    await tester.tap(find.byIcon(Icons.table_chart));
    await _until(tester, () => shared.count > 1);
    expect(shared.count, 2);
  });

  testWidgets('owner exports the season from the expenses screen', (
    tester,
  ) async {
    final (db, _, _) = await _seeded();
    final shared = _Shared();
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/money/expenses',
      overrides: [
        shareFileProvider.overrideWithValue(shared.call),
        voucherPrinterProvider.overrideWithValue(_FakePrinter()),
      ],
    );
    await tester.tap(find.byIcon(Icons.table_chart));
    await _until(tester, () => shared.count > 0);
    expect(shared.mime, xlsxMime);
  });

  testWidgets('full export: Excel to send, PDF report to Download', (
    tester,
  ) async {
    final (db, _, _) = await _seeded();
    final shared = _Shared();
    final printer = _FakePrinter();
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/export',
      overrides: [
        shareFileProvider.overrideWithValue(shared.call),
        voucherPrinterProvider.overrideWithValue(printer),
      ],
    );
    await _until(
      tester,
      () =>
          tester
              .widget<OutlinedButton>(find.byKey(const Key('exportShare')))
              .onPressed !=
          null,
    );
    await tester.tap(find.byKey(const Key('exportShare')));
    await tester.pump();
    await _until(tester, () => shared.count > 0);
    expect(shared.mime, xlsxMime);
    expect(shared.fileName, endsWith('.xlsx'));

    await tester.tap(find.text(S.exportPdfReport));
    await tester.pump();
    await tester.tap(find.text(S.fromToDates));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('exportFrom')), findsOneWidget);
    await tester.tap(find.byKey(const Key('exportDownload')));
    await tester.pump();
    await _until(tester, () => printer.downloaded.isNotEmpty);
    expect(printer.downloaded.single.$1, endsWith('.pdf'));
    expect(
      String.fromCharCodes(printer.downloaded.single.$2.sublist(0, 5)),
      '%PDF-',
    );
  });

  testWidgets('a worker cannot open the full export', (tester) async {
    final (db, _, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/export');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('exportShare')), findsNothing);
  });

  testWidgets('a failing share shows an error SnackBar', (tester) async {
    final (db, farmerId, _) = await _seeded();
    var attempted = false;
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/farmers/$farmerId',
      overrides: [
        shareFileProvider.overrideWithValue(({
          required bytes,
          required fileName,
          required mimeType,
        }) async {
          attempted = true;
          throw StateError('boom');
        }),
      ],
    );
    await tester.tap(find.byIcon(Icons.table_chart));
    await _until(tester, () => attempted);
    expect(find.textContaining('ما تصدّرش'), findsOneWidget);
  });

  test('file names lose the characters a file system refuses', () {
    expect(
      safeFileName(r'buyer-معمل/الواحة:1*?"<>|\.xlsx'),
      'buyer-معمل_الواحة_1_______.xlsx',
    );
    expect(safeFileName('farmer-17.xlsx'), 'farmer-17.xlsx');
  });

  testWidgets('a buyer name with a slash still gives a valid file name', (
    tester,
  ) async {
    final (db, _, _) = await _seeded();
    final id = await repoFor(
      db,
    ).addBuyer(const Buyer(id: '', type: BuyerType.factory, name: 'معمل 1/2'));
    final shared = _Shared();
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/buyers/$id',
      overrides: [
        shareFileProvider.overrideWithValue(shared.call),
        voucherPrinterProvider.overrideWithValue(_FakePrinter()),
      ],
    );
    await tester.tap(find.byIcon(Icons.table_chart));
    await _until(tester, () => shared.count > 0);
    expect(shared.fileName, 'buyer-معمل 1_2.xlsx');
  });

  testWidgets('Excel export waits until the data has loaded', (tester) async {
    final (db, farmerId, _) = await _seeded();
    final shared = _Shared();
    final never = StreamController<Map<String, DeliveryPrice>>();
    addTearDown(never.close);
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/farmers/$farmerId',
      overrides: [
        shareFileProvider.overrideWithValue(shared.call),
        deliveryPricesProvider.overrideWith((ref) => never.stream),
      ],
      settle: false,
    );
    final button = find.widgetWithIcon(IconButton, Icons.table_chart);
    expect(tester.widget<IconButton>(button).onPressed, isNull);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shared.count, 0);
  });
}

class _FakePrinter implements VoucherPrinter {
  SavedPrinter? saved;
  VoucherPaper sheet = VoucherPaper.a5;
  final downloaded = <(String, Uint8List)>[];
  @override
  Future<VoucherPaper> loadSheet() async => sheet;
  @override
  Future<void> saveSheet(VoucherPaper p) async => sheet = p;
  @override
  Future<String> saveToDownloads(
    Uint8List bytes,
    String fileName, {
    String mime = pdfMime,
  }) async {
    downloaded.add((fileName, bytes));
    return 'Download/$fileName';
  }

  final printed = <(String, Uint8List)>[];
  @override
  Future<void> printPdf(Uint8List pdf, String name) async {}
  @override
  Future<bool> bluetoothAllowed() async => true;
  @override
  Future<bool> bluetoothOn() async => true;
  @override
  Future<List<PairedPrinter>> paired() async => [(name: 'طابعة', mac: 'AA')];
  @override
  Future<bool> printThermal(String mac, Uint8List pdf) async {
    printed.add((mac, pdf));
    return true;
  }

  @override
  Future<SavedPrinter?> loadSaved() async => saved;
  @override
  Future<void> save(SavedPrinter p) async => saved = p;
}
