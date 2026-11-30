"""
router_crud.py — Customers, Products, and Reports endpoints
=============================================================
What this file does:
  Provides all the data-management endpoints added in Phase 3.
  Every endpoint requires a valid Bearer token.
  Delete endpoints require the owner role.

  Every read and write is scoped to the authenticated user's ID so that
  users cannot see or modify another user's customers, products, or
  transactions.

  Endpoints:
    GET    /api/customers                    — list all customers
    POST   /api/customers                    — create a customer
    PUT    /api/customers/{id}               — update a customer's name
    DELETE /api/customers/{id}              — delete (owner only)
    GET    /api/customers/{id}/transactions  — transaction history

    GET    /api/products                     — list all products
    POST   /api/products                     — create a product
    PUT    /api/products/{id}               — update a product
    DELETE /api/products/{id}              — delete (owner only)

    GET    /api/reports/summary?days=7       — sales/payment summary
"""

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from typing import Optional

import db
import auth

router = APIRouter()


# ---------------------------------------------------------------------------
# Pydantic models
# ---------------------------------------------------------------------------

class CustomerIn(BaseModel):
    name:    str   = Field(..., min_length=1, max_length=100)
    # F-04: starting balance must not be negative.
    balance: float = Field(0.0, ge=0)

class CustomerUpdate(BaseModel):
    name: str = Field(..., min_length=1, max_length=100)

class ProductIn(BaseModel):
    name:  str   = Field(..., min_length=1, max_length=100)
    unit:  str   = Field(..., min_length=1, max_length=20)
    # F-03: price must be strictly positive on create.
    price: float = Field(..., gt=0)
    stock: float = Field(0.0, ge=0)

class ProductUpdate(BaseModel):
    # F-08: when name/unit are supplied they must not be empty strings.
    # F-03: when price is supplied it must be strictly positive.
    name:  Optional[str]   = Field(None, min_length=1, max_length=100)
    unit:  Optional[str]   = Field(None, min_length=1, max_length=20)
    price: Optional[float] = Field(None, gt=0)
    stock: Optional[float] = Field(None, ge=0)


# ---------------------------------------------------------------------------
# Customers
# ---------------------------------------------------------------------------

@router.get("/api/customers")
def list_customers(user: dict = Depends(auth.get_current_user)):
    """Return all customers for the authenticated user."""
    return db.get_all_customers(user["id"])


@router.post("/api/customers", status_code=201)
def create_customer(
    req:  CustomerIn,
    user: dict = Depends(auth.get_current_user),
):
    """Create a new customer owned by the authenticated user."""
    uid = user["id"]
    # Reject duplicates within this user's own shop.
    if db.get_customer_by_name(req.name, uid):
        raise HTTPException(status_code=409,
                            detail=f"Customer '{req.name}' already exists.")
    with db.get_conn() as conn:
        conn.execute(
            "INSERT INTO customers (user_id, name, balance) VALUES (?, ?, ?)",
            (uid, req.name, req.balance),
        )
        row = conn.execute(
            "SELECT * FROM customers WHERE user_id = ? AND name = ?",
            (uid, req.name),
        ).fetchone()
    return dict(row)


@router.put("/api/customers/{cid}")
def update_customer(
    cid:  int,
    req:  CustomerUpdate,
    user: dict = Depends(auth.get_current_user),
):
    """Rename a customer. Returns 404 if the customer does not belong to this user.
    Returns 409 if the new name collides with another customer in this user's shop."""
    uid = user["id"]
    if not db.get_customer_by_id(cid, uid):
        raise HTTPException(status_code=404, detail="Customer not found.")
    # F-09: check for duplicate name before writing so we return 409, not 500.
    existing = db.get_customer_by_name(req.name, uid)
    if existing and existing["id"] != cid:
        raise HTTPException(
            status_code=409,
            detail=f"Customer '{req.name}' already exists.",
        )
    with db.get_conn() as conn:
        conn.execute(
            "UPDATE customers SET name = ? WHERE id = ? AND user_id = ?",
            (req.name, cid, uid),
        )
        row = conn.execute(
            "SELECT * FROM customers WHERE id = ? AND user_id = ?",
            (cid, uid),
        ).fetchone()
    return dict(row)


@router.delete("/api/customers/{cid}")
def delete_customer(
    cid:   int,
    owner: dict = Depends(auth.require_owner),
):
    """Delete a customer and their transaction history (owner only)."""
    uid = owner["id"]
    if not db.get_customer_by_id(cid, uid):
        raise HTTPException(status_code=404, detail="Customer not found.")
    with db.get_conn() as conn:
        # Only delete transactions belonging to this user's customer.
        conn.execute(
            "DELETE FROM transactions WHERE customer_id = ? AND user_id = ?",
            (cid, uid),
        )
        conn.execute(
            "DELETE FROM customers WHERE id = ? AND user_id = ?",
            (cid, uid),
        )
    return {"message": "Customer deleted."}


@router.get("/api/customers/{cid}/transactions")
def customer_transactions(
    cid:  int,
    user: dict = Depends(auth.get_current_user),
):
    """Return all transactions for a specific customer (newest first).
    Returns 404 if the customer does not belong to this user."""
    uid = user["id"]
    if not db.get_customer_by_id(cid, uid):
        raise HTTPException(status_code=404, detail="Customer not found.")
    with db.get_conn() as conn:
        rows = conn.execute(
            "SELECT t.*, p.name AS product_name "
            "FROM transactions t "
            "LEFT JOIN products p ON t.product_id = p.id AND p.user_id = t.user_id "
            "WHERE t.customer_id = ? AND t.user_id = ? ORDER BY t.id DESC",
            (cid, uid),
        ).fetchall()
    return [dict(r) for r in rows]


# ---------------------------------------------------------------------------
# Products
# ---------------------------------------------------------------------------

@router.get("/api/products")
def list_products(user: dict = Depends(auth.get_current_user)):
    """Return all products for the authenticated user."""
    return db.get_all_products(user["id"])


@router.post("/api/products", status_code=201)
def create_product(
    req:  ProductIn,
    user: dict = Depends(auth.get_current_user),
):
    """Create a new product owned by the authenticated user."""
    uid = user["id"]
    if db.get_product_by_name(req.name, uid):
        raise HTTPException(status_code=409,
                            detail=f"Product '{req.name}' already exists.")
    with db.get_conn() as conn:
        conn.execute(
            "INSERT INTO products (user_id, name, unit, price, stock) VALUES (?, ?, ?, ?, ?)",
            (uid, req.name, req.unit, req.price, req.stock),
        )
        row = conn.execute(
            "SELECT * FROM products WHERE user_id = ? AND name = ?",
            (uid, req.name),
        ).fetchone()
    return dict(row)


@router.put("/api/products/{pid}")
def update_product(
    pid:  int,
    req:  ProductUpdate,
    user: dict = Depends(auth.get_current_user),
):
    """Update any subset of product fields.
    Returns 404 if the product does not belong to this user."""
    uid     = user["id"]
    product = db.get_product_by_id(pid, uid)
    if not product:
        raise HTTPException(status_code=404, detail="Product not found.")
    # F-11: Strict allowlist prevents any non-approved column from reaching the SQL.
    _PRODUCT_UPDATE_ALLOWED = frozenset({"name", "unit", "price", "stock"})
    updates = {}
    if req.name  is not None: updates["name"]  = req.name
    if req.unit  is not None: updates["unit"]  = req.unit
    if req.price is not None: updates["price"] = req.price
    if req.stock is not None: updates["stock"] = req.stock
    updates = {k: v for k, v in updates.items() if k in _PRODUCT_UPDATE_ALLOWED}
    if not updates:
        return product
    set_clause = ", ".join(f"{k} = ?" for k in updates)
    values     = list(updates.values()) + [pid, uid]
    with db.get_conn() as conn:
        conn.execute(
            f"UPDATE products SET {set_clause} WHERE id = ? AND user_id = ?",
            values,
        )
        row = conn.execute(
            "SELECT * FROM products WHERE id = ? AND user_id = ?",
            (pid, uid),
        ).fetchone()
    return dict(row)


@router.delete("/api/products/{pid}")
def delete_product(
    pid:   int,
    owner: dict = Depends(auth.require_owner),
):
    """Delete a product (owner only). Returns 404 if not owned by this user."""
    uid = owner["id"]
    if not db.get_product_by_id(pid, uid):
        raise HTTPException(status_code=404, detail="Product not found.")
    with db.get_conn() as conn:
        # A-11: Delete orphaned transaction rows first (same atomicity as delete_customer).
        conn.execute(
            "DELETE FROM transactions WHERE product_id = ? AND user_id = ?",
            (pid, uid),
        )
        conn.execute(
            "DELETE FROM products WHERE id = ? AND user_id = ?",
            (pid, uid),
        )
    return {"message": "Product deleted."}


# ---------------------------------------------------------------------------
# Reports
# ---------------------------------------------------------------------------

# F-05: cap maximum report window to 365 days to prevent unbounded queries.
# F-12: reject days <= 0 to avoid misleading results from future-looking dates.
REPORT_DAYS_MIN = 1
REPORT_DAYS_MAX = 365


@router.get("/api/reports/summary")
def reports_summary(
    days: int  = Query(
        default=7,
        ge=REPORT_DAYS_MIN,
        le=REPORT_DAYS_MAX,
        description=(
            f"Number of days to include in the report (1–{REPORT_DAYS_MAX}). "
            "Values outside this range return HTTP 422."
        ),
    ),
    user: dict = Depends(auth.get_current_user),
):
    """
    Return a summary for the last `days` days, scoped to the authenticated user:
      • total_sales      — total sales amount
      • total_payments   — total payment amount
      • sales_by_day     — list of {date, amount} for the bar chart
      • top_items        — top 5 products by sales count
      • top_debtors      — top 5 customers by outstanding balance

    `days` must be between 1 and 365 (inclusive); values outside that range
    return HTTP 422 Unprocessable Entity.
    """
    uid = user["id"]
    # F-06: wrap all DB work in a try/except so internal errors are never
    # surfaced verbatim in the HTTP response body.
    try:
        with db.get_conn() as conn:
            # Daily sales aggregated (this user only).
            sales_by_day = conn.execute(
                """SELECT DATE(created_at) AS day, SUM(amount) AS amount
                   FROM transactions
                   WHERE user_id = ?
                     AND kind = 'sale'
                     AND DATE(created_at) >= DATE('now', ? || ' days')
                   GROUP BY day
                   ORDER BY day""",
                (uid, f"-{days}"),
            ).fetchall()

            # Totals (this user only).
            totals = conn.execute(
                """SELECT
                     SUM(CASE WHEN kind='sale'    THEN amount ELSE 0 END) AS total_sales,
                     SUM(CASE WHEN kind='payment' THEN amount ELSE 0 END) AS total_payments
                   FROM transactions
                   WHERE user_id = ?
                     AND DATE(created_at) >= DATE('now', ? || ' days')""",
                (uid, f"-{days}"),
            ).fetchone()

            # Top items (by number of sale transactions involving them, this user only).
            top_items = conn.execute(
                """SELECT p.name, COUNT(*) AS count, SUM(t.amount) AS amount
                   FROM transactions t
                   JOIN products p ON t.product_id = p.id AND p.user_id = t.user_id
                   WHERE t.user_id = ?
                     AND t.kind = 'sale'
                     AND DATE(t.created_at) >= DATE('now', ? || ' days')
                   GROUP BY p.name
                   ORDER BY count DESC
                   LIMIT 5""",
                (uid, f"-{days}"),
            ).fetchall()

            # Top debtors by current balance (this user only).
            top_debtors = conn.execute(
                "SELECT name, balance FROM customers "
                "WHERE user_id = ? AND balance > 0 "
                "ORDER BY balance DESC LIMIT 5",
                (uid,),
            ).fetchall()

    except Exception:
        # F-06: never expose raw DB error details to the caller.
        raise HTTPException(
            status_code=500,
            detail="An internal error occurred while generating the report.",
        )

    return {
        "days":           days,
        "total_sales":    totals["total_sales"]    or 0,
        "total_payments": totals["total_payments"] or 0,
        "sales_by_day":   [dict(r) for r in sales_by_day],
        "top_items":      [dict(r) for r in top_items],
        "top_debtors":    [dict(r) for r in top_debtors],
    }
