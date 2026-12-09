import 'package:date_agency/domain/models.dart';
import 'package:date_agency/domain/search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const farmers = [
    Farmer(id: 'a', number: 17, name: 'محمد بن علي', phone: '98123456'),
    Farmer(id: 'b', number: 170, name: 'صالح الهادي'),
    Farmer(id: 'c', number: 7, name: 'علي الهمامي'),
  ];
  const buyers = [
    Buyer(id: 'f', type: BuyerType.factory, name: 'معمل الواحة',
        phone: '75000111'),
  ];
  List<String> ids(String q) => [
        for (final h in search(q, farmers, buyers))
          h.farmer?.id ?? h.buyer!.id,
      ];

  test('a number finds that farmer first, then numbers starting with it', () {
    expect(ids('17'), ['a', 'b']);
    expect(ids('١٧'), ['a', 'b']); // Arabic-Indic digits
  });

  test('a phone finds the farmer or the factory', () {
    expect(ids('75000111'), ['f']);
    expect(ids('9812'), ['a']);
  });

  test('a name finds farmers and buyers containing it', () {
    expect(ids('علي'), ['c', 'a']); // by farmer number
    expect(ids('الواحة'), ['f']);
    expect(ids('   '), isEmpty);
    expect(ids('zzz'), isEmpty);
  });
}
