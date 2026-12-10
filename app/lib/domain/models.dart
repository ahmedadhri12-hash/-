// Pure-Dart domain models. Dates are DateTime; Firestore Timestamp conversion
// belongs to the repository layer.
import 'units.dart' as units;

enum MovementKind {
  factoryBoxesIn,
  factoryBoxesReturn,
  farmerBoxesOut,
  farmerEmptyReturn,
  delivery,
  shipment,
  boxesLost,
}

enum BuyerType { factory, person }

enum Role { owner, worker, chief }

enum PaymentDirection { fromBuyer, toFarmer }

/// buyerBoxes: photos of a buyer's boxes (partyId = buyer id); every staff
/// member can see them.
enum PhotoPartyType { farmer, buyer, truck, buyerBoxes }

T _enumByName<T extends Enum>(List<T> values, Object? name) =>
    values.byName(name as String);

bool _listEq<T>(List<T>? a, List<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class Farmer {
  final String id;
  final int number;
  final String name;
  final String phone;

  /// Grades the farmer brings and the buy price agreed for each, in millimes
  /// per kg (0: no price agreed yet). Insertion order is the display order.
  /// Visible to workers.
  final Map<String, int> agreedPrices;
  const Farmer({
    required this.id,
    required this.number,
    required this.name,
    this.phone = '',
    this.agreedPrices = const {},
  });

  factory Farmer.fromMap(Map<String, dynamic> m) => Farmer(
        id: m['id'] as String,
        number: m['number'] as int,
        name: m['name'] as String,
        phone: (m['phone'] as String?) ?? '',
        agreedPrices: {
          for (final g in (m['grades'] as List?) ?? const [])
            (g as Map)['variety'] as String: (g['price'] as int?) ?? 0,
        },
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'number': number,
        'name': name,
        'phone': phone,
        if (agreedPrices.isNotEmpty) 'grades': gradesToList(agreedPrices),
      };

  /// Stored shape of [agreedPrices]: [{'variety', 'price'}] in order.
  static List<Map<String, Object>> gradesToList(Map<String, int> g) => [
        for (final e in g.entries) {'variety': e.key, 'price': e.value},
      ];

  @override
  bool operator ==(Object other) =>
      other is Farmer &&
      other.id == id &&
      other.number == number &&
      other.name == name &&
      other.phone == phone &&
      _sameOrderedMap(other.agreedPrices, agreedPrices);
  @override
  int get hashCode => Object.hash(
        id,
        number,
        name,
        phone,
        Object.hashAll([
          for (final e in agreedPrices.entries) ...[e.key, e.value],
        ]),
      );
}

bool _sameOrderedMap(Map<String, int> a, Map<String, int> b) {
  if (a.length != b.length) return false;
  final ak = a.keys.toList(), bk = b.keys.toList();
  for (var i = 0; i < ak.length; i++) {
    if (ak[i] != bk[i] || a[ak[i]] != b[bk[i]]) return false;
  }
  return true;
}

class Buyer {
  final String id;
  final BuyerType type;
  final String name;
  final String phone;
  final String address;

  /// The date grades this buyer takes (prices are owner-only, elsewhere).
  final List<String> varieties;

  /// How this buyer's boxes look: a colour key (see box_color.dart, '' when
  /// unset) and a free note (type, marking...). Visible to workers.
  final String boxColor;
  final String boxNote;

  /// Grams of each grade this buyer wants (0 / absent: not said).
  final Map<String, int> needGrams;
  const Buyer({
    required this.id,
    required this.type,
    required this.name,
    this.phone = '',
    this.address = '',
    this.varieties = const [],
    this.boxColor = '',
    this.boxNote = '',
    this.needGrams = const {},
  });

  factory Buyer.fromMap(Map<String, dynamic> m) => Buyer(
        id: m['id'] as String,
        type: _enumByName(BuyerType.values, m['type']),
        name: m['name'] as String,
        phone: (m['phone'] as String?) ?? '',
        address: (m['address'] as String?) ?? '',
        varieties: ((m['varieties'] as List?) ?? const []).cast<String>(),
        boxColor: (m['boxColor'] as String?) ?? '',
        boxNote: (m['boxNote'] as String?) ?? '',
        needGrams: {
          for (final l in (m['needs'] as List?) ?? const [])
            (l as Map)['variety'] as String: l['grams'] as int,
        },
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type.name,
        'name': name,
        'phone': phone,
        'address': address,
        'varieties': varieties,
        'boxColor': boxColor,
        'boxNote': boxNote,
        'needs': [
          for (final e in needGrams.entries)
            {'variety': e.key, 'grams': e.value},
        ],
      };

  @override
  bool operator ==(Object other) =>
      other is Buyer &&
      other.id == id &&
      other.type == type &&
      other.name == name &&
      other.phone == phone &&
      other.address == address &&
      _listEq(other.varieties, varieties) &&
      other.boxColor == boxColor &&
      other.boxNote == boxNote &&
      other.needGrams.length == needGrams.length &&
      needGrams.entries.every((e) => other.needGrams[e.key] == e.value);
  @override
  int get hashCode => Object.hash(id, type, name, phone, address,
      Object.hashAll(varieties), boxColor, boxNote, needGrams.length);
}

class Truck {
  final String plate;
  final String driverName;
  final String driverPhone;
  const Truck({required this.plate, this.driverName = '', this.driverPhone = ''});

  factory Truck.fromMap(Map<String, dynamic> m) => Truck(
        plate: m['plate'] as String,
        driverName: (m['driverName'] as String?) ?? '',
        driverPhone: (m['driverPhone'] as String?) ?? '',
      );

  Map<String, dynamic> toMap() =>
      {'plate': plate, 'driverName': driverName, 'driverPhone': driverPhone};

  @override
  bool operator ==(Object other) =>
      other is Truck && other.plate == plate && other.driverName == driverName && other.driverPhone == driverPhone;
  @override
  int get hashCode => Object.hash(plate, driverName, driverPhone);
}

/// Agency-side net weight per variety on a shipment.
class VarietyLine {
  final String variety;
  final int agencyNetGrams;
  const VarietyLine({required this.variety, required this.agencyNetGrams});

  factory VarietyLine.fromMap(Map<String, dynamic> m) => VarietyLine(
        variety: m['variety'] as String,
        agencyNetGrams: m['agencyNetGrams'] as int,
      );

  Map<String, dynamic> toMap() => {'variety': variety, 'agencyNetGrams': agencyNetGrams};

  @override
  bool operator ==(Object other) =>
      other is VarietyLine && other.variety == variety && other.agencyNetGrams == agencyNetGrams;
  @override
  int get hashCode => Object.hash(variety, agencyNetGrams);
}

/// Box owner id of the farmer's own boxes on a delivery weighing: the agency
/// owes them back to him.
const farmerBoxOwner = '_farmer';

/// One weighing (وزنة) of a delivery: its boxes, the tare per box, the gross
/// on the scale and the grade; whose boxes they are ([boxOwner]: a buyer id,
/// `_agency` or [farmerBoxOwner]; [ownBoxCount] of them the agency's when the
/// owner is a buyer) and whom the dates are for ([buyerId]; null while
/// waiting for a buyer). Weighings saved before owners existed have a null
/// [boxOwner]: the delivery's own fields hold that.
class Weighing {
  final int boxCount;
  final int tareGrams;
  final int grossGrams;
  final String variety;
  final String? boxOwner;
  final int ownBoxCount;
  final String? buyerId;
  const Weighing({
    required this.boxCount,
    required this.tareGrams,
    required this.grossGrams,
    required this.variety,
    this.boxOwner,
    this.ownBoxCount = 0,
    this.buyerId,
  });

  /// Null when the stored data yields a negative net.
  int? get netGrams {
    try {
      return units.netGrams(grossGrams: grossGrams, boxCount: boxCount, tareGrams: tareGrams);
    } on units.NegativeNetException {
      return null;
    }
  }

  factory Weighing.fromMap(Map<String, dynamic> m) => Weighing(
        boxCount: m['boxCount'] as int,
        tareGrams: m['tareGrams'] as int,
        grossGrams: m['grossGrams'] as int,
        variety: m['variety'] as String,
        boxOwner: m['boxOwner'] as String?,
        ownBoxCount: (m['ownBoxCount'] as int?) ?? 0,
        buyerId: m['buyerId'] as String?,
      );

  /// Stored inside a list: absent optional fields are left out.
  Map<String, dynamic> toMap() => {
        'boxCount': boxCount,
        'tareGrams': tareGrams,
        'grossGrams': grossGrams,
        'variety': variety,
        if (boxOwner != null) 'boxOwner': boxOwner,
        if (ownBoxCount > 0) 'ownBoxCount': ownBoxCount,
        if (buyerId != null) 'buyerId': buyerId,
      };

  @override
  bool operator ==(Object other) =>
      other is Weighing &&
      other.boxCount == boxCount &&
      other.tareGrams == tareGrams &&
      other.grossGrams == grossGrams &&
      other.variety == variety &&
      other.boxOwner == boxOwner &&
      other.ownBoxCount == ownBoxCount &&
      other.buyerId == buyerId;
  @override
  int get hashCode => Object.hash(boxCount, tareGrams, grossGrams, variety,
      boxOwner, ownBoxCount, buyerId);
}

/// A delivery's boxes and dates for one box owner and one buyer: each
/// weighing of a delivery with owners, else the whole delivery (see
/// [Movement.parts]).
class DeliveryPart {
  final int boxCount;
  final int ownBoxCount;

  /// A buyer id, `_agency`, [farmerBoxOwner], or null (no owner recorded).
  final String? boxOwner;

  /// Whom the dates are for; null with [waitingBuyer] when not chosen yet.
  final String? buyerId;
  final bool waitingBuyer;
  final String? variety;
  final int? netGrams;
  const DeliveryPart({
    required this.boxCount,
    this.ownBoxCount = 0,
    this.boxOwner,
    this.buyerId,
    this.waitingBuyer = false,
    this.variety,
    this.netGrams,
  });
}

class Movement {
  final String id;
  final MovementKind kind;
  final DateTime date;
  final String seasonId;
  final String? farmerId;

  /// Buyer; also the box owner.
  final String? buyerId;
  final int boxCount;

  /// Delivery only: how many of [boxCount] are the agency's own boxes (the
  /// rest belong to the factory [buyerId]).
  final int ownBoxCount;

  /// Delivery only: the buyer the dates are for, when it is not the box
  /// owner (see [forBuyerId]).
  final String? saleBuyerId;
  final int? tareGrams;
  final int? grossGrams;
  final String? variety;
  final Truck? truck;
  final List<VarietyLine>? varietyLines;

  /// Delivery or truck weighings (a truck's carry no owner or buyer, and an
  /// empty grade when none was picked; its [varietyLines] are their nets by
  /// grade). Then [boxCount] and [grossGrams] are the totals,
  /// [tareGrams] is the tare when there is one weighing (else null), and
  /// [variety], [buyerId], [saleBuyerId] are the first weighing's; the net
  /// is the sum of the weighings' nets.
  final List<Weighing>? weighings;
  final String note;

  /// 'active' or 'cancelled'.
  final String status;
  final String createdBy;
  final int version;

  /// Server creation time, read-only: never part of [toMap], so edits cannot
  /// write it. Null while the create is still pending (offline).
  final DateTime? createdAt;

  const Movement({
    required this.id,
    required this.kind,
    required this.date,
    required this.seasonId,
    this.farmerId,
    this.buyerId,
    required this.boxCount,
    this.ownBoxCount = 0,
    this.saleBuyerId,
    this.tareGrams,
    this.grossGrams,
    this.variety,
    this.truck,
    this.varietyLines,
    this.weighings,
    this.note = '',
    this.status = 'active',
    required this.createdBy,
    this.version = 1,
    this.createdAt,
  });

  bool get isCancelled => status == 'cancelled';

  /// Delivery: whose goods these dates are — [saleBuyerId], else the box
  /// owner factory (never the agency).
  String? get forBuyerId =>
      saleBuyerId ?? (buyerId == '_agency' ? null : buyerId);

  /// Null when gross/tare are absent or the stored data yields a negative net
  /// (forms validate with units.netGrams, which throws).
  int? get netGrams {
    final ws = weighings;
    if (ws != null && ws.isNotEmpty) {
      var sum = 0;
      for (final w in ws) {
        final n = w.netGrams;
        if (n == null) return null;
        sum += n;
      }
      return sum;
    }
    final g = grossGrams, t = tareGrams;
    if (g == null || t == null) return null;
    try {
      return units.netGrams(grossGrams: g, boxCount: boxCount, tareGrams: t);
    } on units.NegativeNetException {
      return null;
    }
  }

  /// Whether the weighings carry their own box owner and buyer.
  bool get hasOwnedWeighings =>
      (weighings ?? const []).isNotEmpty && weighings!.first.boxOwner != null;

  /// The delivery split by box owner and buyer: one part per weighing when
  /// they carry owners, else a single part from the delivery's fields.
  List<DeliveryPart> get parts {
    if (hasOwnedWeighings) {
      return [
        for (final w in weighings!)
          DeliveryPart(
            boxCount: w.boxCount,
            ownBoxCount: w.ownBoxCount,
            boxOwner: w.boxOwner,
            buyerId: w.buyerId,
            waitingBuyer: w.buyerId == null,
            variety: w.variety,
            netGrams: w.netGrams,
          ),
      ];
    }
    return [
      DeliveryPart(
        boxCount: boxCount,
        ownBoxCount: ownBoxCount,
        boxOwner: buyerId,
        buyerId: forBuyerId,
        variety: variety,
        netGrams: netGrams,
      ),
    ];
  }

  /// The buyers the dates go to, in weighing order.
  List<String> get saleBuyerIds => {
    for (final p in parts)
      if (p.buyerId != null) p.buyerId!,
  }.toList();

  /// Some weighing still waits for a buyer.
  bool get waitingBuyer => parts.any((p) => p.waitingBuyer);

  /// The delivery's grades, first weighing first, without repeats.
  List<String> get varieties {
    final ws = weighings;
    if (ws != null && ws.isNotEmpty) {
      return {for (final w in ws) w.variety}.toList();
    }
    final v = variety;
    return v == null || v.isEmpty ? const [] : [v];
  }

  /// Delivery net per grade (several when weighed in batches of different
  /// grades); a grade-less delivery counts under [fallback]. Empty when the
  /// net is unknown.
  Map<String, int> netByVariety([String fallback = '']) {
    final ws = weighings;
    if (ws != null && ws.isNotEmpty) {
      if (netGrams == null) return const {};
      final out = <String, int>{};
      for (final w in ws) {
        out[w.variety] = (out[w.variety] ?? 0) + w.netGrams!;
      }
      return out;
    }
    final n = netGrams;
    return n == null ? const {} : {variety ?? fallback: n};
  }

  factory Movement.fromMap(Map<String, dynamic> m) => Movement(
        id: m['id'] as String,
        kind: _enumByName(MovementKind.values, m['kind']),
        date: m['date'] as DateTime,
        seasonId: m['seasonId'] as String,
        farmerId: m['farmerId'] as String?,
        buyerId: m['buyerId'] as String?,
        boxCount: m['boxCount'] as int,
        ownBoxCount: (m['ownBoxCount'] as int?) ?? 0,
        saleBuyerId: m['saleBuyerId'] as String?,
        tareGrams: m['tareGrams'] as int?,
        grossGrams: m['grossGrams'] as int?,
        variety: m['variety'] as String?,
        truck: m['truck'] == null
            ? null
            : Truck.fromMap(Map<String, dynamic>.from(m['truck'] as Map)),
        varietyLines: (m['varietyLines'] as List?)
            ?.map((e) => VarietyLine.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
        weighings: (m['weighings'] as List?)
            ?.map((e) => Weighing.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
        note: (m['note'] as String?) ?? '',
        status: (m['status'] as String?) ?? 'active',
        createdBy: m['createdBy'] as String,
        version: (m['version'] as int?) ?? 1,
        createdAt: m['createdAt'] as DateTime?,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.name,
        'date': date,
        'seasonId': seasonId,
        'farmerId': farmerId,
        'buyerId': buyerId,
        'boxCount': boxCount,
        'ownBoxCount': ownBoxCount,
        'saleBuyerId': saleBuyerId,
        'tareGrams': tareGrams,
        'grossGrams': grossGrams,
        'variety': variety,
        'truck': truck?.toMap(),
        'varietyLines': varietyLines?.map((e) => e.toMap()).toList(),
        'weighings': weighings?.map((e) => e.toMap()).toList(),
        'note': note,
        'status': status,
        'createdBy': createdBy,
        'version': version,
      };

  @override
  bool operator ==(Object other) =>
      other is Movement &&
      other.id == id &&
      other.kind == kind &&
      other.date == date &&
      other.seasonId == seasonId &&
      other.farmerId == farmerId &&
      other.buyerId == buyerId &&
      other.boxCount == boxCount &&
      other.ownBoxCount == ownBoxCount &&
      other.saleBuyerId == saleBuyerId &&
      other.tareGrams == tareGrams &&
      other.grossGrams == grossGrams &&
      other.variety == variety &&
      other.truck == truck &&
      _listEq(other.varietyLines, varietyLines) &&
      _listEq(other.weighings, weighings) &&
      other.note == note &&
      other.status == status &&
      other.createdBy == createdBy &&
      other.version == version;

  @override
  int get hashCode => Object.hash(id, kind, date, seasonId, farmerId, buyerId, boxCount,
      ownBoxCount, saleBuyerId, tareGrams, grossGrams, variety, truck, Object.hashAll(varietyLines ?? const []),
      Object.hashAll(weighings ?? const []), note, status, createdBy, version);
}

/// Owner-only price attached to a delivery (what the agency pays the farmer).
/// A delivery weighed in batches of several grades carries a price per grade
/// in [varietyPrices]; [buyPriceMillimesPerKg] is then the first grade's.
class DeliveryPrice {
  final String movementId;
  final int buyPriceMillimesPerKg;
  final Map<String, int> varietyPrices;
  const DeliveryPrice({
    required this.movementId,
    required this.buyPriceMillimesPerKg,
    this.varietyPrices = const {},
  });

  /// The price per kg of [variety]: its own, else the delivery's.
  int priceFor(String? variety) =>
      varietyPrices[variety] ?? buyPriceMillimesPerKg;

  /// What the delivery is worth: each grade's net at its price. Null when
  /// the net is unknown.
  int? valueOf(Movement m) {
    if (m.netGrams == null) return null;
    var sum = 0;
    m.netByVariety().forEach((v, g) {
      sum += units.valueMillimes(grams: g, priceMillimesPerKg: priceFor(v));
    });
    return sum;
  }

  factory DeliveryPrice.fromMap(Map<String, dynamic> m) => DeliveryPrice(
        movementId: m['movementId'] as String,
        buyPriceMillimesPerKg: m['buyPriceMillimesPerKg'] as int,
        varietyPrices: {
          for (final e in (m['varietyPrices'] as List?) ?? const [])
            (e as Map)['variety'] as String: e['price'] as int,
        },
      );

  Map<String, dynamic> toMap() => {
        'movementId': movementId,
        'buyPriceMillimesPerKg': buyPriceMillimesPerKg,
        'varietyPrices': varietyPrices.isEmpty
            ? null
            : [
                for (final e in varietyPrices.entries)
                  {'variety': e.key, 'price': e.value},
              ],
      };

  @override
  bool operator ==(Object other) =>
      other is DeliveryPrice &&
      other.movementId == movementId &&
      other.buyPriceMillimesPerKg == buyPriceMillimesPerKg &&
      _sameMap(other.varietyPrices, varietyPrices);
  @override
  int get hashCode => Object.hash(movementId, buyPriceMillimesPerKg,
      Object.hashAllUnordered(varietyPrices.entries.map((e) => Object.hash(e.key, e.value))));
}

bool _sameMap(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

/// Sale line on factory weight (وزن المعمل) with price per kg.
class SaleLine {
  final String variety;
  final int factoryGrams;
  final int priceMillimesPerKg;
  const SaleLine({
    required this.variety,
    required this.factoryGrams,
    required this.priceMillimesPerKg,
  });

  factory SaleLine.fromMap(Map<String, dynamic> m) => SaleLine(
        variety: m['variety'] as String,
        factoryGrams: m['factoryGrams'] as int,
        priceMillimesPerKg: m['priceMillimesPerKg'] as int,
      );

  Map<String, dynamic> toMap() => {
        'variety': variety,
        'factoryGrams': factoryGrams,
        'priceMillimesPerKg': priceMillimesPerKg,
      };

  @override
  bool operator ==(Object other) =>
      other is SaleLine &&
      other.variety == variety &&
      other.factoryGrams == factoryGrams &&
      other.priceMillimesPerKg == priceMillimesPerKg;
  @override
  int get hashCode => Object.hash(variety, factoryGrams, priceMillimesPerKg);
}

class ShipmentPrice {
  final String movementId;
  final int factoryWeightGrams;
  final List<SaleLine> saleLines;
  const ShipmentPrice({
    required this.movementId,
    required this.factoryWeightGrams,
    this.saleLines = const [],
  });

  factory ShipmentPrice.fromMap(Map<String, dynamic> m) => ShipmentPrice(
        movementId: m['movementId'] as String,
        factoryWeightGrams: m['factoryWeightGrams'] as int,
        saleLines: ((m['saleLines'] as List?) ?? const [])
            .map((e) => SaleLine.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  Map<String, dynamic> toMap() => {
        'movementId': movementId,
        'factoryWeightGrams': factoryWeightGrams,
        'saleLines': saleLines.map((e) => e.toMap()).toList(),
      };

  @override
  bool operator ==(Object other) =>
      other is ShipmentPrice &&
      other.movementId == movementId &&
      other.factoryWeightGrams == factoryWeightGrams &&
      _listEq(other.saleLines, saleLines);
  @override
  int get hashCode =>
      Object.hash(movementId, factoryWeightGrams, Object.hashAll(saleLines));
}

class Payment {
  final String id;
  final PaymentDirection direction;
  final String partyId;
  final int amountMillimes;
  final DateTime date;
  final String note;
  final String status;
  final String seasonId;

  /// To a farmer: the deliveries this payment is for, in the order it covers
  /// them. Empty: not tied to any (covers his oldest unpaid ones).
  final List<String> movementIds;
  const Payment({
    required this.id,
    required this.direction,
    required this.partyId,
    required this.amountMillimes,
    required this.date,
    this.note = '',
    this.status = 'active',
    required this.seasonId,
    this.movementIds = const [],
  });

  bool get isCancelled => status == 'cancelled';

  factory Payment.fromMap(Map<String, dynamic> m) => Payment(
        id: m['id'] as String,
        direction: _enumByName(PaymentDirection.values, m['direction']),
        partyId: m['partyId'] as String,
        amountMillimes: m['amountMillimes'] as int,
        date: m['date'] as DateTime,
        note: (m['note'] as String?) ?? '',
        status: (m['status'] as String?) ?? 'active',
        seasonId: m['seasonId'] as String,
        movementIds: [
          for (final id in (m['movementIds'] as List?) ?? const []) id as String,
        ],
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'direction': direction.name,
        'partyId': partyId,
        'amountMillimes': amountMillimes,
        'date': date,
        'note': note,
        'status': status,
        'seasonId': seasonId,
        if (movementIds.isNotEmpty) 'movementIds': movementIds,
      };

  @override
  bool operator ==(Object other) =>
      other is Payment &&
      other.id == id &&
      other.direction == direction &&
      other.partyId == partyId &&
      other.amountMillimes == amountMillimes &&
      other.date == date &&
      other.note == note &&
      other.status == status &&
      other.seasonId == seasonId &&
      other.movementIds.join('|') == movementIds.join('|');
  @override
  int get hashCode =>
      Object.hash(id, direction, partyId, amountMillimes, date, note, status, seasonId);
}

class Expense {
  final String id;
  final String category;
  final int amountMillimes;
  final DateTime date;
  final String note;
  final String? truckMovementId;
  final String status;
  final String seasonId;

  /// Set on a permanent worker's pay ([paidUntil] set) or advance.
  final String? staffId;

  /// On a worker's pay: the moment up to which his work is paid.
  final DateTime? paidUntil;
  const Expense({
    required this.id,
    required this.category,
    required this.amountMillimes,
    required this.date,
    this.note = '',
    this.truckMovementId,
    this.status = 'active',
    required this.seasonId,
    this.staffId,
    this.paidUntil,
  });

  bool get isCancelled => status == 'cancelled';

  factory Expense.fromMap(Map<String, dynamic> m) => Expense(
        id: m['id'] as String,
        category: m['category'] as String,
        amountMillimes: m['amountMillimes'] as int,
        date: m['date'] as DateTime,
        note: (m['note'] as String?) ?? '',
        truckMovementId: m['truckMovementId'] as String?,
        status: (m['status'] as String?) ?? 'active',
        seasonId: m['seasonId'] as String,
        staffId: m['staffId'] as String?,
        paidUntil: m['paidUntil'] as DateTime?,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'category': category,
        'amountMillimes': amountMillimes,
        'date': date,
        'note': note,
        'truckMovementId': truckMovementId,
        'status': status,
        'seasonId': seasonId,
        'staffId': staffId,
        'paidUntil': paidUntil,
      };

  @override
  bool operator ==(Object other) =>
      other is Expense &&
      other.id == id &&
      other.category == category &&
      other.amountMillimes == amountMillimes &&
      other.date == date &&
      other.note == note &&
      other.truckMovementId == truckMovementId &&
      other.status == status &&
      other.seasonId == seasonId &&
      other.staffId == staffId &&
      other.paidUntil == paidUntil;
  @override
  int get hashCode => Object.hash(id, category, amountMillimes, date, note,
      truckMovementId, status, seasonId, staffId, paidUntil);
}

/// Photo metadata; the binary data is not part of the model.
class Photo {
  final String id;
  final PhotoPartyType partyType;
  final String partyId;
  final String? movementId;
  final String note;
  final DateTime date;
  final String createdBy;
  final String status;
  const Photo({
    required this.id,
    required this.partyType,
    required this.partyId,
    this.movementId,
    this.note = '',
    required this.date,
    required this.createdBy,
    this.status = 'active',
  });

  bool get isCancelled => status == 'cancelled';

  factory Photo.fromMap(Map<String, dynamic> m) => Photo(
        id: m['id'] as String,
        partyType: _enumByName(PhotoPartyType.values, m['partyType']),
        partyId: m['partyId'] as String,
        movementId: m['movementId'] as String?,
        note: (m['note'] as String?) ?? '',
        date: m['date'] as DateTime,
        createdBy: m['createdBy'] as String,
        status: (m['status'] as String?) ?? 'active',
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'partyType': partyType.name,
        'partyId': partyId,
        'movementId': movementId,
        'note': note,
        'date': date,
        'createdBy': createdBy,
        'status': status,
      };

  @override
  bool operator ==(Object other) =>
      other is Photo &&
      other.id == id &&
      other.partyType == partyType &&
      other.partyId == partyId &&
      other.movementId == movementId &&
      other.note == note &&
      other.date == date &&
      other.createdBy == createdBy &&
      other.status == status;
  @override
  int get hashCode =>
      Object.hash(id, partyType, partyId, movementId, note, date, createdBy, status);
}

class Season {
  final String id;
  final String name;
  final DateTime startDate;
  const Season({required this.id, required this.name, required this.startDate});

  factory Season.fromMap(Map<String, dynamic> m) => Season(
        id: m['id'] as String,
        name: m['name'] as String,
        startDate: m['startDate'] as DateTime,
      );

  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'startDate': startDate};

  @override
  bool operator ==(Object other) =>
      other is Season && other.id == id && other.name == name && other.startDate == startDate;
  @override
  int get hashCode => Object.hash(id, name, startDate);
}

class AppUser {
  final String uid;
  final String username;
  final String displayName;
  final Role role;
  final bool active;
  const AppUser({
    required this.uid,
    required this.username,
    required this.displayName,
    required this.role,
    this.active = true,
  });

  factory AppUser.fromMap(Map<String, dynamic> m) => AppUser(
        uid: m['uid'] as String,
        username: m['username'] as String,
        displayName: (m['displayName'] as String?) ?? '',
        role: _enumByName(Role.values, m['role']),
        active: (m['active'] as bool?) ?? true,
      );

  Map<String, dynamic> toMap() => {
        'uid': uid,
        'username': username,
        'displayName': displayName,
        'role': role.name,
        'active': active,
      };

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.uid == uid &&
      other.username == username &&
      other.displayName == displayName &&
      other.role == role &&
      other.active == active;
  @override
  int get hashCode => Object.hash(uid, username, displayName, role, active);
}

/// App-wide settings stored in `settings/app`.
class AppSettings {
  final String ownerUid;
  final List<String> varieties;
  final List<String> expenseCategories;
  final int overdueDays;
  final String activeSeasonId;

  /// Printed on receipts; empty = the app's default name.
  final String agencyName;

  /// How many boxes the agency owns itself (not owed to any factory).
  final int ownBoxes;

  /// Hours of a full working day (staff pay is pro rata of it).
  final int dayHours;

  /// Varieties / expense categories the owner hid from the pickers. They stay
  /// in the lists above (old records keep showing their names).
  final List<String> hiddenVarieties;
  final List<String> hiddenExpenseCategories;

  /// Usernames the owner has opened for self-signup (worker creation window);
  /// the rules let a new account create its users doc only while its username
  /// is listed here.
  final Map<String, bool> pendingWorkers;
  const AppSettings({
    this.ownerUid = '',
    this.varieties = defaultVarieties,
    this.expenseCategories = defaultExpenseCategories,
    this.overdueDays = 10,
    this.activeSeasonId = '',
    this.agencyName = '',
    this.ownBoxes = 0,
    this.dayHours = 8,
    this.hiddenVarieties = const [],
    this.hiddenExpenseCategories = const [],
    this.pendingWorkers = const {},
  });

  /// What the pickers offer.
  List<String> get activeVarieties => [
    for (final v in varieties)
      if (!hiddenVarieties.contains(v)) v,
  ];
  List<String> get activeExpenseCategories => [
    for (final c in expenseCategories)
      if (!hiddenExpenseCategories.contains(c)) c,
  ];

  static const defaultVarieties = [
    'صنف أول',
    'صنف ثاني',
    'مجبودة',
    'بث صنف أول',
    'بث صنف ثاني',
    'بث مجبودة',
    'ميني',
    'كاج',
    'عرجون',
    'علفة',
  ];
  static const defaultExpenseCategories = [
    'يد عاملة تعبية',
    'يد عاملة أخرى',
    'كراء',
    'ضوء وماء',
    'أخرى',
  ];

  factory AppSettings.fromMap(Map<String, dynamic> m) => AppSettings(
    ownerUid: (m['ownerUid'] as String?) ?? '',
    varieties: (m['varieties'] as List?)?.cast<String>() ?? defaultVarieties,
    expenseCategories:
        (m['expenseCategories'] as List?)?.cast<String>() ??
        defaultExpenseCategories,
    overdueDays: (m['overdueDays'] as int?) ?? 10,
    activeSeasonId: (m['activeSeasonId'] as String?) ?? '',
    agencyName: (m['agencyName'] as String?) ?? '',
    ownBoxes: (m['ownBoxes'] as int?) ?? 0,
    dayHours: (m['dayHours'] as int?) ?? 8,
    hiddenVarieties:
        (m['hiddenVarieties'] as List?)?.cast<String>() ?? const [],
    hiddenExpenseCategories:
        (m['hiddenExpenseCategories'] as List?)?.cast<String>() ?? const [],
    pendingWorkers: {
      for (final e in ((m['pendingWorkers'] as Map?) ?? const {}).entries)
        e.key as String: e.value == true,
    },
  );

  Map<String, dynamic> toMap() => {
    'ownerUid': ownerUid,
    'varieties': varieties,
    'expenseCategories': expenseCategories,
    'overdueDays': overdueDays,
    'activeSeasonId': activeSeasonId,
    'agencyName': agencyName,
    'ownBoxes': ownBoxes,
    'dayHours': dayHours,
    'hiddenVarieties': hiddenVarieties,
    'hiddenExpenseCategories': hiddenExpenseCategories,
    'pendingWorkers': pendingWorkers,
  };
}
