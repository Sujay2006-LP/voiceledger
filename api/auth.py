"""
auth.py — Authentication helpers for VoiceLedger
==================================================
What this file does:
  • Hash passwords with PBKDF2-HMAC-SHA256 (a random salt per user, 200 000
    iterations). Never stores or logs plain passwords.
  • Compare hashes with hmac.compare_digest to prevent timing attacks.
  • Generate session tokens (secrets.token_urlsafe(32)) and store only their
    SHA-256 hash in the DB.
  • Lock an account for 60 seconds after 5 consecutive failed logins.
  • Provide get_current_user() — a dependency that every protected endpoint
    uses to validate the Bearer token and return the user row.

Nothing here writes to the database directly; it calls db_auth functions.
"""

import hashlib
import hmac
import os
import secrets
from datetime import datetime, timedelta, timezone
from typing import Optional

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

import db_auth  # the auth-specific DB helpers (users, sessions, settings)

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

PBKDF2_ITERATIONS = 210_000     # A-14: meets NIST SP 800-132 (2023) recommendation of >= 210 000
SALT_BYTES        = 32          # bytes of random salt per user
TOKEN_BYTES       = 32          # secrets.token_urlsafe(32) → 43 URL-safe chars
SESSION_DAYS      = 7           # tokens expire after 7 days
MAX_FAILED        = 5           # failed attempts before lockout
LOCKOUT_SECONDS   = 60          # lockout duration

# HTTPBearer reads the "Authorization: Bearer <token>" header.
_bearer = HTTPBearer(auto_error=False)


# ---------------------------------------------------------------------------
# Password hashing
# ---------------------------------------------------------------------------

def hash_password(plain: str) -> tuple[str, str]:
    """
    Hash `plain` and return (hex_hash, hex_salt).

    Both values are hex strings — safe to store in TEXT columns.
    The salt is freshly generated (random 32 bytes) on every call.
    """
    salt_bytes = os.urandom(SALT_BYTES)
    dk = hashlib.pbkdf2_hmac(
        "sha256",
        plain.encode("utf-8"),
        salt_bytes,
        PBKDF2_ITERATIONS,
    )
    return dk.hex(), salt_bytes.hex()


def verify_password(plain: str, stored_hash: str, stored_salt: str) -> bool:
    """
    Re-hash `plain` with the same salt and compare with hmac.compare_digest
    to avoid timing-based side-channel leaks.

    Returns True only when the password is correct.
    """
    salt_bytes = bytes.fromhex(stored_salt)
    dk = hashlib.pbkdf2_hmac(
        "sha256",
        plain.encode("utf-8"),
        salt_bytes,
        PBKDF2_ITERATIONS,
    )
    # hmac.compare_digest prevents timing attacks.
    return hmac.compare_digest(dk.hex(), stored_hash)


# ---------------------------------------------------------------------------
# Session tokens
# ---------------------------------------------------------------------------

def _hash_token(token: str) -> str:
    """SHA-256 hash of a token (hex string). Only the hash is stored in DB."""
    return hashlib.sha256(token.encode()).hexdigest()


def create_session(user_id: int) -> str:
    """
    Generate a new session token, store its hash in the DB, return the
    plain token to the caller (sent to the client once; never stored again).
    """
    token = secrets.token_urlsafe(TOKEN_BYTES)
    token_hash = _hash_token(token)
    expires_at = datetime.now(timezone.utc) + timedelta(days=SESSION_DAYS)
    db_auth.insert_session(user_id, token_hash, expires_at.isoformat())
    return token  # plain token returned to client; we keep only the hash


def validate_session(token: str) -> Optional[dict]:
    """
    Look up the token hash in DB. Return the user row if the session exists
    and has not expired; return None otherwise.
    """
    token_hash = _hash_token(token)
    session = db_auth.get_session_by_hash(token_hash)
    if session is None:
        return None
    # Check expiry (stored as ISO-8601 UTC string).
    exp = datetime.fromisoformat(session["expires_at"])
    if exp.tzinfo is None:
        exp = exp.replace(tzinfo=timezone.utc)
    if datetime.now(timezone.utc) > exp:
        db_auth.delete_session(session["id"])
        return None
    # Return the full user row.
    return db_auth.get_user_by_id(session["user_id"])


def invalidate_session(token: str) -> None:
    """Delete the session for this token (logout)."""
    token_hash = _hash_token(token)
    session = db_auth.get_session_by_hash(token_hash)
    if session:
        db_auth.delete_session(session["id"])


# ---------------------------------------------------------------------------
# Lockout helpers
# ---------------------------------------------------------------------------

def record_failed_attempt(user_id: int) -> None:
    """
    Increment failed_attempts. If >= MAX_FAILED, set locked_until to now + 60s.
    """
    user = db_auth.get_user_by_id(user_id)
    if user is None:
        return
    attempts = (user["failed_attempts"] or 0) + 1
    locked_until = None
    if attempts >= MAX_FAILED:
        locked_until = (
            datetime.now(timezone.utc) + timedelta(seconds=LOCKOUT_SECONDS)
        ).isoformat()
    db_auth.update_failed_attempts(user_id, attempts, locked_until)


def clear_failed_attempts(user_id: int) -> None:
    """Reset failed attempts and lock after a successful login."""
    db_auth.update_failed_attempts(user_id, 0, None)


def is_locked(user: dict) -> bool:
    """Return True if the account is currently locked."""
    if not user.get("locked_until"):
        return False
    locked_until = datetime.fromisoformat(user["locked_until"])
    if locked_until.tzinfo is None:
        locked_until = locked_until.replace(tzinfo=timezone.utc)
    return datetime.now(timezone.utc) < locked_until


# ---------------------------------------------------------------------------
# FastAPI dependency — get_current_user
# ---------------------------------------------------------------------------

def get_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(_bearer),
) -> dict:
    """
    FastAPI dependency used on every protected endpoint.

    Usage:
        @app.get("/api/something")
        def something(user = Depends(get_current_user)):
            ...

    Raises HTTP 401 if:
      • No Authorization header is present.
      • The token is not found or is expired.
    Returns the full user row dict on success.
    """
    if credentials is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Bearer token",
            headers={"WWW-Authenticate": "Bearer"},
        )
    user = validate_session(credentials.credentials)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired token",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user


def require_owner(user: dict = Depends(get_current_user)) -> dict:
    """
    Dependency that additionally enforces the 'owner' role.
    Staff get HTTP 403.
    """
    if user.get("role") != "owner":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Owner role required",
        )
    return user
