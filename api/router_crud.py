"""
router_crud.py — Customers, Products, and Reports endpoints
=============================================================
What this file does:
  Provides all the data-management endpoints added in Phase 3.
  Every endpoint requires a valid Bearer token.
  Delete endpoints require the owner role.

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

from fastapi import APIRouter, Depends, HTTPException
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
    balance: float = Field(0.0)

class CustomerUpdate(BaseModel):
    name: str = Field(..., min_length=1, max_length=100)

class ProductIn(BaseModel):
    name:  str   = Field(..., min_length=1, max_length=100)
    unit:  str   = Field(..., min_length=1, max_length=20)
    price: float = Field(..., ge=0)
    stock: float = Field(0.0, ge=0)

class ProductUpdate(BaseModel):
    name:  Optional[str]   = None
    unit:  Optional[str]   = None
    price: Optional[float] = None
    stock: Optional[float] = None


# ---------------------------------------------------------------------------
# Customers
# ---------------------------------------------------------------------------

@router.get("/api/customers")
def list_customers(user: dict = Depends(auth.get_current_user)):
    """Return all customers with their current balances."""
    return db.get_all_customers()


@router.post("/api/customers", status_code=201)
def create_customer(
    req:  CustomerIn,
    user: dict = Depends(auth.get_current_user),
):
    """Create a new customer. Returns the created row."""
    # Reject duplicates.
    if db.get_customer_by_name(req.name):
        raise HTTPException(status_code=409,
                            detail=f"Customer '{req.name}' already exists.")
    with db.get_conn() as conn:
        conn.execute(
            "INSERT INTO customers (name, balance) VALUES (?, ?)",
            (req.name, req.balance),
        )
        row = conn.execute(
            "SELECT * FROM customers WHERE name = ?", (req.name,)
        ).fetchone()
    return dict(row)


@router.put("/api/customers/{cid}")
def update_customer(
    cid:  int,
    req:  CustomerUpdate,
    user: dict = Depends(auth.get_current_user),
):
    """Rename a customer."""
    if not db.get_customer_by_id(cid):
        raise HTTPException(status_code=404, detail="Customer not found.")
    with db.get_conn() as conn:
        conn.execute("UPDATE customers SET name = ? WHERE id = ?", (req.name, cid))
        row = conn.execute("SELECT * FROM customers WHERE id = ?", (cid,)).fetchone()
    return dict(row)


@router.delete("/api/customers/{cid}")
def delete_customer(
    cid:   int,
    owner: dict = Depends(auth.require_owner),
):
    """Delete a customer and their transaction history (owner only)."""
    if not db.get_customer_by_id(cid):
        raise HTTPException(status_code=404, detail="Customer not found.")
    with db.get_conn() as conn:
        conn.execute("DELETE FROM transactions WHERE customer_id = ?", (cid,))
        conn.execute("DELETE FROM customers WHERE id = ?", (cid,))
    return {"message": "Customer deleted."}


@router.get("/api/customers/{cid}/transactions")
def customer_transactions(
    cid:  int,
    user: dict = Depends(auth.get_current_user),
):
    """Return all transactions for a specific customer (newest first)."""
    if not db.get_customer_by_id(cid):
        raise HTTPException(status_code=404, detail="Customer not found.")
    with db.get_conn() as conn:
        rows = conn.execute(
            "SELECT t.*, p.name AS product_name "
            "FROM transactions t "
            "LEFT JOIN products p ON t.product_id = p.id "
            "WHERE t.customer_id = ? ORDER BY t.id DESC",
            (cid,),
        ).fetchall()
    return [dict(r) for r in rows]


# ---------------------------------------------------------------------------
# Products
# ---------------------------------------------------------------------------

@router.get("/api/products")
def list_products(user: dict = Depends(auth.get_current_user)):
    """Return all products with current stock and price."""
    return db.get_all_products()


@router.post("/api/products", status_code=201)
def create_product(
    req:  ProductIn,
    user: dict = Depends(auth.get_current_user),
):
    """Create a new product."""
    if db.get_product_by_name(req.name):
        raise HTTPException(status_code=409,
                            detail=f"Product '{req.name}' already exists.")
    with db.get_conn() as conn:
        conn.execute(
            "INSERT INTO products (name, unit, price, stock) VALUES (?, ?, ?, ?)",
            (req.name, req.unit, req.price, req.stock),
        )
        row = conn.execute(
            "SELECT * FROM products WHERE name = ?", (req.name,)
        ).fetchone()
    return dict(row)


@router.put("/api/products/{pid}")
def update_product(
    pid:  int,
    req:  ProductUpdate,
    user: dict = Depends(auth.get_current_user),
):
    """Update any subset of product fields."""
    product = db.get_product_by_id(pid)
    if not product:
        raise HTTPException(status_code=404, detail="Product not found.")
    updates = {}
    if req.name  is not None: updates["name"]  = req.name
    if req.unit  is not None: updates["unit"]  = req.unit
    if req.price is not None: updates["price"] = req.price
    if req.stock is not None: updates["stock"] = req.stock
    if not updates:
        return product
    set_clause = ", ".join(f"{k} = ?" for k in updates)
    values     = list(updates.values()) + [pid]
    with db.get_conn() as conn:
        conn.execute(f"UPDATE products SET {set_clause} WHERE id = ?", values)
        row = conn.execute("SELECT * FROM products WHERE id = ?", (pid,)).fetchone()
    return dict(row)


@router.delete("/api/products/{pid}")
def delete_product(
    pid:   int,
    owner: dict = Depends(auth.require_owner),
):
    """Delete a product (owner only)."""
    if not db.get_product_by_id(pid):
        raise HTTPException(status_code=404, detail="Product not found.")
    with db.get_conn() as conn:
        conn.execute("DELETE FROM products WHERE id = ?", (pid,))
    return {"message": "Product deleted."}


# ---------------------------------------------------------------------------
# Reports
# ---------------------------------------------------------------------------

@router.get("/api/reports/summary")
def reports_summary(
    days: int  = 7,
    user: dict = Depends(auth.get_current_user),
):
    """
    Return a summary for the last `days` days:
      • total_sales      — total sales amount
      • total_payments   — total payment amount
      • sales_by_day     — list of {date, amount} for the bar chart
      • top_items        — top 5 products by sales count
      • top_debtors      — top 5 customers by outstanding balance
    """
    with db.get_conn() as conn:
        # Daily sales aggregated.
        sales_by_day = conn.execute(
            """SELECT DATE(created_at) AS day, SUM(amount) AS amount
               FROM transactions
               WHERE kind = 'sale'
                 AND DATE(created_at) >= DATE('now', ? || ' days')
               GROUP BY day
               ORDER BY day""",
            (f"-{days}",),
        ).fetchall()

        # Totals.
        totals = conn.execute(
            """SELECT
                 SUM(CASE WHEN kind='sale'    THEN amount ELSE 0 END) AS total_sales,
                 SUM(CASE WHEN kind='payment' THEN amount ELSE 0 END) AS total_payments
               FROM transactions
               WHERE DATE(created_at) >= DATE('now', ? || ' days')""",
            (f"-{days}",),
        ).fetchone()

        # Top items (by number of sale transactions involving them).
        top_items = conn.execute(
            """SELECT p.name, COUNT(*) AS count, SUM(t.amount) AS amount
               FROM transactions t
               JOIN products p ON t.product_id = p.id
               WHERE t.kind = 'sale'
                 AND DATE(t.created_at) >= DATE('now', ? || ' days')
               GROUP BY p.name
               ORDER BY count DESC
               LIMIT 5""",
            (f"-{days}",),
        ).fetchall()

        # Top debtors by current balance.
        top_debtors = conn.execute(
            "SELECT name, balance FROM customers WHERE balance > 0 "
            "ORDER BY balance DESC LIMIT 5"
        ).fetchall()

    return {
        "days":           days,
        "total_sales":    totals["total_sales"]    or 0,
        "total_payments": totals["total_payments"] or 0,
        "sales_by_day":   [dict(r) for r in sales_by_day],
        "top_items":      [dict(r) for r in top_items],
        "top_debtors":    [dict(r) for r in top_debtors],
    }
