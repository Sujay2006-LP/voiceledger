"""
nlu.py — Natural Language Understanding for VoiceLedger
=========================================================
Responsibilities
----------------
1. Load two pre-trained sklearn models lazily (once, on first use):
   • intent.joblib  — TfidfVectorizer + LogisticRegression pipeline
   • slots.joblib   — sklearn-crfsuite CRF for token-level slot tagging

2. Tokenise a transcript by stripping punctuation and splitting on spaces.

3. Run intent classification → (intent_label, confidence).

4. Run slot extraction → dict of slot values keyed by slot type
   (CUSTOMER, ITEM, QTY, UNIT, AMOUNT, STATUS).

5. Combine results into a single NLUResult dict for callers.

Nothing in this file reads from or writes to the database.
"""

import os
import re
from pathlib import Path
from typing import Optional

# joblib is used to serialise/deserialise sklearn objects.
import joblib

# ---------------------------------------------------------------------------
# Model file paths — relative to this file so the app works from any cwd.
# ---------------------------------------------------------------------------

_HERE = Path(__file__).parent
INTENT_MODEL_PATH = _HERE / "models" / "intent.joblib"
SLOTS_MODEL_PATH  = _HERE / "models" / "slots.joblib"

# ---------------------------------------------------------------------------
# Lazy singletons — None until first access, then cached for the process life.
# ---------------------------------------------------------------------------

_intent_model = None   # sklearn Pipeline with .predict / .predict_proba
_slots_model  = None   # sklearn-crfsuite CRF with .predict_single


def _load_intent_model():
    """Load intent model from disk once; return None if the file is missing."""
    global _intent_model
    if _intent_model is None:
        if INTENT_MODEL_PATH.exists():
            _intent_model = joblib.load(INTENT_MODEL_PATH)
        else:
            # Warn but don't crash — the app can still serve health checks.
            print(f"[nlu] WARNING: intent model not found at {INTENT_MODEL_PATH}")
    return _intent_model


def _load_slots_model():
    """Load CRF model from disk once; return None if the file is missing."""
    global _slots_model
    if _slots_model is None:
        if SLOTS_MODEL_PATH.exists():
            _slots_model = joblib.load(SLOTS_MODEL_PATH)
        else:
            print(f"[nlu] WARNING: slots model not found at {SLOTS_MODEL_PATH}")
    return _slots_model


# ---------------------------------------------------------------------------
# Tokeniser
# ---------------------------------------------------------------------------

# Punctuation to strip before splitting on whitespace.
_PUNCT_RE = re.compile(r"[,\.?!;:]")


def tokenise(text: str) -> list[str]:
    """
    Strip punctuation (,.?!;:) from `text`, then split on whitespace.
    Returns a list of lowercase-stripped tokens (empty tokens are removed).

    Example:
        tokenise("Ramesh ne 2 kg rice liya, baaki hai.")
        → ["Ramesh", "ne", "2", "kg", "rice", "liya", "baaki", "hai"]
    """
    cleaned = _PUNCT_RE.sub("", text)
    # Keep original capitalisation for slot extraction; callers can lower() as needed.
    return [t for t in cleaned.split() if t]


# ---------------------------------------------------------------------------
# CRF feature function — MUST match what the model was trained with exactly.
# ---------------------------------------------------------------------------

def feats(t: list[str], i: int) -> dict:
    """
    Build a feature dict for token at position `i` in token list `t`.
    This exact function was used during CRF training, so it must not change.

    Features:
      w      — the token in lowercase
      digit  — whether the token is all digits
      pre3   — first three characters (prefix)
      suf3   — last three characters (suffix)
      prev   — previous token lowercased (or '<s>' at the start)
      next   — next token lowercased (or '</s>' at the end)
    """
    w = t[i].lower()
    return {
        "w":     w,
        "digit": w.isdigit(),
        "pre3":  w[:3],
        "suf3":  w[-3:],
        "prev":  t[i - 1].lower() if i else "<s>",
        "next":  t[i + 1].lower() if i < len(t) - 1 else "</s>",
    }


# ---------------------------------------------------------------------------
# BIO tag collector
# ---------------------------------------------------------------------------

def _bio_to_slots(tokens: list[str], tags: list[str]) -> dict[str, str]:
    """
    Convert a BIO-tagged token sequence into a flat slot dictionary.

    BIO scheme:
      B-CUSTOMER marks the beginning of a customer span.
      I-CUSTOMER continues it.
      O marks non-slot tokens.

    Supported slot types: CUSTOMER, ITEM, QTY, UNIT, AMOUNT, STATUS.

    When the same slot type appears more than once, the first span wins
    (simplifies edge cases in short commands).

    Example:
        tokens = ["Ramesh", "ko", "2", "kg", "rice", "baaki"]
        tags   = ["B-CUSTOMER", "O", "B-QTY", "B-UNIT", "B-ITEM", "B-STATUS"]
        → {"CUSTOMER": "Ramesh", "QTY": "2", "UNIT": "kg",
           "ITEM": "rice", "STATUS": "baaki"}
    """
    slots: dict[str, list[str]] = {}   # slot_type → list of token strings
    current_type: Optional[str] = None

    for token, tag in zip(tokens, tags):
        if tag.startswith("B-"):
            current_type = tag[2:]          # strip "B-" prefix
            if current_type not in slots:   # first span wins
                slots[current_type] = [token]
            else:
                current_type = None         # ignore subsequent spans of same type

        elif tag.startswith("I-") and current_type == tag[2:]:
            # Continue the current span.
            slots[current_type].append(token)

        else:
            current_type = None             # O tag or mismatch → reset

    # Join multi-token spans with a space.
    return {slot_type: " ".join(words) for slot_type, words in slots.items()}


# ---------------------------------------------------------------------------
# Public NLU function
# ---------------------------------------------------------------------------

def run_nlu(text: str) -> dict:
    """
    Run the full NLU pipeline on a transcript string.

    Returns a dict:
        {
          "tokens":     list[str],
          "intent":     str | None,   # e.g. "sale", "payment", "balance_query"
          "confidence": float | None, # 0–1 probability of the top class
          "slots":      dict,         # e.g. {"CUSTOMER": "Ramesh", "QTY": "2"}
        }

    If a model is unavailable, the corresponding fields are None / {}.
    """
    tokens = tokenise(text)

    # --- Intent classification ---
    intent_clf = _load_intent_model()
    intent, confidence = None, None

    if intent_clf is not None and tokens:
        # The pipeline expects a list of strings (documents).
        pred = intent_clf.predict([text])[0]
        # predict_proba returns shape (1, n_classes); take the max probability.
        proba_row = intent_clf.predict_proba([text])[0]
        confidence = float(max(proba_row))
        intent = str(pred)

    # --- Slot extraction via CRF ---
    crf = _load_slots_model()
    slots: dict[str, str] = {}

    if crf is not None and tokens:
        # Build one feature dict per token.
        feature_list = [feats(tokens, i) for i in range(len(tokens))]
        # predict_single expects a list of feature dicts for one sentence.
        tags = crf.predict_single(feature_list)
        slots = _bio_to_slots(tokens, tags)

    return {
        "tokens":     tokens,
        "intent":     intent,
        "confidence": confidence,
        "slots":      slots,
    }


# ---------------------------------------------------------------------------
# Wake-word parser ("Hey Dora")
# ---------------------------------------------------------------------------

DORA_ALIASES = ("dora", "doora", "dohra", "dhora", "dorra")
WAKE_FILLERS = {"hey", "hi", "hii", "ok", "okay", "arre"}


def strip_wake(
    text: str,
    strict: bool = True,
    extra_aliases: list[str] | None = None,
) -> Optional[str]:
    """
    Strip the "Hey Dora" wake phrase from `text`.

    • When `strict=True` (default): requires at least one filler
      (hey, hi, hii, ok, okay, arre) followed by Dora (or an alias).
    • When `strict=False`: Dora alone at the very start also works.

    Returns:
      - Remaining command string (trimmed) if a command follows the name.
      - "" (empty string) if only the wake word was said.
      - None if no wake word was detected near the start.
    """
    cleaned = re.sub(r"[^\w\s]", " ", text.lower())
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    if not cleaned:
        return None

    words = cleaned.split(" ")
    idx = 0
    while idx < len(words) and idx < 2 and words[idx] in WAKE_FILLERS:
        idx += 1

    if strict and idx == 0:
        return None
    if idx >= len(words):
        return None

    remaining = " ".join(words[idx:])
    aliases = list(DORA_ALIASES)
    if extra_aliases:
        for a in extra_aliases:
            norm = re.sub(r"\s+", " ", a.lower().strip())
            if norm and norm not in aliases:
                aliases.append(norm)

    # Check longest aliases first so multi-word variants match before short ones.
    aliases.sort(key=len, reverse=True)
    for alias in aliases:
        if remaining == alias:
            return ""
        if remaining.startswith(alias + " "):
            return remaining[len(alias):].strip()

    return None
