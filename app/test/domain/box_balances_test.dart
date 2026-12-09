import 'package:flutter_test/flutter_test.dart';
import 'package:date_agency/domain/box_balances.dart';
import 'package:date_agency/domain/models.dart';

int _n = 0;
Movement mv(
  MovementKind kind,
  int boxes, {
  String? farmer,
  String? buyer,
  String status = 'active',
  int own = 0,
}) {
  _n++;
  return Movement(
    id: 'm$_n',
    kind: kind,
    date: DateTime(2026, 12, 7),
    seasonId: 's1',
    farmerId: farmer,
    buyerId: buyer,
    boxCount: boxes,
    ownBoxCount: own,
    status: status,
    createdBy: 'u1',
  );
}

void main() {
  List<Movement> scenario() => [
    mv(MovementKind.factoryBoxesIn, 100, buyer: 'F'),
    mv(MovementKind.farmerBoxesOut, 50, farmer: 'A', buyer: 'F'),
    mv(MovementKind.delivery, 10, farmer: 'A', buyer: 'F'),
    mv(MovementKind.delivery, 5, farmer: 'A', buyer: 'F'),
    mv(MovementKind.delivery, 10, farmer: 'A', buyer: 'F'),
    mv(MovementKind.farmerEmptyReturn, 3, farmer: 'A', buyer: 'F'),
    mv(MovementKind.boxesLost, 2, farmer: 'A', buyer: 'F'),
    mv(MovementKind.shipment, 20, buyer: 'F'),
    mv(MovementKind.factoryBoxesReturn, 10, buyer: 'F'),
  ];

  void expectScenario(Map<String, FactoryBoxBalance> r) {
    final f = r['F']!;
    expect(f.owedToFactory, 70);
    expect(f.emptyInAgency, 43);
    expect(f.withFarmers, 20);
    expect(f.fullInAgency, 5);
    expect(f.lost, 2);
    expect(f.broughtIn, 100);
    expect(f.returnedToFactory, 10);
    expect(f.shippedFull, 20);
  }

  test('factory scenario', () {
    expectScenario(boxBalancesByFactory(scenario(), personBuyerIds: const {}));
  });

  test('farmer scenario', () {
    final a = farmerBoxBalance('A', scenario());
    expect(a.taken, 50);
    expect(a.returnedFull, 25);
    expect(a.returnedEmpty, 3);
    expect(a.lost, 2);
    expect(a.stillHeld, 20);
  });

  test('cancelled movements change nothing', () {
    final ms = [
      ...scenario(),
      mv(
        MovementKind.delivery,
        5,
        farmer: 'A',
        buyer: 'F',
        status: 'cancelled',
      ),
    ];
    expectScenario(boxBalancesByFactory(ms, personBuyerIds: const {}));
    expect(farmerBoxBalance('A', ms).stillHeld, 20);
  });

  test('person sale with boxCount 0 creates no entry', () {
    final ms = [...scenario(), mv(MovementKind.shipment, 0, buyer: 'P')];
    final r = boxBalancesByFactory(ms, personBuyerIds: {'P'});
    expectScenario(r);
    expect(r.containsKey('P'), isFalse);
  });

  test('a person who left boxes here is counted like a factory', () {
    final ms = [
      mv(MovementKind.factoryBoxesIn, 50, buyer: 'P'),
      mv(MovementKind.farmerBoxesOut, 50, farmer: 'f1', buyer: 'P'),
      mv(MovementKind.delivery, 50, farmer: 'f1', buyer: 'P'),
      mv(MovementKind.shipment, 30, buyer: 'P'),
    ];
    final r = boxBalancesByFactory(ms, personBuyerIds: {'P'})['P']!;
    expect(r.broughtIn, 50);
    expect(r.fullInAgency, 20);
    expect(r.shippedFull, 30);
    expect(r.owedToFactory, 20);
    expect(boxBringerIds(ms), {'P'});
    const buyers = [
      Buyer(id: 'F', type: BuyerType.factory, name: 'معمل'),
      Buyer(id: 'P', type: BuyerType.person, name: 'شخص بصناديق'),
      Buyer(id: 'Q', type: BuyerType.person, name: 'شخص'),
    ];
    expect(boxOwnerBuyers(buyers, ms).map((b) => b.id), ['F', 'P']);
  });

  // The person brings his own boxes (sometimes not full): count and tare
  // only serve the net, no box balance moves.
  test('person sale with boxes changes no box balance at all', () {
    final ms = [...scenario(), mv(MovementKind.shipment, 40, buyer: 'P')];
    final r = boxBalancesByFactory(ms, personBuyerIds: {'P'});
    expectScenario(r);
    expect(r.containsKey('P'), isFalse);
    expect(farmerBoxBalance('A', ms).stillHeld, 20);
  });

  test('farmer balance ignores other farmers', () {
    final ms = [
      ...scenario(),
      mv(MovementKind.farmerBoxesOut, 30, farmer: 'B', buyer: 'F'),
    ];
    expect(farmerBoxBalance('A', ms).stillHeld, 20);
    expect(farmerBoxBalance('B', ms).stillHeld, 30);
  });

  group('agency boxes', () {
    final ms = [
      mv(MovementKind.factoryBoxesIn, 100, buyer: 'F'),
      mv(MovementKind.farmerBoxesOut, 30, farmer: 'A', buyer: 'F'),
      mv(MovementKind.farmerBoxesOut, 40, farmer: 'A', buyer: agencyBoxOwner),
      // 25 boxes come back full: 10 of them are the agency's.
      mv(MovementKind.delivery, 25, farmer: 'A', buyer: 'F', own: 10),
      mv(MovementKind.farmerEmptyReturn, 5, farmer: 'A', buyer: agencyBoxOwner),
      mv(MovementKind.boxesLost, 2, farmer: 'A', buyer: agencyBoxOwner),
      mv(
        MovementKind.farmerBoxesOut,
        9,
        farmer: 'A',
        buyer: agencyBoxOwner,
        status: 'cancelled',
      ),
    ];

    test('the agency count: with farmers, lost, in the agency', () {
      final a = agencyBoxBalance(ms, ownBoxes: 200);
      expect(a.total, 200);
      expect(a.withFarmers, 40 - 10 - 5 - 2);
      expect(a.lost, 2);
      expect(a.inAgency, 200 - 23 - 2);
    });

    test('factory boxes: the dates in agency boxes are moved into empties', () {
      final r = boxBalancesByFactory(ms, personBuyerIds: const {});
      expect(r.keys, ['F']);
      final f = r['F']!;
      expect(f.owedToFactory, 100);
      expect(f.withFarmers, 30 - 15);
      expect(f.fullInAgency, 25);
      expect(f.emptyInAgency, 100 - 30 - 10);
    });

    test('the farmer holds all his boxes, whoever owns them', () {
      final b = farmerBoxBalance('A', ms);
      expect(b.taken, 70);
      expect(b.stillHeld, 70 - 25 - 5 - 2);
    });
  });

  test('a farmer holds boxes by owner; a delivery gives back agency boxes '
      'to the agency and the rest to its owner', () {
    final ms = [
      mv(MovementKind.farmerBoxesOut, 30, farmer: 'A', buyer: 'F'),
      mv(MovementKind.farmerBoxesOut, 20, farmer: 'A', buyer: 'G'),
      mv(MovementKind.farmerBoxesOut, 10, farmer: 'A', buyer: agencyBoxOwner),
      mv(MovementKind.farmerBoxesOut, 99, farmer: 'B', buyer: 'F'),
      mv(MovementKind.delivery, 15, farmer: 'A', buyer: 'F', own: 5),
      mv(MovementKind.farmerEmptyReturn, 20, farmer: 'A', buyer: 'G'),
      mv(
        MovementKind.farmerBoxesOut,
        7,
        farmer: 'A',
        buyer: 'G',
        status: 'cancelled',
      ),
    ];
    final held = farmerBoxesByOwner('A', ms);
    expect(held, {'F': 20, agencyBoxOwner: 5});
    expect(likelyBoxOwner(held, ['F', 'G']), 'F');
    expect(likelyBoxOwner(held, ['G']), isNull);
  });
}
