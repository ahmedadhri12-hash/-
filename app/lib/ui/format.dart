import '../domain/units.dart';

/// dd/MM without needing locale data.
String formatDayMonth(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Weight in kg without the unit suffix (for formulas like `520 − (10 × 2)`).
String kgNumber(int grams) {
  final s = formatKg(grams);
  return s.substring(0, s.length - ' كغ'.length);
}

/// Exact kg text for editing fields (no rounding): 2000 -> `2`, 1550 -> `1.55`.
String kgText(int grams) =>
    grams % 1000 == 0 ? '${grams ~/ 1000}' : (grams / 1000).toString();
