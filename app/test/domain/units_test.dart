import 'package:flutter_test/flutter_test.dart';
import 'package:date_agency/domain/units.dart';

void main() {
  group('parseNumber', () {
    test('parses Arabic-Indic digits with Arabic decimal separator', () {
      expect(parseNumber('٢٫٥'), 2.5);
    });
    test('parses comma decimal separator', () {
      expect(parseNumber('2,5'), 2.5);
    });
    test('trims spaces', () {
      expect(parseNumber(' 520 '), 520);
    });
    test('parses dot decimal', () {
      expect(parseNumber('2.5'), 2.5);
    });
    test('returns null for invalid or empty', () {
      expect(parseNumber('abc'), isNull);
      expect(parseNumber(''), isNull);
      expect(parseNumber('   '), isNull);
      expect(parseNumber('1.2.3'), isNull);
      expect(parseNumber('NaN'), isNull);
    });
  });

  group('conversions and formatting', () {
    test('kgToGrams / dinarsToMillimes', () {
      expect(kgToGrams(2.5), 2500);
      expect(dinarsToMillimes(2.5), 2500);
      expect(dinarsToMillimes(1.234), 1234);
    });
    test('formatMoney', () {
      expect(formatMoney(1862000), '1862.000 د');
      expect(formatMoney(2500), '2.500 د');
      expect(formatMoney(5), '0.005 د');
      expect(formatMoney(-2500), '-2.500 د');
    });
    test('formatKg', () {
      expect(formatKg(500000), '500 كغ');
      expect(formatKg(2500), '2.5 كغ');
    });
  });

  group('netGrams', () {
    test('subtracts box tare', () {
      expect(netGrams(grossGrams: 520000, boxCount: 10, tareGrams: 2000), 500000);
    });
    test('throws when negative', () {
      expect(() => netGrams(grossGrams: 10000, boxCount: 10, tareGrams: 2000),
          throwsA(isA<NegativeNetException>()));
    });
  });

  group('valueMillimes', () {
    test('computes and rounds', () {
      expect(valueMillimes(grams: 500000, priceMillimesPerKg: 2500), 1250000);
      expect(valueMillimes(grams: 255000, priceMillimesPerKg: 2400), 612000);
    });
  });
}
