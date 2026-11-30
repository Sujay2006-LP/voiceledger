"""
tests/test_security_fixes.py — Regression tests for Phase-2 security fixes
===========================================================================
Covers:
  F-07  Integration tests use the fixture's actual user_id (not hardcoded 1).
  F-10  db._ensure_column rejects unlisted table or column names.
  F-11  db_auth.upsert_settings only updates columns in its allowlist.
  F-13  /api/reset requires {confirm: true} in the body.
  F-14  Deleting a customer removes all related transactions atomically.
"""

import os
import sys
import tempfile

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))


# ---------------------------------------------------------------------------
# Shared auth fixture (isolated temp DB, demo owner login)
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def auth_client():
    """
    Spin up a fresh in-memory (temp-file) TestClient logged in as demo owner.
    Stores:
      .headers    — auth headers dict
      .user_id    — the demo owner's actual DB user_id  (F-07)
    """
    import db as db_module
    import db_auth as db_auth_module
    from fastapi.testclient import TestClient
    from main import app

    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as f:
        tmp_path = f.name

    db_module.DB_PATH = tmp_path
    db_module.init_db()
    db_auth_module.init_auth_tables()

    with TestClient(app) as c:
        resp  = c.post("/api/auth/login",
                       json={"username": "demo", "password": "demo1234"})
        token = resp.json()["token"]
        headers = {"Authorization": f"Bearer {token}"}
        me    = c.get("/api/auth/me", headers=headers).json()
        c._auth_headers = headers
        c._user_id      = me["id"]   # F-07: actual id, never assume == 1
        yield c

    os.unlink(tmp_path)


# ===========================================================================
# F-10 — _ensure_column allowlist
# ===========================================================================

class TestEnsureColumnAllowlist:
    """db._ensure_column must reject non-allowlisted tables and columns."""

    def _fresh_conn(self):
        """Return a connection to a temporary in-memory SQLite DB."""
        import sqlite3
        conn = sqlite3.connect(":memory:")
        conn.row_factory = sqlite3.Row
        return conn

    def test_rejects_unlisted_table(self):
        from db import _ensure_column
        conn = self._fresh_conn()
        with pytest.raises(ValueError, match="table"):
            _ensure_column(conn, "arbitrary_table", "user_id", "INTEGER NOT NULL DEFAULT 1")
        conn.close()

    def test_rejects_unlisted_column(self):
        from db import _ensure_column
        conn = self._fresh_conn()
        with pytest.raises(ValueError, match="column"):
            _ensure_column(conn, "customers", "injected_col", "TEXT")
        conn.close()

    def test_accepts_allowed_table_and_column(self):
        """Should NOT raise for a known-good (table, column) pair."""
        import sqlite3
        from db import _ensure_column

        conn = sqlite3.connect(":memory:")
        conn.row_factory = sqlite3.Row
        # Create the customers table without user_id first.
        conn.execute(
            "CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT NOT NULL)"
        )
        # _ensure_column should add user_id without raising.
        _ensure_column(conn, "customers", "user_id", "INTEGER NOT NULL DEFAULT 1")
        cols = [r["name"] for r in conn.execute("PRAGMA table_info(customers)").fetchall()]
        assert "user_id" in cols
        conn.close()

    def test_sql_injection_in_table_param_is_blocked(self):
        """A SQL-injection attempt via the table parameter must raise ValueError."""
        from db import _ensure_column
        conn = self._fresh_conn()
        with pytest.raises(ValueError, match="table"):
            _ensure_column(conn, "customers; DROP TABLE customers--", "user_id", "INTEGER")
        conn.close()

    def test_sql_injection_in_column_param_is_blocked(self):
        """A SQL-injection attempt via the column parameter must raise ValueError."""
        from db import _ensure_column
        conn = self._fresh_conn()
        with pytest.raises(ValueError, match="column"):
            _ensure_column(conn, "customers", "x) INTEGER; DROP TABLE customers--", "INTEGER")
        conn.close()


# ===========================================================================
# F-11 — upsert_settings allowlist
# ===========================================================================

class TestUpsertSettingsAllowlist:
    """upsert_settings must only update columns in its built-in allowlist."""

    def test_unknown_key_is_silently_ignored(self, auth_client):
        """Passing an unknown key should not raise and must not add columns."""
        import db_auth as db_auth_module

        uid = auth_client._user_id
        # Pass a benign unknown key — should not crash.
        result = db_auth_module.upsert_settings(uid, injected_col="evil")
        # 'injected_col' must not appear in the returned dict.
        assert "injected_col" not in result

    def test_known_key_is_updated(self, auth_client):
        """A valid key (theme) must actually be persisted."""
        import db_auth as db_auth_module

        uid = auth_client._user_id
        result = db_auth_module.upsert_settings(uid, theme="dark")
        assert result["theme"] == "dark"

    def test_mixed_keys_only_updates_allowed(self, auth_client):
        """With mixed keys, only the allowed ones should update."""
        import db_auth as db_auth_module

        uid = auth_client._user_id
        result = db_auth_module.upsert_settings(uid, language="hi", bad_key="x")
        assert result["language"] == "hi"
        assert "bad_key" not in result


# ===========================================================================
# F-13 — /api/reset confirmation safeguard
# ===========================================================================

class TestResetConfirmationSafeguard:
    """POST /api/reset must refuse requests that do not pass confirm=true."""

    def test_reset_without_body_returns_422(self, auth_client):
        """/api/reset with no body at all should return 422 (Pydantic validation)."""
        resp = auth_client.post("/api/reset", headers=auth_client._auth_headers)
        assert resp.status_code in (400, 422), (
            f"Expected 400 or 422 without body, got {resp.status_code}"
        )

    def test_reset_with_confirm_false_returns_400(self, auth_client):
        """confirm=false must be rejected with HTTP 400."""
        resp = auth_client.post(
            "/api/reset",
            json={"confirm": False},
            headers=auth_client._auth_headers,
        )
        assert resp.status_code == 400
        assert "confirm" in resp.json()["detail"].lower()

    def test_reset_with_confirm_true_succeeds(self, auth_client):
        """confirm=true must actually execute the reset and return 200."""
        resp = auth_client.post(
            "/api/reset",
            json={"confirm": True},
            headers=auth_client._auth_headers,
        )
        assert resp.status_code == 200
        assert resp.json()["kind"] == "reset"

    def test_reset_requires_owner_role(self, auth_client):
        """
        Staff users must not be able to reset — this test verifies that
        a non-owner token is rejected with 403.
        """
        import db_auth as db_auth_module
        import auth as auth_module
        from fastapi.testclient import TestClient
        from main import app

        # Create a staff user in the same DB.
        pw_hash, salt = auth_module.hash_password("staffpass")
        db_auth_module.create_user(
            username="staff_reset_test",
            name="Staff User",
            role="staff",
            password_hash=pw_hash,
            salt=salt,
        )

        with TestClient(app) as c:
            resp  = c.post("/api/auth/login",
                           json={"username": "staff_reset_test", "password": "staffpass"})
            token = resp.json()["token"]
            staff_headers = {"Authorization": f"Bearer {token}"}
            reset_resp = c.post(
                "/api/reset",
                json={"confirm": True},
                headers=staff_headers,
            )
        assert reset_resp.status_code == 403


# ===========================================================================
# F-14 — Customer deletion atomicity and regression tests
# ===========================================================================

class TestCustomerDeletionAtomicity:
    """
    DELETE /api/customers/{id} must:
      1. Remove the customer row.
      2. Remove all related transactions atomically (no orphaned rows).
      3. Return 404 for a customer belonging to another user.
    """

    def test_delete_removes_customer_and_transactions(self, auth_client):
        """Creating a customer, adding a transaction, then deleting removes both."""
        import db as db_module

        uid = auth_client._user_id

        # Create a fresh customer so we don't disturb seed data.
        resp = auth_client.post(
            "/api/customers",
            json={"name": "DeleteMe", "balance": 0.0},
            headers=auth_client._auth_headers,
        )
        assert resp.status_code == 201
        cid = resp.json()["id"]

        # Add a transaction for that customer directly via db layer.
        import sqlite3
        with db_module.get_conn() as conn:
            conn.execute(
                "INSERT INTO transactions (user_id, kind, customer_id, amount, status) "
                "VALUES (?, 'payment', ?, 50.0, 'paid')",
                (uid, cid),
            )

        # Confirm the transaction exists before deletion.
        with db_module.get_conn() as conn:
            count_before = conn.execute(
                "SELECT COUNT(*) FROM transactions WHERE customer_id = ? AND user_id = ?",
                (cid, uid),
            ).fetchone()[0]
        assert count_before == 1, "Setup: transaction should exist before delete"

        # Delete the customer.
        del_resp = auth_client.delete(
            f"/api/customers/{cid}",
            headers=auth_client._auth_headers,
        )
        assert del_resp.status_code == 200

        # Customer must be gone.
        assert db_module.get_customer_by_id(cid, uid) is None, (
            "Customer must be removed after deletion"
        )

        # Transactions must be gone too (no orphans).
        with db_module.get_conn() as conn:
            count_after = conn.execute(
                "SELECT COUNT(*) FROM transactions WHERE customer_id = ? AND user_id = ?",
                (cid, uid),
            ).fetchone()[0]
        assert count_after == 0, (
            "All transactions for deleted customer must be removed (no orphaned rows)"
        )

    def test_delete_customer_not_found_returns_404(self, auth_client):
        """Deleting a non-existent customer ID must return 404."""
        resp = auth_client.delete(
            "/api/customers/999999",
            headers=auth_client._auth_headers,
        )
        assert resp.status_code == 404

    def test_delete_customer_isolation(self, auth_client):
        """
        A customer owned by user A must not be deletable via user B's token.
        We simulate this by checking that a second user cannot see/delete
        a customer whose user_id doesn't match.
        """
        import db as db_module
        import db_auth as db_auth_module
        import auth as auth_module
        from fastapi.testclient import TestClient
        from main import app

        # Create a second owner user in the same temp DB.
        pw_hash, salt = auth_module.hash_password("pass2")
        db_auth_module.create_user(
            username="owner2_del_test",
            name="Owner 2",
            role="owner",
            password_hash=pw_hash,
            salt=salt,
        )

        uid = auth_client._user_id

        # Create a customer for the demo owner.
        resp = auth_client.post(
            "/api/customers",
            json={"name": "OwnerOneCustomer", "balance": 0.0},
            headers=auth_client._auth_headers,
        )
        assert resp.status_code == 201
        cid = resp.json()["id"]

        with TestClient(app) as c2:
            login2 = c2.post("/api/auth/login",
                             json={"username": "owner2_del_test", "password": "pass2"})
            token2 = login2.json()["token"]
            h2 = {"Authorization": f"Bearer {token2}"}
            del_resp = c2.delete(f"/api/customers/{cid}", headers=h2)
        # Must be 404 — user 2 cannot see user 1's customer.
        assert del_resp.status_code == 404, (
            "Cross-user deletion must return 404, not 200/403"
        )

        # Verify the customer still exists for the original owner.
        assert db_module.get_customer_by_id(cid, uid) is not None, (
            "Original owner's customer must NOT be deleted by another user"
        )
