import 'package:material_ui/material_ui.dart';
import 'package:date_agency/data/providers.dart';
import 'package:date_agency/data/repositories.dart';
import 'package:date_agency/domain/models.dart';
import 'package:date_agency/strings.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

Future<(FakeFirebaseFirestore, String)> _seeded() async {
  final db = FakeFirebaseFirestore();
  await seedUsers(db);
  final repo = repoFor(db);
  final buyer = await repo.addBuyer(
    const Buyer(
      id: '',
      type: BuyerType.factory,
      name: 'معمل الواحة',
      phone: '71000000',
      address: 'توزر',
    ),
  );
  await repo.addMovement(
    Movement(
      id: '',
      kind: MovementKind.shipment,
      date: DateTime(2026, 12, 6),
      seasonId: 's1',
      buyerId: buyer,
      boxCount: 100,
      tareGrams: 2000,
      grossGrams: 5200000,
      truck: const Truck(plate: '123 تونس 4567'),
      createdBy: 'owner1',
    ),
  );
  final truckId = (await db.collection('movements').get()).docs.single.id;
  await repo.setPrice(
    truckId,
    ShipmentPrice(
      movementId: truckId,
      factoryWeightGrams: 4900000,
      saleLines: const [
        SaleLine(
          variety: 'صنف أول',
          factoryGrams: 4900000,
          priceMillimesPerKg: 3000,
        ),
      ],
    ),
  );
  await repo.addPayment(
    Payment(
      id: '',
      direction: PaymentDirection.fromBuyer,
      partyId: buyer,
      amountMillimes: 10000000,
      date: DateTime(2026, 12, 7),
      seasonId: 's1',
    ),
  );
  return (db, buyer);
}

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(800, 2400);
    view.devicePixelRatio = 1;
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
  });
  testWidgets('owner buyer file shows the account with نسالو', (tester) async {
    final (db, id) = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/buyers/$id');
    expect(find.text(S.owesMe), findsOneWidget);
    expect(find.text(S.factoryWeight), findsOneWidget);
    expect(find.text('4900 كغ'), findsOneWidget);
    expect(find.text('14700.000 د'), findsWidgets);
    expect(find.text('4700.000 د'), findsOneWidget);
  });

  testWidgets('worker buyer file lists trucks without any money', (
    tester,
  ) async {
    final (db, id) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers/$id');
    expect(find.text('معمل الواحة'), findsWidgets);
    expect(find.textContaining('100 صندوق · '), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d د$')), findsNothing);
    expect(find.text(S.owesMe), findsNothing);
    expect(find.text(S.accountTitle), findsNothing);
  });

  testWidgets('buyers list and new buyer form', (tester) async {
    final (db, _) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers');
    expect(find.text('معمل الواحة'), findsOneWidget);
    await tester.tap(find.text(S.addBuyer));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'سالم التاجر');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text('سالم التاجر'), findsWidgets);
  });

  testWidgets('new buyer form records the boxes he brought and their look', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers/new');
    // Workers do not add box photos.
    expect(find.byKey(const Key('addBoxPhoto')), findsNothing);
    await tester.tap(find.text(S.buyerPerson));
    await tester.enterText(find.byType(TextFormField).first, 'حمدي التاجر');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('buyerBoxesIn')),
        matching: find.byType(TextField),
      ),
      '0',
    );
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.text(S.boxCountInvalid), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('buyerBoxesIn')),
        matching: find.byType(TextField),
      ),
      '80',
    );
    await tester.tap(find.byKey(const ValueKey('boxColor:blue')));
    await tester.enterText(
      find.byKey(const Key('boxNoteField')),
      'مكتوب عليهم ح',
    );
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();

    final b =
        (await db
                .collection('buyers')
                .where('name', isEqualTo: 'حمدي التاجر')
                .get())
            .docs
            .single;
    expect(b['type'], 'person');
    expect(b['boxColor'], 'blue');
    expect(b['boxNote'], 'مكتوب عليهم ح');
    final ms =
        (await db
                .collection('movements')
                .where('buyerId', isEqualTo: b.id)
                .get())
            .docs;
    expect(ms, hasLength(1));
    expect(ms.single['kind'], 'factoryBoxesIn');
    expect(ms.single['boxCount'], 80);
    // His page shows the boxes card with the count.
    expect(find.byKey(const Key('boxesIn')), findsOneWidget);
    expect(find.byKey(const Key('boxSpec')), findsOneWidget);
  });

  testWidgets(
    'owner sees the farmers of the buyer, oldest first, paid or not',
    (tester) async {
      final (db, buyer) = await _seeded();
      final repo = repoFor(db);
      final ali = await repo.addFarmer(number: 3, name: 'علي');
      final salem = await repo.addFarmer(number: 9, name: 'سالم');
      Future<void> deliver(String farmer, int day) => repo.addMovement(
        Movement(
          id: '',
          kind: MovementKind.delivery,
          date: DateTime(2026, 12, day),
          seasonId: 's1',
          farmerId: farmer,
          buyerId: buyer,
          boxCount: 0,
          tareGrams: 0,
          grossGrams: 500000,
          variety: 'صنف أول',
          createdBy: 'owner1',
        ),
        price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 2000),
      );
      await deliver(salem, 4);
      await deliver(ali, 2);
      await repo.addPayment(
        Payment(
          id: '',
          direction: PaymentDirection.toFarmer,
          partyId: ali,
          amountMillimes: 1000000,
          date: DateTime(2026, 12, 8),
          seasonId: 's1',
        ),
      );
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpAt(tester, db, uid: 'owner1', location: '/buyers/$buyer');
      expect(find.byKey(const Key('buyerFarmers')), findsOneWidget);
      final aliY = tester.getTopLeft(find.byKey(Key('buyerFarmer:$ali'))).dy;
      final salemY = tester
          .getTopLeft(find.byKey(Key('buyerFarmer:$salem')))
          .dy;
      expect(aliY, lessThan(salemY));
      expect(find.byKey(Key('paid:$ali')), findsOneWidget);
      expect(find.byKey(Key('left:$salem')), findsOneWidget);
      expect(find.text(S.leftToPay('1.000.000 د')), findsNothing);

      await pumpAt(tester, db, uid: 'worker1', location: '/buyers/$buyer');
      expect(find.byKey(const Key('buyerFarmers')), findsNothing);
    },
  );

  testWidgets('owner edits a buyer', (tester) async {
    final (db, id) = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/buyers/$id');
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'معمل جديد');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    final doc = await db.doc('buyers/$id').get();
    expect(doc['name'], 'معمل جديد');
    expect(doc['phone'], '71000000');
    expect(doc['version'], 2);
  });

  testWidgets('worker has no edit action', (tester) async {
    final (db, id) = await _seeded();
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers/$id');
    expect(find.byIcon(Icons.edit), findsNothing);
  });

  testWidgets('failed save re-enables the form and shows a snackbar', (
    tester,
  ) async {
    final (db, _) = await _seeded();
    await pumpAt(
      tester,
      db,
      uid: 'worker1',
      location: '/buyers/new',
      overrides: [repoProvider.overrideWith((ref) => _FailingRepo(db))],
    );
    await tester.enterText(find.byType(TextFormField).first, 'x');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(find.textContaining(S.writeFailed('')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, S.save))
          .onPressed,
      isNotNull,
    );
  });
  testWidgets('owner sets the grades a buyer takes and their agreed prices; '
      'the last price paid shows beside them', (tester) async {
    final (db, id) = await _seeded();
    await pumpAt(tester, db, uid: 'owner1', location: '/buyers/$id');
    // The seeded truck sold صنف أول at 3.000 د/كغ.
    expect(find.byKey(const ValueKey('last:صنف أول')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('last:صنف أول'))).data,
      '3.000',
    );
    await tester.tap(find.byKey(const Key('editBuyerGrades')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pickGrade:صنف أول')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('gradePrice:صنف أول')),
      '3.2',
    );
    await tester.enterText(
      find.byKey(const ValueKey('gradeNeed:صنف أول')),
      '5000',
    );
    await tester.tap(find.byKey(const Key('saveBuyerGrades')));
    await tester.pumpAndSettle();
    expect((await db.doc('buyers/$id').get())['varieties'], ['صنف أول']);
    final prices = (await db.doc('buyerPrices/$id').get()).data()!;
    expect(prices['lines'], [
      {'variety': 'صنف أول', 'priceMillimesPerKg': 3200},
    ]);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('agreed:صنف أول'))).data,
      '3.200',
    );
    expect((await db.doc('buyers/$id').get())['needs'], [
      {'variety': 'صنف أول', 'grams': 5000000},
    ]);
    // The seeded truck has no grade lines: nothing counted as sent yet.
    String needText() => tester
        .widget<Text>(find.byKey(const ValueKey('needText:صنف أول')))
        .textSpan!
        .toPlainText();
    expect(needText(), contains(S.needWants('5000 كغ')));
    expect(needText(), contains(S.needLeft('5000 كغ')));

    // The worker sees the grade, never a price.
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers/$id');
    expect(find.byKey(const ValueKey('buyerGrade:صنف أول')), findsOneWidget);
    expect(needText(), contains(S.needWants('5000 كغ')));
    expect(find.text('3.200'), findsNothing);
    expect(find.byKey(const Key('editBuyerGrades')), findsNothing);
  });

  testWidgets('owner describes the boxes; everyone sees them with the counts', (
    tester,
  ) async {
    final (db, id) = await _seeded();
    await repoFor(db).addMovement(
      Movement(
        id: '',
        kind: MovementKind.factoryBoxesIn,
        date: DateTime(2026, 12, 1),
        seasonId: 's1',
        buyerId: id,
        boxCount: 300,
        createdBy: 'owner1',
      ),
    );
    await pumpAt(tester, db, uid: 'owner1', location: '/buyers/$id');
    expect(find.text(S.boxSpecEmpty), findsOneWidget);
    void count(String key, int n) => expect(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.text(S.boxesCount(n)),
      ),
      findsOneWidget,
    );
    count('boxesIn', 300);
    count('boxesShipped', 100);
    count('boxesOwed', 200);

    await tester.tap(find.byKey(const Key('editBoxSpec')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('boxColor:green')));
    await tester.enterText(
      find.byKey(const Key('boxNoteField')),
      'بلاستيك، مكتوب عليه الواحة',
    );
    await tester.tap(find.byKey(const Key('saveBoxSpec')));
    await tester.pumpAndSettle();
    final stored = (await db.doc('buyers/$id').get()).data()!;
    expect(stored['boxColor'], 'green');
    expect(stored['boxNote'], 'بلاستيك، مكتوب عليه الواحة');
    expect(
      tester.widget<Text>(find.byKey(const Key('boxColorName'))).data,
      'أخضر',
    );

    // The worker sees the description and the counts, cannot edit them.
    await pumpAt(tester, db, uid: 'worker1', location: '/buyers/$id');
    expect(find.byKey(const Key('boxNote')), findsOneWidget);
    expect(find.byKey(const Key('boxesOwed')), findsOneWidget);
    expect(find.byKey(const Key('editBoxSpec')), findsNothing);
  });
}

class _FailingRepo extends AgencyRepository {
  _FailingRepo(FakeFirebaseFirestore db) : super(db, 'worker1', seasonId: 's1');
  @override
  Future<String> addBuyer(Buyer buyer) => throw StateError('boom');
}
