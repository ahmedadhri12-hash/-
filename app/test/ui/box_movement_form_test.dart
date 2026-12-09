import 'package:date_agency/domain/box_balances.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_harness.dart';

Future<(FakeFirebaseFirestore, String farmerId, String factoryId)>
_seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final farmer = await repo.addFarmer(number: 17, name: 'محمد بن علي');
  final factory = await repo.addBuyer(
    const Buyer(id: '', type: BuyerType.factory, name: 'معمل الواحة'),
  );
  return (db, farmer, factory);
}

Future<void> _type(WidgetTester t, String key, String text) async {
  await t.enterText(find.byKey(Key(key)), text);
  await t.pump();
}

Future<void> _pick(WidgetTester t, String key, String text) async {
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

void main() {
  // Tall surface so the whole form is on screen.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2400);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });

  testWidgets('factory boxes in records the box owner', (tester) async {
    final (db, _, factory) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/boxes/new?kind=factoryBoxesIn',
    );
    await _pick(tester, 'factoryPicker', 'معمل الواحة');
    await _type(tester, 'boxes', '٥٠');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final m = (await db.collection('movements').get()).docs.single;
    expect(m['kind'], 'factoryBoxesIn');
    expect(m['boxCount'], 50);
    expect(m['buyerId'], factory);
    expect(m['createdBy'], 'worker1');
  });

  testWidgets('boxes to a farmer can be the agency\'s own', (tester) async {
    final (db, farmer, _) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/boxes/new?kind=farmerBoxesOut',
    );
    await _pick(tester, 'farmerPicker', S.farmerPick(17, 'محمد بن علي'));
    await _pick(tester, 'factoryPicker', S.agencyBoxes);
    await _type(tester, 'boxes', '40');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final m = (await db.collection('movements').get()).docs.single;
    expect(m['buyerId'], agencyBoxOwner);
    expect(m['farmerId'], farmer);
    expect(m['boxCount'], 40);
  });

  testWidgets('factory boxes in offers no agency boxes', (tester) async {
    final (db, _, _) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/boxes/new?kind=factoryBoxesIn',
    );
    await tester.tap(find.byKey(const Key('factoryPicker')));
    await tester.pumpAndSettle();
    expect(find.text(S.agencyBoxes), findsNothing);
  });

  testWidgets('saving without a box owner is blocked', (tester) async {
    final (db, _, _) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/boxes/new?kind=factoryBoxesReturn',
    );
    await _type(tester, 'boxes', '5');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect((await db.collection('movements').get()).docs, isEmpty);
    expect(find.text(S.fieldRequired), findsOneWidget);
  });

  testWidgets('lost boxes without a note are blocked, with a note saved', (
    tester,
  ) async {
    final (db, _, _) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/boxes/new?kind=boxesLost',
    );
    await _pick(tester, 'farmerPicker', S.farmerPick(17, 'محمد بن علي'));
    await _pick(tester, 'factoryPicker', 'معمل الواحة');
    await _type(tester, 'boxes', '3');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect((await db.collection('movements').get()).docs, isEmpty);
    expect(find.text(S.noteRequired), findsOneWidget);

    await _type(tester, 'note', 'سقطو في الواد');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final m = (await db.collection('movements').get()).docs.single;
    expect(m['kind'], 'boxesLost');
    expect(m['note'], 'سقطو في الواد');
  });

  testWidgets('farmer boxes out needs the farmer', (tester) async {
    final (db, farmerId, factory) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/boxes/new?kind=farmerBoxesOut&farmerId=$farmerId',
    );
    await _pick(tester, 'factoryPicker', 'معمل الواحة');
    await _type(tester, 'boxes', '20');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final m = (await db.collection('movements').get()).docs.single;
    expect(m['farmerId'], farmerId);
    expect(m['buyerId'], factory);
  });

  testWidgets(
    'owner fixes then cancels a box movement; history lists versions',
    (tester) async {
      final (db, farmerId, factory) = await _seeded();
      final id = await repoFor(db).addMovement(
        Movement(
          id: '',
          kind: MovementKind.farmerBoxesOut,
          date: DateTime.now(),
          seasonId: 's1',
          farmerId: farmerId,
          buyerId: factory,
          boxCount: 20,
          createdBy: 'owner1',
        ),
      );
      await pumpAt(tester, db, uid: 'owner1', location: '/farmers/$farmerId');
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.fix));
      await tester.pumpAndSettle();
      await _type(tester, 'boxes', '25');
      await tester.tap(find.text(S.save));
      await tester.pumpAndSettle();
      expect((await db.doc('movements/$id').get())['boxCount'], 25);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.cancel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.yes));
      await tester.pumpAndSettle();
      final doc = await db.doc('movements/$id').get();
      expect(doc['status'], 'cancelled');
      expect(doc['version'], 3);
      // Still listed, tagged as cancelled.
      expect(find.textContaining(S.cancelledTag), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.historyAction));
      await tester.pumpAndSettle();
      expect(find.text(S.versionN(1)), findsOneWidget);
      expect(find.text(S.versionN(2)), findsOneWidget);
      expect(find.text(S.versionN(3)), findsOneWidget);
    },
  );

  testWidgets('worker cannot reach the history route', (tester) async {
    final (db, _, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/movements/x/history');
    expect(find.text(S.historyTitle), findsNothing);
  });

  testWidgets('box form refuses a delivery id and a different kind', (
    tester,
  ) async {
    final (db, farmerId, factory) = await _seeded();
    final repo = repoFor(db);
    Future<String> add(MovementKind k) => repo.addMovement(
      Movement(
        id: '',
        kind: k,
        date: DateTime.now(),
        seasonId: 's1',
        farmerId: farmerId,
        buyerId: factory,
        boxCount: 5,
        tareGrams: k == MovementKind.delivery ? 2000 : null,
        grossGrams: k == MovementKind.delivery ? 50000 : null,
        createdBy: 'owner1',
      ),
    );
    final d = await add(MovementKind.delivery);
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/boxes/new?kind=factoryBoxesIn&edit=$d',
    );
    expect(find.text(S.movementNotAllowed), findsOneWidget);
    final b = await add(MovementKind.farmerBoxesOut);
    await pumpAt(
      tester,
      db,
      uid: 'owner1',
      location: '/boxes/new?kind=boxesLost&edit=$b',
    );
    expect(find.text(S.movementNotAllowed), findsOneWidget);
  });
}
