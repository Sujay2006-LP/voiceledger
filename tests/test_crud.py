"""
tests/test_crud.py — Pytest suite for Phase 3 Customers, Products, and Reports
===============================================================================
Covers:
  • GET/POST/PUT/DELETE /api/customers
  • GET /api/customers/{id}/transactions
  • GET/POST/PUT/DELETE /api/products
  • GET /api/reports/summary?days=7
  • Deleting requires owner role (staff gets 403)
  • Unauthenticated requests return 401
"""

import os
import sys
import tempfile
import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))


@pytest.fixture(scope="module")
def env():
    import db as db_module
    import db_auth as db_auth_module
    import auth as auth_module
    from fastapi.testclient import TestClient
    from main import app

    with tempfile.NamedTemporaryFile(suffix=".db", delete=False) as f:
        tmp_path = f.name

    db_module.DB_PATH = tmp_path
    db_module.init_db()
    db_auth_module.init_auth_tables()

    # Create a staff user for permission checks.
    pw_hash, salt = auth_module.hash_password("staff123")
    db_auth_module.create_user("crudstaff", "CRUD Staff", "staff", pw_hash, salt)

    with TestClient(app) as c:
        owner_tok = c.post(
            "/api/auth/login", json={"username": "demo", "password": "demo1234"}
        ).json()["token"]
        staff_tok = c.post(
            "/api/auth/login", json={"username": "crudstaff", "password": "staff123"}
        ).json()["token"]
        yield {
            "client": c,
            "owner": {"Authorization": f"Bearer {owner_tok}"},
            "staff": {"Authorization": f"Bearer {staff_tok}"},
        }

    os.unlink(tmp_path)


class TestCustomersCRUD:
    def test_list_customers_requires_auth(self, env):
        resp = env["client"].get("/api/customers")
        assert resp.status_code == 401

    def test_create_update_transactions_delete_customer(self, env):
        c = env["client"]
        # Create
        r = c.post("/api/customers", json={"name": "Kiran", "balance": 50.0}, headers=env["staff"])
        assert r.status_code == 201
        cid = r.json()["id"]

        # Update
        r = c.put(f"/api/customers/{cid}", json={"name": "Kiran Kumar"}, headers=env["staff"])
        assert r.status_code == 200
        assert r.json()["name"] == "Kiran Kumar"

        # Transactions
        r = c.get(f"/api/customers/{cid}/transactions", headers=env["staff"])
        assert r.status_code == 200
        assert isinstance(r.json(), list)

        # Staff cannot delete
        r = c.delete(f"/api/customers/{cid}", headers=env["staff"])
        assert r.status_code == 403

        # Owner can delete
        r = c.delete(f"/api/customers/{cid}", headers=env["owner"])
        assert r.status_code == 200


class TestProductsCRUD:
    def test_create_update_delete_product(self, env):
        c = env["client"]
        # Create
        r = c.post(
            "/api/products",
            json={"name": "salt", "unit": "kg", "price": 20.0, "stock": 30.0},
            headers=env["staff"],
        )
        assert r.status_code == 201
        pid = r.json()["id"]

        # Update
        r = c.put(f"/api/products/{pid}", json={"stock": 12.0, "price": 22.0}, headers=env["staff"])
        assert r.status_code == 200
        assert r.json()["stock"] == 12.0
        assert r.json()["price"] == 22.0

        # Staff cannot delete
        r = c.delete(f"/api/products/{pid}", headers=env["staff"])
        assert r.status_code == 403

        # Owner can delete
        r = c.delete(f"/api/products/{pid}", headers=env["owner"])
        assert r.status_code == 200


class TestReportsSummary:
    def test_reports_summary(self, env):
        r = env["client"].get("/api/reports/summary?days=7", headers=env["staff"])
        assert r.status_code == 200
        data = r.json()
        assert data["days"] == 7
        assert "total_sales" in data
        assert "sales_by_day" in data
        assert "top_items" in data
        assert "top_debtors" in data
