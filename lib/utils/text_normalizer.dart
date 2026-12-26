import 'dart:math';

/// Normalization and fuzzy string scoring helpers for DDA brand, strength,
/// and manufacturer alias matching.
class TextNormalizer {
  static final RegExp _trademarks = RegExp(r'[®™©]');
  static final RegExp _nonAlnum = RegExp(r'[^a-z0-9]+');
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _legalSuffix = RegExp(
    r'\b(private\s+limited|pvt\.?\s*ltd\.?|p\.?\s*ltd\.?|ltd\.?|limited|'
    r'inc\.?|llc|co\.?\s*ltd\.?|pharmaceuticals?|pharma|laboratories|labs?|'
    r'industries|remedies|nepal|india|bangladesh|pakistan)\b',
    caseSensitive: false,
  );
  static final RegExp _formNoise = RegExp(
    r'\b(tabs?|tablets?|caps?|capsules?|syrups?|syp|susp|suspension|'
    r'inj|injection|drops?|cream|gel|oint|ointment|sachet|bolus|spray|'
    r'bottle|strip|box|pack|pcs|vial|amp|ampoule)\b',
    caseSensitive: false,
  );

  static String norm(String input) {
    return input
        .toLowerCase()
        .replaceAll(_trademarks, '')
        .replaceAll(_nonAlnum, ' ')
        .replaceAll(_multiSpace, ' ')
        .trim();
  }

  static String compact(String input) => norm(input).replaceAll(' ', '');

  static String normStrength(String input) {
    var s = input.toLowerCase().replaceAll(_multiSpace, '').trim();
    if (s.isEmpty || s == '0' || s == '0mg') return '';
    // Normalize gm -> g, mcg stays mcg
    s = s.replaceAll('gm', 'g').replaceAll('tabs', '').replaceAll('tab', '');
    return s;
  }

  /// Extract bare numeric strength tokens (e.g., "625mg" -> {"625"}, "40+30mg" -> {"40", "30"}).
  static Set<String> strengthNumbers(String input) {
    final matches = RegExp(r'\d+(?:\.\d+)?').allMatches(input);
    return matches.map((m) => m.group(0)!).toSet();
  }

  static String stripFormNoise(String input) {
    return norm(input).replaceAll(_formNoise, ' ').replaceAll(_multiSpace, ' ').trim();
  }

  static String manufacturerCanonicalKey(String input) {
    final cleaned = norm(input).replaceAll(_legalSuffix, ' ').replaceAll(_multiSpace, ' ').trim();
    return cleaned.isEmpty ? norm(input) : cleaned;
  }

  static double similarity(String a, String b) {
    final na = compact(a);
    final nb = compact(b);
    if (na.isEmpty || nb.isEmpty) return 0.0;
    if (na == nb) return 1.0;

    final maxLen = max(na.length, nb.length);
    final dist = _levenshtein(na, nb);
    return 1.0 - (dist / maxLen);
  }

  static double tokenOverlap(String a, String b) {
    final ta = norm(a).split(' ').where((t) => t.isNotEmpty).toSet();
    final tb = norm(b).split(' ').where((t) => t.isNotEmpty).toSet();
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final inter = ta.intersection(tb).length;
    final union = ta.union(tb).length;
    return inter / union;
  }

  static int _levenshtein(String a, String b) {
    final m = a.length;
    final n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;
    var prev = List<int>.generate(n + 1, (j) => j);
    var curr = List<int>.filled(n + 1, 0);
    for (var i = 1; i <= m; i++) {
      curr[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = min(
          min(prev[j] + 1, curr[j - 1] + 1),
          prev[j - 1] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[n];
  }
}
