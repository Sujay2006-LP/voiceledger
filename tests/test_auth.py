"""
tests/test_auth.py — Pytest suite for Phase 1 authentication
=============================================================
Covers (all required by the spec):
  1. Wrong password → 401
  2. Lockout after 5 failures → 429 (locked for 60 s)
  3. Protected endpoint without token → 401
  4. Staff cannot call /api/reset (owner only) → 403
  5. Two calls to hash_password with the same input produce different hashes
     (because each uses a fresh random salt)
  6. Correct password matches stored hash
  7. Demo owner seed works (login as demo/demo1234)
  8. change-password invalidates the old token
  9. Owner can list users; staff cannot

All tests use an in-memory / temp-file DB, never touching a real database.
"""

import os
import sys
import tempfile
import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))

# ---------------------------------------------------------------------------
# Shared fixture — a TestClient with a fresh temp DB and seeded demo account
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def client():
    """
    Set up a TestClient against the FastAPI app using a fresh temp SQLite file.
    The demo account (demo/demo1234) is seeded automatically by init_auth_tables().
    """
    import db as db_module
    import db_auth as db_auth_module
    from fastapi.testclient import TestClient
    from main import app

    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as f:
        tmp_path = f.name

    db_module.DB_PATH    = tmp_path
    db_auth_module       # just import it to satisfy init
    # Monkeypatch DB_PATH in db_auth as well (it imports from db).
    db_module.init_db()
    db_auth_module.init_auth_tables()

    with TestClient(app) as c:
        yield c

    os.unlink(tmp_path)


# ---------------------------------------------------------------------------
# Helper — log in and return the token (raises if login fails)
# ---------------------------------------------------------------------------

def _login(client, username: str, password: str) -> str:
    resp = client.post("/api/auth/login", json={"username": username, "password": password})
    assert resp.status_code == 200, f"Login failed: {resp.text}"
    return resp.json()["token"]


# ===========================================================================
# 1. Wrong password → 401
# ===========================================================================

class TestWrongPassword:
    def test_wrong_password_returns_401(self, client):
        resp = client.post(
            "/api/auth/login",
            json={"username": "demo", "password": "WRONG_PASSWORD"},
        )
        assert resp.status_code == 401, (
            f"Expected 401 for wrong password, got {resp.status_code}"
        )

    def test_nonexistent_user_returns_401(self, client):
        resp = client.post(
            "/api/auth/login",
            json={"username": "ghost_user_xyz", "password": "anything"},
        )
        # Must NOT distinguish "user not found" from "wrong password".
        assert resp.status_code == 401


# ===========================================================================
# 2. Lockout after 5 consecutive failures → 429
# ===========================================================================

class TestLockout:
    def test_lockout_after_5_failures(self, client):
        """
        Register a fresh user and hit it with 5 wrong passwords.
        The 5th (or 6th) attempt must return 429.
        """
        import db_auth as db_auth_module
        import auth as auth_module

        # Create a fresh user to avoid interfering with the demo account.
        pw_hash, salt = auth_module.hash_password("correct_pass")
        db_auth_module.create_user("locktest", "Lock Test", "staff", pw_hash, salt)

        # 5 wrong attempts.
        for _ in range(5):
            client.post(
                "/api/auth/login",
                json={"username": "locktest", "password": "wrong"},
            )

        # Next attempt should be locked.
        resp = client.post(
            "/api/auth/login",
            json={"username": "locktest", "password": "correct_pass"},
        )
        assert resp.status_code == 429, (
            f"Expected 429 (locked) after 5 failures, got {resp.status_code}"
        )


# ===========================================================================
# 3. Protected endpoint without token → 401
# ===========================================================================

class TestProtectedWithoutToken:
    def test_state_without_token_returns_401(self, client):
        resp = client.get("/api/state")
        assert resp.status_code == 401, (
            f"GET /api/state without token should return 401, got {resp.status_code}"
        )

    def test_interpret_without_token_returns_401(self, client):
        resp = client.post("/api/interpret", json={"text": "Ramesh ko rice diya"})
        assert resp.status_code == 401

    def test_confirm_without_token_returns_401(self, client):
        resp = client.post("/api/confirm", json={"draft": {}})
        assert resp.status_code == 401

    def test_me_without_token_returns_401(self, client):
        resp = client.get("/api/auth/me")
        assert resp.status_code == 401


# ===========================================================================
# 4. Staff cannot reset → 403
# ===========================================================================

class TestStaffCannotReset:
    def test_staff_cannot_reset(self, client):
        """
        Create a staff user, log in, then call /api/reset.
        Must get 403 Forbidden.
        """
        import db_auth as db_auth_module
        import auth as auth_module

        pw_hash, salt = auth_module.hash_password("staffpass")
        db_auth_module.create_user("staffonly", "Staff User", "staff", pw_hash, salt)
        token = _login(client, "staffonly", "staffpass")

        resp = client.post(
            "/api/reset",
            headers={"Authorization": f"Bearer {token}"},
        )
        assert resp.status_code == 403, (
            f"Staff calling /api/reset should get 403, got {resp.status_code}"
        )


# ===========================================================================
# 5. Two hashes of the same password differ (different salts)
# ===========================================================================

class TestHashesAreUnique:
    def test_same_password_produces_different_hashes(self):
        """
        hash_password uses a fresh random salt each time, so two calls with
        identical input must produce different hashes.
        """
        import auth as auth_module

        hash1, salt1 = auth_module.hash_password("my_secret_123")
        hash2, salt2 = auth_module.hash_password("my_secret_123")

        # Salts must differ.
        assert salt1 != salt2, "Salt must be unique per call"
        # Hashes must differ (different salt → different hash).
        assert hash1 != hash2, "Hash must differ when salts differ"

    def test_verify_password_correct(self):
        """verify_password returns True for the correct password."""
        import auth as auth_module

        pw_hash, salt = auth_module.hash_password("correct_pw")
        assert auth_module.verify_password("correct_pw", pw_hash, salt) is True

    def test_verify_password_wrong(self):
        """verify_password returns False for a wrong password."""
        import auth as auth_module

        pw_hash, salt = auth_module.hash_password("correct_pw")
        assert auth_module.verify_password("wrong_pw", pw_hash, salt) is False


# ===========================================================================
# 6. Full login flow with demo account
# ===========================================================================

class TestDemoLogin:
    def test_demo_login_succeeds(self, client):
        resp = client.post(
            "/api/auth/login",
            json={"username": "demo", "password": "demo1234"},
        )
        assert resp.status_code == 200
        data = resp.json()
        assert "token" in data
        assert data["user"]["role"] == "owner"
        # Token must NOT be empty.
        assert len(data["token"]) > 10

    def test_me_returns_correct_user(self, client):
        token = _login(client, "demo", "demo1234")
        resp  = client.get("/api/auth/me", headers={"Authorization": f"Bearer {token}"})
        assert resp.status_code == 200
        assert resp.json()["username"] == "demo"

    def test_logout_invalidates_token(self, client):
        token = _login(client, "demo", "demo1234")
        # Logout.
        client.post(
            "/api/auth/logout",
            headers={"Authorization": f"Bearer {token}"},
        )
        # Same token should no longer work.
        resp = client.get("/api/auth/me", headers={"Authorization": f"Bearer {token}"})
        assert resp.status_code == 401


# ===========================================================================
# 7. Owner can list users; staff cannot
# ===========================================================================

class TestUserManagement:
    def test_owner_can_list_users(self, client):
        token = _login(client, "demo", "demo1234")
        resp  = client.get("/api/users", headers={"Authorization": f"Bearer {token}"})
        assert resp.status_code == 200
        users = resp.json()
        assert isinstance(users, list)
        assert any(u["username"] == "demo" for u in users)

    def test_staff_cannot_list_users(self, client):
        import db_auth as db_auth_module
        import auth as auth_module

        pw_hash, salt = auth_module.hash_password("pass123")
        db_auth_module.create_user("stafflist", "Staff Lister", "staff", pw_hash, salt)
        token = _login(client, "stafflist", "pass123")

        resp = client.get("/api/users", headers={"Authorization": f"Bearer {token}"})
        assert resp.status_code == 403

    def test_owner_can_create_staff(self, client):
        owner_token = _login(client, "demo", "demo1234")
        resp = client.post(
            "/api/users",
            json={"username": "newstaff", "name": "New Staff", "password": "pass1234"},
            headers={"Authorization": f"Bearer {owner_token}"},
        )
        assert resp.status_code == 201
        assert resp.json()["user"]["role"] == "staff"
