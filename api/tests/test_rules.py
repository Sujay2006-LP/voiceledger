"""
tests/test_rules.py — Pytest suite for VoiceLedger business rules
==================================================================
Covers:
  1. Number-word parsing (parse_number)
  2. Status normalisation (normalise_status)
  3. Item alias resolution (canonicalise_item)
  4. Name fuzzy matching (match_name)
  5. Draft building from NLU slots (build_draft)
  6. Validation — missing fields → correct question returned
  7. Validation — misspelled customer → "Did you mean X?"
  8. Validation — amount vs qty×price mismatch → asks which is right
  9. Validation — oversold stock → asks "Record anyway?"
 10. Validation — overpayment → asks before saving

Integration tests via TestClient (uses an in-memory SQLite DB):
 11. /api/interpret NEVER modifies customer/product tables
 12. /api/confirm changes stock and balance correctly
 13. /api/confirm rejects an incomplete draft (missing status)
"""

import os
import sys
import tempfile

import pytest

# ---------------------------------------------------------------------------
# Path setup — make sure the api/ package is importable when running from
# the project root with:  pytest tests/
# ---------------------------------------------------------------------------
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))

# ---------------------------------------------------------------------------
# Shared fixture data (mirrors SEED_CUSTOMERS / SEED_PRODUCTS in db.py)
# ---------------------------------------------------------------------------

CUSTOMERS = [
    {"id": 1, "name": "Ramesh",  "balance": 400.0},
    {"id": 2, "name": "Suresh",  "balance": 0.0},
    {"id": 3, "name": "Lakshmi", "balance": 0.0},
    {"id": 4, "name": "Priya",   "balance": 0.0},
]

PRODUCTS = [
    {"id": 1, "name": "rice",     "unit": "kg",  "price": 80.0,  "stock": 40.0},
    {"id": 2, "name": "sugar",    "unit": "kg",  "price": 45.0,  "stock": 20.0},
    {"id": 3, "name": "atta",     "unit": "kg",  "price": 40.0,  "stock": 25.0},
    {"id": 4, "name": "tea",      "unit": "kg",  "price": 300.0, "stock": 8.0},
    {"id": 5, "name": "biscuits", "unit": "pkt", "price": 10.0,  "stock": 15.0},
]


# ===========================================================================
# Unit tests — rules.py functions only (no DB, no HTTP)
# ===========================================================================

class TestParseNumber:
    """parse_number converts numeric strings AND word-based numbers."""

    def test_plain_integer(self):
        from rules import parse_number
        assert parse_number("5") == 5.0

    def test_plain_float(self):
        from rules import parse_number
        assert parse_number("2.5") == 2.5

    def test_word_ek(self):
        from rules import parse_number
        assert parse_number("ek") == 1.0

    def test_word_paanch(self):
        from rules import parse_number
        assert parse_number("paanch") == 5.0

    def test_word_half(self):
        from rules import parse_number
        assert parse_number("half") == 0.5

    def test_phrase_do_sau(self):
        from rules import parse_number
        assert parse_number("do sau") == 200.0

    def test_phrase_paanch_sau(self):
        from rules import parse_number
        assert parse_number("paanch sau") == 500.0

    def test_unknown_returns_none(self):
        from rules import parse_number
        assert parse_number("xyz") is None

    def test_ondu(self):
        from rules import parse_number
        assert parse_number("ondu") == 1.0

    def test_eradu(self):
        from rules import parse_number
        assert parse_number("eradu") == 2.0


class TestNormaliseStatus:
    """normalise_status maps synonyms to 'baaki' or 'paid'."""

    def test_baaki(self):
        from rules import normalise_status
        assert normalise_status("baaki") == "baaki"

    def test_udhaar(self):
        from rules import normalise_status
        assert normalise_status("udhaar") == "baaki"

    def test_due(self):
        from rules import normalise_status
        assert normalise_status("due") == "baaki"

    def test_paid(self):
        from rules import normalise_status
        assert normalise_status("paid") == "paid"

    def test_upi(self):
        from rules import normalise_status
        assert normalise_status("upi") == "paid"

    def test_cash(self):
        from rules import normalise_status
        assert normalise_status("cash") == "paid"

    def test_unknown(self):
        from rules import normalise_status
        assert normalise_status("dunno") is None


class TestItemAliases:
    """canonicalise_item + alias table maps regional words to product names."""

    def test_chawal_to_rice(self):
        from rules import canonicalise_item
        names = [p["name"] for p in PRODUCTS]
        assert canonicalise_item("chawal", names) == "rice"

    def test_cheeni_to_sugar(self):
        from rules import canonicalise_item
        names = [p["name"] for p in PRODUCTS]
        assert canonicalise_item("cheeni", names) == "sugar"

    def test_akki_to_rice(self):
        from rules import canonicalise_item
        names = [p["name"] for p in PRODUCTS]
        assert canonicalise_item("akki", names) == "rice"

    def test_chai_to_tea(self):
        from rules import canonicalise_item
        names = [p["name"] for p in PRODUCTS]
        assert canonicalise_item("chai", names) == "tea"

    def test_no_alias_passthrough(self):
        from rules import canonicalise_item
        names = [p["name"] for p in PRODUCTS]
        assert canonicalise_item("atta", names) == "atta"


class TestMatchName:
    """match_name does case-insensitive exact + difflib fuzzy matching."""

    def test_exact_match(self):
        from rules import match_name
        names = [c["name"] for c in CUSTOMERS]
        result = match_name("Ramesh", names)
        assert result["exact"] == "Ramesh"
        assert result["matched"] == "Ramesh"

    def test_case_insensitive(self):
        from rules import match_name
        names = [c["name"] for c in CUSTOMERS]
        result = match_name("ramesh", names)
        assert result["exact"] == "Ramesh"

    def test_close_match_on_typo(self):
        """'Ramsh' is close enough to 'Ramesh' for difflib at cutoff 0.7."""
        from rules import match_name
        names = [c["name"] for c in CUSTOMERS]
        result = match_name("Ramsh", names)
        # No exact match, but 'Ramesh' should be in the close list.
        assert result["exact"] is None
        assert "Ramesh" in result["close"]

    def test_no_match_at_all(self):
        from rules import match_name
        names = [c["name"] for c in CUSTOMERS]
        result = match_name("Zxywqr", names)
        assert result["exact"] is None
        assert result["close"] == []
        assert result["matched"] is None


# ===========================================================================
# Validation unit tests (validate_draft, no DB)
# ===========================================================================

class TestValidateDraft:
    """validate_draft returns the first issue or None for a complete draft."""

    def _sale(self, **overrides) -> dict:
        """Return a fully valid sale draft, with optional field overrides."""
        base = {
            "intent":   "sale",
            "customer": "Ramesh",
            "item":     "rice",
            "qty":      2.0,
            "unit":     "kg",
            "amount":   160.0,
            "status":   "paid",
        }
        base.update(overrides)
        return base

    def test_valid_sale_returns_none(self):
        from rules import validate_draft
        issue = validate_draft(self._sale(), CUSTOMERS, PRODUCTS)
        assert issue is None

    def test_missing_customer_asks_which_customer(self):
        from rules import validate_draft
        draft = self._sale(customer=None)
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert issue["field"] == "customer"
        assert "Which customer" in issue["question"]
        # Options should include all known customer names.
        assert "Ramesh" in issue["options"]

    def test_misspelled_customer_asks_did_you_mean(self):
        """
        'Ramsh' is close to 'Ramesh'; validator should ask 'Did you mean Ramesh?'
        """
        from rules import validate_draft
        draft = self._sale(customer="Ramsh")
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert issue["field"] == "customer"
        assert "Did you mean" in issue["question"]
        assert "Ramesh" in issue["question"]

    def test_missing_item_asks_which_item(self):
        from rules import validate_draft
        draft = self._sale(item=None)
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert issue["field"] == "item"

    def test_missing_qty_asks_question(self):
        from rules import validate_draft
        draft = self._sale(qty=None, amount=None)
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert issue["field"] == "qty"

    def test_missing_status_asks_paid_or_baaki(self):
        from rules import validate_draft
        draft = self._sale(status=None)
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert issue["field"] == "status"
        assert "paid" in issue["options"]
        assert "baaki" in issue["options"]

    def test_amount_mismatch_asks_which_is_right(self):
        """
        2 kg rice at ₹80 = ₹160. Giving amount=300 is >25% off; should ask.
        """
        from rules import validate_draft
        draft = self._sale(qty=2.0, amount=300.0)
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert issue["field"] == "amount"
        # Both the given amount and the computed amount should be in options.
        assert "300.0" in issue["options"] or "300" in " ".join(str(o) for o in issue["options"])

    def test_no_mismatch_within_25_percent(self):
        """
        ₹170 is within 25% of ₹160 (6.25%), so no mismatch issue should be raised.
        """
        from rules import validate_draft
        draft = self._sale(qty=2.0, amount=170.0)
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is None

    def test_oversold_stock_asks_record_anyway(self):
        """
        Tea has 8 units; asking for 10 should trigger the low-stock question.
        """
        from rules import validate_draft
        draft = self._sale(item="tea", qty=10.0, amount=3000.0)
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert "Record anyway" in issue["question"]

    def test_overpayment_asks_before_saving(self):
        """
        Ramesh owes 400; a payment of 600 should trigger a warning question.
        """
        from rules import validate_draft
        draft = {
            "intent":   "payment",
            "customer": "Ramesh",
            "item":     None,
            "qty":      None,
            "unit":     None,
            "amount":   600.0,
            "status":   None,
        }
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is not None
        assert "600" in issue["question"] or "balance" in issue["question"].lower()

    def test_payment_within_balance_no_issue(self):
        """Payment of ₹400 equals Ramesh's balance exactly — should be fine."""
        from rules import validate_draft
        draft = {
            "intent":   "payment",
            "customer": "Ramesh",
            "item":     None,
            "qty":      None,
            "unit":     None,
            "amount":   400.0,
            "status":   None,
        }
        issue = validate_draft(draft, CUSTOMERS, PRODUCTS)
        assert issue is None


# ===========================================================================
# Integration tests — HTTP via FastAPI TestClient with an in-memory SQLite DB
# ===========================================================================

@pytest.fixture(scope="module")
def client():
    """
    Set up a TestClient against the FastAPI app using a temporary SQLite file.
    The 'module' scope means the DB is shared across all integration tests
    in this class (order matters for the balance / stock mutation tests).

    Auth tables are also initialised so the demo account (demo/demo1234) is
    seeded and integration tests can obtain a valid Bearer token.
    """
    import db as db_module
    import db_auth as db_auth_module
    from fastapi.testclient import TestClient
    from main import app

    # Point the DB at a temp file so tests never touch a real database.
    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as f:
        tmp_path = f.name

    db_module.DB_PATH = tmp_path
    db_module.init_db()
    db_auth_module.init_auth_tables()   # seeds demo/demo1234 owner account

    with TestClient(app) as c:
        yield c

    os.unlink(tmp_path)


@pytest.fixture(scope="module")
def auth_token(client):
    """
    Log in as the seeded demo owner once per module and return the Bearer token.
    All integration tests that call protected endpoints share this token.
    """
    resp = client.post(
        "/api/auth/login",
        json={"username": "demo", "password": "demo1234"},
    )
    assert resp.status_code == 200, f"Login failed during test setup: {resp.text}"
    return resp.json()["token"]


class TestInterpretDoesNotWrite:
    """
    /api/interpret must NEVER change customers, products, or transactions.
    It may only append to voice_logs (which we don't check here — it's internal).
    """

    def test_interpret_does_not_change_balance(self, client, auth_token):
        """
        Posting a sale transcript to /api/interpret should NOT alter any balance.
        We read balances before and after the call and assert:
          1. The endpoint returns HTTP 200 (authenticated call accepted).
          2. No customer balance changed (interpret is read-only for shop data).
        """
        import db as db_module

        before = {c["name"]: c["balance"] for c in db_module.get_all_customers()}

        # Post a realistic sale command with a valid Bearer token.
        resp = client.post(
            "/api/interpret",
            json={"text": "Ramesh ko 2 kg rice diya baaki"},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 200, (
            f"/api/interpret must return 200 for an authenticated request, "
            f"got {resp.status_code}: {resp.text}"
        )

        after = {c["name"]: c["balance"] for c in db_module.get_all_customers()}
        assert before == after, (
            "/api/interpret must not modify customer balances"
        )

    def test_interpret_does_not_change_stock(self, client, auth_token):
        """Similarly, stock must not be deducted by /api/interpret.
        Also asserts the endpoint returns HTTP 200 for an authenticated request.
        """
        import db as db_module

        before = {p["name"]: p["stock"] for p in db_module.get_all_products()}

        resp = client.post(
            "/api/interpret",
            json={"text": "Suresh ne 5 kg sugar liya paid"},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 200, (
            f"/api/interpret must return 200 for an authenticated request, "
            f"got {resp.status_code}: {resp.text}"
        )

        after = {p["name"]: p["stock"] for p in db_module.get_all_products()}
        assert before == after, (
            "/api/interpret must not modify product stock"
        )


class TestConfirmChangesDB:
    """
    /api/confirm must atomically update stock and balance.
    """

    def test_confirm_sale_baaki_increases_balance_and_decreases_stock(
        self, client, auth_token
    ):
        """
        Confirm a 'sale + baaki' draft:
          • rice stock should decrease by qty.
          • Ramesh's balance should increase by amount.
        """
        import db as db_module

        before_cust = db_module.get_customer_by_name("Ramesh")
        before_prod = db_module.get_product_by_name("rice")

        draft = {
            "intent":   "sale",
            "customer": "Ramesh",
            "item":     "rice",
            "qty":      2.0,
            "unit":     "kg",
            "amount":   160.0,
            "status":   "baaki",
        }
        resp = client.post(
            "/api/confirm",
            json={"draft": draft},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 200
        data = resp.json()
        assert data["kind"] == "saved"

        after_cust = db_module.get_customer_by_name("Ramesh")
        after_prod = db_module.get_product_by_name("rice")

        assert after_prod["stock"] == before_prod["stock"] - 2.0, (
            "Stock must decrease by qty after a sale"
        )
        assert after_cust["balance"] == before_cust["balance"] + 160.0, (
            "Balance must increase by amount for a baaki sale"
        )

    def test_confirm_payment_decreases_balance(self, client, auth_token):
        """A payment draft must reduce the customer's balance."""
        import db as db_module

        # Get the balance after the previous test (which added 160).
        before = db_module.get_customer_by_name("Ramesh")

        draft = {
            "intent":   "payment",
            "customer": "Ramesh",
            "item":     None,
            "qty":      None,
            "unit":     None,
            "amount":   100.0,
            "status":   None,
        }
        resp = client.post(
            "/api/confirm",
            json={"draft": draft},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 200

        after = db_module.get_customer_by_name("Ramesh")
        assert after["balance"] == before["balance"] - 100.0, (
            "Balance must decrease by amount after a payment"
        )

    def test_confirm_sale_paid_does_not_change_balance(self, client, auth_token):
        """A 'paid' sale should deduct stock but NOT change the balance."""
        import db as db_module

        before_cust = db_module.get_customer_by_name("Suresh")
        before_prod = db_module.get_product_by_name("sugar")

        draft = {
            "intent":   "sale",
            "customer": "Suresh",
            "item":     "sugar",
            "qty":      1.0,
            "unit":     "kg",
            "amount":   45.0,
            "status":   "paid",
        }
        resp = client.post(
            "/api/confirm",
            json={"draft": draft},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 200

        after_cust = db_module.get_customer_by_name("Suresh")
        after_prod = db_module.get_product_by_name("sugar")

        assert after_prod["stock"] == before_prod["stock"] - 1.0
        # Paid sale must NOT affect balance.
        assert after_cust["balance"] == before_cust["balance"], (
            "A paid sale must not change the customer's balance"
        )


class TestConfirmRejectsIncompleteDraft:
    """
    /api/confirm must reject drafts that are still missing required fields.
    """

    def test_reject_draft_missing_status(self, client, auth_token):
        """A sale draft with no status should be rejected with HTTP 422."""
        draft = {
            "intent":   "sale",
            "customer": "Priya",
            "item":     "biscuits",
            "qty":      3.0,
            "unit":     "pkt",
            "amount":   30.0,
            "status":   None,   # ← missing!
        }
        resp = client.post(
            "/api/confirm",
            json={"draft": draft},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 422, (
            "/api/confirm must return 422 when status is missing"
        )

    def test_reject_draft_missing_customer(self, client, auth_token):
        """A draft with no customer must also be rejected."""
        draft = {
            "intent":   "sale",
            "customer": None,
            "item":     "rice",
            "qty":      1.0,
            "unit":     "kg",
            "amount":   80.0,
            "status":   "paid",
        }
        resp = client.post(
            "/api/confirm",
            json={"draft": draft},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 422

    def test_reject_draft_missing_amount(self, client, auth_token):
        """A draft with no amount must be rejected."""
        draft = {
            "intent":   "payment",
            "customer": "Lakshmi",
            "item":     None,
            "qty":      None,
            "unit":     None,
            "amount":   None,   # ← missing!
            "status":   None,
        }
        resp = client.post(
            "/api/confirm",
            json={"draft": draft},
            headers={"Authorization": f"Bearer {auth_token}"},
        )
        assert resp.status_code == 422
