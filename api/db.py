"""
db.py — Database layer for VoiceLedger (per-user isolated shop data)
=====================================================================
Responsibilities:
  1. Open (and create) the SQLite database at a path set by the DB_PATH env var.
  2. Create tables with IF NOT EXISTS + safe ALTER TABLE migrations so existing
     Docker volumes keep working without data loss.
  3. Scope all customers, products, transactions, and voice_logs by `user_id`
     so each user has their own isolated shop data.
  4. Seed demo data for the demo owner (user_id=1) when empty.
"""

import os
import sqlite3
from contextlib import contextmanager
from datetime import date

DB_PATH: str = os.getenv("DB_PATH", "./voiceledger.db")

SEED_CUSTOMERS = [
    ("Ramesh", 400.0),
    ("Suresh", 0.0),
    ("Lakshmi", 0.0),
    ("Priya", 0.0),
]

SEED_PRODUCTS = [
    ("rice",     "kg",  80.0, 40.0),
    ("sugar",    "kg",  45.0, 20.0),
    ("atta",     "kg",  40.0, 25.0),
    ("tea",      "kg", 300.0,  8.0),
    ("biscuits", "pkt", 10.0, 15.0),
]


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA foreign_keys=ON")
    return conn


@contextmanager
def get_conn():
    conn = _connect()
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


_CREATE_CUSTOMERS = """
CREATE TABLE IF NOT EXISTS customers (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL DEFAULT 1,
    name    TEXT    NOT NULL,
    balance REAL    NOT NULL DEFAULT 0,
    UNIQUE(user_id, name)
);
"""

_CREATE_PRODUCTS = """
CREATE TABLE IF NOT EXISTS products (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL DEFAULT 1,
    name    TEXT    NOT NULL,
    unit    TEXT    NOT NULL,
    price   REAL    NOT NULL DEFAULT 0,
    stock   REAL    NOT NULL DEFAULT 0,
    UNIQUE(user_id, name)
);
"""

_CREATE_TRANSACTIONS = """
CREATE TABLE IF NOT EXISTS transactions (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id     INTEGER NOT NULL DEFAULT 1,
    kind        TEXT    NOT NULL,
    customer_id INTEGER REFERENCES customers(id),
    product_id  INTEGER REFERENCES products(id),
    qty         REAL,
    amount      REAL,
    status      TEXT,
    created_at  TEXT    NOT NULL DEFAULT (datetime('now'))
);
"""

_CREATE_VOICE_LOGS = """
CREATE TABLE IF NOT EXISTS voice_logs (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id     INTEGER NOT NULL DEFAULT 1,
    transcript  TEXT    NOT NULL,
    intent      TEXT,
    confidence  REAL,
    created_at  TEXT    NOT NULL DEFAULT (datetime('now'))
);
"""


# F-10: Strict allowlists prevent SQL-injection via _ensure_column.
_ALLOWED_TABLES: frozenset[str] = frozenset(
    {"customers", "products", "transactions", "voice_logs", "users", "sessions", "settings"}
)
_ALLOWED_COLUMNS: frozenset[str] = frozenset(
    {"user_id", "onboarded", "wake_name"}
)


def _ensure_column(conn: sqlite3.Connection, table: str, col: str, ddl: str) -> None:
    """Safely add a column to an existing table if it does not exist yet.

    Only tables in _ALLOWED_TABLES and columns in _ALLOWED_COLUMNS are
    permitted.  Any other value raises ValueError immediately so that a
    programmer mistake is caught at startup rather than silently injecting SQL.
    """
    if table not in _ALLOWED_TABLES:
        raise ValueError(f"_ensure_column: table '{table}' is not in the allowlist.")
    if col not in _ALLOWED_COLUMNS:
        raise ValueError(f"_ensure_column: column '{col}' is not in the allowlist.")
    cols = [r["name"] for r in conn.execute(f"PRAGMA table_info({table})").fetchall()]
    if col not in cols:
        conn.execute(f"ALTER TABLE {table} ADD COLUMN {col} {ddl}")


def init_db() -> None:
    """Create tables, migrate existing columns if needed, and seed demo data."""
    with get_conn() as conn:
        conn.execute(_CREATE_CUSTOMERS)
        conn.execute(_CREATE_PRODUCTS)
        conn.execute(_CREATE_TRANSACTIONS)
        conn.execute(_CREATE_VOICE_LOGS)

        # Safe migrations for pre-existing volumes
        for tbl in ("customers", "products", "transactions", "voice_logs"):
            _ensure_column(conn, tbl, "user_id", "INTEGER NOT NULL DEFAULT 1")

        if conn.execute("SELECT COUNT(*) FROM customers").fetchone()[0] == 0:
            conn.executemany(
                "INSERT INTO customers (user_id, name, balance) VALUES (1, ?, ?)",
                SEED_CUSTOMERS,
            )

        if conn.execute("SELECT COUNT(*) FROM products").fetchone()[0] == 0:
            conn.executemany(
                "INSERT INTO products (user_id, name, unit, price, stock) VALUES (1, ?, ?, ?, ?)",
                SEED_PRODUCTS,
            )


# ---------------------------------------------------------------------------
# Customer helpers (scoped by user_id)
# ---------------------------------------------------------------------------

def get_all_customers(user_id: int = 1) -> list[dict]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM customers WHERE user_id = ? ORDER BY name", (user_id,)
        ).fetchall()
    return [dict(r) for r in rows]


def get_customer_by_name(name: str, user_id: int = 1) -> dict | None:
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM customers WHERE user_id = ? AND LOWER(name) = LOWER(?)",
            (user_id, name),
        ).fetchone()
    return dict(row) if row else None


def get_customer_by_id(cid: int, user_id: int = 1) -> dict | None:
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM customers WHERE id = ? AND user_id = ?", (cid, user_id)
        ).fetchone()
    return dict(row) if row else None


# ---------------------------------------------------------------------------
# Product helpers (scoped by user_id)
# ---------------------------------------------------------------------------

def get_all_products(user_id: int = 1) -> list[dict]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM products WHERE user_id = ? ORDER BY name", (user_id,)
        ).fetchall()
    return [dict(r) for r in rows]


def get_product_by_name(name: str, user_id: int = 1) -> dict | None:
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM products WHERE user_id = ? AND LOWER(name) = LOWER(?)",
            (user_id, name),
        ).fetchone()
    return dict(row) if row else None


def get_product_by_id(pid: int, user_id: int = 1) -> dict | None:
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM products WHERE id = ? AND user_id = ?", (pid, user_id)
        ).fetchone()
    return dict(row) if row else None


def get_low_stock_products(threshold: float = 10.0, user_id: int = 1) -> list[dict]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM products WHERE user_id = ? AND stock < ? ORDER BY stock",
            (user_id, threshold),
        ).fetchall()
    return [dict(r) for r in rows]


# ---------------------------------------------------------------------------
# Transaction helpers (scoped by user_id)
# ---------------------------------------------------------------------------

def get_todays_transactions(user_id: int = 1) -> list[dict]:
    today = date.today().isoformat()
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM transactions WHERE user_id = ? AND DATE(created_at) = ? ORDER BY id DESC",
            (user_id, today),
        ).fetchall()
    return [dict(r) for r in rows]


def get_recent_transactions(n: int = 10, user_id: int = 1) -> list[dict]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM transactions WHERE user_id = ? ORDER BY id DESC LIMIT ?",
            (user_id, n),
        ).fetchall()
    return [dict(r) for r in rows]


def save_transaction_atomic(
    *,
    user_id: int = 1,
    kind: str,
    customer_id: int,
    product_id: int | None,
    qty: float | None,
    amount: float,
    status: str,
) -> dict:
    """Insert transaction, adjust stock and customer balance in one atomic DB transaction."""
    conn = _connect()
    try:
        cur = conn.execute(
            """INSERT INTO transactions
               (user_id, kind, customer_id, product_id, qty, amount, status)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (user_id, kind, customer_id, product_id, qty, amount, status),
        )
        txn_id = cur.lastrowid

        if kind == "sale":
            if product_id is not None and qty is not None:
                conn.execute(
                    "UPDATE products SET stock = stock - ? WHERE id = ? AND user_id = ?",
                    (qty, product_id, user_id),
                )
            if status == "baaki":
                conn.execute(
                    "UPDATE customers SET balance = balance + ? WHERE id = ? AND user_id = ?",
                    (amount, customer_id, user_id),
                )

        elif kind == "payment":
            conn.execute(
                "UPDATE customers SET balance = balance - ? WHERE id = ? AND user_id = ?",
                (amount, customer_id, user_id),
            )

        conn.commit()
        row = conn.execute(
            "SELECT * FROM transactions WHERE id = ?", (txn_id,)
        ).fetchone()
        return dict(row)
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def log_voice(
    transcript: str,
    intent: str | None,
    confidence: float | None,
    user_id: int = 1,
) -> None:
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO voice_logs (user_id, transcript, intent, confidence) VALUES (?, ?, ?, ?)",
            (user_id, transcript, intent, confidence),
        )


def reset_db(user_id: int = 1) -> None:
    """
    Reset shop data for `user_id` and restore the original demo seed data.
    Users, sessions, and settings tables are NEVER deleted.
    """
    with get_conn() as conn:
        conn.execute("DELETE FROM voice_logs WHERE user_id = ?", (user_id,))
        conn.execute("DELETE FROM transactions WHERE user_id = ?", (user_id,))
        conn.execute("DELETE FROM products WHERE user_id = ?", (user_id,))
        conn.execute("DELETE FROM customers WHERE user_id = ?", (user_id,))
        conn.executemany(
            "INSERT INTO customers (user_id, name, balance) VALUES (?, ?, ?)",
            [(user_id, n, b) for n, b in SEED_CUSTOMERS],
        )
        conn.executemany(
            "INSERT INTO products (user_id, name, unit, price, stock) VALUES (?, ?, ?, ?, ?)",
            [(user_id, n, u, p, s) for n, u, p, s in SEED_PRODUCTS],
        )
