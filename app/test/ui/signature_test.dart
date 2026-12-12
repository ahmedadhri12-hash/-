import 'dart:typed_data';

import 'package:date_agency/app.dart';
import 'package:date_agency/data/signature_store.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/domain/signature_image.dart';
import 'package:date_agency/export/share_file.dart';
import 'package:date_agency/export/voucher_pdf.dart';
import 'package:date_agency/strings.dart';
import 'package:date_agency/ui/export/print_actions.dart';
import 'package:date_agency/ui/photos/photo_capture.dart';
import 'package:date_agency/ui/settings/signature_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

/// A small transparent PNG standing for a cleaned signature.
final _png = () {
  final im = img.Image(width: 120, height: 40, numChannels: 4);
  for (var x = 10; x < 110; x++) {
    im.setPixelRgba(x, 20 + (x % 9), 16, 30, 90, 255);
  }
  return img.encodePng(im);
}();

int _images(Uint8List pdf) {
  final t = String.fromCharCodes(pdf);
  return RegExp(r'/Subtype\s*/Image').allMatches(t).length -
      RegExp(r'/SMask\s+\d+').allMatches(t).length;
}

class _Printer implements VoucherPrinter {
  @override
  Future<VoucherPaper> loadSheet() async => VoucherPaper.a5;
  @override
  Future<void> saveSheet(VoucherPaper p) async {}
  @override
  Future<String> saveToDownloads(
    Uint8List bytes,
    String fileName, {
    String mime = pdfMime,
  }) async => fileName;
  @override
  Future<void> printPdf(Uint8List pdf, String name) async {}
  @override
  Future<bool> bluetoothAllowed() async => true;
  @override
  Future<bool> bluetoothOn() async => true;
  @override
  Future<List<PairedPrinter>> paired() async => const [];
  @override
  Future<bool> printThermal(String mac, Uint8List pdf) async => true;
  @override
  Future<SavedPrinter?> loadSaved() async => null;
  @override
  Future<void> save(SavedPrinter p) async {}
}

Future<(FakeFirebaseFirestore, String)> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final farmerId = await repo.addFarmer(number: 9, name: 'مفتاح', phone: '');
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
  return (db, farmerId);
}

Future<void> _until(WidgetTester tester, bool Function() done) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 100 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  await tester.pumpAndSettle();
}

/// Shares the farmer's delivery receipt; returns the PDF.
Future<Uint8List> _shareReceipt(
  WidgetTester tester, {
  required bool owner,
}) async {
  Uint8List? out;
  final (db, farmerId) = await _seeded();
  final store = MemorySignatureStore()..png = _png;
  await pumpAt(
    tester,
    db,
    uid: owner ? 'owner1' : 'worker1',
    location: '/farmers/$farmerId',
    signatureStore: store,
    overrides: [
      voucherPrinterProvider.overrideWithValue(_Printer()),
      shareFileProvider.overrideWithValue(({
        required Uint8List bytes,
        required String fileName,
        required String mimeType,
      }) async {
        out = bytes;
      }),
    ],
  );
  await tester.tap(find.byIcon(Icons.more_vert).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(S.shareReceipt));
  await tester.pumpAndSettle();
  if (owner) {
    await tester.tap(find.text(S.receiptWithoutPrice));
    await tester.pump();
  }
  await _until(
    tester,
    () => find.byKey(const Key('sharePdf')).evaluate().isNotEmpty,
  );
  await tester.tap(find.byKey(const Key('sharePdf')));
  await tester.pump();
  await _until(tester, () => out != null);
  return out!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2400);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });

  testWidgets('owner adds a photo of the signature, sees it, saves it', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final store = MemorySignatureStore();
    ImageSource? asked;
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/settings',
      signatureStore: store,
      overrides: [
        photoPickerProvider.overrideWithValue((source) async {
          asked = source;
          return Uint8List.fromList([1, 2, 3]);
        }),
        signatureCleanerProvider.overrideWithValue(
          (photo, strength, turns) async => _png,
        ),
      ],
    );
    expect(find.text(S.signatureTitle), findsOneWidget);
    await tester.tap(find.byKey(const Key('maSignature')));
    await tester.pumpAndSettle();
    expect(find.text(S.signatureNone), findsOneWidget);
    expect(find.byKey(const Key('signatureRemove')), findsNothing);

    await tester.tap(find.byKey(const Key('signatureGallery')));
    await tester.pumpAndSettle();
    expect(asked, ImageSource.gallery);
    expect(find.text(S.signaturePreviewTitle), findsOneWidget);
    expect(find.byKey(const Key('signaturePreview')), findsOneWidget);
    expect(find.text(S.signAgency), findsOneWidget);
    expect(store.png, isNull, reason: 'nothing saved before Save');

    await tester.tap(find.byKey(const Key('signatureSave')));
    await tester.pumpAndSettle();
    expect(store.png, _png);
    expect(find.text(S.signatureSaved), findsOneWidget);
    expect(find.byKey(const Key('signaturePreview')), findsOneWidget);
    expect(find.byKey(const Key('signatureRemove')), findsOneWidget);
  });

  testWidgets('a photo with no signature says so and cannot be saved', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final store = MemorySignatureStore();
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/settings/signature',
      signatureStore: store,
      overrides: [
        photoPickerProvider.overrideWithValue(
          (_) async => Uint8List.fromList([1]),
        ),
        signatureCleanerProvider.overrideWithValue(
          (photo, strength, turns) async => throw const SignatureNotFound(),
        ),
      ],
    );
    await tester.tap(find.byKey(const Key('signatureCamera')));
    await tester.pumpAndSettle();
    expect(find.text(S.signatureNotFound), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.byKey(const Key('signatureSave')),
    );
    expect(save.onPressed, isNull);
    await tester.tap(find.byKey(const Key('signatureRetake')));
    await tester.pumpAndSettle();
    expect(store.png, isNull);
    expect(find.text(S.signatureNone), findsOneWidget);
  });

  testWidgets('rotate and thin-lines run the cleaning again', (tester) async {
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final calls = <(double, int)>[];
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/settings/signature',
      overrides: [
        photoPickerProvider.overrideWithValue(
          (_) async => Uint8List.fromList([1]),
        ),
        signatureCleanerProvider.overrideWithValue((
          photo,
          strength,
          turns,
        ) async {
          calls.add((strength, turns));
          return _png;
        }),
      ],
    );
    await tester.tap(find.byKey(const Key('signatureGallery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('signatureRotate')));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('signatureStrength')),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(calls.first, (0.5, 0));
    expect(calls[1], (0.5, 1));
    expect(calls.last.$1, lessThan(0.5));
    expect(calls.last.$2, 1);
  });

  testWidgets('owner removes the signature', (tester) async {
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final store = MemorySignatureStore()..png = _png;
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/settings/signature',
      signatureStore: store,
    );
    expect(find.byKey(const Key('signaturePreview')), findsOneWidget);
    await tester.tap(find.byKey(const Key('signatureRemove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmRemoveSignature')));
    await tester.pumpAndSettle();
    expect(store.png, isNull);
    expect(find.text(S.signatureNone), findsOneWidget);
  });

  testWidgets('owner draws the signature with a finger', (tester) async {
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final store = MemorySignatureStore();
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/settings/signature',
      signatureStore: store,
    );
    await tester.tap(find.byKey(const Key('signatureDraw')));
    await tester.pumpAndSettle();
    // Save with nothing drawn: asks to draw first.
    await tester.tap(find.byKey(const Key('signatureDrawSave')));
    await tester.pump();
    expect(find.text(S.signatureDrawEmpty), findsOneWidget);
    final pad = tester.getCenter(find.byKey(const Key('signaturePad')));
    final g = await tester.startGesture(pad - const Offset(120, 0));
    for (var i = 0; i < 24; i++) {
      await g.moveBy(Offset(10, i.isEven ? -12 : 12));
    }
    await g.up();
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('signatureDrawSave')));
      for (var i = 0; i < 60 && store.png == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(store.png, isNotNull);
    final saved = img.decodePng(store.png!)!;
    expect(saved.numChannels, 4);
    // Cropped to the stroke (about 240 × 24 at 3×), corners transparent.
    expect(saved.width, inInclusiveRange(700, 800));
    expect(saved.getPixel(0, 0).a, 0);
    expect(find.text(S.signatureSaved), findsOneWidget);
  });

  testWidgets('workers have no Ma signature and cannot open it', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final c = await pumpAt(tester, db, uid: 'worker1', location: '/settings');
    expect(find.byKey(const Key('maSignature')), findsNothing);
    c.read(routerProvider).go('/settings/signature');
    await tester.pumpAndSettle();
    expect(find.byType(SignatureScreen), findsNothing);
  });

  testWidgets('owner\'s voucher carries the saved signature', (tester) async {
    final pdf = await _shareReceipt(tester, owner: true);
    expect(_images(pdf), 1);
  });

  testWidgets('a worker\'s voucher never does, even on the same phone', (
    tester,
  ) async {
    final pdf = await _shareReceipt(tester, owner: false);
    expect(_images(pdf), 0);
  });
}
