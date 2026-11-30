"""
router_auth.py — All /api/auth/* and /api/users, /api/settings endpoints
==========================================================================
What this file does:
  Provides a FastAPI APIRouter with every authentication endpoint:

    POST /api/auth/register        — create first user (owner) or staff (owner only)
    POST /api/auth/login           — returns a session token
    POST /api/auth/logout          — invalidates the token
    GET  /api/auth/me              — returns the current user (requires token)
    POST /api/auth/change-password — change own password (requires token)

    GET  /api/users                — list all users (owner only)
    POST /api/users                — create a new staff user (owner only)

    GET  /api/settings             — get caller's settings
    PUT  /api/settings             — update caller's settings

Security rules enforced here:
  • Every endpoint except /register and /login requires a valid Bearer token.
  • Only the owner can add users or list all users.
  • Passwords are never logged or returned in responses.
  • Account locked for 60 s after 5 wrong passwords.
"""

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from pydantic import field_validator
from typing import Literal, Optional

import auth
import db_auth

router = APIRouter()


# ---------------------------------------------------------------------------
# Request / response models
# ---------------------------------------------------------------------------

class RegisterRequest(BaseModel):
    username: str  = Field(..., min_length=3, max_length=50)
    name:     str  = Field(..., min_length=1, max_length=100)
    password: str  = Field(..., min_length=6, max_length=200)
    # role is ignored for the very first registration (auto-becomes owner).
    # For subsequent registrations an owner must supply 'staff' or 'owner'.
    role: Optional[str] = Field("staff")


class LoginRequest(BaseModel):
    username: str
    password: str


class ChangePasswordRequest(BaseModel):
    old_password: str
    new_password: str = Field(..., min_length=6, max_length=200)


# A-04: Valid enum values for settings fields.
_VALID_LANGUAGES = {"en", "hi", "kn", "ta"}
_VALID_THEMES    = {"system", "light", "dark", "high_contrast"}


class SettingsRequest(BaseModel):
    # A-04: Enum-validated strings — Pydantic rejects unlisted values with 422.
    language:     Optional[Literal["en", "hi", "kn", "ta"]] = None
    wake_enabled: Optional[bool]  = None
    strict_wake:  Optional[bool]  = None
    # A-04: Clamp speech_rate to a sensible audible range.
    speech_rate:  Optional[float] = Field(None, ge=0.5, le=3.0)
    theme:        Optional[Literal["system", "light", "dark", "high_contrast"]] = None
    # A-04: wake_name is free text but must be a non-empty string <= 50 chars.
    wake_name:    Optional[str]   = Field(None, min_length=1, max_length=50)


# ---------------------------------------------------------------------------
# POST /api/auth/register
# ---------------------------------------------------------------------------

@router.post("/api/auth/register", status_code=201)
def register(req: RegisterRequest,
             current_user: Optional[dict] = None):
    """
    Register a new user.

    Rules:
      • If users table is empty → no token required; the new user becomes 'owner'.
      • If users already exist → requires a valid owner token.
        (We read the Authorization header manually so the endpoint is not fully
         protected by the dependency — an empty-users system would be unusable.)
    """
    # Check whether this is the very first user.
    all_users = db_auth.get_all_users()
    is_first  = len(all_users) == 0

    if not is_first:
        # Must be called by an owner — reuse the token from the request if
        # the caller passes it.  We do this via a separate endpoint call path:
        # the router_auth_protected router below handles the owner-only path.
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="A user already exists. Use POST /api/users (owner only) to add more users.",
        )

    # First user always becomes owner, regardless of the requested role.
    role = "owner"
    pw_hash, salt = auth.hash_password(req.password)
    user = db_auth.create_user(req.username, req.name, role, pw_hash, salt)
    return {"message": "Owner account created.", "user": user}


# ---------------------------------------------------------------------------
# POST /api/auth/login
# ---------------------------------------------------------------------------

@router.post("/api/auth/login")
def login(req: LoginRequest):
    """
    Validate username + password, return a session token.

    The plain token is returned ONCE and must be stored securely by the client.
    We store only its SHA-256 hash.
    """
    user = db_auth.get_user_by_username(req.username)

    # Generic error message — do NOT distinguish "user not found" from
    # "wrong password" to prevent user-enumeration attacks.
    _bad = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid username or password",
        headers={"WWW-Authenticate": "Bearer"},
    )

    if user is None:
        raise _bad

    # Check lockout BEFORE verifying password.
    if auth.is_locked(user):
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Account locked for 60 seconds after too many failed attempts.",
        )

    if not auth.verify_password(req.password, user["password_hash"], user["salt"]):
        auth.record_failed_attempt(user["id"])
        # Re-read to see if we just hit the lockout threshold.
        user = db_auth.get_user_by_id(user["id"])
        if auth.is_locked(user):
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Account locked for 60 seconds after too many failed attempts.",
            )
        raise _bad

    # Correct password — reset failure counter and issue token.
    auth.clear_failed_attempts(user["id"])
    token = auth.create_session(user["id"])

    # Never log or return the plain token in anything other than this JSON response.
    return {
        "token": token,   # client stores this securely (flutter_secure_storage)
        "user": {
            "id":       user["id"],
            "username": user["username"],
            "name":     user["name"],
            "role":     user["role"],
        },
    }


# ---------------------------------------------------------------------------
# POST /api/auth/logout  (requires token)
# ---------------------------------------------------------------------------

@router.post("/api/auth/logout")
def logout(
    credentials = Depends(auth._bearer),
    _user: dict = Depends(auth.get_current_user),
):
    """Invalidate the caller's session token."""
    if credentials:
        auth.invalidate_session(credentials.credentials)
    return {"message": "Logged out."}


# ---------------------------------------------------------------------------
# GET /api/auth/me  (requires token)
# ---------------------------------------------------------------------------

@router.get("/api/auth/me")
def me(user: dict = Depends(auth.get_current_user)):
    """Return the current user's public profile (no password hash)."""
    return {
        "id":       user["id"],
        "username": user["username"],
        "name":     user["name"],
        "role":     user["role"],
    }


# ---------------------------------------------------------------------------
# POST /api/auth/change-password  (requires token)
# ---------------------------------------------------------------------------

@router.post("/api/auth/change-password")
def change_password(
    req:  ChangePasswordRequest,
    user: dict = Depends(auth.get_current_user),
):
    """Change the caller's own password. Old password must be correct."""
    if not auth.verify_password(req.old_password, user["password_hash"], user["salt"]):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Old password is incorrect.",
        )
    new_hash, new_salt = auth.hash_password(req.new_password)
    db_auth.update_password(user["id"], new_hash, new_salt)
    # Invalidate all sessions so other devices log out too.
    db_auth.delete_sessions_for_user(user["id"])
    return {"message": "Password changed. Please log in again."}


# ---------------------------------------------------------------------------
# GET /api/users  (owner only)
# ---------------------------------------------------------------------------

@router.get("/api/users")
def list_users(owner: dict = Depends(auth.require_owner)):
    """List all users (safe fields only — no password hashes)."""
    return db_auth.get_all_users()


# ---------------------------------------------------------------------------
# POST /api/users  (owner only — add a staff member)
# ---------------------------------------------------------------------------

@router.post("/api/users", status_code=201)
def create_user(
    req:   RegisterRequest,
    owner: dict = Depends(auth.require_owner),
):
    """
    Owner creates a new user (staff or owner).
    Returns the created user's public profile.
    """
    # Check username is not already taken.
    if db_auth.get_user_by_username(req.username):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Username '{req.username}' is already taken.",
        )
    role = req.role if req.role in ("owner", "staff") else "staff"
    pw_hash, salt = auth.hash_password(req.password)
    user = db_auth.create_user(req.username, req.name, role, pw_hash, salt)
    return {"message": "User created.", "user": user}


# ---------------------------------------------------------------------------
# GET /api/settings  (requires token)
# ---------------------------------------------------------------------------

@router.get("/api/settings")
def get_settings(user: dict = Depends(auth.get_current_user)):
    """Return the caller's voice and UI settings."""
    settings = db_auth.get_settings(user["id"])
    if settings is None:
        # Create default row if missing (shouldn't happen but be safe).
        db_auth.upsert_settings(user["id"])
        settings = db_auth.get_settings(user["id"]) or {}
    return settings


# ---------------------------------------------------------------------------
# PUT /api/settings  (requires token)
# ---------------------------------------------------------------------------

@router.put("/api/settings")
def update_settings(
    req:  SettingsRequest,
    user: dict = Depends(auth.get_current_user),
):
    """Update any subset of the caller's settings. Unset fields are unchanged."""
    updates: dict = {}
    if req.language     is not None: updates["language"]     = req.language
    if req.wake_enabled is not None: updates["wake_enabled"] = int(req.wake_enabled)
    if req.strict_wake  is not None: updates["strict_wake"]  = int(req.strict_wake)
    if req.speech_rate  is not None: updates["speech_rate"]  = req.speech_rate
    if req.theme        is not None: updates["theme"]        = req.theme
    if req.wake_name    is not None: updates["wake_name"]    = req.wake_name
    result = db_auth.upsert_settings(user["id"], **updates)
    return result
