"""
db.py — Database layer for VoiceLedger
=======================================
Responsibilities
----------------
1. Open (and create) the SQLite database at a path set by the DB_PATH env var.
2. Create the four tables if they don't exist yet.
3. Seed the database with demo customers and products (only when empty).
4. Expose small helper functions used by main.py for all CRUD operations.

We use Python's built-in `sqlite3` module so there are no extra ORM deps.
Row dicts are returned as plain Python dicts so callers don't need to know
about sqlite3.Row objects.
"""

import os
import sqlite3
from contextlib import contextmanager
from datetime import date, datetime

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

# DB_PATH can be overridden via an environment variable (handy for Docker).
# Default keeps the file next to the api/ folder during local development.
DB_PATH: str = os.getenv("DB_PATH", "/data/voiceledger.db")

# ---------------------------------------------------------------------------
# Seed data — only inserted when the table is empty
# ---------------------------------------------------------------------------

SEED_CUSTOMERS = [
    # (name, opening_balance)
    ("Ramesh", 400.0),
    ("Suresh", 0.0),
    ("Lakshmi", 0.0),
    ("Priya", 0.0),
]

SEED_PRODUCTS = [
    # (name, unit, price_per_unit, opening_stock)
    ("rice",     "kg",  80.0, 40.0),
    ("sugar",    "kg",  45.0, 20.0),
    ("atta",     "kg",  40.0, 25.0),
    ("tea",      "kg", 300.0,  8.0),   # stock < 10 → will appear in low-stock
    ("biscuits", "pkt",  10.0, 15.0),
]

# ---------------------------------------------------------------------------
# Connection helper
# ---------------------------------------------------------------------------

def _connect() -> sqlite3.Connection:
    """Open a connection to the SQLite file and configure it for dict rows."""
    conn = sqlite3.connect(DB_PATH)
    # row_factory lets us use column names instead of positional indices.
    conn.row_factory = sqlite3.Row
    # Enable WAL mode for slightly better concurrent reads.
    conn.execute("PRAGMA journal_mode=WAL")
    # Enforce foreign-key constraints at the SQLite level.
    conn.execute("PRAGMA foreign_keys=ON")
    return conn


@contextmanager
def get_conn():
    """
    Context manager that yields an open connection and commits on success
    or rolls back on any exception.

    Usage:
        with get_conn() as conn:
            conn.execute(...)
    """
    conn = _connect()
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()

# ---------------------------------------------------------------------------
# Schema creation
# ---------------------------------------------------------------------------

_CREATE_CUSTOMERS = """
CREATE TABLE IF NOT EXISTS customers (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    name    TEXT    UNIQUE NOT NULL,
    balance REAL    NOT NULL DEFAULT 0
);
"""

_CREATE_PRODUCTS = """
CREATE TABLE IF NOT EXISTS products (
    id    INTEGER PRIMARY KEY AUTOINCREMENT,
    name  TEXT    UNIQUE NOT NULL,
    unit  TEXT    NOT NULL,
    price REAL    NOT NULL DEFAULT 0,
    stock REAL    NOT NULL DEFAULT 0
);
"""

_CREATE_TRANSACTIONS = """
CREATE TABLE IF NOT EXISTS transactions (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    kind        TEXT    NOT NULL,          -- 'sale' or 'payment'
    customer_id INTEGER REFERENCES customers(id),
    product_id  INTEGER REFERENCES products(id),
    qty         REAL,
    amount      REAL,
    status      TEXT,                      -- 'paid' or 'baaki'
    created_at  TEXT    NOT NULL DEFAULT (datetime('now'))
);
"""

_CREATE_VOICE_LOGS = """
CREATE TABLE IF NOT EXISTS voice_logs (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    transcript  TEXT    NOT NULL,
    intent      TEXT,
    confidence  REAL,
    created_at  TEXT    NOT NULL DEFAULT (datetime('now'))
);
"""


def init_db() -> None:
    """
    Create all tables and insert seed rows.
    Safe to call every time the app starts (IF NOT EXISTS guards DDL,
    and we check rowcount before seeding).
    """
    with get_conn() as conn:
        conn.execute(_CREATE_CUSTOMERS)
        conn.execute(_CREATE_PRODUCTS)
        conn.execute(_CREATE_TRANSACTIONS)
        conn.execute(_CREATE_VOICE_LOGS)

        # Only seed if the tables are empty.
        if conn.execute("SELECT COUNT(*) FROM customers").fetchone()[0] == 0:
            conn.executemany(
                "INSERT INTO customers (name, balance) VALUES (?, ?)",
                SEED_CUSTOMERS,
            )

        if conn.execute("SELECT COUNT(*) FROM products").fetchone()[0] == 0:
            conn.executemany(
                "INSERT INTO products (name, unit, price, stock) VALUES (?, ?, ?, ?)",
                SEED_PRODUCTS,
            )


# ---------------------------------------------------------------------------
# Customer helpers
# ---------------------------------------------------------------------------

def get_all_customers() -> list[dict]:
    """Return every customer row as a list of dicts."""
    with get_conn() as conn:
        rows = conn.execute("SELECT * FROM customers ORDER BY name").fetchall()
    return [dict(r) for r in rows]


def get_customer_by_name(name: str) -> dict | None:
    """
    Case-insensitive exact lookup by name.
    Returns None when no match is found.
    """
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM customers WHERE LOWER(name) = LOWER(?)", (name,)
        ).fetchone()
    return dict(row) if row else None


def get_customer_by_id(cid: int) -> dict | None:
    with get_conn() as conn:
        row = conn.execute("SELECT * FROM customers WHERE id = ?", (cid,)).fetchone()
    return dict(row) if row else None


# ---------------------------------------------------------------------------
# Product helpers
# ---------------------------------------------------------------------------

def get_all_products() -> list[dict]:
    """Return every product row."""
    with get_conn() as conn:
        rows = conn.execute("SELECT * FROM products ORDER BY name").fetchall()
    return [dict(r) for r in rows]


def get_product_by_name(name: str) -> dict | None:
    """Case-insensitive exact lookup by product name."""
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM products WHERE LOWER(name) = LOWER(?)", (name,)
        ).fetchone()
    return dict(row) if row else None


def get_product_by_id(pid: int) -> dict | None:
    with get_conn() as conn:
        row = conn.execute("SELECT * FROM products WHERE id = ?", (pid,)).fetchone()
    return dict(row) if row else None


def get_low_stock_products(threshold: float = 10.0) -> list[dict]:
    """Products whose current stock is below `threshold`."""
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM products WHERE stock < ? ORDER BY stock", (threshold,)
        ).fetchall()
    return [dict(r) for r in rows]


# ---------------------------------------------------------------------------
# Transaction helpers
# ---------------------------------------------------------------------------

def get_todays_transactions() -> list[dict]:
    """All transactions created today (in UTC — SQLite datetime('now') is UTC)."""
    today = date.today().isoformat()          # e.g. '2026-11-29'
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM transactions WHERE DATE(created_at) = ? ORDER BY id DESC",
            (today,),
        ).fetchall()
    return [dict(r) for r in rows]


def get_recent_transactions(n: int = 10) -> list[dict]:
    """The most recent `n` transactions across all time."""
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM transactions ORDER BY id DESC LIMIT ?", (n,)
        ).fetchall()
    return [dict(r) for r in rows]


def save_transaction_atomic(
    *,
    kind: str,
    customer_id: int,
    product_id: int | None,
    qty: float | None,
    amount: float,
    status: str,
) -> dict:
    """
    Insert a transaction row, adjust stock and customer balance — all inside
    ONE database transaction so a failure in any step leaves the DB unchanged.

    Rules:
    • Sale + baaki  → stock ↓ by qty, customer balance ↑ by amount
    • Sale + paid   → stock ↓ by qty, balance unchanged
    • Payment       → customer balance ↓ by amount
    """
    conn = _connect()
    try:
        # 1. Insert transaction row.
        cur = conn.execute(
            """INSERT INTO transactions
               (kind, customer_id, product_id, qty, amount, status)
               VALUES (?, ?, ?, ?, ?, ?)""",
            (kind, customer_id, product_id, qty, amount, status),
        )
        txn_id = cur.lastrowid

        if kind == "sale":
            # 2a. Deduct stock.
            if product_id is not None and qty is not None:
                conn.execute(
                    "UPDATE products SET stock = stock - ? WHERE id = ?",
                    (qty, product_id),
                )
            # 2b. Add to balance only if the customer hasn't paid yet.
            if status == "baaki":
                conn.execute(
                    "UPDATE customers SET balance = balance + ? WHERE id = ?",
                    (amount, customer_id),
                )

        elif kind == "payment":
            # 3. Reduce balance — payment clears debt.
            conn.execute(
                "UPDATE customers SET balance = balance - ? WHERE id = ?",
                (amount, customer_id),
            )

        conn.commit()

        # Fetch and return the freshly inserted row.
        row = conn.execute(
            "SELECT * FROM transactions WHERE id = ?", (txn_id,)
        ).fetchone()
        return dict(row)

    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


# ---------------------------------------------------------------------------
# Voice log helper
# ---------------------------------------------------------------------------

def log_voice(transcript: str, intent: str | None, confidence: float | None) -> None:
    """Persist an NLU result so the shop owner can review past voice commands."""
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO voice_logs (transcript, intent, confidence) VALUES (?, ?, ?)",
            (transcript, intent, confidence),
        )


# ---------------------------------------------------------------------------
# Reset helper
# ---------------------------------------------------------------------------

def reset_db() -> None:
    """
    Wipe all rows from every table and re-seed with the original demo data.
    Useful for hackathon demos and test isolation.
    """
    with get_conn() as conn:
        conn.execute("DELETE FROM voice_logs")
        conn.execute("DELETE FROM transactions")
        conn.execute("DELETE FROM products")
        conn.execute("DELETE FROM customers")
        conn.executemany(
            "INSERT INTO customers (name, balance) VALUES (?, ?)", SEED_CUSTOMERS
        )
        conn.executemany(
            "INSERT INTO products (name, unit, price, stock) VALUES (?, ?, ?, ?)",
            SEED_PRODUCTS,
        )
