import 'package:material_ui/material_ui.dart';

import '../../domain/units.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';
import '../widgets/stat_card.dart';

/// Live صافي: `520 − (10 × 2)` and the result.
class NetCard extends StatelessWidget {
  const NetCard({
    super.key,
    required this.gross,
    required this.boxes,
    required this.tare,
    required this.net,
  });

  final int? gross;
  final int? boxes;
  final int? tare;
  final int? net;

  @override
  Widget build(BuildContext context) {
    final formula = gross == null || boxes == null || tare == null
        ? ''
        : '${kgNumber(gross!)} − ($boxes × ${kgNumber(tare!)})';
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            StatCard(
              value: net == null || net! <= 0 ? '—' : formatKg(net!),
              label: S.netShort,
              color: net != null && net! <= 0
                  ? AppColors.negative
                  : AppColors.primary,
            ),
            if (formula.isNotEmpty)
              Text(
                formula,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontFamily: appFontFamily,
                  fontSize: 16,
                  color: AppColors.muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
