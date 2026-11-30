"""
tests/test_phase3_fixes.py — Regression tests for Phase 3 audit fixes
======================================================================
Covers:
  A-04  settings inputs validated (language/theme enums, wake_name length,
        speech_rate bounds) — invalid values return 422, valid ones succeed.
  A-11  DELETE /api/products/{id} also removes associated transaction rows
        atomically, with no cross-user leakage.
  A-14  PBKDF2_ITERATIONS == 210_000 (NIST SP 800-132 compliant).

A-10 is covered by the fix to test_product_customer_validation.py itself.
"""

import os
import sys
import tempfile

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))


# ---------------------------------------------------------------------------
# Shared fixture — isolated temp DB, demo owner logged in
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def env():
    """
    Fresh temp DB with demo owner.  Yields dict with:
        client  — TestClient
        owner   — Authorization headers
        user_id — real integer id of the demo owner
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
        hdrs  = {"Authorization": f"Bearer {token}"}
        uid   = c.get("/api/auth/me", headers=hdrs).json()["id"]
        yield {"client": c, "owner": hdrs, "user_id": uid}

    os.unlink(tmp_path)


# ===========================================================================
# A-04 — Settings input validation
# ===========================================================================

class TestSettingsValidation:
    """PUT /api/settings must enforce enum constraints and length limits."""

    # --- language ---

    def test_invalid_language_returns_422(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"language": "xyzzy"},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"language='xyzzy' should return 422, got {resp.status_code}"
        )

    def test_valid_language_hi_accepted(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"language": "hi"},
            headers=env["owner"],
        )
        assert resp.status_code == 200
        assert resp.json()["language"] == "hi"

    def test_valid_language_en_accepted(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"language": "en"},
            headers=env["owner"],
        )
        assert resp.status_code == 200
        assert resp.json()["language"] == "en"

    def test_valid_language_kn_accepted(self, env):
        resp = env["client"].put("/api/settings", json={"language": "kn"},
                                 headers=env["owner"])
        assert resp.status_code == 200

    def test_valid_language_ta_accepted(self, env):
        resp = env["client"].put("/api/settings", json={"language": "ta"},
                                 headers=env["owner"])
        assert resp.status_code == 200

    # --- theme ---

    def test_invalid_theme_returns_422(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"theme": "rainbow"},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"theme='rainbow' should return 422, got {resp.status_code}"
        )

    def test_valid_theme_dark_accepted(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"theme": "dark"},
            headers=env["owner"],
        )
        assert resp.status_code == 200
        assert resp.json()["theme"] == "dark"

    def test_valid_theme_light_accepted(self, env):
        resp = env["client"].put("/api/settings", json={"theme": "light"},
                                 headers=env["owner"])
        assert resp.status_code == 200

    def test_valid_theme_system_accepted(self, env):
        resp = env["client"].put("/api/settings", json={"theme": "system"},
                                 headers=env["owner"])
        assert resp.status_code == 200

    def test_valid_theme_high_contrast_accepted(self, env):
        resp = env["client"].put("/api/settings",
                                 json={"theme": "high_contrast"},
                                 headers=env["owner"])
        assert resp.status_code == 200

    # --- wake_name ---

    def test_empty_wake_name_returns_422(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"wake_name": ""},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"wake_name='' should return 422, got {resp.status_code}"
        )

    def test_wake_name_too_long_returns_422(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"wake_name": "A" * 51},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"wake_name with 51 chars should return 422, got {resp.status_code}"
        )

    def test_valid_wake_name_accepted(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"wake_name": "Alexa"},
            headers=env["owner"],
        )
        assert resp.status_code == 200
        assert resp.json()["wake_name"] == "Alexa"

    def test_wake_name_max_length_50_accepted(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"wake_name": "B" * 50},
            headers=env["owner"],
        )
        assert resp.status_code == 200

    # --- speech_rate ---

    def test_speech_rate_below_min_returns_422(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"speech_rate": 0.4},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"speech_rate=0.4 (< 0.5) should return 422, got {resp.status_code}"
        )

    def test_speech_rate_above_max_returns_422(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"speech_rate": 3.1},
            headers=env["owner"],
        )
        assert resp.status_code == 422, (
            f"speech_rate=3.1 (> 3.0) should return 422, got {resp.status_code}"
        )

    def test_valid_speech_rate_accepted(self, env):
        resp = env["client"].put(
            "/api/settings",
            json={"speech_rate": 1.25},
            headers=env["owner"],
        )
        assert resp.status_code == 200
        assert resp.json()["speech_rate"] == 1.25

    def test_speech_rate_boundaries_accepted(self, env):
        for rate in (0.5, 1.0, 3.0):
            resp = env["client"].put(
                "/api/settings", json={"speech_rate": rate},
                headers=env["owner"],
            )
            assert resp.status_code == 200, (
                f"speech_rate={rate} should be accepted, got {resp.status_code}"
            )

    # --- unchanged fields are preserved ---

    def test_partial_update_preserves_other_fields(self, env):
        """Updating only 'theme' must not change 'language'."""
        # Set a known language first.
        env["client"].put("/api/settings", json={"language": "kn"},
                          headers=env["owner"])
        # Now update only theme.
        resp = env["client"].put("/api/settings", json={"theme": "dark"},
                                 headers=env["owner"])
        assert resp.status_code == 200
        assert resp.json()["language"] == "kn", (
            "Updating theme must not reset language"
        )


# ===========================================================================
# A-11 — delete_product cleans up transactions atomically
# ===========================================================================

class TestDeleteProductTransactionCleanup:
    """
    DELETE /api/products/{id} must atomically remove all transaction rows
    that reference that product, with no cross-user leakage.
    """

    def test_delete_product_removes_transactions(self, env):
        """Creating a product + transaction then deleting removes both rows."""
        import db as db_module

        uid = env["user_id"]

        # Create a product via the API.
        r = env["client"].post(
            "/api/products",
            json={"name": "cleanup_prod", "unit": "kg",
                  "price": 10.0, "stock": 5.0},
            headers=env["owner"],
        )
        assert r.status_code == 201
        pid = r.json()["id"]

        # Find a customer to attach the transaction to.
        customers = db_module.get_all_customers(uid)
        assert customers, "Seed customers must exist"
        cid = customers[0]["id"]

        # Insert a transaction referencing that product.
        with db_module.get_conn() as conn:
            conn.execute(
                "INSERT INTO transactions "
                "(user_id, kind, customer_id, product_id, qty, amount, status) "
                "VALUES (?, 'sale', ?, ?, 2.0, 20.0, 'paid')",
                (uid, cid, pid),
            )

        # Confirm the transaction exists.
        with db_module.get_conn() as conn:
            count_before = conn.execute(
                "SELECT COUNT(*) FROM transactions "
                "WHERE product_id = ? AND user_id = ?",
                (pid, uid),
            ).fetchone()[0]
        assert count_before == 1, "Setup: transaction must exist before delete"

        # Delete the product via the API.
        del_resp = env["client"].delete(
            f"/api/products/{pid}", headers=env["owner"]
        )
        assert del_resp.status_code == 200

        # Product must be gone.
        assert db_module.get_product_by_id(pid, uid) is None, (
            "Product must be removed after deletion"
        )

        # Transactions referencing it must be gone too (no orphans).
        with db_module.get_conn() as conn:
            count_after = conn.execute(
                "SELECT COUNT(*) FROM transactions "
                "WHERE product_id = ? AND user_id = ?",
                (pid, uid),
            ).fetchone()[0]
        assert count_after == 0, (
            "All transactions for a deleted product must be removed"
        )

    def test_delete_product_not_found_returns_404(self, env):
        resp = env["client"].delete(
            "/api/products/999999", headers=env["owner"]
        )
        assert resp.status_code == 404

    def test_delete_product_cross_user_isolation(self, env):
        """
        A product owned by user A must not be deletable via user B's token.
        """
        import db as db_module
        import db_auth as db_auth_module
        import auth as auth_module
        from fastapi.testclient import TestClient
        from main import app

        uid = env["user_id"]

        # Create a product as the owner.
        r = env["client"].post(
            "/api/products",
            json={"name": "owner_only_prod", "unit": "pkt",
                  "price": 5.0, "stock": 10.0},
            headers=env["owner"],
        )
        assert r.status_code == 201
        pid = r.json()["id"]

        # Create a second owner user in the same DB.
        pw_hash, salt = auth_module.hash_password("pass_p3")
        db_auth_module.create_user(
            "owner2_p3", "Owner 2 P3", "owner", pw_hash, salt
        )

        with TestClient(app) as c2:
            login2 = c2.post("/api/auth/login",
                             json={"username": "owner2_p3", "password": "pass_p3"})
            h2 = {"Authorization": f"Bearer {login2.json()['token']}"}
            del_resp = c2.delete(f"/api/products/{pid}", headers=h2)

        # Must be 404 — user 2 cannot see user 1's product.
        assert del_resp.status_code == 404, (
            "Cross-user product deletion must return 404, not 200"
        )

        # Verify the product still exists for the original owner.
        assert db_module.get_product_by_id(pid, uid) is not None, (
            "Original owner's product must NOT be deleted by another user"
        )

        # Cleanup.
        env["client"].delete(f"/api/products/{pid}", headers=env["owner"])

    def test_delete_product_with_no_transactions_succeeds(self, env):
        """A product with zero transactions can still be deleted cleanly."""
        r = env["client"].post(
            "/api/products",
            json={"name": "no_txn_prod", "unit": "pkt",
                  "price": 1.0, "stock": 0.0},
            headers=env["owner"],
        )
        assert r.status_code == 201
        pid = r.json()["id"]

        del_resp = env["client"].delete(
            f"/api/products/{pid}", headers=env["owner"]
        )
        assert del_resp.status_code == 200


# ===========================================================================
# A-14 — PBKDF2_ITERATIONS == 210 000
# ===========================================================================

class TestPBKDF2Iterations:
    """auth.PBKDF2_ITERATIONS must be >= 210 000 (NIST SP 800-132, 2023)."""

    def test_iterations_meet_nist_minimum(self):
        import auth as auth_module
        assert auth_module.PBKDF2_ITERATIONS >= 210_000, (
            f"PBKDF2_ITERATIONS must be >= 210 000, got {auth_module.PBKDF2_ITERATIONS}"
        )

    def test_iterations_exact_value(self):
        import auth as auth_module
        assert auth_module.PBKDF2_ITERATIONS == 210_000

    def test_hash_and_verify_still_work(self):
        """Confirm that hashing + verification still round-trips correctly."""
        import auth as auth_module
        pw_hash, salt = auth_module.hash_password("test_pass_210k")
        assert auth_module.verify_password("test_pass_210k", pw_hash, salt) is True
        assert auth_module.verify_password("wrong", pw_hash, salt) is False
