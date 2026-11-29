"""
db_auth.py — Database layer for authentication tables
=======================================================
What this file does:
  Manages five extra tables (users, sessions, settings, customers_ext,
  products_ext are NOT here — only auth/settings tables live here).

  Tables (all created with IF NOT EXISTS so the existing Docker volume keeps
  working and existing rows in customers / products are untouched):

    users(id, username UNIQUE, name, role, password_hash, salt,
          failed_attempts, locked_until, created_at)
    sessions(id, user_id, token_hash UNIQUE, expires_at)
    settings(user_id, language, wake_enabled, strict_wake, speech_rate, theme)

  A demo "owner" account (username=demo, password=demo1234) is seeded ONLY
  when the users table is empty. See README for the security note about this.

This file imports db.py's _connect() so both use the same SQLite file.
"""

import sys, os
sys.path.insert(0, os.path.dirname(__file__))

from db import _connect, get_conn, _ensure_column   # re-use the same DB file and row_factory

# ---------------------------------------------------------------------------
# Schema DDL
# ---------------------------------------------------------------------------

_CREATE_USERS = """
CREATE TABLE IF NOT EXISTS users (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    username        TEXT    UNIQUE NOT NULL,
    name            TEXT    NOT NULL,
    role            TEXT    NOT NULL DEFAULT 'staff',  -- 'owner' or 'staff'
    password_hash   TEXT    NOT NULL,
    salt            TEXT    NOT NULL,
    failed_attempts INTEGER NOT NULL DEFAULT 0,
    locked_until    TEXT,                               -- ISO-8601 UTC or NULL
    onboarded       INTEGER NOT NULL DEFAULT 0,         -- 0 = new user, 1 = onboarded
    created_at      TEXT    NOT NULL DEFAULT (datetime('now'))
);
"""

_CREATE_SESSIONS = """
CREATE TABLE IF NOT EXISTS sessions (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_hash  TEXT    UNIQUE NOT NULL,   -- SHA-256 hex; plain token is never stored
    expires_at  TEXT    NOT NULL           -- ISO-8601 UTC string
);
"""

_CREATE_SETTINGS = """
CREATE TABLE IF NOT EXISTS settings (
    user_id      INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    language     TEXT    NOT NULL DEFAULT 'en',
    wake_name    TEXT    NOT NULL DEFAULT 'Dora',
    wake_enabled INTEGER NOT NULL DEFAULT 0,     -- 0 = off, 1 = on
    strict_wake  INTEGER NOT NULL DEFAULT 1,     -- 1 = strict (requires filler)
    speech_rate  REAL    NOT NULL DEFAULT 1.0,
    theme        TEXT    NOT NULL DEFAULT 'system'  -- 'system','light','dark'
);
"""


def init_auth_tables() -> None:
    """
    Create auth tables and seed the demo owner account (once, when empty).

    ⚠️  DEMO ACCOUNT: username=demo, password=demo1234
    This is a PUBLIC demo account for hackathon judges. Remove or change it
    before any real deployment.
    """
    # Import here to avoid circular imports at module load time.
    import auth as auth_module

    with get_conn() as conn:
        conn.execute(_CREATE_USERS)
        conn.execute(_CREATE_SESSIONS)
        conn.execute(_CREATE_SETTINGS)

        # Safe migrations for pre-existing volumes
        _ensure_column(conn, "users", "onboarded", "INTEGER NOT NULL DEFAULT 0")
        _ensure_column(conn, "settings", "wake_name", "TEXT NOT NULL DEFAULT 'Dora'")

        # Seed demo owner only when users table is completely empty.
        count = conn.execute("SELECT COUNT(*) FROM users").fetchone()[0]
        if count == 0:
            pw_hash, salt = auth_module.hash_password("demo1234")
            conn.execute(
                """INSERT INTO users (username, name, role, password_hash, salt, onboarded)
                   VALUES (?, ?, ?, ?, ?, 1)""",
                ("demo", "Demo Owner", "owner", pw_hash, salt),
            )
            # Insert default settings row for demo user.
            demo_id = conn.execute(
                "SELECT id FROM users WHERE username = 'demo'"
            ).fetchone()[0]
            conn.execute(
                "INSERT OR IGNORE INTO settings (user_id) VALUES (?)",
                (demo_id,),
            )
            print(
                "\n[VoiceLedger] Demo account seeded: username=demo password=demo1234\n"
                "             This is a PUBLIC demo account — do not use in production.\n"
            )


# ---------------------------------------------------------------------------
# User helpers
# ---------------------------------------------------------------------------

def get_user_by_username(username: str) -> dict | None:
    """Case-insensitive lookup by username."""
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM users WHERE LOWER(username) = LOWER(?)", (username,)
        ).fetchone()
    return dict(row) if row else None


def get_user_by_id(user_id: int) -> dict | None:
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM users WHERE id = ?", (user_id,)
        ).fetchone()
    return dict(row) if row else None


def get_all_users() -> list[dict]:
    """Return all users (without password_hash/salt for safety)."""
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT id, username, name, role, onboarded, failed_attempts, locked_until, created_at "
            "FROM users ORDER BY created_at"
        ).fetchall()
    return [dict(r) for r in rows]


def create_user(username: str, name: str, role: str,
                password_hash: str, salt: str) -> dict:
    """Insert a new user and return the created row (without hash/salt)."""
    with get_conn() as conn:
        conn.execute(
            """INSERT INTO users (username, name, role, password_hash, salt)
               VALUES (?, ?, ?, ?, ?)""",
            (username, name, role, password_hash, salt),
        )
        row = conn.execute(
            "SELECT id, username, name, role, onboarded, created_at FROM users "
            "WHERE username = ?", (username,)
        ).fetchone()
        # Create default settings row for the new user.
        conn.execute(
            "INSERT OR IGNORE INTO settings (user_id) VALUES (?)",
            (row["id"],),
        )
    return dict(row)


def mark_user_onboarded(user_id: int) -> None:
    """Mark a user as having completed Welcome + How-it-works onboarding."""
    with get_conn() as conn:
        conn.execute("UPDATE users SET onboarded = 1 WHERE id = ?", (user_id,))


def update_password(user_id: int, password_hash: str, salt: str) -> None:
    """Update a user's password hash and salt."""
    with get_conn() as conn:
        conn.execute(
            "UPDATE users SET password_hash = ?, salt = ? WHERE id = ?",
            (password_hash, salt, user_id),
        )


def update_failed_attempts(user_id: int, attempts: int,
                            locked_until: str | None) -> None:
    """Update the failed_attempts counter and optional lockout time."""
    with get_conn() as conn:
        conn.execute(
            "UPDATE users SET failed_attempts = ?, locked_until = ? WHERE id = ?",
            (attempts, locked_until, user_id),
        )


# ---------------------------------------------------------------------------
# Session helpers
# ---------------------------------------------------------------------------

def insert_session(user_id: int, token_hash: str, expires_at: str) -> None:
    """Store a new session. token_hash is the SHA-256 hex of the plain token."""
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO sessions (user_id, token_hash, expires_at) VALUES (?, ?, ?)",
            (user_id, token_hash, expires_at),
        )


def get_session_by_hash(token_hash: str) -> dict | None:
    """Look up a session by its token hash."""
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM sessions WHERE token_hash = ?", (token_hash,)
        ).fetchone()
    return dict(row) if row else None


def delete_session(session_id: int) -> None:
    """Delete a session by ID (used for logout and expired-token cleanup)."""
    with get_conn() as conn:
        conn.execute("DELETE FROM sessions WHERE id = ?", (session_id,))


def delete_sessions_for_user(user_id: int) -> None:
    """Delete all sessions for a user (used when password changes)."""
    with get_conn() as conn:
        conn.execute("DELETE FROM sessions WHERE user_id = ?", (user_id,))


# ---------------------------------------------------------------------------
# Settings helpers
# ---------------------------------------------------------------------------

def get_settings(user_id: int) -> dict | None:
    """Return the settings row for a user."""
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM settings WHERE user_id = ?", (user_id,)
        ).fetchone()
    return dict(row) if row else None


def upsert_settings(user_id: int, **fields) -> dict:
    """
    Update any subset of settings fields.
    Allowed keys: language, wake_name, wake_enabled, strict_wake, speech_rate, theme.
    """
    allowed = {"language", "wake_name", "wake_enabled", "strict_wake", "speech_rate", "theme"}
    updates = {k: v for k, v in fields.items() if k in allowed}
    if not updates:
        return get_settings(user_id) or {}
    set_clause = ", ".join(f"{k} = ?" for k in updates)
    values = list(updates.values()) + [user_id]
    with get_conn() as conn:
        conn.execute(
            f"UPDATE settings SET {set_clause} WHERE user_id = ?", values
        )
        row = conn.execute(
            "SELECT * FROM settings WHERE user_id = ?", (user_id,)
        ).fetchone()
    return dict(row) if row else {}
