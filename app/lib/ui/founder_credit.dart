import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../theme.dart';

/// Founder photo (72 px, circular) with the design credit beside it. Shown at
/// the bottom of the login screen and in settings > About.
class FounderCredit extends StatelessWidget {
  const FounderCredit({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipOval(
          child: Image.asset(
            'assets/images/founder.jpg',
            width: 72,
            height: 72,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 12),
        const Text(
          S.founderCredit,
          style: TextStyle(
            fontFamily: appFontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.muted,
          ),
        ),
      ],
    );
  }
}
