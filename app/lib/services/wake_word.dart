// lib/services/wake_word.dart — Hands-free wake-word parser ("Munimji")
// =======================================================================
// Checks if the heard phrase starts with an optional filler ("hey", "ok",
// "arre") followed by Munimji (or one of its spelling/pronunciation aliases).

const List<String> _wakeAliases = [
  'munim ji',
  'muneem ji',
  'munimji',
  'muneem',
  'monimji',
  'munim',
];

const Set<String> _fillers = {'hey', 'ok', 'okay', 'arre', 'are'};

/// Strips the wake word from [heard].
///
/// Returns:
///   - the remaining command after the wake word (trimmed),
///   - `''` (empty string) if only the wake word (plus optional fillers) was said,
///   - `null` if no wake word was found near the start.
String? stripWake(String heard) {
  // Normalize whitespace and strip punctuation around words.
  final cleaned = heard
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  if (cleaned.isEmpty) return null;

  final words = cleaned.split(' ');
  int idx = 0;

  // Allow up to 2 leading filler words ("hey", "ok", "arre").
  while (idx < words.length && idx < 2 && _fillers.contains(words[idx])) {
    idx++;
  }

  if (idx >= words.length) return null;

  final remainingText = words.sublist(idx).join(' ');

  for (final alias in _wakeAliases) {
    if (remainingText == alias) {
      return '';
    }
    if (remainingText.startsWith('$alias ')) {
      return remainingText.substring(alias.length).trim();
    }
  }

  return null;
}
