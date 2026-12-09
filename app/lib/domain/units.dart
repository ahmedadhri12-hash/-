// Pure-Dart units: number parsing, weight/money conversion, net-weight rule.

const _arabicIndicZero = 0x0660;
final _numberPattern = RegExp(r'^(\d+(\.\d*)?|\.\d+)$');

/// Parses user-typed numbers. Accepts Western and Arabic-Indic digits and
/// `.`, `,`, `٫` as decimal separator. Returns null for empty/invalid input.
double? parseNumber(String input) {
  final buf = StringBuffer();
  for (final r in input.trim().runes) {
    if (r >= _arabicIndicZero && r <= _arabicIndicZero + 9) {
      buf.writeCharCode(0x30 + r - _arabicIndicZero);
    } else if (r == 0x2C || r == 0x066B) {
      buf.write('.');
    } else {
      buf.writeCharCode(r);
    }
  }
  final s = buf.toString();
  if (!_numberPattern.hasMatch(s)) return null;
  return double.tryParse(s);
}

int kgToGrams(double kg) => (kg * 1000).round();

/// Up to 1 decimal, `.` separator, suffix ` كغ`.
String formatKg(int grams) => '${formatKgNumber(grams)} كغ';

/// [formatKg] without the unit, for tables whose header names it.
String formatKgNumber(int grams) {
  final sign = grams < 0 ? '-' : '';
  final tenths = (grams.abs() / 100).round();
  final whole = tenths ~/ 10;
  final frac = tenths % 10;
  return '$sign$whole${frac == 0 ? '' : '.$frac'}';
}

int dinarsToMillimes(double d) => (d * 1000).round();

/// 3 decimals, `.` separator, no thousands separator, suffix ` د`.
String formatMoney(int millimes) {
  final sign = millimes < 0 ? '-' : '';
  final m = millimes.abs();
  final frac = (m % 1000).toString().padLeft(3, '0');
  return '$sign${m ~/ 1000}.$frac د';
}

class NegativeNetException implements Exception {
  final int grossGrams;
  final int boxCount;
  final int tareGrams;
  const NegativeNetException(this.grossGrams, this.boxCount, this.tareGrams);

  @override
  String toString() =>
      'NegativeNetException: gross $grossGrams g < $boxCount boxes x $tareGrams g tare';
}

/// صافي = قائم − (عدد الصناديق × وزن الصندوق).
int netGrams({
  required int grossGrams,
  required int boxCount,
  required int tareGrams,
}) {
  final net = grossGrams - boxCount * tareGrams;
  if (net < 0) throw NegativeNetException(grossGrams, boxCount, tareGrams);
  return net;
}

int valueMillimes({required int grams, required int priceMillimesPerKg}) =>
    (grams * priceMillimesPerKg / 1000).round();
