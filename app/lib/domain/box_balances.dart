// Pure-Dart box balance computations. Cancelled movements are ignored.
import 'models.dart';

class FactoryBoxBalance {
  int owedToFactory = 0;
  int emptyInAgency = 0;
  int withFarmers = 0;
  int fullInAgency = 0;
  int lost = 0;
}

class FarmerBoxBalance {
  int taken = 0;
  int returnedFull = 0;
  int returnedEmpty = 0;
  int lost = 0;
  int get stillHeld => taken - returnedFull - returnedEmpty - lost;
}

/// Balances keyed by box owner (the factory's buyerId). Zero-count movements
/// are skipped so they never create an entry. A sale to a person (buyerId in
/// [personBuyerIds]) is skipped too: the person brings his own boxes, so its
/// box count and tare only serve the net and move no balance.
Map<String, FactoryBoxBalance> boxBalancesByFactory(
  Iterable<Movement> ms, {
  required Set<String> personBuyerIds,
}) {
  final out = <String, FactoryBoxBalance>{};
  for (final m in ms) {
    final owner = m.buyerId;
    if (m.isCancelled || owner == null || m.boxCount == 0) continue;
    if (m.kind == MovementKind.shipment && personBuyerIds.contains(owner)) {
      continue;
    }
    final b = out.putIfAbsent(owner, FactoryBoxBalance.new);
    final n = m.boxCount;
    switch (m.kind) {
      case MovementKind.factoryBoxesIn:
        b.owedToFactory += n;
        b.emptyInAgency += n;
      case MovementKind.factoryBoxesReturn:
        b.owedToFactory -= n;
        b.emptyInAgency -= n;
      case MovementKind.farmerBoxesOut:
        b.emptyInAgency -= n;
        b.withFarmers += n;
      case MovementKind.farmerEmptyReturn:
        b.emptyInAgency += n;
        b.withFarmers -= n;
      case MovementKind.delivery:
        b.withFarmers -= n;
        b.fullInAgency += n;
      case MovementKind.shipment:
        b.owedToFactory -= n;
        b.fullInAgency -= n;
      case MovementKind.boxesLost:
        b.withFarmers -= n;
        b.lost += n;
    }
  }
  return out;
}

FarmerBoxBalance farmerBoxBalance(String farmerId, Iterable<Movement> ms) {
  final b = FarmerBoxBalance();
  for (final m in ms) {
    if (m.isCancelled || m.farmerId != farmerId) continue;
    switch (m.kind) {
      case MovementKind.farmerBoxesOut:
        b.taken += m.boxCount;
      case MovementKind.delivery:
        b.returnedFull += m.boxCount;
      case MovementKind.farmerEmptyReturn:
        b.returnedEmpty += m.boxCount;
      case MovementKind.boxesLost:
        b.lost += m.boxCount;
      case MovementKind.factoryBoxesIn:
      case MovementKind.factoryBoxesReturn:
      case MovementKind.shipment:
        break;
    }
  }
  return b;
}

/// Ids of the buyers that are persons (their sales move no boxes).
Set<String> personBuyerIdsOf(Iterable<Buyer> buyers) => {
  for (final b in buyers)
    if (b.type == BuyerType.person) b.id,
};
