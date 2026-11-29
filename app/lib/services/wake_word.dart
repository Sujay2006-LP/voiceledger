// lib/services/wake_word.dart — Wake-word parser for "Hey Dora"
// ==============================================================
// What this file does:
//   Replaces the old "Munimji" wake word with "Dora".
//
//   Aliases: dora, doora, dohra, dhora, dorra
//   Fillers (required by default): hey, hi, hii, ok, okay, arre
//     (Strict mode ON → filler + name required, e.g. "hey dora")
//     (Strict mode OFF → "dora" alone at the very start also works)
//
// stripWake() returns:
//   - the command after the name (trimmed),  e.g. "Ramesh ko rice diya"
//   - ''  (empty string) if only the name was said, i.e. activate → listen
//   - null if the wake word was not found
//
// The Settings screen controls strict mode.

// All recognised spellings / transcription variants of "Dora".
const List<String> _doraAliases = [
  'dora',
  'doora',
  'dohra',
  'dhora',
  'dorra',
];

// Filler words that must precede the name in strict mode.
const Set<String> _fillers = {'hey', 'hi', 'hii', 'ok', 'okay', 'arre'};

/// Strips the wake word from [heard].
///
/// [strictMode] — when true (default) the wake phrase must be a filler + name.
///               When false, the name alone at the start is also accepted.
///
/// Returns:
///   - the remaining command string (trimmed) if wake word found and command follows,
///   - '' (empty string) if only the wake word was said (→ play chime, listen),
///   - null if no wake word was found near the start.
String? stripWake(String heard, {bool strictMode = true}) {
  // Normalise: lowercase, collapse whitespace, strip punctuation.
  final cleaned = heard
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  if (cleaned.isEmpty) return null;

  final words = cleaned.split(' ');
  int idx = 0;

  // Skip up to 2 leading filler words ("hey", "ok", "arre", …).
  while (idx < words.length && idx < 2 && _fillers.contains(words[idx])) {
    idx++;
  }

  // In strict mode, at least one filler must have been consumed.
  final hadFiller = idx > 0;
  if (strictMode && !hadFiller) return null;

  if (idx >= words.length) return null;

  final remaining = words.sublist(idx).join(' ');

  // Try each alias.
  for (final alias in _doraAliases) {
    if (remaining == alias) {
      // Only the name was said.
      return '';
    }
    if (remaining.startsWith('$alias ')) {
      // Name followed by a command.
      return remaining.substring(alias.length).trim();
    }
  }

  return null;  // wake word not found
}
