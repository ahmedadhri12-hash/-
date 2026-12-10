// Pure-Dart box balance computations. Cancelled movements are ignored.
import 'models.dart';

class FactoryBoxBalance {
  int owedToFactory = 0;
  int emptyInAgency = 0;
  int withFarmers = 0;
  int fullInAgency = 0;
  int lost = 0;

  /// Totals over the movements: boxes the factory brought, empties given
  /// back to it, and full boxes that left on its trucks.
  int broughtIn = 0;
  int returnedToFactory = 0;
  int shippedFull = 0;
}

/// Box owner id of the agency's own boxes (stored as the movement's
/// buyerId on farmer box movements).
const agencyBoxOwner = '_agency';

/// The agency's own boxes: [total] from the settings, the rest from the
/// farmer box movements and the agency share of deliveries.
class AgencyBoxBalance {
  final int total;
  final int withFarmers;
  final int lost;
  const AgencyBoxBalance({
    required this.total,
    required this.withFarmers,
    required this.lost,
  });
  int get inAgency => total - withFarmers - lost;
}

AgencyBoxBalance agencyBoxBalance(
  Iterable<Movement> ms, {
  required int ownBoxes,
}) {
  var withFarmers = 0, lost = 0;
  for (final m in ms) {
    if (m.isCancelled) continue;
    if (m.kind == MovementKind.delivery) {
      for (final p in m.parts) {
        withFarmers -= p.boxOwner == agencyBoxOwner
            ? p.boxCount
            : p.ownBoxCount;
      }
      continue;
    }
    if (m.buyerId != agencyBoxOwner) continue;
    switch (m.kind) {
      case MovementKind.farmerBoxesOut:
        withFarmers += m.boxCount;
      case MovementKind.farmerEmptyReturn:
        withFarmers -= m.boxCount;
      case MovementKind.boxesLost:
        withFarmers -= m.boxCount;
        lost += m.boxCount;
      default:
        break;
    }
  }
  return AgencyBoxBalance(
    total: ownBoxes,
    withFarmers: withFarmers,
    lost: lost,
  );
}

class FarmerBoxBalance {
  int taken = 0;
  int returnedFull = 0;
  int returnedEmpty = 0;
  int lost = 0;
  int get stillHeld => taken - returnedFull - returnedEmpty - lost;
}

/// Balances keyed by box owner (the factory's buyerId); the agency's own
/// boxes are left out (see [agencyBoxBalance]). Zero-count movements
/// are skipped so they never create an entry. A sale to a person (buyerId in
/// [personBuyerIds]) is skipped too: the person brings his own boxes, so its
/// box count and tare only serve the net and move no balance. A person who
/// left boxes at the agency (a factoryBoxesIn) is counted like a factory.
Map<String, FactoryBoxBalance> boxBalancesByFactory(
  Iterable<Movement> ms, {
  required Set<String> personBuyerIds,
}) {
  final list = ms.toList();
  final withBoxes = boxBringerIds(list);
  final out = <String, FactoryBoxBalance>{};
  for (final m in list) {
    if (m.isCancelled) continue;
    if (m.kind == MovementKind.delivery) {
      // Dates that came in agency boxes are moved into this factory's
      // empties: the agency boxes stay at the agency. Agency-owned and
      // farmer-owned weighings move no factory boxes.
      for (final p in m.parts) {
        final owner = p.boxOwner, n = p.boxCount;
        if (owner == null ||
            n == 0 ||
            owner == agencyBoxOwner ||
            owner == farmerBoxOwner) {
          continue;
        }
        final b = out.putIfAbsent(owner, FactoryBoxBalance.new);
        final own = p.ownBoxCount.clamp(0, n);
        b.withFarmers -= n - own;
        b.emptyInAgency -= own;
        b.fullInAgency += n;
      }
      continue;
    }
    final owner = m.buyerId;
    if (owner == null || m.boxCount == 0) continue;
    if (owner == agencyBoxOwner || owner == farmerBoxOwner) continue;
    if (m.kind == MovementKind.shipment &&
        personBuyerIds.contains(owner) &&
        !withBoxes.contains(owner)) {
      continue;
    }
    final b = out.putIfAbsent(owner, FactoryBoxBalance.new);
    final n = m.boxCount;
    switch (m.kind) {
      case MovementKind.factoryBoxesIn:
        b.owedToFactory += n;
        b.emptyInAgency += n;
        b.broughtIn += n;
      case MovementKind.factoryBoxesReturn:
        b.owedToFactory -= n;
        b.emptyInAgency -= n;
        b.returnedToFactory += n;
      case MovementKind.farmerBoxesOut:
        b.emptyInAgency -= n;
        b.withFarmers += n;
      case MovementKind.farmerEmptyReturn:
        b.emptyInAgency += n;
        b.withFarmers -= n;
      case MovementKind.delivery:
        break;
      case MovementKind.shipment:
        b.owedToFactory -= n;
        b.fullInAgency -= n;
        b.shippedFull += n;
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
        // Giving him back his own boxes is not lending him ours.
        if (m.buyerId != farmerBoxOwner) b.taken += m.boxCount;
      case MovementKind.delivery:
        for (final p in m.parts) {
          if (p.boxOwner != farmerBoxOwner) b.returnedFull += p.boxCount;
        }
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

/// Buyers that brought boxes to the agency at least once.
Set<String> boxBringerIds(Iterable<Movement> ms) => {
  for (final m in ms)
    if (!m.isCancelled &&
        m.kind == MovementKind.factoryBoxesIn &&
        m.buyerId != null)
      m.buyerId!,
};

/// Buyers whose boxes the agency handles: every factory, and every person
/// who brought boxes (see [boxBringerIds]).
List<Buyer> boxOwnerBuyers(Iterable<Buyer> buyers, Iterable<Movement> ms) {
  final bringers = boxBringerIds(ms);
  return [
    for (final b in buyers)
      if (b.type == BuyerType.factory || bringers.contains(b.id)) b,
  ];
}

/// Ids of the buyers that are persons (their sales move no boxes).
Set<String> personBuyerIdsOf(Iterable<Buyer> buyers) => {
  for (final b in buyers)
    if (b.type == BuyerType.person) b.id,
};

/// The boxes [farmerId] still holds, by owner (a factory's buyerId, or
/// [agencyBoxOwner] for the agency's own boxes). Owners at zero or below
/// are left out. A delivery gives back its agency boxes (ownBoxCount) to
/// the agency and the rest to the delivery's box owner.
Map<String, int> farmerBoxesByOwner(String farmerId, Iterable<Movement> ms) {
  final out = <String, int>{};
  void add(String? owner, int n) {
    if (owner == null || n == 0) return;
    out[owner] = (out[owner] ?? 0) + n;
  }

  for (final m in ms) {
    if (m.isCancelled || m.farmerId != farmerId) continue;
    switch (m.kind) {
      case MovementKind.farmerBoxesOut:
        if (m.buyerId == farmerBoxOwner) break;
        add(m.buyerId, m.boxCount);
      case MovementKind.farmerEmptyReturn:
      case MovementKind.boxesLost:
        add(m.buyerId, -m.boxCount);
      case MovementKind.delivery:
        for (final p in m.parts) {
          if (p.boxOwner == farmerBoxOwner) continue;
          if (p.boxOwner == agencyBoxOwner) {
            add(agencyBoxOwner, -p.boxCount);
            continue;
          }
          final own = p.ownBoxCount.clamp(0, p.boxCount);
          add(agencyBoxOwner, -own);
          add(p.boxOwner, -(p.boxCount - own));
        }
      case MovementKind.factoryBoxesIn:
      case MovementKind.factoryBoxesReturn:
      case MovementKind.shipment:
        break;
    }
  }
  out.removeWhere((_, n) => n <= 0);
  return out;
}

/// The owner whose boxes [farmerId] holds the most of, among [factoryIds]
/// (null when he holds none of theirs).
String? likelyBoxOwner(Map<String, int> held, Iterable<String> factoryIds) {
  String? best;
  for (final id in factoryIds) {
    final n = held[id] ?? 0;
    if (n > 0 && (best == null || n > held[best]!)) best = id;
  }
  return best;
}

/// The farmer's own boxes the agency still owes him: those he brought dates
/// in, less those given back (farmer box movements owned by
/// [farmerBoxOwner]).
int farmerOwnBoxesOwed(String farmerId, Iterable<Movement> ms) {
  var n = 0;
  for (final m in ms) {
    if (m.isCancelled || m.farmerId != farmerId) continue;
    if (m.kind == MovementKind.delivery) {
      for (final p in m.parts) {
        if (p.boxOwner == farmerBoxOwner) n += p.boxCount;
      }
    } else if (m.kind == MovementKind.farmerBoxesOut &&
        m.buyerId == farmerBoxOwner) {
      n -= m.boxCount;
    }
  }
  return n;
}
