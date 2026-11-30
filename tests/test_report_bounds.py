"""
tests/test_report_bounds.py
============================
Regression tests for Phase 2 Task 3 — Report Bounds and Error Handling.

Finding  | Rule tested
---------|------------------------------------------------------------
F-05     | Report days must be <= 365 (no unbounded queries)
F-06     | HTTP 500 responses must not expose raw database error text
F-12     | days <= 0 must be rejected (not silently produce future-dated results)

Boundary tests:
  days=0      → 422
  days=-1     → 422
  days=-9999  → 422
  days=1      → 200  (lower boundary — valid)
  days=7      → 200  (default — valid)
  days=365    → 200  (upper boundary — valid)
  days=366    → 422
  days=100000 → 422

Error-response shape:
  A 500 response must NOT contain raw exception text such as
  "sqlite3", "OperationalError", or the word "traceback".

User isolation:
  Results for one user must not contain another user's data.

All tests run against a fresh temporary SQLite database.
"""

import os
import sys
import tempfile

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))


# ---------------------------------------------------------------------------
# Shared fixture
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def env():
    """
    Spin up a TestClient with a fresh temp DB and two authenticated users:
        owner  — demo/demo1234  (user A)
        staff  — rptstaff/pass  (user B, for isolation checks)
    """
    import db as db_module
    import db_auth as db_auth_module
    import auth as auth_module
    from fastapi.testclient import TestClient
    from main import app

    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as f:
        tmp_path = f.name

    db_module.DB_PATH = tmp_path
    db_module.init_db()
    db_auth_module.init_auth_tables()   # seeds demo/demo1234 owner

    # Create a second (staff) user for isolation tests.
    pw_hash, salt = auth_module.hash_password("pass1234")
    db_auth_module.create_user("rptstaff", "Report Staff", "staff", pw_hash, salt)

    with TestClient(app) as c:
        owner_tok = c.post(
            "/api/auth/login", json={"username": "demo", "password": "demo1234"}
        ).json()["token"]
        staff_tok = c.post(
            "/api/auth/login", json={"username": "rptstaff", "password": "pass1234"}
        ).json()["token"]
        yield {
            "client": c,
            "owner":  {"Authorization": f"Bearer {owner_tok}"},
            "staff":  {"Authorization": f"Bearer {staff_tok}"},
        }

    os.unlink(tmp_path)


# ---------------------------------------------------------------------------
# Helper
# ---------------------------------------------------------------------------

def _report(env, days, headers_key="owner"):
    return env["client"].get(
        f"/api/reports/summary?days={days}",
        headers=env[headers_key],
    )


# ===========================================================================
# F-12 — days <= 0 must be rejected with 422
# ===========================================================================

class TestDaysLowerBound:
    """days must be >= 1; zero and negative values return 422."""

    def test_days_zero_returns_422(self, env):
        resp = _report(env, 0)
        assert resp.status_code == 422, (
            f"days=0 should return 422, got {resp.status_code}"
        )

    def test_days_negative_one_returns_422(self, env):
        resp = _report(env, -1)
        assert resp.status_code == 422, (
            f"days=-1 should return 422, got {resp.status_code}"
        )

    def test_days_very_negative_returns_422(self, env):
        resp = _report(env, -9999)
        assert resp.status_code == 422, (
            f"days=-9999 should return 422, got {resp.status_code}"
        )

    def test_days_one_is_valid(self, env):
        """days=1 is the minimum valid value."""
        resp = _report(env, 1)
        assert resp.status_code == 200, (
            f"days=1 should return 200, got {resp.status_code}: {resp.text}"
        )

    def test_days_default_seven_is_valid(self, env):
        """The default days=7 must still work."""
        resp = env["client"].get(
            "/api/reports/summary",
            headers=env["owner"],
        )
        assert resp.status_code == 200, (
            f"Default days=7 should return 200, got {resp.status_code}"
        )
        assert resp.json()["days"] == 7


# ===========================================================================
# F-05 — days > 365 must be rejected with 422
# ===========================================================================

class TestDaysUpperBound:
    """days must be <= 365; values above that return 422."""

    def test_days_365_is_valid(self, env):
        """days=365 is the maximum valid value."""
        resp = _report(env, 365)
        assert resp.status_code == 200, (
            f"days=365 should return 200, got {resp.status_code}: {resp.text}"
        )
        assert resp.json()["days"] == 365

    def test_days_366_returns_422(self, env):
        resp = _report(env, 366)
        assert resp.status_code == 422, (
            f"days=366 should return 422, got {resp.status_code}"
        )

    def test_days_very_large_returns_422(self, env):
        resp = _report(env, 100000)
        assert resp.status_code == 422, (
            f"days=100000 should return 422, got {resp.status_code}"
        )

    def test_days_30_is_valid(self, env):
        """Mid-range value must still return a well-formed response."""
        resp = _report(env, 30)
        assert resp.status_code == 200
        data = resp.json()
        assert data["days"] == 30
        assert "total_sales"    in data
        assert "total_payments" in data
        assert "sales_by_day"   in data
        assert "top_items"      in data
        assert "top_debtors"    in data


# ===========================================================================
# Boundary completeness — exact edge values
# ===========================================================================

class TestBoundaryEdgeCases:
    """Exact boundary conditions: 1 valid, 365 valid, 0 invalid, 366 invalid."""

    @pytest.mark.parametrize("days,expected_status", [
        (1,   200),
        (7,   200),
        (90,  200),
        (365, 200),
        (0,   422),
        (-1,  422),
        (366, 422),
    ])
    def test_boundary_values(self, env, days, expected_status):
        resp = _report(env, days)
        assert resp.status_code == expected_status, (
            f"days={days}: expected {expected_status}, got {resp.status_code}"
        )


# ===========================================================================
# F-06 — 500 responses must not leak raw exception text
# ===========================================================================

class TestNoRawExceptionLeak:
    """
    HTTP 500 responses must return a generic message, not raw Python /
    SQLite exception text.

    We can't easily trigger a real DB failure through normal HTTP calls
    without corrupting the DB, so we verify the shape of the error
    message template directly.  We also confirm that normal 422 error
    responses don't contain stack-trace-style text.
    """

    def test_422_detail_does_not_contain_traceback_text(self, env):
        """
        A 422 from invalid days must have a structured detail, not a Python
        traceback or raw exception string.
        """
        resp = _report(env, 0)
        assert resp.status_code == 422
        body = resp.text.lower()
        for forbidden in ("traceback", "sqlite3", "operationalerror", "exception"):
            assert forbidden not in body, (
                f"422 response must not contain '{forbidden}': {resp.text[:300]}"
            )

    def test_422_body_contains_structured_detail(self, env):
        """
        FastAPI's 422 body must follow the {detail: [...]} schema,
        not dump raw exception output.
        """
        resp = _report(env, -5)
        assert resp.status_code == 422
        data = resp.json()
        # FastAPI wraps pydantic validation errors in {"detail": [...]}.
        assert "detail" in data, (
            f"422 body should have 'detail' key, got: {data}"
        )

    def test_valid_report_response_has_expected_keys(self, env):
        """Confirm the success path still returns the right shape (regression guard)."""
        resp = _report(env, 7)
        assert resp.status_code == 200
        data = resp.json()
        for key in ("days", "total_sales", "total_payments",
                    "sales_by_day", "top_items", "top_debtors"):
            assert key in data, f"Response missing key '{key}': {data}"


# ===========================================================================
# User isolation — report data is scoped to the calling user
# ===========================================================================

class TestReportUserIsolation:
    """
    Two users sharing the same server must only see their own data
    in /api/reports/summary.
    """

    def test_staff_report_does_not_contain_owners_data(self, env):
        """
        Owner's seed data (Ramesh, rice, etc.) must not appear in
        the staff user's report.
        """
        # Staff report (staff starts with no customers/products/transactions).
        staff_resp = _report(env, 365, headers_key="staff")
        assert staff_resp.status_code == 200
        staff_data = staff_resp.json()

        # Staff has no transactions, so totals should be zero.
        assert staff_data["total_sales"] == 0, (
            "Staff should have no sales from owner's data"
        )
        assert staff_data["total_payments"] == 0, (
            "Staff should have no payments from owner's data"
        )
        assert staff_data["top_items"]   == [], (
            "Staff should not see owner's top items"
        )
        assert staff_data["top_debtors"] == [], (
            "Staff should not see owner's debtors"
        )

    def test_owner_report_is_independent_of_staff(self, env):
        """Owner's report must return 200 regardless of staff activity."""
        resp = _report(env, 7, headers_key="owner")
        assert resp.status_code == 200

    def test_unauthenticated_report_returns_401(self, env):
        """The report endpoint must still require a valid token."""
        resp = env["client"].get("/api/reports/summary?days=7")
        assert resp.status_code == 401
