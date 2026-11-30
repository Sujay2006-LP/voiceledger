// lib/services/command_router.dart — Deterministic command router (runs BEFORE NLU)
// ================================================================================
// Intercepts navigation and quick-view voice/text commands locally before sending
// anything to /api/interpret:
//   • "daily revenue"        -> Daily revenue summary
//   • "udhar dikhao"         -> Udhar (pending balances) view
//   • "open <name> ka khata" -> Open customer khata (with "Did you mean ...?" disambiguation)
//   • "go home"              -> Switch to Home
//   • "go back"              -> Navigate back
//   • "read this page"       -> Speak summary of current page

import 'dart:math' as math;

enum LocalCommandKind {
  dailyRevenue,
  showUdhar,
  openKhata,
  goHome,
  goBack,
  readThisPage,
}

class LocalCommand {
  final LocalCommandKind kind;
  final String? customerQuery;

  const LocalCommand(this.kind, {this.customerQuery});
}

/// Parses [raw] deterministically before NLU. Returns `null` if it should go
/// to `/api/interpret`.
LocalCommand? routeLocalCommand(String raw) {
  final cleaned = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return null;

  // 1. "go home"
  if (cleaned == 'go home' ||
      cleaned == 'home' ||
      cleaned == 'open home' ||
      cleaned == 'ghar jao') {
    return const LocalCommand(LocalCommandKind.goHome);
  }

  // 2. "go back"
  if (cleaned == 'go back' ||
      cleaned == 'back' ||
      cleaned == 'peeche jao' ||
      cleaned == 'wapas jao') {
    return const LocalCommand(LocalCommandKind.goBack);
  }

  // 3. "read this page"
  if (cleaned == 'read this page' ||
      cleaned == 'read page' ||
      cleaned == 'read aloud' ||
      cleaned == 'read screen' ||
      cleaned == 'is page ko padho' ||
      cleaned == 'padh ke sunao') {
    return const LocalCommand(LocalCommandKind.readThisPage);
  }

  // 4. "daily revenue"
  if (cleaned == 'daily revenue' ||
      cleaned == 'daily sales' ||
      cleaned == 'todays revenue' ||
      cleaned == 'today revenue' ||
      cleaned == 'todays sales' ||
      cleaned == 'today sales' ||
      cleaned == 'aaj ki kamai' ||
      cleaned == 'show daily revenue') {
    return const LocalCommand(LocalCommandKind.dailyRevenue);
  }

  // 5. "udhar dikhao"
  if (cleaned == 'udhar dikhao' ||
      cleaned == 'udhar' ||
      cleaned == 'show udhar' ||
      cleaned == 'baaki dikhao' ||
      cleaned == 'pending payments') {
    return const LocalCommand(LocalCommandKind.showUdhar);
  }

  // 6. "open <name> ka khata" (and close variants)
  final khataPatterns = [
    RegExp(r'^open\s+(.+?)\s+ka\s+khata$'),
    RegExp(r'^open\s+(.+?)\s+ki\s+khata$'),
    RegExp(r'^open\s+(.+?)\s+khata$'),
    RegExp(r'^(.+?)\s+ka\s+khata(?:\s+dikhao|\s+kholo|\s+open)?$'),
    RegExp(r'^open\s+khata\s+(.+)$'),
    RegExp(r'^khata\s+(.+)$'),
  ];
  for (final re in khataPatterns) {
    final m = re.firstMatch(cleaned);
    if (m != null) {
      final name = m.group(1)?.trim() ?? '';
      if (name.isNotEmpty) {
        return LocalCommand(LocalCommandKind.openKhata, customerQuery: name);
      }
    }
  }

  return null;
}

class CustomerMatchResult {
  final Map<String, dynamic>? exact;
  final List<Map<String, dynamic>> suggestions;

  const CustomerMatchResult({this.exact, this.suggestions = const []});
}

/// Finds exact or close customer matches for "Did you mean ...?" disambiguation.
CustomerMatchResult matchCustomerName(
  String query,
  List<dynamic> customers,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const CustomerMatchResult();

  final maps = customers
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  final exactMatches = <Map<String, dynamic>>[];
  final partialMatches = <Map<String, dynamic>>[];
  final fuzzyMatches = <MapEntry<int, Map<String, dynamic>>>[];

  for (final c in maps) {
    final name = (c['name'] ?? '').toString().trim();
    final lower = name.toLowerCase();
    if (lower == q) {
      exactMatches.add(c);
    } else if (lower.contains(q) || q.contains(lower)) {
      partialMatches.add(c);
    } else {
      final dist = _levenshtein(q, lower);
      final maxLen = math.max(q.length, lower.length);
      if (dist <= 2 || (maxLen >= 5 && dist <= 3)) {
        fuzzyMatches.add(MapEntry(dist, c));
      }
    }
  }

  if (exactMatches.length == 1) {
    return CustomerMatchResult(exact: exactMatches.first);
  }
  if (exactMatches.length > 1) {
    return CustomerMatchResult(suggestions: exactMatches);
  }
  if (partialMatches.length == 1 && fuzzyMatches.isEmpty) {
    return CustomerMatchResult(exact: partialMatches.first);
  }

  fuzzyMatches.sort((a, b) => a.key.compareTo(b.key));
  final combined = <Map<String, dynamic>>[
    ...partialMatches,
    ...fuzzyMatches.map((e) => e.value),
  ];
  return CustomerMatchResult(suggestions: combined.take(5).toList());
}

int _levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;

  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final curr = List<int>.filled(b.length + 1, 0);
    curr[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      curr[j] = math.min(
        math.min(curr[j - 1] + 1, prev[j] + 1),
        prev[j - 1] + cost,
      );
    }
    prev = curr;
  }
  return prev[b.length];
}
