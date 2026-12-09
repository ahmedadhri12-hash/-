import 'package:material_ui/material_ui.dart';

import '../../theme.dart';

/// Card with a title and a body, used for the sections of a file screen.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: appFontFamily,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

/// Big number with a small label under it.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.value,
    required this.label,
    this.color = AppColors.ink,
    this.background,
  });

  final String value;
  final String label;
  final Color color;

  /// Light tint behind the figure; none keeps the card's own color.
  final Color? background;

  @override
  Widget build(BuildContext context) => Container(
    margin: background == null ? null : const EdgeInsets.all(3),
    padding: background == null
        ? null
        : const EdgeInsets.symmetric(vertical: 6),
    decoration: background == null
        ? null
        : BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(12),
          ),
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: appFontFamily,
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            fontFamily: appFontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w400,
            color: AppColors.muted,
          ),
        ),
      ],
    ),
  );
}

/// Label on one side, value on the other (account rows, delivery lines).
class LabelValueRow extends StatelessWidget {
  const LabelValueRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor = AppColors.ink,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: appFontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: appFontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}
