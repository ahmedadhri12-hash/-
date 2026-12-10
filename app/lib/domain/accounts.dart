// Pure-Dart account, stock, summary and alert computations.
// Cancelled movements/payments/expenses are excluded everywhere.
import 'box_balances.dart';
import 'models.dart';
import 'units.dart' as units;

/// Variety key meaning "all varieties" (total-only stock).
const String allVarieties = 'الكل';

/// Inclusive date range [from, to].
class DateRange {
  final DateTime from;
  final DateTime to;
  const DateRange({required this.from, required this.to});

  bool contains(DateTime d) => !d.isBefore(from) && !d.isAfter(to);

  factory DateRange.today({DateTime? now}) {
    final n = now ?? DateTime.now();
    final start = DateTime(n.year, n.month, n.day);
    return DateRange(from: start, to: DateTime(n.year, n.month, n.day, 23, 59, 59, 999));
  }

  /// Week starting Monday (Tunisian week), ending the following Sunday.
  factory DateRange.thisWeek({DateTime? now}) {
    final n = now ?? DateTime.now();
    final day = DateTime(n.year, n.month, n.day);
    final back = day.weekday - DateTime.monday;
    final start = day.subtract(Duration(days: back));
    final end = DateTime(start.year, start.month, start.day + 6, 23, 59, 59, 999);
    return DateRange(from: start, to: end);
  }

  factory DateRange.thisMonth({DateTime? now}) {
    final n = now ?? DateTime.now();
    return DateRange(
      from: DateTime(n.year, n.month, 1),
      to: DateTime(n.year, n.month + 1, 1).subtract(const Duration(milliseconds: 1)),
    );
  }

  /// From the season's start up to just before the next season starts
  /// (open-ended when there is no next season).
  factory DateRange.season(Season s, Season? next) => DateRange(
        from: s.startDate,
        to: next == null
            ? DateTime(9999, 12, 31)
            : next.startDate.subtract(const Duration(milliseconds: 1)),
      );
}

bool _hasSale(ShipmentPrice? p) => p != null && p.saleLines.isNotEmpty;

/// Σ factoryGrams × price over the sale lines (factory weight, never agency).
int saleValueMillimes(ShipmentPrice? p) {
  if (p == null) return 0;
  var sum = 0;
  for (final l in p.saleLines) {
    sum += units.valueMillimes(grams: l.factoryGrams, priceMillimesPerKg: l.priceMillimesPerKg);
  }
  return sum;
}

int _deliveryValue(Movement m, Map<String, DeliveryPrice> prices) {
  return prices[m.id]?.valueOf(m) ?? 0;
}

class FarmerAccount {
  int netGrams = 0;
  int valueMillimes = 0;
  int paidMillimes = 0;
  final List<String> unpricedDeliveryIds = [];

  /// يسالني: what the agency still owes the farmer.
  int get owedByMeMillimes => valueMillimes - paidMillimes;
}

FarmerAccount farmerAccount(
  String farmerId,
  Iterable<Movement> movements,
  Map<String, DeliveryPrice> prices,
  Iterable<Payment> payments,
) {
  final a = FarmerAccount();
  for (final m in movements) {
    if (m.isCancelled || m.kind != MovementKind.delivery || m.farmerId != farmerId) continue;
    a.netGrams += m.netGrams ?? 0;
    if (prices.containsKey(m.id)) {
      a.valueMillimes += _deliveryValue(m, prices);
    } else {
      a.unpricedDeliveryIds.add(m.id);
    }
  }
  for (final p in payments) {
    if (p.isCancelled || p.direction != PaymentDirection.toFarmer || p.partyId != farmerId) {
      continue;
    }
    a.paidMillimes += p.amountMillimes;
  }
  return a;
}

class BuyerAccount {
  int factoryGrams = 0;
  int saleMillimes = 0;
  int paidMillimes = 0;
  final List<String> awaitingFactoryWeightIds = [];

  /// نسال المعامل / what the buyer still owes the agency.
  int get owesMeMillimes => saleMillimes - paidMillimes;
}

BuyerAccount buyerAccount(
  String buyerId,
  Iterable<Movement> movements,
  Map<String, ShipmentPrice> prices,
  Iterable<Payment> payments,
) {
  final a = BuyerAccount();
  for (final m in movements) {
    if (m.isCancelled || m.kind != MovementKind.shipment || m.buyerId != buyerId) continue;
    final p = prices[m.id];
    if (_hasSale(p)) {
      a.factoryGrams += p!.factoryWeightGrams;
      a.saleMillimes += saleValueMillimes(p);
    } else {
      a.awaitingFactoryWeightIds.add(m.id);
    }
  }
  for (final p in payments) {
    if (p.isCancelled || p.direction != PaymentDirection.fromBuyer || p.partyId != buyerId) {
      continue;
    }
    a.paidMillimes += p.amountMillimes;
  }
  return a;
}

/// Stock per variety: delivery net adds, shipment varietyLines subtract.
/// A line with variety 'الكل' reduces key 'الكل'; a shipment without
/// varietyLines only affects [totalStockGrams].
Map<String, int> datesStockGrams(Iterable<Movement> movements) {
  final out = <String, int>{};
  for (final m in movements) {
    if (m.isCancelled) continue;
    if (m.kind == MovementKind.delivery) {
      m.netByVariety(allVarieties).forEach((v, net) {
        out[v] = (out[v] ?? 0) + net;
      });
    } else if (m.kind == MovementKind.shipment) {
      for (final l in m.varietyLines ?? const <VarietyLine>[]) {
        out[l.variety] = (out[l.variety] ?? 0) - l.agencyNetGrams;
      }
    }
  }
  return out;
}

/// One grade's dates: in and out during a period, and what is left at its end.
class VarietyFlow {
  final int inGrams;
  final int outGrams;
  final int leftGrams;
  const VarietyFlow({
    required this.inGrams,
    required this.outGrams,
    required this.leftGrams,
  });

  @override
  bool operator ==(Object other) =>
      other is VarietyFlow &&
      other.inGrams == inGrams &&
      other.outGrams == outGrams &&
      other.leftGrams == leftGrams;
  @override
  int get hashCode => Object.hash(inGrams, outGrams, leftGrams);
}

/// Per grade: delivery net in and truck variety lines out within [range];
/// left = everything up to [range].to (as [datesStockGrams]). Grades with
/// nothing to show are left out; trucks without lines are not split.
Map<String, VarietyFlow> datesFlowByVariety(
  Iterable<Movement> movements,
  DateRange range,
) {
  final inG = <String, int>{}, outG = <String, int>{}, left = <String, int>{};
  void add(Map<String, int> m, String k, int v) => m[k] = (m[k] ?? 0) + v;
  for (final m in movements) {
    if (m.isCancelled || m.date.isAfter(range.to)) continue;
    final inRange = range.contains(m.date);
    if (m.kind == MovementKind.delivery) {
      m.netByVariety(allVarieties).forEach((v, net) {
        add(left, v, net);
        if (inRange) add(inG, v, net);
      });
    } else if (m.kind == MovementKind.shipment) {
      for (final l in m.varietyLines ?? const <VarietyLine>[]) {
        add(left, l.variety, -l.agencyNetGrams);
        if (inRange) add(outG, l.variety, l.agencyNetGrams);
      }
    }
  }
  return {
    for (final k in {...inG.keys, ...outG.keys, ...left.keys})
      if ((inG[k] ?? 0) != 0 || (outG[k] ?? 0) != 0 || (left[k] ?? 0) != 0)
        k: VarietyFlow(
          inGrams: inG[k] ?? 0,
          outGrams: outG[k] ?? 0,
          leftGrams: left[k] ?? 0,
        ),
  };
}

/// A price per kg and how many grams went at it.
class PriceLine {
  final int priceMillimesPerKg;
  final int grams;
  const PriceLine({required this.priceMillimesPerKg, required this.grams});

  @override
  bool operator ==(Object other) =>
      other is PriceLine &&
      other.priceMillimesPerKg == priceMillimesPerKg &&
      other.grams == grams;
  @override
  int get hashCode => Object.hash(priceMillimesPerKg, grams);
}

/// One grade's buying prices (deliveries) and selling prices (truck sale
/// lines), cheapest first.
class VarietyPrices {
  final List<PriceLine> buy;
  final List<PriceLine> sell;
  const VarietyPrices({required this.buy, required this.sell});
}

/// Per grade, within [range]: every distinct buying price with the delivery
/// net bought at it, and every distinct selling price with the factory
/// weight sold at it. Unpriced and cancelled movements are left out.
Map<String, VarietyPrices> datesPricesByVariety(
  Iterable<Movement> movements,
  DateRange range,
  Map<String, DeliveryPrice> deliveryPrices,
  Map<String, ShipmentPrice> shipmentPrices,
) {
  final buy = <String, Map<int, int>>{};
  final sell = <String, Map<int, int>>{};
  void add(Map<String, Map<int, int>> m, String v, int price, int grams) {
    final byPrice = m.putIfAbsent(v, () => {});
    byPrice[price] = (byPrice[price] ?? 0) + grams;
  }

  for (final m in movements) {
    if (m.isCancelled || !range.contains(m.date)) continue;
    if (m.kind == MovementKind.delivery) {
      final p = deliveryPrices[m.id];
      if (p == null) continue;
      m.netByVariety(allVarieties).forEach((v, net) {
        add(buy, v, p.priceFor(v), net);
      });
    } else if (m.kind == MovementKind.shipment) {
      for (final l in shipmentPrices[m.id]?.saleLines ?? const <SaleLine>[]) {
        add(sell, l.variety, l.priceMillimesPerKg, l.factoryGrams);
      }
    }
  }
  List<PriceLine> lines(Map<int, int>? byPrice) {
    final keys = (byPrice?.keys.toList() ?? <int>[])..sort();
    return [
      for (final k in keys) PriceLine(priceMillimesPerKg: k, grams: byPrice![k]!),
    ];
  }

  return {
    for (final v in {...buy.keys, ...sell.keys})
      v: VarietyPrices(buy: lines(buy[v]), sell: lines(sell[v])),
  };
}

/// Agency net of the active trucks saved without variety lines: they lower
/// [totalStockGrams] but no per-variety row of [datesStockGrams].
int unlinedShipmentGrams(Iterable<Movement> movements) {
  var t = 0;
  for (final m in movements) {
    if (m.isCancelled || m.kind != MovementKind.shipment) continue;
    if ((m.varietyLines ?? const []).isEmpty) t += m.netGrams ?? 0;
  }
  return t;
}

/// Σ delivery net − Σ shipment net (agency weight).
int totalStockGrams(Iterable<Movement> movements) {
  var t = 0;
  for (final m in movements) {
    if (m.isCancelled) continue;
    if (m.kind == MovementKind.delivery) t += m.netGrams ?? 0;
    if (m.kind == MovementKind.shipment) t -= m.netGrams ?? 0;
  }
  return t;
}

class Summary {
  final Map<String, FactoryBoxBalance> boxes;
  final int datesInGrams;
  final int datesOutGrams;
  final int receivedMillimes;
  final int owedToMeMillimes;
  final int paidOutMillimes;
  final int iOweMillimes;
  final int expensesMillimes;
  final int profitMillimes;
  final List<String> unpricedDeliveryIds;
  final List<String> awaitingFactoryWeightIds;

  const Summary({
    required this.boxes,
    required this.datesInGrams,
    required this.datesOutGrams,
    required this.receivedMillimes,
    required this.owedToMeMillimes,
    required this.paidOutMillimes,
    required this.iOweMillimes,
    required this.expensesMillimes,
    required this.profitMillimes,
    this.unpricedDeliveryIds = const [],
    this.awaitingFactoryWeightIds = const [],
  });

  int get totalEmptyInAgency => boxes.values.fold(0, (s, b) => s + b.emptyInAgency);
  int get totalWithFarmers => boxes.values.fold(0, (s, b) => s + b.withFarmers);
  int get totalOwedToFactories => boxes.values.fold(0, (s, b) => s + b.owedToFactory);
  int get totalFullInAgency => boxes.values.fold(0, (s, b) => s + b.fullInAgency);
}

/// Flows (dates in/out, received/paid, expenses, profit) are limited to
/// [range]; balances (box balances, owed to me / I owe) are all-time up to
/// `range.to`, so carry-over across seasons is automatic.
Summary summarize({
  required Iterable<Movement> movements,
  required Map<String, DeliveryPrice> prices,
  required Map<String, ShipmentPrice> shipmentPrices,
  required Iterable<Payment> payments,
  required Iterable<Expense> expenses,
  required DateRange range,
  required Set<String> personBuyerIds,
}) {
  final upTo = movements.where((m) => !m.isCancelled && !m.date.isAfter(range.to)).toList();

  var inG = 0, outG = 0;
  var saleInRange = 0, purchaseInRange = 0;
  var saleAll = 0, purchaseAll = 0;
  final unpriced = <String>[];
  final awaiting = <String>[];

  for (final m in upTo) {
    final inRange = range.contains(m.date);
    if (m.kind == MovementKind.delivery) {
      final priced = prices.containsKey(m.id);
      final v = _deliveryValue(m, prices);
      purchaseAll += v;
      if (inRange) {
        inG += m.netGrams ?? 0;
        purchaseInRange += v;
        if (!priced) unpriced.add(m.id);
      }
    } else if (m.kind == MovementKind.shipment) {
      final p = shipmentPrices[m.id];
      final v = saleValueMillimes(p);
      saleAll += v;
      if (inRange) {
        outG += m.netGrams ?? 0;
        saleInRange += v;
        if (!_hasSale(p)) awaiting.add(m.id);
      }
    }
  }

  var received = 0, receivedAll = 0, paidOut = 0, paidOutAll = 0;
  for (final p in payments) {
    if (p.isCancelled || p.date.isAfter(range.to)) continue;
    final inRange = range.contains(p.date);
    if (p.direction == PaymentDirection.fromBuyer) {
      receivedAll += p.amountMillimes;
      if (inRange) received += p.amountMillimes;
    } else {
      paidOutAll += p.amountMillimes;
      if (inRange) paidOut += p.amountMillimes;
    }
  }

  var expensesTotal = 0;
  for (final e in expenses) {
    if (e.isCancelled || !range.contains(e.date)) continue;
    expensesTotal += e.amountMillimes;
  }

  return Summary(
    boxes: boxBalancesByFactory(upTo, personBuyerIds: personBuyerIds),
    datesInGrams: inG,
    datesOutGrams: outG,
    receivedMillimes: received,
    owedToMeMillimes: saleAll - receivedAll,
    paidOutMillimes: paidOut,
    iOweMillimes: purchaseAll - paidOutAll,
    expensesMillimes: expensesTotal,
    profitMillimes: saleInRange - purchaseInRange - expensesTotal,
    unpricedDeliveryIds: unpriced,
    awaitingFactoryWeightIds: awaiting,
  );
}

class OverdueFarmer {
  final String farmerId;
  final int stillHeld;
  final DateTime lastBoxesOut;
  final int daysSince;
  const OverdueFarmer({
    required this.farmerId,
    required this.stillHeld,
    required this.lastBoxesOut,
    required this.daysSince,
  });
}

/// Farmers still holding boxes whose latest farmerBoxesOut is more than
/// [overdueDays] old and who made no delivery within the last [overdueDays].
List<OverdueFarmer> overdueFarmers(Iterable<Movement> movements, DateTime now, int overdueDays) {
  final active = movements.where((m) => !m.isCancelled).toList();
  final lastOut = <String, DateTime>{};
  final lastDelivery = <String, DateTime>{};
  for (final m in active) {
    final f = m.farmerId;
    if (f == null) continue;
    if (m.kind == MovementKind.farmerBoxesOut) {
      final cur = lastOut[f];
      if (cur == null || m.date.isAfter(cur)) lastOut[f] = m.date;
    } else if (m.kind == MovementKind.delivery) {
      final cur = lastDelivery[f];
      if (cur == null || m.date.isAfter(cur)) lastDelivery[f] = m.date;
    }
  }
  final out = <OverdueFarmer>[];
  lastOut.forEach((f, outDate) {
    final days = now.difference(outDate).inDays;
    if (days <= overdueDays) return;
    final d = lastDelivery[f];
    if (d != null && now.difference(d).inDays <= overdueDays) return;
    final held = farmerBoxBalance(f, active).stillHeld;
    if (held <= 0) return;
    out.add(OverdueFarmer(farmerId: f, stillHeld: held, lastBoxesOut: outDate, daysSince: days));
  });
  out.sort((a, b) => b.daysSince.compareTo(a.daysSince));
  return out;
}

/// Truck sale value (factory weight) minus expenses linked to it.
/// UI label: "بعد اليد العاملة" (purchase cost is not attributable per truck).
int truckNetAfterLabourMillimes(
  String truckId,
  Map<String, ShipmentPrice> prices,
  Iterable<Expense> expenses,
) {
  var net = saleValueMillimes(prices[truckId]);
  for (final e in expenses) {
    if (e.isCancelled || e.truckMovementId != truckId) continue;
    net -= e.amountMillimes;
  }
  return net;
}

/// The last price per kg (millimes) [buyerId] paid for each grade, from the
/// sale lines of his latest truck carrying it (cancelled trucks skipped).
Map<String, int> lastSalePricesFor(
  String buyerId,
  Iterable<Movement> movements,
  Map<String, ShipmentPrice> shipmentPrices,
) {
  final trucks =
      movements
          .where(
            (m) =>
                !m.isCancelled &&
                m.kind == MovementKind.shipment &&
                m.buyerId == buyerId,
          )
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  final out = <String, int>{};
  for (final t in trucks) {
    for (final l in shipmentPrices[t.id]?.saleLines ?? const <SaleLine>[]) {
      if (l.priceMillimesPerKg > 0) out[l.variety] = l.priceMillimesPerKg;
    }
  }
  return out;
}

/// Agency net grams of each grade sent to [buyerId] on active trucks (from
/// the trucks' variety lines; trucks without lines count nowhere).
Map<String, int> sentGramsByVariety(
  String buyerId,
  Iterable<Movement> movements,
) {
  final out = <String, int>{};
  for (final m in movements) {
    if (m.isCancelled ||
        m.kind != MovementKind.shipment ||
        m.buyerId != buyerId) {
      continue;
    }
    for (final l in m.varietyLines ?? const <VarietyLine>[]) {
      out[l.variety] = (out[l.variety] ?? 0) + l.agencyNetGrams;
    }
  }
  return out;
}

/// One farmer whose dates went to a buyer (see [buyerFarmers]).
class BuyerFarmerLine {
  BuyerFarmerLine(this.farmerId, this.firstDate);
  final String farmerId;

  /// His oldest delivery for this buyer: the order farmers are paid in.
  final DateTime firstDate;
  int netGrams = 0;
  int valueMillimes = 0;

  /// Part of [valueMillimes] covered by what he was paid.
  int paidMillimes = 0;
  int unpriced = 0;

  int get leftMillimes => valueMillimes - paidMillimes;

  /// Fully paid: every delivery priced and covered.
  bool get isPaid => unpriced == 0 && valueMillimes > 0 && leftMillimes <= 0;
}

/// How much of each delivery's value the farmer was paid, by delivery id.
/// A payment tied to deliveries ([Payment.movementIds]) covers them first, in
/// its order; what is left of it, and every untied payment, covers the
/// farmer's oldest deliveries still not covered.
Map<String, int> deliveryPaidMillimes(
  Iterable<Movement> movements,
  Map<String, DeliveryPrice> prices,
  Iterable<Payment> payments,
) {
  final deliveries = [
    for (final m in movements)
      if (!m.isCancelled &&
          m.kind == MovementKind.delivery &&
          m.farmerId != null)
        m,
  ]..sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final byId = {for (final m in deliveries) m.id: m};
  final left = {for (final m in deliveries) m.id: _deliveryValue(m, prices)};
  final paid = {for (final m in deliveries) m.id: 0};
  final pool = <String, int>{};
  final farmerPays = [
    for (final p in payments)
      if (!p.isCancelled && p.direction == PaymentDirection.toFarmer) p,
  ]..sort((a, b) => a.date.compareTo(b.date));
  for (final p in farmerPays) {
    var amount = p.amountMillimes;
    for (final id in p.movementIds) {
      final m = byId[id];
      if (m == null || m.farmerId != p.partyId || amount <= 0) continue;
      final c = amount < left[id]! ? amount : left[id]!;
      left[id] = left[id]! - c;
      paid[id] = paid[id]! + c;
      amount -= c;
    }
    pool[p.partyId] = (pool[p.partyId] ?? 0) + amount;
  }
  for (final m in deliveries) {
    final have = pool[m.farmerId!] ?? 0;
    if (have <= 0) continue;
    final c = have < left[m.id]! ? have : left[m.id]!;
    left[m.id] = left[m.id]! - c;
    paid[m.id] = paid[m.id]! + c;
    pool[m.farmerId!] = have - c;
  }
  return paid;
}

/// Value of one delivery (0 while unpriced).
int deliveryValueMillimes(Movement m, Map<String, DeliveryPrice> prices) =>
    _deliveryValue(m, prices);

/// The farmers whose deliveries (or some of their weighings, see
/// [Movement.parts]) are for [buyerId],
/// oldest first; "paid" follows [deliveryPaidMillimes].
List<BuyerFarmerLine> buyerFarmers(
  String buyerId,
  Iterable<Movement> movements,
  Map<String, DeliveryPrice> prices,
  Iterable<Payment> payments,
) {
  final paid = deliveryPaidMillimes(movements, prices, payments);
  final mine = [
    for (final m in movements)
      if (!m.isCancelled &&
          m.kind == MovementKind.delivery &&
          m.farmerId != null &&
          m.parts.any((p) => p.buyerId == buyerId))
        m,
  ]..sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final lines = <String, BuyerFarmerLine>{};
  for (final m in mine) {
    final l = lines.putIfAbsent(m.farmerId!, () => BuyerFarmerLine(m.farmerId!, m.date));
    final price = prices[m.id];
    final total = _deliveryValue(m, prices);
    var net = 0, value = 0;
    for (final p in m.parts) {
      if (p.buyerId != buyerId) continue;
      net += p.netGrams ?? 0;
      if (price != null && p.netGrams != null) {
        value += units.valueMillimes(
          grams: p.netGrams!,
          priceMillimesPerKg: price.priceFor(p.variety),
        );
      }
    }
    l.netGrams += net;
    l.valueMillimes += value;
    // A delivery shared between buyers: its payment in proportion.
    final got = paid[m.id] ?? 0;
    l.paidMillimes += total == 0 || value == total ? got : got * value ~/ total;
    if (price == null) l.unpriced++;
  }
  return lines.values.toList()
    ..sort((a, b) => a.firstDate.compareTo(b.firstDate));
}
