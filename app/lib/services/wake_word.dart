// lib/services/wake_word.dart — Wake-word parser for "Hey Dora"
// ==============================================================
// Aliases: dora, doora, dohra, dhora, dorra (+ optional enrolled variants)
// Fillers (required in strict mode): hey, hi, hii, ok, okay, arre
//
// stripWake() returns:
//   - the command after the name (trimmed)
//   - '' (empty string) if only the wake phrase was said
//   - null if no wake word was found

const List<String> _doraAliases = [
  'dora',
  'doora',
  'dohra',
  'dhora',
  'dorra',
];

const Set<String> _fillers = {'hey', 'hi', 'hii', 'ok', 'okay', 'arre'};

/// Strips the wake word from [heard].
///
/// [strictMode] — when true (default), requires a filler + name.
/// When false, the name alone at the very start also works.
/// [extraAliases] — optional user-enrolled text variants from Voice Match (beta).
String? stripWake(
  String heard, {
  bool strictMode = true,
  List<String> extraAliases = const [],
}) {
  final cleaned = heard
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  if (cleaned.isEmpty) return null;

  final words = cleaned.split(' ');
  int idx = 0;

  while (idx < words.length && idx < 2 && _fillers.contains(words[idx])) {
    idx++;
  }

  final hadFiller = idx > 0;
  if (strictMode && !hadFiller) return null;
  if (idx >= words.length) return null;

  final remaining = words.sublist(idx).join(' ');

  // Combine built-in aliases with enrolled variants, longest first.
  final aliases = <String>[..._doraAliases];
  for (final a in extraAliases) {
    final norm = a.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (norm.isNotEmpty && !aliases.contains(norm)) {
      aliases.add(norm);
    }
  }
  aliases.sort((a, b) => b.length.compareTo(a.length));

  for (final alias in aliases) {
    if (remaining == alias) {
      return '';
    }
    if (remaining.startsWith('$alias ')) {
      return remaining.substring(alias.length).trim();
    }
  }

  return null;
}
