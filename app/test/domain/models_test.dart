import 'package:flutter_test/flutter_test.dart';
import 'package:date_agency/domain/models.dart';

void main() {
  weighingModelTests();
  final delivery = Movement(
    id: 'm1',
    kind: MovementKind.delivery,
    date: DateTime(2026, 12, 7),
    seasonId: 's1',
    farmerId: 'f1',
    buyerId: 'b1',
    boxCount: 10,
    tareGrams: 2000,
    grossGrams: 520000,
    variety: 'صنف أول',
    note: '',
    status: 'active',
    createdBy: 'u1',
    version: 1,
  );
  final shipment = Movement(
    id: 'm2',
    kind: MovementKind.shipment,
    date: DateTime(2026, 12, 8),
    seasonId: 's1',
    buyerId: 'b1',
    boxCount: 100,
    tareGrams: 2000,
    grossGrams: 5200000,
    truck: const Truck(plate: '123 تونس 4567', driverName: 'علي', driverPhone: '22123456'),
    varietyLines: const [
      VarietyLine(variety: 'صنف أول', agencyNetGrams: 3000000),
      VarietyLine(variety: 'صنف ثاني', agencyNetGrams: 2000000),
    ],
    note: 'ملاحظة',
    status: 'cancelled',
    createdBy: 'u2',
    version: 3,
  );

  test('Movement round-trips through map (delivery and shipment)', () {
    expect(Movement.fromMap(delivery.toMap()), delivery);
    expect(Movement.fromMap(shipment.toMap()), shipment);
    expect(Movement.fromMap(delivery.toMap()).hashCode, delivery.hashCode);
    expect(delivery == shipment, isFalse);
  });

  test('netGrams getter', () {
    expect(delivery.netGrams, 500000);
    expect(shipment.netGrams, 5000000);
    final noWeights = Movement(
      id: 'm3',
      kind: MovementKind.factoryBoxesIn,
      date: DateTime(2026, 12, 7),
      seasonId: 's1',
      boxCount: 5,
      createdBy: 'u1',
    );
    expect(noWeights.netGrams, isNull);
  });

  test('netGrams getter returns null on stored bad data (negative net)', () {
    final bad = Movement(
      id: 'm4',
      kind: MovementKind.delivery,
      date: DateTime(2026, 12, 7),
      seasonId: 's1',
      farmerId: 'f1',
      buyerId: 'b1',
      boxCount: 10,
      tareGrams: 2000,
      grossGrams: 10000,
      createdBy: 'u1',
    );
    expect(bad.netGrams, isNull);
  });

  test('isCancelled', () {
    expect(delivery.isCancelled, isFalse);
    expect(shipment.isCancelled, isTrue);
  });

  test('other models round-trip', () {
    final price = ShipmentPrice(
      movementId: 'm2',
      factoryWeightGrams: 4900000,
      saleLines: const [
        SaleLine(variety: 'صنف أول', factoryGrams: 2900000, priceMillimesPerKg: 2500),
      ],
    );
    expect(ShipmentPrice.fromMap(price.toMap()), price);
    const dp = DeliveryPrice(movementId: 'm1', buyPriceMillimesPerKg: 2400);
    expect(DeliveryPrice.fromMap(dp.toMap()), dp);
    const farmer = Farmer(id: 'f1', number: 7, name: 'سالم', phone: '98');
    expect(Farmer.fromMap(farmer.toMap()), farmer);
    const buyer = Buyer(id: 'b1', type: BuyerType.factory, name: 'معمل', phone: '', address: 'قبلي');
    expect(Buyer.fromMap(buyer.toMap()), buyer);
    final payment = Payment(
        id: 'p1', direction: PaymentDirection.toFarmer, partyId: 'f1',
        amountMillimes: 100000, date: DateTime(2026, 12, 7), note: 'x',
        status: 'active', seasonId: 's1');
    expect(Payment.fromMap(payment.toMap()), payment);
    final expense = Expense(
        id: 'e1', category: 'كراء', amountMillimes: 5000, date: DateTime(2026, 12, 7),
        note: '', truckMovementId: 'm2', status: 'active', seasonId: 's1');
    expect(Expense.fromMap(expense.toMap()), expense);
    final photo = Photo(
        id: 'ph1', partyType: PhotoPartyType.truck, partyId: 'm2', movementId: 'm2',
        note: '', date: DateTime(2026, 12, 7), createdBy: 'u1', status: 'active');
    expect(Photo.fromMap(photo.toMap()), photo);
    final season = Season(id: 's1', name: '2026', startDate: DateTime(2026, 9, 1));
    expect(Season.fromMap(season.toMap()), season);
    const user = AppUser(uid: 'u1', username: 'ali', displayName: 'علي', role: Role.worker, active: true);
    expect(AppUser.fromMap(user.toMap()), user);
  });
}

void weighingModelTests() {
  final m = Movement(
    id: 'd1',
    kind: MovementKind.delivery,
    date: DateTime(2026, 10, 1),
    seasonId: 's',
    farmerId: 'f',
    boxCount: 15,
    grossGrams: 730000,
    variety: 'صنف أول',
    weighings: const [
      Weighing(boxCount: 10, tareGrams: 2000, grossGrams: 520000, variety: 'صنف أول'),
      Weighing(boxCount: 5, tareGrams: 2000, grossGrams: 210000, variety: 'مجبودة'),
    ],
    createdBy: 'u',
  );

  test('a weighed delivery: net and grades from its weighings', () {
    expect(m.netGrams, 700000);
    expect(m.netByVariety(), {'صنف أول': 500000, 'مجبودة': 200000});
    expect(m.varieties, ['صنف أول', 'مجبودة']);
    expect(Movement.fromMap(m.toMap()), m);
  });

  test('each grade at its own price; others at the delivery price', () {
    const p = DeliveryPrice(
      movementId: 'd1',
      buyPriceMillimesPerKg: 3000,
      varietyPrices: {'صنف أول': 3000, 'مجبودة': 1500},
    );
    expect(p.valueOf(m), 500 * 3000 + 200 * 1500);
    expect(DeliveryPrice.fromMap(p.toMap()), p);
    const flat = DeliveryPrice(movementId: 'd1', buyPriceMillimesPerKg: 2000);
    expect(flat.valueOf(m), 700 * 2000);
    expect(flat.toMap().containsKey('varietyPrices'), isTrue);
    expect(flat.toMap()['varietyPrices'], isNull);
  });
}
