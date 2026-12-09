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

/// Exact dinars text for editing fields: 862000 -> `862`, 1500 -> `1.5`.
String dinarsText(int millimes) =>
    millimes % 1000 == 0 ? '${millimes ~/ 1000}' : (millimes / 1000).toString();

/// HH:mm.
String formatTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Worked time as `8س 05د`.
String formatDuration(int minutes) =>
    '${minutes ~/ 60}س ${(minutes % 60).toString().padLeft(2, '0')}د';
