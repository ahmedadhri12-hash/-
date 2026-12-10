import 'package:flutter_test/flutter_test.dart';
import 'package:date_agency/domain/accounts.dart';
import 'package:date_agency/domain/models.dart';

int _n = 0;
Movement mv(
  MovementKind kind, {
  String? farmer,
  String? buyer,
  int boxes = 0,
  int? gross,
  int? tare,
  DateTime? date,
  String? variety,
  List<VarietyLine>? lines,
  String status = 'active',
  String? id,
}) {
  _n++;
  return Movement(
    id: id ?? 'm$_n',
    kind: kind,
    date: date ?? DateTime(2026, 12, 7),
    seasonId: 's1',
    farmerId: farmer,
    buyerId: buyer,
    boxCount: boxes,
    grossGrams: gross,
    tareGrams: tare,
    variety: variety,
    varietyLines: lines,
    status: status,
    createdBy: 'u1',
  );
}

Payment pay(
  PaymentDirection d,
  String party,
  int amt, {
  DateTime? date,
  String status = 'active',
}) => Payment(
  id: 'p${_n++}',
  direction: d,
  partyId: party,
  amountMillimes: amt,
  date: date ?? DateTime(2026, 12, 7),
  status: status,
  seasonId: 's1',
);

Expense exp(
  int amt, {
  DateTime? date,
  String? truck,
  String status = 'active',
}) => Expense(
  id: 'e${_n++}',
  category: 'كراء',
  amountMillimes: amt,
  date: date ?? DateTime(2026, 12, 7),
  truckMovementId: truck,
  status: status,
  seasonId: 's1',
);

void main() {
  group('farmerAccount', () {
    final d1 = mv(
      MovementKind.delivery,
      farmer: 'A',
      gross: 500000,
      boxes: 0,
      tare: 0,
      id: 'd1',
    );
    final d2 = mv(
      MovementKind.delivery,
      farmer: 'A',
      gross: 255000,
      boxes: 0,
      tare: 0,
      id: 'd2',
    );
    final prices = {
      'd1': const DeliveryPrice(movementId: 'd1', buyPriceMillimesPerKg: 2500),
      'd2': const DeliveryPrice(movementId: 'd2', buyPriceMillimesPerKg: 2400),
    };
    test(
      'value 1862000 from 500kg@2.500 + 255kg@2.400; paid 1000 millimes',
      () {
        final a = farmerAccount(
          'A',
          [d1, d2],
          prices,
          [pay(PaymentDirection.toFarmer, 'A', 1000)],
        );
        expect(a.netGrams, 755000);
        expect(a.valueMillimes, 1862000);
        expect(a.paidMillimes, 1000);
        expect(a.owedByMeMillimes, 1861000);
      },
    );
    test('owedByMe = value - paid (paid 1000000)', () {
      final a = farmerAccount(
        'A',
        [d1, d2],
        prices,
        [pay(PaymentDirection.toFarmer, 'A', 1000000)],
      );
      expect(a.owedByMeMillimes, 862000);
    });
    test('unpriced delivery listed and excluded from value', () {
      final d3 = mv(
        MovementKind.delivery,
        farmer: 'A',
        gross: 100000,
        boxes: 0,
        tare: 0,
        id: 'd3',
      );
      final a = farmerAccount('A', [d1, d2, d3], prices, []);
      expect(a.unpricedDeliveryIds, ['d3']);
      expect(a.valueMillimes, 1862000);
      expect(a.netGrams, 855000);
    });
    test('cancelled and other-farmer data ignored', () {
      final dc = mv(
        MovementKind.delivery,
        farmer: 'A',
        gross: 100000,
        boxes: 0,
        tare: 0,
        id: 'dc',
        status: 'cancelled',
      );
      final dx = mv(
        MovementKind.delivery,
        farmer: 'B',
        gross: 100000,
        boxes: 0,
        tare: 0,
        id: 'dx',
      );
      final a = farmerAccount(
        'A',
        [d1, dc, dx],
        {
          ...prices,
          'dc': const DeliveryPrice(
            movementId: 'dc',
            buyPriceMillimesPerKg: 9999,
          ),
        },
        [
          pay(PaymentDirection.toFarmer, 'A', 5, status: 'cancelled'),
          pay(PaymentDirection.toFarmer, 'B', 7),
          pay(PaymentDirection.fromBuyer, 'A', 9),
        ],
      );
      expect(a.valueMillimes, 1250000);
      expect(a.paidMillimes, 0);
      expect(a.unpricedDeliveryIds, isEmpty);
    });
  });

  group('buyerAccount', () {
    test('two sale lines on factory weight: sale 27000000, owes 7000000', () {
      final t = mv(MovementKind.shipment, buyer: 'F', id: 't1');
      final prices = {
        't1': const ShipmentPrice(
          movementId: 't1',
          factoryWeightGrams: 10000000,
          saleLines: [
            SaleLine(
              variety: 'صنف أول',
              factoryGrams: 6000000,
              priceMillimesPerKg: 3500,
            ),
            SaleLine(
              variety: 'صنف ثاني',
              factoryGrams: 4000000,
              priceMillimesPerKg: 1500,
            ),
          ],
        ),
      };
      final a = buyerAccount(
        'F',
        [t],
        prices,
        [pay(PaymentDirection.fromBuyer, 'F', 20000000)],
      );
      expect(a.factoryGrams, 10000000);
      expect(a.saleMillimes, 27000000);
      expect(a.paidMillimes, 20000000);
      expect(a.owesMeMillimes, 7000000);
      expect(a.awaitingFactoryWeightIds, isEmpty);
    });
    test('truck without price or without lines awaits factory weight', () {
      final t1 = mv(MovementKind.shipment, buyer: 'F', id: 't1');
      final t2 = mv(MovementKind.shipment, buyer: 'F', id: 't2');
      final prices = {
        't2': const ShipmentPrice(movementId: 't2', factoryWeightGrams: 5000),
      };
      final a = buyerAccount('F', [t1, t2], prices, []);
      expect(a.awaitingFactoryWeightIds, ['t1', 't2']);
      expect(a.saleMillimes, 0);
      expect(a.factoryGrams, 0);
    });
    test('cancelled truck ignored', () {
      final t = mv(
        MovementKind.shipment,
        buyer: 'F',
        id: 't1',
        status: 'cancelled',
      );
      final a = buyerAccount('F', [t], {}, []);
      expect(a.awaitingFactoryWeightIds, isEmpty);
    });
  });

  group('stock', () {
    test('per variety and total', () {
      final ms = [
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 1000,
          boxes: 0,
          tare: 0,
          variety: 'صنف أول',
        ),
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 500,
          boxes: 0,
          tare: 0,
          variety: 'صنف ثاني',
        ),
        mv(
          MovementKind.shipment,
          buyer: 'F',
          gross: 300,
          boxes: 0,
          tare: 0,
          lines: [const VarietyLine(variety: 'صنف أول', agencyNetGrams: 300)],
        ),
        mv(
          MovementKind.shipment,
          buyer: 'F',
          gross: 100,
          boxes: 0,
          tare: 0,
          lines: [const VarietyLine(variety: 'الكل', agencyNetGrams: 100)],
        ),
        mv(MovementKind.shipment, buyer: 'F', gross: 50, boxes: 0, tare: 0),
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 9999,
          boxes: 0,
          tare: 0,
          variety: 'صنف ثاني',
          status: 'cancelled',
        ),
      ];
      final s = datesStockGrams(ms);
      expect(s['صنف أول'], 700);
      expect(s['صنف ثاني'], 500);
      expect(s['الكل'], -100);
      expect(totalStockGrams(ms), 1500 - 450);
      // Only the truck without lines: per-variety rows cannot show it.
      expect(unlinedShipmentGrams(ms), 50);
    });
  });

  group('summarize', () {
    final range = DateRange(
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 31, 23, 59, 59),
    );
    final d1 = mv(
      MovementKind.delivery,
      farmer: 'A',
      buyer: 'F',
      boxes: 0,
      gross: 1000000,
      tare: 0,
      id: 'd1',
    );
    final t1 = mv(
      MovementKind.shipment,
      buyer: 'F',
      boxes: 0,
      gross: 900000,
      tare: 0,
      id: 't1',
    );
    final t2 = mv(MovementKind.shipment, buyer: 'F', id: 't2');
    final prices = {
      'd1': const DeliveryPrice(movementId: 'd1', buyPriceMillimesPerKg: 2000),
    };
    final sprices = {
      't1': const ShipmentPrice(
        movementId: 't1',
        factoryWeightGrams: 950000,
        saleLines: [
          SaleLine(
            variety: 'صنف أول',
            factoryGrams: 950000,
            priceMillimesPerKg: 3000,
          ),
        ],
      ),
    };
    Summary run({List<Expense>? ex, List<Payment>? pays, DateRange? r}) =>
        summarize(
          movements: [d1, t1, t2],
          prices: prices,
          shipmentPrices: sprices,
          payments: pays ?? [],
          expenses: ex ?? [],
          range: r ?? range,
          personBuyerIds: const {},
        );

    test('profit = sale - purchase - expenses', () {
      final s = run(ex: [exp(500)]);
      // sale 2,850,000 ; purchase 2,000,000 ; expense 500
      expect(s.profitMillimes, 2850000 - 2000000 - 500);
      expect(s.expensesMillimes, 500);
      expect(s.datesInGrams, 1000000);
      expect(s.datesOutGrams, 900000);
      expect(s.awaitingFactoryWeightIds, ['t2']);
    });
    test('expense outside range excluded; cancelled excluded', () {
      final s = run(
        ex: [
          exp(500),
          exp(700, date: DateTime(2026, 11, 30)),
          exp(900, status: 'cancelled'),
        ],
      );
      expect(s.expensesMillimes, 500);
      expect(s.profitMillimes, 2850000 - 2000000 - 500);
    });
    test('payments in range and all-time balances', () {
      final s = run(
        pays: [
          pay(PaymentDirection.fromBuyer, 'F', 1000000),
          pay(
            PaymentDirection.fromBuyer,
            'F',
            100000,
            date: DateTime(2026, 11, 1),
          ),
          pay(PaymentDirection.toFarmer, 'A', 400000),
          pay(PaymentDirection.toFarmer, 'A', 50, status: 'cancelled'),
        ],
      );
      expect(s.receivedMillimes, 1000000);
      expect(s.paidOutMillimes, 400000);
      expect(s.owedToMeMillimes, 2850000 - 1100000);
      expect(s.iOweMillimes, 2000000 - 400000);
    });
    test('range excludes movements outside it from flows and profit', () {
      final s = run(
        r: DateRange(from: DateTime(2026, 1, 1), to: DateTime(2026, 1, 31)),
      );
      expect(s.datesInGrams, 0);
      expect(s.profitMillimes, 0);
      expect(s.owedToMeMillimes, 0);
      expect(s.iOweMillimes, 0);
    });
    test('box aggregates', () {
      final s = summarize(
        movements: [
          mv(MovementKind.factoryBoxesIn, buyer: 'F', boxes: 100),
          mv(MovementKind.farmerBoxesOut, farmer: 'A', buyer: 'F', boxes: 40),
        ],
        prices: {},
        shipmentPrices: {},
        payments: [],
        expenses: [],
        range: range,
        personBuyerIds: const {},
      );
      expect(s.totalEmptyInAgency, 60);
      expect(s.totalWithFarmers, 40);
      expect(s.totalOwedToFactories, 100);
      expect(s.totalFullInAgency, 0);
      expect(s.boxes['F']!.owedToFactory, 100);
    });
  });

  test('a person sale moves no boxes in the summary', () {
    final s = summarize(
      movements: [
        mv(MovementKind.factoryBoxesIn, buyer: 'F', boxes: 100),
        mv(MovementKind.farmerBoxesOut, farmer: 'A', buyer: 'F', boxes: 40),
        mv(MovementKind.delivery, farmer: 'A', buyer: 'F', boxes: 40),
        mv(MovementKind.shipment, buyer: 'P', boxes: 30),
      ],
      prices: {},
      shipmentPrices: {},
      payments: [],
      expenses: [],
      range: DateRange(from: DateTime(2000), to: DateTime(2100)),
      personBuyerIds: {'P'},
    );
    expect(s.boxes.keys, ['F']);
    expect(s.totalFullInAgency, 40);
    expect(s.totalOwedToFactories, 100);
  });

  group('DateRange', () {
    test('contains is inclusive; season uses next start', () {
      final r = DateRange.season(
        Season(id: 's1', name: 'a', startDate: DateTime(2026, 9, 1)),
        Season(id: 's2', name: 'b', startDate: DateTime(2027, 9, 1)),
      );
      expect(r.contains(DateTime(2026, 9, 1)), isTrue);
      expect(r.contains(DateTime(2027, 8, 31, 23)), isTrue);
      expect(r.contains(DateTime(2027, 9, 1)), isFalse);
      expect(r.contains(DateTime(2026, 8, 31)), isFalse);
    });
    test('today / thisWeek / thisMonth', () {
      final now = DateTime(2026, 12, 7, 15); // Monday
      expect(
        DateRange.today(now: now).contains(DateTime(2026, 12, 7, 0)),
        isTrue,
      );
      expect(
        DateRange.today(now: now).contains(DateTime(2026, 12, 8)),
        isFalse,
      );
      // The Tunisian week starts on Monday and ends on Sunday.
      final w = DateRange.thisWeek(now: now);
      expect(w.contains(DateTime(2026, 12, 7)), isTrue); // Monday start
      expect(w.contains(DateTime(2026, 12, 6, 23)), isFalse); // Sunday before
      expect(w.contains(DateTime(2026, 12, 13, 23)), isTrue); // Sunday end
      expect(w.contains(DateTime(2026, 12, 14)), isFalse);
      // A Sunday belongs to the week that started the Monday before.
      final sun = DateRange.thisWeek(now: DateTime(2026, 12, 13, 9));
      expect(sun.contains(DateTime(2026, 12, 7)), isTrue);
      expect(sun.contains(DateTime(2026, 12, 14)), isFalse);
      expect(
        DateRange.thisMonth(now: now).contains(DateTime(2026, 12, 1)),
        isTrue,
      );
      expect(
        DateRange.thisMonth(now: now).contains(DateTime(2026, 11, 30)),
        isFalse,
      );
    });
  });

  group('overdueFarmers', () {
    final now = DateTime(2026, 12, 20);
    test('11 days listed, 9 days not (threshold 10)', () {
      final ms = [
        mv(
          MovementKind.farmerBoxesOut,
          farmer: 'A',
          buyer: 'F',
          boxes: 20,
          date: now.subtract(const Duration(days: 11)),
        ),
        mv(
          MovementKind.farmerBoxesOut,
          farmer: 'B',
          buyer: 'F',
          boxes: 20,
          date: now.subtract(const Duration(days: 9)),
        ),
      ];
      final r = overdueFarmers(ms, now, 10);
      expect(r.map((e) => e.farmerId), ['A']);
      expect(r.single.stillHeld, 20);
      expect(r.single.daysSince, 11);
    });
    test('recent delivery or nothing held excludes', () {
      final old = now.subtract(const Duration(days: 30));
      final ms = [
        mv(
          MovementKind.farmerBoxesOut,
          farmer: 'A',
          buyer: 'F',
          boxes: 20,
          date: old,
        ),
        mv(
          MovementKind.delivery,
          farmer: 'A',
          buyer: 'F',
          boxes: 5,
          date: now.subtract(const Duration(days: 2)),
        ),
        mv(
          MovementKind.farmerBoxesOut,
          farmer: 'B',
          buyer: 'F',
          boxes: 20,
          date: old,
        ),
        mv(
          MovementKind.farmerEmptyReturn,
          farmer: 'B',
          buyer: 'F',
          boxes: 20,
          date: old,
        ),
        mv(
          MovementKind.farmerBoxesOut,
          farmer: 'C',
          buyer: 'F',
          boxes: 20,
          date: old,
          status: 'cancelled',
        ),
      ];
      expect(overdueFarmers(ms, now, 10), isEmpty);
    });
  });

  test('truckNetAfterLabourMillimes = sale - linked expenses', () {
    final prices = {
      't1': const ShipmentPrice(
        movementId: 't1',
        factoryWeightGrams: 1000000,
        saleLines: [
          SaleLine(
            variety: 'x',
            factoryGrams: 1000000,
            priceMillimesPerKg: 3000,
          ),
        ],
      ),
    };
    final ex = [
      exp(1000, truck: 't1'),
      exp(200, truck: 't1', status: 'cancelled'),
      exp(300, truck: 't2'),
      exp(400),
    ];
    expect(truckNetAfterLabourMillimes('t1', prices, ex), 3000000 - 1000);
    expect(truckNetAfterLabourMillimes('none', prices, ex), 0);
  });

  group('flow per grade', () {
    test('in and out inside the period, left up to its end', () {
      final ms = [
        // Before the period: counts in "left" only.
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 400,
          boxes: 0,
          tare: 0,
          variety: 'مجبودة',
          date: DateTime(2026, 11, 20),
        ),
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 1000,
          boxes: 0,
          tare: 0,
          variety: 'صنف أول',
          date: DateTime(2026, 12, 5),
        ),
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 300,
          boxes: 0,
          tare: 0,
          variety: 'مجبودة',
          date: DateTime(2026, 12, 6),
        ),
        mv(
          MovementKind.shipment,
          buyer: 'F',
          gross: 600,
          boxes: 0,
          tare: 0,
          date: DateTime(2026, 12, 7),
          lines: [
            const VarietyLine(variety: 'صنف أول', agencyNetGrams: 450),
            const VarietyLine(variety: 'مجبودة', agencyNetGrams: 150),
          ],
        ),
        // A truck without lines is not split by grade.
        mv(
          MovementKind.shipment,
          buyer: 'F',
          gross: 70,
          boxes: 0,
          tare: 0,
          date: DateTime(2026, 12, 7),
        ),
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 999,
          boxes: 0,
          tare: 0,
          variety: 'صنف أول',
          status: 'cancelled',
          date: DateTime(2026, 12, 5),
        ),
        // After the period: ignored.
        mv(
          MovementKind.delivery,
          farmer: 'A',
          gross: 50,
          boxes: 0,
          tare: 0,
          variety: 'صنف أول',
          date: DateTime(2027, 1, 2),
        ),
      ];
      final f = datesFlowByVariety(
        ms,
        DateRange(
          from: DateTime(2026, 12, 1),
          to: DateTime(2026, 12, 31, 23, 59),
        ),
      );
      expect(f.keys, unorderedEquals(['صنف أول', 'مجبودة']));
      expect(
        f['صنف أول'],
        const VarietyFlow(inGrams: 1000, outGrams: 450, leftGrams: 550),
      );
      expect(
        f['مجبودة'],
        const VarietyFlow(inGrams: 300, outGrams: 150, leftGrams: 550),
      );
    });
  });

  group('prices per grade', () {
    test('each distinct price on its own line, with its weight', () {
      final range = DateRange(
        from: DateTime(2026, 12, 1),
        to: DateTime(2026, 12, 31, 23, 59),
      );
      final ms = [
        mv(
          MovementKind.delivery,
          id: 'd1',
          gross: 500,
          tare: 0,
          variety: 'مجبودة',
        ),
        mv(
          MovementKind.delivery,
          id: 'd2',
          gross: 300,
          tare: 0,
          variety: 'مجبودة',
        ),
        mv(
          MovementKind.delivery,
          id: 'd3',
          gross: 200,
          tare: 0,
          variety: 'مجبودة',
        ),
        mv(
          MovementKind.delivery,
          id: 'd4',
          gross: 100,
          tare: 0,
          variety: 'مجبودة',
        ),
        mv(
          MovementKind.delivery,
          id: 'd5',
          gross: 999,
          tare: 0,
          variety: 'مجبودة',
          status: 'cancelled',
        ),
        mv(
          MovementKind.delivery,
          id: 'd6',
          gross: 999,
          tare: 0,
          variety: 'مجبودة',
          date: DateTime(2026, 11, 1),
        ),
        mv(MovementKind.shipment, id: 't1', gross: 0),
      ];
      final p = datesPricesByVariety(
        ms,
        range,
        {
          'd1': const DeliveryPrice(
            movementId: 'd1',
            buyPriceMillimesPerKg: 2300,
          ),
          'd2': const DeliveryPrice(
            movementId: 'd2',
            buyPriceMillimesPerKg: 2500,
          ),
          'd3': const DeliveryPrice(
            movementId: 'd3',
            buyPriceMillimesPerKg: 2300,
          ),
          // d4 has no price yet: left out.
          'd5': const DeliveryPrice(
            movementId: 'd5',
            buyPriceMillimesPerKg: 9000,
          ),
          'd6': const DeliveryPrice(
            movementId: 'd6',
            buyPriceMillimesPerKg: 9000,
          ),
        },
        {
          't1': const ShipmentPrice(
            movementId: 't1',
            factoryWeightGrams: 900,
            saleLines: [
              SaleLine(
                variety: 'مجبودة',
                factoryGrams: 600,
                priceMillimesPerKg: 3100,
              ),
              SaleLine(
                variety: 'صنف أول',
                factoryGrams: 300,
                priceMillimesPerKg: 4000,
              ),
            ],
          ),
        },
      );
      expect(p['مجبودة']!.buy, const [
        PriceLine(priceMillimesPerKg: 2300, grams: 700),
        PriceLine(priceMillimesPerKg: 2500, grams: 300),
      ]);
      expect(p['مجبودة']!.sell, const [
        PriceLine(priceMillimesPerKg: 3100, grams: 600),
      ]);
      expect(p['صنف أول']!.buy, isEmpty);
      expect(p['صنف أول']!.sell, const [
        PriceLine(priceMillimesPerKg: 4000, grams: 300),
      ]);
    });
  });

  test('sent grams per grade come from the trucks\' grade lines', () {
    Movement truck(
      String buyer,
      List<VarietyLine> lines, {
      String status = 'active',
    }) => Movement(
      id: 't${lines.length}$buyer$status',
      kind: MovementKind.shipment,
      date: DateTime(2026, 12, 1),
      seasonId: 's1',
      buyerId: buyer,
      boxCount: 1,
      varietyLines: lines,
      status: status,
      createdBy: 'u',
    );
    final ms = [
      truck('F', const [
        VarietyLine(variety: 'أ', agencyNetGrams: 1000),
        VarietyLine(variety: 'ب', agencyNetGrams: 500),
      ]),
      truck('F', const [VarietyLine(variety: 'أ', agencyNetGrams: 200)]),
      truck('F', const [
        VarietyLine(variety: 'أ', agencyNetGrams: 999),
      ], status: 'cancelled'),
      truck('G', const [VarietyLine(variety: 'أ', agencyNetGrams: 7)]),
    ];
    expect(sentGramsByVariety('F', ms), {'أ': 1200, 'ب': 500});
  });

  test('buyerFarmers: oldest first, payments cover oldest deliveries', () {
    // 1000 kg net each (gross 1000 kg, no boxes, no tare).
    Movement d(
      String id,
      String farmer,
      String buyer,
      int day, {
      String? sale,
    }) => Movement(
      id: id,
      kind: MovementKind.delivery,
      date: DateTime(2026, 12, day),
      seasonId: 's1',
      farmerId: farmer,
      buyerId: buyer,
      saleBuyerId: sale,
      boxCount: 0,
      tareGrams: 0,
      grossGrams: 1000000,
      createdBy: 'u1',
    );
    final ms = [
      d('a2', 'A', 'W', 5), // later delivery of A
      d('b1', 'B', 'W', 1),
      d('a1', 'A', 'N', 2), // A's oldest, for another buyer
      d('c1', 'C', '_agency', 3, sale: 'W'), // agency boxes, sold to W
      d('x1', 'X', 'W', 4, sale: 'N'), // W's boxes, sold to N
    ];
    const pr = 2000; // 2 د/كغ -> 2000 د per delivery
    final prices = {
      for (final id in ['a2', 'b1', 'a1', 'c1'])
        id: DeliveryPrice(movementId: id, buyPriceMillimesPerKg: pr),
    };
    final payments = [
      pay(PaymentDirection.toFarmer, 'B', 2000000),
      pay(PaymentDirection.toFarmer, 'A', 3000000), // a1 full, a2 half
      pay(PaymentDirection.fromBuyer, 'W', 9000000),
    ];
    final r = buyerFarmers('W', ms, prices, payments);
    expect(r.map((l) => l.farmerId), ['B', 'C', 'A']);
    expect(r[0].isPaid, isTrue);
    expect(r[1].isPaid, isFalse);
    expect(r[1].leftMillimes, 2000000);
    expect(r[2].netGrams, 1000000);
    expect(r[2].paidMillimes, 1000000);
    expect(r[2].leftMillimes, 1000000);
    expect(buyerFarmers('N', ms, prices, payments).map((l) => l.farmerId), [
      'A',
      'X',
    ]);
    final x = buyerFarmers('N', ms, prices, payments)[1];
    expect(x.unpriced, 1);
    expect(x.isPaid, isFalse);
  });

  test('buyerFarmers: one delivery split between two buyers', () {
    final d = Movement(
      id: 'sp',
      kind: MovementKind.delivery,
      date: DateTime(2026, 12, 1),
      seasonId: 's1',
      farmerId: 'A',
      buyerId: 'W',
      boxCount: 20,
      createdBy: 'u1',
      weighings: const [
        Weighing(boxCount: 10, tareGrams: 0, grossGrams: 300000,
            variety: 'دقلة', boxOwner: 'W', buyerId: 'W'),
        Weighing(boxCount: 10, tareGrams: 0, grossGrams: 100000,
            variety: 'عليق', boxOwner: 'W', buyerId: 'N'),
      ],
    );
    final prices = {
      'sp': DeliveryPrice(
        movementId: 'sp',
        buyPriceMillimesPerKg: 2000,
        varietyPrices: const {'عليق': 1000},
      ),
    };
    // 600 + 100 = 700 د; he was paid 350 د: half of each part.
    final pays = [pay(PaymentDirection.toFarmer, 'A', 350000)];
    final w = buyerFarmers('W', [d], prices, pays).single;
    expect(w.netGrams, 300000);
    expect(w.valueMillimes, 600000);
    expect(w.paidMillimes, 300000);
    final n = buyerFarmers('N', [d], prices, pays).single;
    expect(n.netGrams, 100000);
    expect(n.valueMillimes, 100000);
    expect(n.paidMillimes, 50000);
    expect(d.saleBuyerIds, ['W', 'N']);
    expect(d.waitingBuyer, isFalse);
  });

  test('deliveryPaidMillimes: tied payments first, in their order', () {
    Movement d(String id, int day) => Movement(
      id: id,
      kind: MovementKind.delivery,
      date: DateTime(2026, 12, day),
      seasonId: 's1',
      farmerId: 'A',
      buyerId: 'W',
      boxCount: 0,
      tareGrams: 0,
      grossGrams: 1000000,
      createdBy: 'u1',
    );
    final ms = [d('old', 1), d('mid', 2), d('new', 3)];
    final prices = {
      for (final id in ['old', 'mid', 'new'])
        id: DeliveryPrice(movementId: id, buyPriceMillimesPerKg: 1000),
    };
    Payment p(int amt, List<String> ids) => Payment(
      id: 'p$amt',
      direction: PaymentDirection.toFarmer,
      partyId: 'A',
      amountMillimes: amt,
      date: DateTime(2026, 12, 4),
      seasonId: 's1',
      movementIds: ids,
    );
    // 1500 on [new, mid]: new full, mid half. 700 untied: oldest first.
    final r = deliveryPaidMillimes(ms, prices, [
      p(1500000, ['new', 'mid']),
      p(700000, []),
    ]);
    expect(r, {'old': 700000, 'mid': 500000, 'new': 1000000});
    // Overpaying a tied delivery spills over to the oldest.
    expect(
      deliveryPaidMillimes(ms, prices, [
        p(1200000, ['new']),
      ]),
      {'old': 200000, 'mid': 0, 'new': 1000000},
    );
  });
}
