"""
tests/test_product_customer_validation.py
==========================================
Regression tests for Phase 2 Task 2 — Product and Customer Validation.

Finding  | Rule tested
---------|------------------------------------------------------------
F-03     | Product price must be > 0 (create and update)
F-04     | Customer starting balance must be >= 0
F-08     | Product name and unit must not be empty strings on update
F-09     | Duplicate customer name on update → 409, not 500

Each invalid case asserts the correct HTTP status code AND verifies that
the database was not modified (balance / stock / row unchanged).

All tests run against a fresh temporary SQLite database.
Authentication uses the demo owner account (demo/demo1234).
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
def env():
    """
    Spin up a TestClient with a fresh temp DB.
    Yields a dict with:
        client  — TestClient instance
        owner   — Authorization header dict for the demo owner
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
        owner_headers = {"Authorization": f"Bearer {token}"}
        # A-10: capture the real user_id instead of assuming id=1.
        me = c.get("/api/auth/me", headers=owner_headers).json()
        yield {
            "client":  c,
            "owner":   owner_headers,
            "user_id": me["id"],
        }

    os.unlink(tmp_path)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _create_customer(env, name: str, balance: float = 0.0) -> int:
    """Create a customer and return its id. Asserts 201."""
    r = env["client"].post(
        "/api/customers",
        json={"name": name, "balance": balance},
        headers=env["owner"],
    )
    assert r.status_code == 201, f"Expected 201, got {r.status_code}: {r.text}"
    return r.json()["id"]


def _create_product(env, name: str, unit: str = "kg",
                    price: float = 10.0, stock: float = 5.0) -> int:
    """Create a product and return its id. Asserts 201."""
    r = env["client"].post(
        "/api/products",
        json={"name": name, "unit": unit, "price": price, "stock": stock},
        headers=env["owner"],
    )
    assert r.status_code == 201, f"Expected 201, got {r.status_code}: {r.text}"
    return r.json()["id"]


def _get_product(env, pid: int) -> dict:
    """Fetch the product list and return the row with the matching id."""
    r = env["client"].get("/api/products", headers=env["owner"])
    for p in r.json():
        if p["id"] == pid:
            return p
    return {}


def _get_customer(env, cid: int) -> dict:
    """Fetch the customer list and return the row with the matching id."""
    r = env["client"].get("/api/customers", headers=env["owner"])
    for c in r.json():
        if c["id"] == cid:
            return c
    return {}


# ===========================================================================
# F-03 — Product price must be > 0
# ===========================================================================

class TestProductPriceValidation:
    """POST /api/products and PUT /api/products/{id} must reject price <= 0."""

    # --- create ---

    def test_create_zero_price_returns_422(self, env):
        resp = env["client"].post(
            "/api/products",
            json={"name": "zeroproduct", "unit": "kg", "price": 0, "stock": 10.0},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"price=0 on create should return 422, got {resp.status_code}"
        )

    def test_create_negative_price_returns_422(self, env):
        resp = env["client"].post(
            "/api/products",
            json={"name": "negproduct", "unit": "kg", "price": -5.0, "stock": 10.0},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"price=-5 on create should return 422, got {resp.status_code}"
        )

    def test_create_positive_price_succeeds(self, env):
        resp = env["client"].post(
            "/api/products",
            json={"name": "valid_price_product", "unit": "pkt", "price": 0.01, "stock": 0.0},
            headers=env["owner"],
        )
        assert resp.status_code == 201, (
            f"price=0.01 should be accepted, got {resp.status_code}: {resp.text}"
        )

    # --- update ---

    def test_update_zero_price_returns_422(self, env):
        pid = _create_product(env, "upd_zero_price_prod")
        resp = env["client"].put(
            f"/api/products/{pid}",
            json={"price": 0},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"price=0 on update should return 422, got {resp.status_code}"
        )

    def test_update_negative_price_returns_422(self, env):
        pid = _create_product(env, "upd_neg_price_prod")
        resp = env["client"].put(
            f"/api/products/{pid}",
            json={"price": -1.0},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"price=-1 on update should return 422, got {resp.status_code}"
        )

    def test_update_negative_price_does_not_change_stock(self, env):
        """Rejected update must leave the product unchanged."""
        pid = _create_product(env, "unchanged_price_prod", price=50.0, stock=100.0)
        before = _get_product(env, pid)

        env["client"].put(
            f"/api/products/{pid}",
            json={"price": -99.0},
            headers=env["owner"],
        )

        after = _get_product(env, pid)
        assert after["price"] == before["price"], (
            "Rejected update must not change the price"
        )
        assert after["stock"] == before["stock"], (
            "Rejected update must not change the stock"
        )

    def test_update_positive_price_succeeds(self, env):
        pid = _create_product(env, "valid_upd_price_prod", price=10.0)
        resp = env["client"].put(
            f"/api/products/{pid}",
            json={"price": 15.0},
            headers=env["owner"],
        )
        assert resp.status_code == 200, (
            f"price=15 on update should succeed, got {resp.status_code}: {resp.text}"
        )
        assert resp.json()["price"] == 15.0


# ===========================================================================
# F-04 — Customer starting balance must be >= 0
# ===========================================================================

class TestCustomerBalanceValidation:
    """POST /api/customers must reject a negative starting balance."""

    def test_negative_balance_returns_422(self, env):
        resp = env["client"].post(
            "/api/customers",
            json={"name": "NegBalCust", "balance": -1.0},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"balance=-1 should return 422, got {resp.status_code}"
        )

    def test_very_negative_balance_returns_422(self, env):
        resp = env["client"].post(
            "/api/customers",
            json={"name": "NegBalCust2", "balance": -1000.0},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"balance=-1000 should return 422, got {resp.status_code}"
        )

    def test_zero_balance_is_accepted(self, env):
        """Zero starting balance is valid (the default)."""
        resp = env["client"].post(
            "/api/customers",
            json={"name": "ZeroBalCust", "balance": 0.0},
            headers=env["owner"],
        )
        assert resp.status_code == 201, (
            f"balance=0 should be accepted, got {resp.status_code}: {resp.text}"
        )

    def test_positive_balance_is_accepted(self, env):
        """Positive starting balance represents pre-existing credit."""
        resp = env["client"].post(
            "/api/customers",
            json={"name": "PosBalCust", "balance": 250.0},
            headers=env["owner"],
        )
        assert resp.status_code == 201, (
            f"balance=250 should be accepted, got {resp.status_code}: {resp.text}"
        )
        assert resp.json()["balance"] == 250.0

    def test_negative_balance_customer_not_created(self, env):
        """A rejected create must not insert a row."""
        import db as db_module
        uid = env["user_id"]  # A-10: use the fixture's actual user_id
        before_count = len(db_module.get_all_customers(uid))

        env["client"].post(
            "/api/customers",
            json={"name": "GhostCust", "balance": -50.0},
            headers=env["owner"],
        )

        after_count = len(db_module.get_all_customers(uid))
        assert after_count == before_count, (
            "Rejected create (negative balance) must not insert a row"
        )


# ===========================================================================
# F-08 — Empty product name and unit on update must be rejected
# ===========================================================================

class TestProductUpdateEmptyFields:
    """PUT /api/products/{id} must reject empty string name or unit."""

    def test_empty_name_on_update_returns_422(self, env):
        pid = _create_product(env, "emptyname_prod")
        resp = env["client"].put(
            f"/api/products/{pid}",
            json={"name": ""},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"name='' on update should return 422, got {resp.status_code}"
        )

    def test_empty_unit_on_update_returns_422(self, env):
        pid = _create_product(env, "emptyunit_prod")
        resp = env["client"].put(
            f"/api/products/{pid}",
            json={"unit": ""},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"unit='' on update should return 422, got {resp.status_code}"
        )

    def test_empty_name_does_not_change_product(self, env):
        """Rejected update (empty name) must leave the product row unchanged."""
        pid = _create_product(env, "stable_name_prod", unit="litre", price=5.0)
        before = _get_product(env, pid)

        env["client"].put(
            f"/api/products/{pid}",
            json={"name": ""},
            headers=env["owner"],
        )

        after = _get_product(env, pid)
        assert after["name"] == before["name"], (
            "Rejected update must not change the product name"
        )
        assert after["unit"] == before["unit"], (
            "Rejected update must not change the product unit"
        )

    def test_empty_unit_does_not_change_product(self, env):
        """Rejected update (empty unit) must leave the product row unchanged."""
        pid = _create_product(env, "stable_unit_prod", unit="pkt", price=12.0)
        before = _get_product(env, pid)

        env["client"].put(
            f"/api/products/{pid}",
            json={"unit": ""},
            headers=env["owner"],
        )

        after = _get_product(env, pid)
        assert after["unit"] == before["unit"], (
            "Rejected update (empty unit) must not change the unit"
        )

    def test_valid_name_update_succeeds(self, env):
        """Non-empty name on update must still work (regression guard)."""
        pid = _create_product(env, "rename_me_prod")
        resp = env["client"].put(
            f"/api/products/{pid}",
            json={"name": "renamed_prod"},
            headers=env["owner"],
        )
        assert resp.status_code == 200, (
            f"Non-empty name on update should succeed, got {resp.status_code}"
        )
        assert resp.json()["name"] == "renamed_prod"

    def test_valid_unit_update_succeeds(self, env):
        """Non-empty unit on update must still work (regression guard)."""
        pid = _create_product(env, "reunit_me_prod", unit="kg")
        resp = env["client"].put(
            f"/api/products/{pid}",
            json={"unit": "pkt"},
            headers=env["owner"],
        )
        assert resp.status_code == 200, (
            f"Non-empty unit on update should succeed, got {resp.status_code}"
        )
        assert resp.json()["unit"] == "pkt"


# ===========================================================================
# F-09 — Duplicate customer name on update → 409, not 500
# ===========================================================================

class TestCustomerUpdateDuplicateName:
    """PUT /api/customers/{id} must return 409 when renaming to an existing name."""

    def test_rename_to_existing_name_returns_409(self, env):
        """
        Create two customers A and B.  Renaming B to A's name must yield 409.
        """
        cid_a = _create_customer(env, "DupTestA")
        cid_b = _create_customer(env, "DupTestB")

        resp = env["client"].put(
            f"/api/customers/{cid_b}",
            json={"name": "DupTestA"},   # collision with existing customer A
            headers=env["owner"],
        )
        assert resp.status_code == 409, (
            f"Renaming to an existing name should return 409, got {resp.status_code}"
        )

    def test_rename_to_existing_name_does_not_change_either_customer(self, env):
        """The rejected rename must leave both customer rows intact."""
        cid_a = _create_customer(env, "NoDupA")
        cid_b = _create_customer(env, "NoDupB")

        before_a = _get_customer(env, cid_a)
        before_b = _get_customer(env, cid_b)

        env["client"].put(
            f"/api/customers/{cid_b}",
            json={"name": "NoDupA"},
            headers=env["owner"],
        )

        after_a = _get_customer(env, cid_a)
        after_b = _get_customer(env, cid_b)

        assert after_a["name"] == before_a["name"], (
            "The existing customer A must be unchanged after a rejected rename"
        )
        assert after_b["name"] == before_b["name"], (
            "Customer B must keep its original name after a rejected rename"
        )

    def test_rename_to_same_name_succeeds(self, env):
        """
        Renaming a customer to its own current name is a no-op and must
        return 200, not 409 (the duplicate check must exclude the customer itself).
        """
        cid = _create_customer(env, "SelfRename")
        resp = env["client"].put(
            f"/api/customers/{cid}",
            json={"name": "SelfRename"},
            headers=env["owner"],
        )
        assert resp.status_code == 200, (
            f"Renaming to the same name should return 200, got {resp.status_code}: {resp.text}"
        )

    def test_rename_to_unique_name_succeeds(self, env):
        """Normal rename to a fresh name must still return 200 (regression guard)."""
        cid = _create_customer(env, "BeforeRename")
        resp = env["client"].put(
            f"/api/customers/{cid}",
            json={"name": "AfterRename"},
            headers=env["owner"],
        )
        assert resp.status_code == 200, (
            f"Rename to a unique name should return 200, got {resp.status_code}"
        )
        assert resp.json()["name"] == "AfterRename"
