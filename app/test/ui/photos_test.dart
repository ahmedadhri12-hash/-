import 'dart:math';
import 'dart:typed_data';

import 'package:date_agency/app.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:date_agency/ui/photos/photo_capture.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

/// A w x h JPEG of a gradient with a little noise (compresses like a photo).
Uint8List _jpeg(int w, int h, {int quality = 90}) {
  final rnd = Random(1);
  final im = img.Image(width: w, height: h);
  for (final p in im) {
    p
      ..r = (p.x * 255 ~/ w + rnd.nextInt(24)).clamp(0, 255)
      ..g = (p.y * 255 ~/ h + rnd.nextInt(24)).clamp(0, 255)
      ..b = ((p.x + p.y) * 255 ~/ (w + h) + rnd.nextInt(24)).clamp(0, 255);
  }
  return img.encodeJpg(im, quality: quality);
}

Future<String> _addPhoto(
  FakeFirebaseFirestore db, {
  String uid = 'owner1',
  String partyId = 'f1',
  PhotoPartyType type = PhotoPartyType.farmer,
  String? movementId,
  required DateTime date,
  String note = '',
}) => repoForUid(db, uid).addPhoto(
  partyType: type,
  partyId: partyId,
  movementId: movementId,
  note: note,
  date: date,
  jpeg: _jpeg(64, 48),
  thumb: _jpeg(24, 18),
);

/// Tall screen: the file screens are lazy lists and the strip is at the end.
void _tall(WidgetTester t) {
  t.view.physicalSize = const Size(800, 6000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  group('compression', () {
    test('4000x3000 compresses to < 900 KB with longest side 1280', () async {
      final out = await compressForUpload(_jpeg(4000, 3000));
      expect(out.length, lessThan(900 * 1024));
      final d = img.decodeJpg(out)!;
      expect(d.width, 1280);
      expect(d.height, 960);
    });

    test('portrait: the longest side (height) is 1280', () async {
      final d = img.decodeJpg(await compressForUpload(_jpeg(900, 1600)))!;
      expect(d.height, 1280);
      expect(d.width, 720);
    });

    test('lowers quality, then throws PhotoTooLarge', () async {
      final raw = _jpeg(1600, 1200);
      final q70 = await compressForUpload(raw);
      final smaller = await compressForUpload(raw, maxBytes: q70.length - 1);
      expect(smaller.length, lessThan(q70.length));
      await expectLater(
        compressForUpload(raw, maxBytes: 1000),
        throwsA(isA<PhotoTooLarge>()),
      );
    });

    test('thumbnail has its longest side at 240', () async {
      final d = img.decodeJpg(await makeThumb(_jpeg(2000, 1000)))!;
      expect(d.width, 240);
      expect(d.height, 120);
    });
  });

  group('repository', () {
    test('create = photos v1 + history + photoData in one go', () async {
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final id = await _addPhoto(db, date: DateTime(2026, 11, 1), note: 'ن');
      await pumpEventQueue();
      final p = await db.doc('photos/$id').get();
      expect(p['version'], 1);
      expect(p['status'], 'active');
      expect(p['createdBy'], 'owner1');
      expect(p['seasonId'], 's1');
      expect(p.data()!.containsKey('movementId'), isFalse);
      expect((await db.doc('photoData/$id').get())['createdBy'], 'owner1');
      expect(
        (await db.doc('history/photos_${id}_1').get())['path'],
        'photos/$id',
      );
    });

    test(
      'cancel keeps the doc: status cancelled, version 2, history',
      () async {
        final db = FakeFirebaseFirestore();
        await seedUsers(db);
        final id = await _addPhoto(db, date: DateTime(2026, 11, 1));
        await pumpEventQueue();
        await repoFor(db).cancel('photos', id, 1);
        await pumpEventQueue();
        final p = await db.doc('photos/$id').get();
        expect(p['status'], 'cancelled');
        expect(p['version'], 2);
        expect((await db.doc('history/photos_${id}_2').get())['version'], 2);
        expect((await db.doc('photoData/$id').get()).exists, isTrue);
      },
    );
  });

  group('PhotoStrip on the farmer file', () {
    testWidgets('shows thumbnails newest first, not the full images', (
      t,
    ) async {
      _tall(t);
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final f = await repoFor(db).addFarmer(number: 5, name: 'علي');
      final old = await _addPhoto(db, partyId: f, date: DateTime(2026, 10, 1));
      final mid = await _addPhoto(db, partyId: f, date: DateTime(2026, 10, 15));
      final neu = await _addPhoto(db, partyId: f, date: DateTime(2026, 11, 1));
      await _addPhoto(db, partyId: 'other', date: DateTime(2026, 11, 2));
      await pumpAt(t, db, uid: 'owner1', location: '/farmers/$f');
      final keys = [
        for (final w in t.widgetList(
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey &&
                '${(w.key as ValueKey).value}'.startsWith('photo_'),
          ),
        ))
          (w.key as ValueKey).value,
      ];
      expect(keys, ['photo_$neu', 'photo_$mid', 'photo_$old']);
    });

    testWidgets('worker sees only their own photos (query filtered)', (
      t,
    ) async {
      _tall(t);
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final f = await repoFor(db).addFarmer(number: 5, name: 'علي');
      final mine = await _addPhoto(
        db,
        uid: 'worker1',
        partyId: f,
        date: DateTime(2026, 11, 1),
      );
      final theirs = await _addPhoto(
        db,
        partyId: f,
        date: DateTime(2026, 11, 2),
      );
      await pumpAt(t, db, uid: 'worker1', location: '/farmers/$f');
      expect(find.byKey(ValueKey('photo_$mine')), findsOneWidget);
      expect(find.byKey(ValueKey('photo_$theirs')), findsNothing);
    });

    testWidgets('cancelled photo is greyed and tagged ملغاة', (t) async {
      _tall(t);
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final f = await repoFor(db).addFarmer(number: 5, name: 'علي');
      final id = await _addPhoto(db, partyId: f, date: DateTime(2026, 11, 1));
      await repoFor(db).cancel('photos', id, 1);
      await pumpAt(t, db, uid: 'owner1', location: '/farmers/$f');
      expect(find.text(S.photoCancelledTag), findsOneWidget);
      expect(find.byKey(ValueKey('photo_$id')), findsOneWidget);
      expect(find.byKey(ValueKey('photoGrey_$id')), findsOneWidget);
    });

    testWidgets('only the owner can cancel a photo', (t) async {
      _tall(t);
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final f = await repoFor(db).addFarmer(number: 5, name: 'علي');
      final id = await _addPhoto(
        db,
        uid: 'worker1',
        partyId: f,
        date: DateTime(2026, 11, 1),
      );
      await pumpAt(t, db, uid: 'worker1', location: '/farmers/$f');
      expect(find.byKey(ValueKey('cancelPhoto_$id')), findsNothing);

      final db2 = FakeFirebaseFirestore();
      await seedUsers(db2);
      final f2 = await repoFor(db2).addFarmer(number: 5, name: 'علي');
      final id2 = await _addPhoto(
        db2,
        partyId: f2,
        date: DateTime(2026, 11, 1),
      );
      await pumpAt(t, db2, uid: 'owner1', location: '/farmers/$f2');
      await t.tap(find.byKey(ValueKey('cancelPhoto_$id2')));
      await t.pumpAndSettle();
      await t.tap(find.text(S.yes));
      await t.pumpAndSettle();
      expect((await db2.doc('photos/$id2').get())['status'], 'cancelled');
    });

    testWidgets('tapping a thumbnail opens the viewer with photoData', (
      t,
    ) async {
      _tall(t);
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final f = await repoFor(db).addFarmer(number: 5, name: 'علي');
      final id = await _addPhoto(
        db,
        partyId: f,
        date: DateTime(2026, 11, 1),
        note: 'فيشة 12',
      );
      await pumpAt(t, db, uid: 'owner1', location: '/farmers/$f');
      await t.tap(find.byKey(ValueKey('photo_$id')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('photoFull')), findsOneWidget);
      expect(find.text('فيشة 12'), findsOneWidget);
    });

    testWidgets('capture: pick, note + date dialog, saved with the party', (
      t,
    ) async {
      _tall(t);
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final f = await repoFor(db).addFarmer(number: 5, name: 'علي');
      final raw = _jpeg(800, 600);
      await pumpAt(
        t,
        db,
        uid: 'worker1',
        location: '/farmers/$f',
        overrides: [
          photoPickerProvider.overrideWithValue((ImageSource s) async => raw),
        ],
      );
      await t.tap(find.text(S.addPhoto));
      await t.pumpAndSettle();
      await t.tap(find.text(S.takePhoto));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('photoNote')), findsOneWidget);
      await t.enterText(find.byKey(const Key('photoNote')), 'فيشة 7');
      await t.tap(find.text(S.save));
      // The two compressions run in isolates (real time); the flow's
      // continuations run on the fake clock: alternate until both are done.
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await t.pumpAndSettle();
      }
      await t.runAsync(pumpEventQueue);
      await t.pumpAndSettle();
      final q = await db.collection('photos').get();
      expect(q.docs, hasLength(1));
      final d = q.docs.single.data();
      expect(d['partyType'], 'farmer');
      expect(d['partyId'], f);
      expect(d['note'], 'فيشة 7');
      expect(d['createdBy'], 'worker1');
      expect(
        (await db.doc('photoData/${q.docs.single.id}').get()).exists,
        isTrue,
      );
    });
    testWidgets('second tap during a flow is ignored; leaving the screen keeps '
        'the photo', (t) async {
      _tall(t);
      final db = FakeFirebaseFirestore();
      await seedUsers(db);
      final f = await repoFor(db).addFarmer(number: 5, name: 'علي');
      final raw = _jpeg(800, 600);
      final c = await pumpAt(
        t,
        db,
        uid: 'worker1',
        location: '/farmers/$f',
        overrides: [
          photoPickerProvider.overrideWithValue((ImageSource s) async => raw),
        ],
      );
      await t.tap(find.text(S.addPhoto));
      await t.pumpAndSettle();
      await t.tap(find.text(S.takePhoto));
      await t.pumpAndSettle();
      await t.tap(find.text(S.save));
      await t.pump();
      // Compression is running: the button is disabled, a tap does nothing.
      await t.tap(find.text(S.addPhoto), warnIfMissed: false);
      await t.pump();
      expect(find.text(S.takePhoto), findsNothing);
      // Navigate away mid-flight: the widget is disposed.
      c.read(routerProvider).go('/');
      await t.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await t.pumpAndSettle();
      }
      await t.runAsync(pumpEventQueue);
      await t.pumpAndSettle();
      expect((await db.collection('photos').get()).docs, hasLength(1));
    });
  });

  testWidgets('truck completion screen carries a strip for that truck', (
    t,
  ) async {
    _tall(t);
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final repo = repoFor(db);
    final b = await repo.addBuyer(
      const Buyer(id: '', type: BuyerType.factory, name: 'معمل'),
    );
    final truck = await repo.addMovement(
      Movement(
        id: '',
        kind: MovementKind.shipment,
        date: DateTime.now(),
        seasonId: 's1',
        buyerId: b,
        boxCount: 10,
        tareGrams: 2000,
        grossGrams: 30000,
        truck: const Truck(plate: '1 تونس 2', driverName: 'علي'),
        createdBy: 'owner1',
      ),
    );
    final p = await _addPhoto(
      db,
      type: PhotoPartyType.truck,
      partyId: truck,
      movementId: truck,
      date: DateTime(2026, 11, 1),
    );
    await pumpAt(t, db, uid: 'owner1', location: '/truck/$truck/complete');
    expect(find.byKey(ValueKey('photo_$p')), findsOneWidget);
  });

  testWidgets('owner adds a box photo on the new buyer form', (t) async {
    _tall(t);
    final db = FakeFirebaseFirestore();
    await seedUsers(db);
    final raw = _jpeg(800, 600);
    await pumpAt(
      t,
      db,
      uid: 'owner1',
      location: '/buyers/new',
      overrides: [
        photoPickerProvider.overrideWithValue((ImageSource s) async => raw),
      ],
    );
    await t.enterText(find.byType(TextFormField).first, 'معمل جديد');
    await t.tap(find.byKey(const Key('addBoxPhoto')));
    await t.pumpAndSettle();
    await t.tap(find.text(S.takePhoto));
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await t.pumpAndSettle();
    }
    expect(find.byKey(const Key('pendingBoxPhoto')), findsOneWidget);
    await t.tap(find.text(S.save));
    await t.pumpAndSettle();
    await t.runAsync(pumpEventQueue);
    await t.pumpAndSettle();
    final buyer = (await db.collection('buyers').get()).docs.single.id;
    final q = await db.collection('photos').get();
    expect(q.docs, hasLength(1));
    expect(q.docs.single['partyType'], 'buyerBoxes');
    expect(q.docs.single['partyId'], buyer);
    expect(
      (await db.doc('photoData/${q.docs.single.id}').get())['shared'],
      isTrue,
    );
  });
}
