"""
ml/make_data.py — Synthetic training-data generator for VoiceLedger
=====================================================================
Run this script once (before training) to produce:
    ml/data/train.jsonl   ≈ 320 labelled sentences
    ml/data/test.jsonl    = 104 labelled sentences  (held-out)

Each line is a JSON object:
    {
      "text":   raw sentence string,
      "intent": one of sale | payment | balance_query |
                        stock_query | today_sales | other,
      "tokens": list[str]  — same as nlu.tokenise(text),
      "tags":   list[str]  — BIO tags aligned with tokens
    }

Design
------
• Template-based: each intent has a list of sentence patterns with
  {SLOT} placeholders.
• The script iterates over templates × slot values to get coverage,
  then shuffles and splits 75/25 train/test.
• BIO tags are computed automatically from which word(s) in the
  sentence came from which slot.
• No randomness seed → re-running produces slightly different splits,
  which is intentional (adds variety each retraining cycle).
"""

import json
import random
import re
from pathlib import Path

# ---------------------------------------------------------------------------
# Output paths
# ---------------------------------------------------------------------------

OUT_DIR = Path(__file__).parent / "data"
TRAIN_FILE = OUT_DIR / "train.jsonl"
TEST_FILE  = OUT_DIR / "test.jsonl"

# ---------------------------------------------------------------------------
# Slot vocabularies
# ---------------------------------------------------------------------------

CUSTOMERS = ["Ramesh", "Suresh", "Lakshmi", "Priya", "Mohan", "Geeta", "Ravi"]

ITEMS = ["rice", "sugar", "atta", "tea", "biscuits"]

# Quantities as strings — includes number-word variants from rules.py
QTYS = ["1", "2", "3", "5", "10", "half", "ek", "do", "teen", "paanch"]

UNITS = ["kg", "pkt", "litre", "gram", "packet"]

# Amounts (rupees), as strings
AMOUNTS = ["50", "80", "100", "160", "200", "250", "300", "500",
           "do sau", "paanch sau"]

STATUSES_BAAKI = ["baaki", "udhaar", "due", "pending"]
STATUSES_PAID  = ["paid", "cash", "upi"]

# ---------------------------------------------------------------------------
# Sentence templates per intent
# Each {TAG} placeholder is replaced by a slot value.
# The placeholder name must match a slot tag name.
# ---------------------------------------------------------------------------

SALE_TEMPLATES = [
    "{CUSTOMER} ko {QTY} {UNIT} {ITEM} diya {STATUS}",
    "{CUSTOMER} ne {QTY} {UNIT} {ITEM} liya {STATUS}",
    "{CUSTOMER} ko {ITEM} diya {QTY} {UNIT} {STATUS}",
    "{ITEM} {QTY} {UNIT} {CUSTOMER} ko {STATUS}",
    "aaj {CUSTOMER} ko {QTY} {UNIT} {ITEM} diya {STATUS}",
    "{CUSTOMER} {QTY} {UNIT} {ITEM} le gaya {STATUS}",
    "bech diya {CUSTOMER} ko {QTY} {UNIT} {ITEM} {STATUS}",
]

PAYMENT_TEMPLATES = [
    "{CUSTOMER} ne {AMOUNT} rupees diya",
    "{CUSTOMER} ne {AMOUNT} diya",
    "{CUSTOMER} ka payment {AMOUNT}",
    "{CUSTOMER} se {AMOUNT} mila",
    "{AMOUNT} rupees {CUSTOMER} ne pay kiya",
    "payment {AMOUNT} {CUSTOMER} se",
    "{CUSTOMER} ne paise diye {AMOUNT}",
]

BALANCE_QUERY_TEMPLATES = [
    "{CUSTOMER} ka kitna baaki hai",
    "{CUSTOMER} ka balance kya hai",
    "{CUSTOMER} ne kitna dena hai",
    "kitna baaki hai {CUSTOMER} ka",
    "{CUSTOMER} ka hisaab kya hai",
    "{CUSTOMER} ka khata dikhao",
    "{CUSTOMER} kitna baki hai",
]

STOCK_QUERY_TEMPLATES = [
    "{ITEM} kitna hai",
    "{ITEM} ka stock kya hai",
    "{ITEM} stock dikhao",
    "kitna {ITEM} bacha hai",
    "{ITEM} remaining kya hai",
    "how much {ITEM} left",
    "{ITEM} stock check karo",
]

TODAY_SALES_TEMPLATES = [
    "aaj kitna hua",
    "aaj ki biki kya hai",
    "aaj ka total kya hai",
    "today sales kitni hai",
    "aaj kitna sale hua",
    "aaj ka hisaab batao",
    "daily report dikhao",
    "aaj kitna kamaaya",
]

OTHER_TEMPLATES = [
    "hello",
    "kya haal hai",
    "time kya hua",
    "weather kaisa hai",
    "mujhe neend aa rahi hai",
    "phone rakh do",
    "aaj band kar do",
    "chai piyoge",
    "kitne baje hain",
    "kuch nahi",
]

# ---------------------------------------------------------------------------
# BIO tag builder
# ---------------------------------------------------------------------------

def _tokenise(text: str) -> list[str]:
    """Mirror of nlu.tokenise — strip ,.:?!; then split on spaces."""
    cleaned = re.sub(r"[,\.?!;:]", "", text)
    return [t for t in cleaned.split() if t]


def _make_example(template: str, slots: dict, intent: str) -> dict:
    """
    Fill `template` with slot values from `slots`, tokenise the result,
    and assign BIO tags.

    How BIO tags are computed:
    • We remember, for each slot name, the exact string(s) it contributed.
    • After tokenising the final sentence, we scan tokens left-to-right and
      annotate matching sub-sequences.
    """
    # Build the sentence and remember which token spans come from which slot.
    text = template
    for tag, value in slots.items():
        text = text.replace("{" + tag + "}", value)

    tokens = _tokenise(text)
    tags   = ["O"] * len(tokens)

    # For each slot, find its tokens in the sentence and label them.
    for slot_tag, slot_value in slots.items():
        slot_tokens = _tokenise(slot_value)
        n = len(slot_tokens)
        # Sliding-window search.
        for start in range(len(tokens) - n + 1):
            if [t.lower() for t in tokens[start:start+n]] == \
               [t.lower() for t in slot_tokens]:
                # Mark B- for first token, I- for the rest.
                tags[start] = f"B-{slot_tag}"
                for j in range(1, n):
                    tags[start + j] = f"I-{slot_tag}"

    return {"text": text, "intent": intent, "tokens": tokens, "tags": tags}


# ---------------------------------------------------------------------------
# Generators per intent
# ---------------------------------------------------------------------------

def _gen_sale() -> list[dict]:
    rows = []
    for tmpl in SALE_TEMPLATES:
        for cust in CUSTOMERS:
            for item in random.sample(ITEMS, 2):         # 2 items per customer
                for qty in random.sample(QTYS, 2):
                    unit = random.choice(UNITS)
                    status = random.choice(STATUSES_BAAKI + STATUSES_PAID)
                    slots = {
                        "CUSTOMER": cust,
                        "ITEM":     item,
                        "QTY":      qty,
                        "UNIT":     unit,
                        "STATUS":   status,
                    }
                    rows.append(_make_example(tmpl, slots, "sale"))
    return rows


def _gen_payment() -> list[dict]:
    rows = []
    for tmpl in PAYMENT_TEMPLATES:
        for cust in CUSTOMERS:
            for amount in random.sample(AMOUNTS, 3):
                slots = {"CUSTOMER": cust, "AMOUNT": amount}
                rows.append(_make_example(tmpl, slots, "payment"))
    return rows


def _gen_balance_query() -> list[dict]:
    rows = []
    for tmpl in BALANCE_QUERY_TEMPLATES:
        for cust in CUSTOMERS:
            slots = {"CUSTOMER": cust}
            rows.append(_make_example(tmpl, slots, "balance_query"))
    return rows


def _gen_stock_query() -> list[dict]:
    rows = []
    for tmpl in STOCK_QUERY_TEMPLATES:
        for item in ITEMS:
            slots = {"ITEM": item}
            rows.append(_make_example(tmpl, slots, "stock_query"))
    return rows


def _gen_today_sales() -> list[dict]:
    return [
        {"text": t, "intent": "today_sales",
         "tokens": _tokenise(t), "tags": ["O"] * len(_tokenise(t))}
        for t in TODAY_SALES_TEMPLATES
    ]


def _gen_other() -> list[dict]:
    return [
        {"text": t, "intent": "other",
         "tokens": _tokenise(t), "tags": ["O"] * len(_tokenise(t))}
        for t in OTHER_TEMPLATES
    ]


# ---------------------------------------------------------------------------
# Main entry point
# ---------------------------------------------------------------------------

def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # Collect all examples.
    all_examples: list[dict] = []
    all_examples.extend(_gen_sale())
    all_examples.extend(_gen_payment())
    all_examples.extend(_gen_balance_query())
    all_examples.extend(_gen_stock_query())
    all_examples.extend(_gen_today_sales())
    all_examples.extend(_gen_other())

    random.shuffle(all_examples)
    print(f"Total examples generated: {len(all_examples)}")

    # Split: keep 104 for test, the rest for training.
    # (104 is a fixed number specified in the project brief.)
    test_examples  = all_examples[:104]
    train_examples = all_examples[104:]

    def _write(path: Path, rows: list[dict]) -> None:
        with open(path, "w", encoding="utf-8") as f:
            for row in rows:
                f.write(json.dumps(row, ensure_ascii=False) + "\n")
        print(f"Wrote {len(rows)} rows → {path}")

    _write(TRAIN_FILE, train_examples)
    _write(TEST_FILE,  test_examples)
    print("Done.")


if __name__ == "__main__":
    main()
