import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import '../format.dart';

/// Read-only field that opens the date picker. The caller owns [value].
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () async {
      final d = await showDatePicker(
        context: context,
        initialDate: value,
        firstDate: DateTime(2020),
        lastDate: DateTime.now().add(const Duration(days: 366)),
      );
      if (d != null) onChanged(d);
    },
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: const Icon(Icons.calendar_today),
      ),
      child: Text(
        '${formatDayMonth(value)}/${value.year}',
        style: inputTextStyle,
      ),
    ),
  );
}
