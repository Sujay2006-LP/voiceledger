"""
rules.py — Business-rule validation for VoiceLedger drafts
===========================================================
Responsibilities
----------------
1. Normalise raw NLU slot values into typed fields:
   • Spelling aliases for items (chawal → rice, cheeni → sugar, …).
   • Number-word to digit conversion (ek → 1, do sau → 200, …).
   • Status synonyms (udhaar → baaki, upi → paid, …).

2. Match customer and item names against the database with
   difflib.get_close_matches for typo tolerance.

3. Validate a draft dict ONE question at a time (the caller loops):
   - Missing field → ask a question.
   - Ambiguous / misspelled name → ask for confirmation.
   - Amount vs. qty × price mismatch (> 25%) → ask which is right.
   - Oversold stock → ask 'Record anyway?'
   - Overpayment → ask before saving.

4. `build_draft` — convert raw NLU output into the initial draft dict.

A draft dict has these keys (all optional until confirmed):
    intent, customer, item, qty, unit, amount, status

Nothing in this file writes to the database.
"""

import difflib
from typing import Optional

# ---------------------------------------------------------------------------
# Alias tables — map regional / colloquial words to canonical product names
# ---------------------------------------------------------------------------

ITEM_ALIASES: dict[str, str] = {
    # Rice aliases
    "chawal": "rice",
    "akki":   "rice",
    "arisi":  "rice",
    # Sugar aliases
    "cheeni":  "sugar",
    "sakkare": "sugar",
    # Tea alias
    "chai": "tea",
}

# ---------------------------------------------------------------------------
# Number-word to float conversion
# ---------------------------------------------------------------------------

# Single-word numbers (Hindi / Kannada / Tamil mix used in kirana shops).
_WORD_NUMS: dict[str, float] = {
    "ek":    1, "ondu": 1, "onru": 1,
    "do":    2, "eradu": 2, "rendu": 2,
    "teen":  3, "mooru": 3, "moonu": 3,
    "char":  4,
    "paanch": 5,
    "chhe":  6,
    "saat":  7,
    "aath":  8,
    "nau":   9,
    "das":   10,
    "half":  0.5,
    "bees":  20,
    "pachees": 25,
    "pachaas": 50,
    "sau":   100,  # standalone "sau" = 100
}

# Two-word phrases that mean a larger number (checked before single words).
_PHRASE_NUMS: dict[tuple[str, str], float] = {
    ("do",     "sau"):   200,
    ("teen",   "sau"):   300,
    ("paanch", "sau"):   500,
    ("das",    "sau"):  1000,
}


def parse_number(text: str) -> Optional[float]:
    """
    Convert a string to a float, handling:
      • Plain digits / floats: "2", "2.5", "0.5"
      • Single number-words:   "ek", "paanch", "half"
      • Two-word phrases:      "do sau" → 200, "paanch sau" → 500

    Returns None if the string cannot be parsed as a number.
    """
    # Clean up and try numeric first.
    t = text.strip().lower()
    try:
        return float(t)
    except ValueError:
        pass

    # Check two-word phrases (split and look up the pair).
    words = t.split()
    if len(words) == 2:
        pair = (words[0], words[1])
        if pair in _PHRASE_NUMS:
            return _PHRASE_NUMS[pair]

    # Fall back to single-word lookup.
    return _WORD_NUMS.get(t)


# ---------------------------------------------------------------------------
# Status normalisation
# ---------------------------------------------------------------------------

# Synonyms that all mean the item was sold on credit (owe money).
_BAAKI_WORDS = {"baaki", "due", "pending", "udhaar", "udhar", "credit"}
# Synonyms that mean the customer has paid.
_PAID_WORDS  = {"paid", "cash", "upi", "gpay", "clear", "cleared", "pay"}


def normalise_status(raw: str) -> Optional[str]:
    """
    Map a raw status string to 'baaki' or 'paid'.
    Returns None if the word is not recognised.
    """
    w = raw.strip().lower()
    if w in _BAAKI_WORDS:
        return "baaki"
    if w in _PAID_WORDS:
        return "paid"
    return None


# ---------------------------------------------------------------------------
# Fuzzy name matching
# ---------------------------------------------------------------------------

def match_name(raw: str, known_names: list[str]) -> dict:
    """
    Match `raw` against `known_names` using difflib.

    Returns a dict with:
      "exact"   — str if the raw value is an exact (case-insensitive) match
      "close"   — list[str] of near matches (empty list if none)
      "matched" — str | None, the matched canonical name (None if no match at all)

    Strategy:
      1. Exact case-insensitive match → matched = that name.
      2. Close match (cutoff 0.7) found → caller should ask for confirmation.
      3. No match → caller should ask 'Which customer?'
    """
    raw_lower = raw.strip().lower()
    lower_map = {n.lower(): n for n in known_names}  # lowercase → canonical

    # Exact match (case-insensitive).
    if raw_lower in lower_map:
        canonical = lower_map[raw_lower]
        return {"exact": canonical, "close": [], "matched": canonical}

    # Fuzzy close matches — returns up to 3 results with similarity ≥ 0.7.
    close_lower = difflib.get_close_matches(raw_lower, lower_map.keys(), n=3, cutoff=0.7)
    close = [lower_map[c] for c in close_lower]

    return {"exact": None, "close": close, "matched": None}


# ---------------------------------------------------------------------------
# Item canonicalisation (alias + fuzzy)
# ---------------------------------------------------------------------------

def canonicalise_item(raw: str, known_items: list[str]) -> str:
    """
    1. Check the alias table first (chawal → rice).
    2. Then run fuzzy matching against known product names.
    Returns the best-matched canonical name, or the original `raw` if nothing fits.
    """
    low = raw.strip().lower()
    # Apply alias table.
    if low in ITEM_ALIASES:
        low = ITEM_ALIASES[low]
    return low   # the caller will pass this through match_name


# ---------------------------------------------------------------------------
# Draft builder
# ---------------------------------------------------------------------------

def build_draft(intent: str, slots: dict) -> dict:
    """
    Convert raw NLU slots into an initial draft dict.

    The draft may be incomplete; `validate_draft` will generate questions
    for whatever is missing or ambiguous.

    Keys in the returned draft:
        intent, customer, item, qty, unit, amount, status
    All values are None until they can be filled from slots.
    """
    draft: dict = {
        "intent":   intent,
        "customer": None,
        "item":     None,
        "qty":      None,
        "unit":     None,
        "amount":   None,
        "status":   None,
    }

    # Customer name — raw string; will be validated later.
    if "CUSTOMER" in slots:
        draft["customer"] = slots["CUSTOMER"].strip()

    # Item — apply alias table immediately so we store the canonical name.
    if "ITEM" in slots:
        raw_item = slots["ITEM"].strip().lower()
        draft["item"] = ITEM_ALIASES.get(raw_item, raw_item)

    # Quantity — parse number words.
    if "QTY" in slots:
        draft["qty"] = parse_number(slots["QTY"])

    # Unit — raw string (kg, pkt, …).
    if "UNIT" in slots:
        draft["unit"] = slots["UNIT"].strip().lower()

    # Amount — parse number words.
    if "AMOUNT" in slots:
        draft["amount"] = parse_number(slots["AMOUNT"])

    # Status — normalise synonyms.
    if "STATUS" in slots:
        draft["status"] = normalise_status(slots["STATUS"])

    return draft


# ---------------------------------------------------------------------------
# Main validation function
# ---------------------------------------------------------------------------

def validate_draft(
    draft: dict,
    customers: list[dict],   # rows from db.get_all_customers()
    products: list[dict],    # rows from db.get_all_products()
) -> dict:
    """
    Inspect the draft and return exactly ONE issue at a time, or None if
    the draft is complete and consistent.

    Return value:
        None — draft is fully valid; caller may proceed to /api/confirm.
        {
          "field":    str,         # which draft field is in question
          "question": str,         # human-readable question for the UI
          "options":  list[str] | None,  # suggested answer choices (may be None)
        }

    Validation order (per spec):
        1. customer
        2. item           (only for sale)
        3. qty            (only for sale)
        4. amount
        5. status         (only for sale)
        6. amount vs qty×price mismatch  (> 25%)
        7. stock lower than qty
        8. payment larger than balance
    """
    intent          = draft.get("intent")
    customer_names  = [c["name"] for c in customers]
    product_names   = [p["name"] for p in products]

    # --- 1. Customer ---
    raw_customer = draft.get("customer")
    if not raw_customer:
        # We don't know the customer at all.
        return {
            "field":    "customer",
            "question": "Which customer?",
            "options":  customer_names,
        }

    cust_match = match_name(raw_customer, customer_names)
    if cust_match["exact"] is None:
        # Fuzzy match found — ask for confirmation.
        if cust_match["close"]:
            best = cust_match["close"][0]
            return {
                "field":    "customer",
                "question": f"Did you mean {best}?",
                "options":  cust_match["close"] + ["None of these"],
            }
        # No match at all — ask which customer.
        return {
            "field":    "customer",
            "question": "Which customer?",
            "options":  customer_names,
        }
    # Normalise to the canonical capitalisation stored in the DB.
    draft["customer"] = cust_match["exact"]

    # --- 2. Item (sales only) ---
    if intent == "sale":
        raw_item = draft.get("item")
        if not raw_item:
            return {
                "field":    "item",
                "question": "Which item?",
                "options":  product_names,
            }

        # Apply alias table then fuzzy-match.
        canonical_item = canonicalise_item(raw_item, product_names)
        item_match = match_name(canonical_item, product_names)

        if item_match["exact"] is None:
            if item_match["close"]:
                best = item_match["close"][0]
                return {
                    "field":    "item",
                    "question": f"Did you mean {best}?",
                    "options":  item_match["close"] + ["None of these"],
                }
            return {
                "field":    "item",
                "question": "Which item?",
                "options":  product_names,
            }
        draft["item"] = item_match["exact"]

    # --- 3. Quantity (sales only) ---
    if intent == "sale":
        if draft.get("qty") is None:
            return {
                "field":    "qty",
                "question": "How many / how much?",
                "options":  None,
            }

    # --- 4. Amount ---
    if draft.get("amount") is None:
        if intent == "payment":
            return {
                "field":    "amount",
                "question": "What is the payment amount?",
                "options":  None,
            }
        # For sales, we can compute amount from qty × price if item is known.
        if intent == "sale" and draft.get("item") and draft.get("qty") is not None:
            # Look up the product to get the unit price.
            product = next(
                (p for p in products if p["name"].lower() == draft["item"].lower()),
                None,
            )
            if product:
                draft["amount"] = round(draft["qty"] * product["price"], 2)
                # We'll still validate the computed amount below.
            else:
                return {
                    "field":    "amount",
                    "question": "What is the total amount?",
                    "options":  None,
                }
        elif intent == "sale":
            return {
                "field":    "amount",
                "question": "What is the total amount?",
                "options":  None,
            }

    # --- 5. Status (sales only) ---
    if intent == "sale" and draft.get("status") is None:
        return {
            "field":    "status",
            "question": "Was it paid or baaki (credit)?",
            "options":  ["paid", "baaki"],
        }

    # --- 6. Amount vs qty × price mismatch (> 25%) ---
    if intent == "sale" and draft.get("item") and draft.get("qty") is not None:
        product = next(
            (p for p in products if p["name"].lower() == draft["item"].lower()),
            None,
        )
        if product and draft.get("amount") is not None:
            expected = draft["qty"] * product["price"]
            actual   = draft["amount"]
            # Avoid divide-by-zero; skip check if expected is zero.
            if expected > 0:
                ratio = abs(actual - expected) / expected
                if ratio > 0.25:
                    return {
                        "field":    "amount",
                        "question": (
                            f"Amount ₹{actual} differs from "
                            f"{draft['qty']} × ₹{product['price']} = ₹{expected:.0f}. "
                            "Which is correct?"
                        ),
                        "options":  [str(actual), str(round(expected, 2))],
                    }

    # --- 7. Stock lower than qty ---
    if intent == "sale" and draft.get("item") and draft.get("qty") is not None:
        product = next(
            (p for p in products if p["name"].lower() == draft["item"].lower()),
            None,
        )
        if product and product["stock"] < draft["qty"]:
            return {
                "field":    "qty",
                "question": (
                    f"Only {product['stock']} {product['unit']} of "
                    f"{product['name']} in stock. Record anyway?"
                ),
                "options":  ["Yes, record anyway", "No, cancel"],
            }

    # --- 8. Payment larger than balance ---
    if intent == "payment" and draft.get("amount") is not None:
        customer = next(
            (c for c in customers if c["name"].lower() == draft["customer"].lower()),
            None,
        )
        if customer and draft["amount"] > customer["balance"]:
            return {
                "field":    "amount",
                "question": (
                    f"{draft['customer']}'s balance is ₹{customer['balance']:.0f} "
                    f"but payment is ₹{draft['amount']:.0f}. Proceed anyway?"
                ),
                "options":  ["Yes, proceed", "No, cancel"],
            }

    # Draft is complete and consistent.
    return None


# ---------------------------------------------------------------------------
# Answer applicator — called when the user replies to a question
# ---------------------------------------------------------------------------

def apply_answer(draft: dict, field: str, answer: str, products: list[dict]) -> dict:
    """
    Apply the user's spoken/typed answer to the given field of the draft.
    Returns the updated draft (mutated in place and also returned for chaining).

    Special cases handled:
    • 'None of these' answer → clear the field so the question is re-asked.
    • 'No, cancel' answers → caller should abort the transaction.
    • Number-word answers for qty / amount.
    • Status synonym normalisation.
    • Item alias + canonicalisation.
    """
    answer = answer.strip()

    if field == "customer":
        draft["customer"] = answer if answer != "None of these" else None

    elif field == "item":
        if answer == "None of these":
            draft["item"] = None
        else:
            # Apply alias table then store raw; validate_draft will fuzzy-match next round.
            draft["item"] = ITEM_ALIASES.get(answer.lower(), answer.lower())

    elif field == "qty":
        # 'No, cancel' is handled by the caller checking draft.get('_cancel').
        if answer.lower().startswith("no"):
            draft["_cancel"] = True
        else:
            parsed = parse_number(answer)
            if parsed is not None:
                draft["qty"] = parsed
                # Invalidate cached auto-computed amount so it recalculates.
                draft["amount"] = None

    elif field == "amount":
        if answer.lower().startswith("no"):
            draft["_cancel"] = True
        else:
            parsed = parse_number(answer)
            if parsed is not None:
                draft["amount"] = parsed

    elif field == "status":
        draft["status"] = normalise_status(answer)

    return draft
