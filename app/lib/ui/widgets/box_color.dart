import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';

/// The colours a crate can be, by stored key (Buyer.boxColor).
const boxColors = <String, (String, Color)>{
  'green': ('أخضر', Color(0xFF2E7D32)),
  'blue': ('أزرق', Color(0xFF1565C0)),
  'red': ('أحمر', Color(0xFFC62828)),
  'yellow': ('أصفر', Color(0xFFF9A825)),
  'orange': ('برتقالي', Color(0xFFEF6C00)),
  'black': ('أكحل', Color(0xFF212121)),
  'grey': ('رمادي', Color(0xFF9E9E9E)),
  'white': ('أبيض', Color(0xFFFFFFFF)),
  'brown': ('قهوي', Color(0xFF6D4C41)),
  'purple': ('بنفسجي', Color(0xFF6A1B9A)),
};

/// The colour's name, or '' for an unknown or empty key.
String boxColorName(String key) => boxColors[key]?.$1 ?? '';

/// A buyer's name followed by its box colour, for box owner pickers.
String boxOwnerLabel(Buyer b) {
  final c = boxColorName(b.boxColor);
  return c.isEmpty ? b.name : '${b.name} · $c';
}

/// A small round swatch of a box colour; nothing for an unknown key.
class BoxColorDot extends StatelessWidget {
  const BoxColorDot(this.colorKey, {super.key, this.size = 18});

  final String colorKey;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = boxColors[colorKey]?.$2;
    if (c == null) return const SizedBox.shrink();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black26),
      ),
    );
  }
}
