import 'package:material_ui/material_ui.dart';

import '../../domain/units.dart';
import '../../theme.dart';

/// Millimes shown as dinars. Only ever built inside owner-only branches.
class MoneyText extends StatelessWidget {
  const MoneyText(this.millimes, {super.key, this.colored = false, this.style});

  final int millimes;

  /// Green when positive, red when negative.
  final bool colored;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final color = !colored || millimes == 0
        ? null
        : millimes > 0
        ? AppColors.positive
        : AppColors.negative;
    return Text(
      formatMoney(millimes),
      style: (style ?? const TextStyle(fontWeight: FontWeight.w700)).copyWith(
        color: color,
      ),
    );
  }
}
