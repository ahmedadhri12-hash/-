import 'package:material_ui/material_ui.dart';

import '../../domain/units.dart';
import '../../theme.dart';

/// Whole number >= 1 (box counts); null when empty/invalid/fractional.
int? parseCount(String input) {
  final d = parseNumber(input);
  return d == null || d != d.truncate() || d < 1 ? null : d.toInt();
}

/// Kilograms typed by the user, as grams; null when empty/invalid.
int? parseKgToGrams(String input) {
  final d = parseNumber(input);
  return d == null ? null : kgToGrams(d);
}

/// Dinars typed by the user, as millimes; null when empty/invalid.
int? parseDinarsToMillimes(String input) {
  final d = parseNumber(input);
  return d == null ? null : dinarsToMillimes(d);
}

/// Numeric entry: numeric keyboard, large bold text. Parsing (Arabic-Indic
/// digits, `,` / `٫` separators) is [parseNumber]'s job, done by the caller
/// through [parseCount] / [parseKgToGrams], so nothing is filtered while typing.
class NumberField extends StatelessWidget {
  const NumberField({
    super.key,
    required this.controller,
    required this.label,
    this.errorText,
    this.onChanged,
    this.decimal = true,
    this.suffixText,
    this.helperText,
  });

  final TextEditingController controller;
  final String label;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final bool decimal;
  final String? suffixText;
  final String? helperText;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    style: inputTextStyle,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      errorText: errorText,
      suffixText: suffixText,
      helperText: helperText,
      helperMaxLines: 2,
    ),
  );
}
