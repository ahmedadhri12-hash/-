// Home search: farmers by number, name or phone; buyers by name or phone.
import 'models.dart';

/// One search hit: a farmer or a buyer.
class SearchHit {
  const SearchHit.farmer(Farmer this.farmer) : buyer = null;
  const SearchHit.buyer(Buyer this.buyer) : farmer = null;
  final Farmer? farmer;
  final Buyer? buyer;
}

/// Western digits for Arabic-Indic ones, spaces dropped, lower case.
String _norm(String s) {
  final buf = StringBuffer();
  for (final r in s.trim().toLowerCase().runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      buf.writeCharCode(0x30 + r - 0x0660);
    } else if (r != 0x20) {
      buf.writeCharCode(r);
    }
  }
  return buf.toString();
}

/// Hits for [query], best first: an exact farmer number, then numbers that
/// start with it, then phone and name matches. At most [limit].
List<SearchHit> search(
  String query,
  List<Farmer> farmers,
  List<Buyer> buyers, {
  int limit = 8,
}) {
  final q = _norm(query);
  if (q.isEmpty) return const [];
  final isDigits = RegExp(r'^\d+$').hasMatch(q);
  final scored = <(int, String, SearchHit)>[];
  for (final f in farmers) {
    final n = '${f.number}';
    final int? score;
    if (isDigits && n == q) {
      score = 0;
    } else if (isDigits && n.startsWith(q)) {
      score = 1;
    } else if (isDigits && q.length >= 3 && _norm(f.phone).contains(q)) {
      score = 2;
    } else if (!isDigits && _norm(f.name).contains(q)) {
      score = 3;
    } else {
      score = null;
    }
    if (score != null) scored.add((score, n.padLeft(6, '0'), SearchHit.farmer(f)));
  }
  for (final b in buyers) {
    final int? score;
    if (isDigits && q.length >= 3 && _norm(b.phone).contains(q)) {
      score = _norm(b.phone) == q ? 0 : 2;
    } else if (!isDigits && _norm(b.name).contains(q)) {
      score = 3;
    } else {
      score = null;
    }
    if (score != null) scored.add((score, b.name, SearchHit.buyer(b)));
  }
  scored.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  return [for (final s in scored.take(limit)) s.$3];
}
