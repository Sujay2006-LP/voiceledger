"""
tests/test_confirm_validation.py
=================================
Regression tests for the two critical validation rules in POST /api/confirm:

  Bug 1 — Amount must be > 0
      • amount == 0   → 422
      • amount < 0    → 422
      • amount > 0    → 200 (valid)

  Bug 2 — Sale quantity must be > 0
      • qty == 0      → 422
      • qty < 0       → 422
      • qty > 0       → 200 (valid)

Side-effect assertions:
  • A rejected request must NOT modify customer balances.
  • A rejected request must NOT modify product stock.
  • A rejected request must NOT insert a transaction row.

All tests use a fresh temporary SQLite database and authenticate as the demo owner.
"""

import os
import sys
import tempfile

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))


# ---------------------------------------------------------------------------
# Shared fixture — isolated temp DB + authenticated TestClient
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def client():
    """
    Spin up a TestClient with a fresh temp DB and return an augmented client
    that carries the demo-owner Bearer token in `client._auth_headers`.
    """
    import db as db_module
    import db_auth as db_auth_module
    from fastapi.testclient import TestClient
    from main import app

    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as f:
        tmp_path = f.name

    db_module.DB_PATH = tmp_path
    db_module.init_db()
    db_auth_module.init_auth_tables()   # seeds demo/demo1234 owner

    with TestClient(app) as c:
        resp  = c.post("/api/auth/login",
                       json={"username": "demo", "password": "demo1234"})
        token = resp.json()["token"]
        c._auth_headers = {"Authorization": f"Bearer {token}"}
        yield c

    os.unlink(tmp_path)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _sale_draft(**overrides) -> dict:
    """Return a fully-valid sale draft; callers may override specific fields."""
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


def _payment_draft(**overrides) -> dict:
    """Return a fully-valid payment draft; callers may override specific fields."""
    base = {
        "intent":   "payment",
        "customer": "Ramesh",
        "item":     None,
        "qty":      None,
        "unit":     None,
        "amount":   100.0,
        "status":   None,
    }
    base.update(overrides)
    return base


def _snapshot(db_module) -> dict:
    """Capture a snapshot of balances, stock and transaction count."""
    customers = db_module.get_all_customers()
    products  = db_module.get_all_products()
    txns      = db_module.get_recent_transactions(n=1000)
    return {
        "balances":    {c["name"]: c["balance"] for c in customers},
        "stock":       {p["name"]: p["stock"]   for p in products},
        "txn_count":   len(txns),
    }


# ===========================================================================
# Bug 1 — amount must be > 0
# ===========================================================================

class TestAmountValidation:
    """POST /api/confirm must reject amount <= 0 with HTTP 422."""

    def test_zero_amount_sale_returns_422(self, client):
        resp = client.post(
            "/api/confirm",
            json={"draft": _sale_draft(amount=0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 422, (
            f"amount=0 for a sale should return 422, got {resp.status_code}"
        )

    def test_negative_amount_sale_returns_422(self, client):
        resp = client.post(
            "/api/confirm",
            json={"draft": _sale_draft(amount=-50.0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 422, (
            f"amount=-50 for a sale should return 422, got {resp.status_code}"
        )

    def test_zero_amount_payment_returns_422(self, client):
        resp = client.post(
            "/api/confirm",
            json={"draft": _payment_draft(amount=0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 422, (
            f"amount=0 for a payment should return 422, got {resp.status_code}"
        )

    def test_negative_amount_payment_returns_422(self, client):
        resp = client.post(
            "/api/confirm",
            json={"draft": _payment_draft(amount=-1.0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 422, (
            f"amount=-1 for a payment should return 422, got {resp.status_code}"
        )

    def test_positive_amount_sale_succeeds(self, client):
        """A valid positive amount should return 200 (regression guard)."""
        resp = client.post(
            "/api/confirm",
            json={"draft": _sale_draft(amount=160.0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 200, (
            f"Valid amount=160 should succeed, got {resp.status_code}: {resp.text}"
        )

    def test_positive_amount_payment_succeeds(self, client):
        """A valid positive payment amount should return 200 (regression guard)."""
        resp = client.post(
            "/api/confirm",
            json={"draft": _payment_draft(amount=50.0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 200, (
            f"Valid payment amount=50 should succeed, got {resp.status_code}: {resp.text}"
        )


# ===========================================================================
# Bug 2 — sale qty must be > 0
# ===========================================================================

class TestQtyValidation:
    """POST /api/confirm must reject sale qty <= 0 with HTTP 422."""

    def test_zero_qty_sale_returns_422(self, client):
        resp = client.post(
            "/api/confirm",
            json={"draft": _sale_draft(qty=0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 422, (
            f"qty=0 for a sale should return 422, got {resp.status_code}"
        )

    def test_negative_qty_sale_returns_422(self, client):
        resp = client.post(
            "/api/confirm",
            json={"draft": _sale_draft(qty=-3.0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 422, (
            f"qty=-3 for a sale should return 422, got {resp.status_code}"
        )

    def test_positive_qty_sale_succeeds(self, client):
        """A valid positive qty sale should return 200 (regression guard)."""
        resp = client.post(
            "/api/confirm",
            json={"draft": _sale_draft(qty=1.0, amount=80.0)},
            headers=client._auth_headers,
        )
        assert resp.status_code == 200, (
            f"Valid qty=1 should succeed, got {resp.status_code}: {resp.text}"
        )


# ===========================================================================
# Side-effect assertions — invalid requests must leave DB unchanged
# ===========================================================================

class TestInvalidRequestsLeaveDBUnchanged:
    """
    Rejected /api/confirm calls must NOT modify balances, stock, or transactions.
    """

    def test_zero_amount_does_not_change_balance(self, client):
        import db as db_module
        snap_before = _snapshot(db_module)

        client.post(
            "/api/confirm",
            json={"draft": _sale_draft(amount=0, status="baaki")},
            headers=client._auth_headers,
        )

        snap_after = _snapshot(db_module)
        assert snap_after["balances"] == snap_before["balances"], (
            "A rejected request (amount=0) must not modify customer balances"
        )

    def test_zero_amount_does_not_change_stock(self, client):
        import db as db_module
        snap_before = _snapshot(db_module)

        client.post(
            "/api/confirm",
            json={"draft": _sale_draft(amount=0)},
            headers=client._auth_headers,
        )

        snap_after = _snapshot(db_module)
        assert snap_after["stock"] == snap_before["stock"], (
            "A rejected request (amount=0) must not modify product stock"
        )

    def test_zero_amount_does_not_insert_transaction(self, client):
        import db as db_module
        snap_before = _snapshot(db_module)

        client.post(
            "/api/confirm",
            json={"draft": _sale_draft(amount=0)},
            headers=client._auth_headers,
        )

        snap_after = _snapshot(db_module)
        assert snap_after["txn_count"] == snap_before["txn_count"], (
            "A rejected request (amount=0) must not insert a transaction"
        )

    def test_negative_amount_does_not_change_balance(self, client):
        import db as db_module
        snap_before = _snapshot(db_module)

        client.post(
            "/api/confirm",
            json={"draft": _payment_draft(amount=-200.0)},
            headers=client._auth_headers,
        )

        snap_after = _snapshot(db_module)
        assert snap_after["balances"] == snap_before["balances"], (
            "A rejected request (amount=-200) must not modify customer balances"
        )

    def test_zero_qty_does_not_change_stock(self, client):
        import db as db_module
        snap_before = _snapshot(db_module)

        client.post(
            "/api/confirm",
            json={"draft": _sale_draft(qty=0)},
            headers=client._auth_headers,
        )

        snap_after = _snapshot(db_module)
        assert snap_after["stock"] == snap_before["stock"], (
            "A rejected request (qty=0) must not modify product stock"
        )

    def test_negative_qty_does_not_insert_transaction(self, client):
        import db as db_module
        snap_before = _snapshot(db_module)

        client.post(
            "/api/confirm",
            json={"draft": _sale_draft(qty=-5.0)},
            headers=client._auth_headers,
        )

        snap_after = _snapshot(db_module)
        assert snap_after["txn_count"] == snap_before["txn_count"], (
            "A rejected request (qty=-5) must not insert a transaction"
        )

    def test_negative_qty_does_not_change_balance(self, client):
        import db as db_module
        snap_before = _snapshot(db_module)

        client.post(
            "/api/confirm",
            json={"draft": _sale_draft(qty=-5.0, status="baaki")},
            headers=client._auth_headers,
        )

        snap_after = _snapshot(db_module)
        assert snap_after["balances"] == snap_before["balances"], (
            "A rejected request (qty=-5, baaki) must not modify customer balances"
        )
