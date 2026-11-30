"""
main.py — FastAPI application for VoiceLedger
===============================================
Endpoints
---------
  GET  /api/health      → {status: 'ok'}
  POST /api/interpret   → classify voice text, return draft or query answer
  POST /api/confirm     → commit a validated draft to the database
  GET  /api/state       → dashboard data (balances, stock, today's sales)
  POST /api/reset       → restore seed data for demos / tests

Design notes
------------
• /api/interpret NEVER writes to the database (read-only + voice_logs only).
• /api/confirm does all writes in a single atomic DB transaction.
• All business logic lives in rules.py; all DB access lives in db.py.
• No API keys; the app is designed for LAN use in a kirana shop.
• Every endpoint that touches shop data passes the authenticated user's ID
  into the DB layer so each user's data is fully isolated.
"""

from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException, Depends
from pydantic import BaseModel, Field
from typing import Optional

import sys, os
sys.path.append(os.path.dirname(__file__))
import db, nlu, rules
import db_auth
import auth
from router_auth import router as auth_router
from router_crud import router as crud_router

# ---------------------------------------------------------------------------
# Lifespan — runs startup / shutdown logic
# ---------------------------------------------------------------------------

@asynccontextmanager
async def lifespan(app: FastAPI):
    """Initialise the database (create tables + seed) when the server starts."""
    db.init_db()
    db_auth.init_auth_tables()   # create users/sessions/settings tables + demo seed
    yield
    # Nothing special to clean up on shutdown.


app = FastAPI(
    title="VoiceLedger API",
    description="Voice-first ledger backend for a kirana shop.",
    version="2.0.0",
    lifespan=lifespan,
)

# Register the auth and CRUD routers.
app.include_router(auth_router)
app.include_router(crud_router)

# ---------------------------------------------------------------------------
# Request / Response models (Pydantic validates incoming JSON automatically)
# ---------------------------------------------------------------------------

class InterpretRequest(BaseModel):
    text: str = Field(..., description="Raw transcript from the microphone.")
    # If a draft is already in progress, the client sends it back.
    draft: Optional[dict] = Field(None, description="Existing draft being refined.")
    # If the text is the answer to a previous question, say which field.
    field: Optional[str] = Field(None, description="Field the user is answering.")


class ConfirmRequest(BaseModel):
    draft: dict = Field(..., description="The draft to persist.")


class ResetRequest(BaseModel):
    # F-13: Callers must explicitly pass confirm=true to prevent accidental resets.
    confirm: bool = Field(
        False,
        description="Must be true to execute the reset. Prevents accidental data loss.",
    )


# ---------------------------------------------------------------------------
# 1. Health check
# ---------------------------------------------------------------------------

@app.get("/api/health")
def health():
    """Simple liveness probe — returns 200 OK if the server is running."""
    return {"status": "ok"}


# ---------------------------------------------------------------------------
# 2. Interpret — the main NLU endpoint
# ---------------------------------------------------------------------------

@app.post("/api/interpret")
def interpret(req: InterpretRequest, user: dict = Depends(auth.get_current_user)):
    """
    Process a voice transcript and return either:
      • {kind:'error', code:'nospeech'}  — empty transcript
      • {kind:'error', code:'unclear'}   — low confidence or intent='other'
      • {kind:'draft', draft:{...}, issue:{...}|null}  — sale or payment
      • {kind:'query', answer:'...'}  — balance_query, stock_query, today_sales

    If `draft` and `field` are provided in the request, the endpoint treats
    `text` as the user's answer to the previous clarifying question and
    applies it to that field before re-running validation.

    THIS ENDPOINT NEVER MODIFIES CUSTOMERS, PRODUCTS OR TRANSACTIONS.
    It only appends a row to voice_logs.
    """
    uid  = user["id"]   # authenticated user's ID — never trust the client for this
    text = req.text.strip()

    # --- Guard: empty transcript ---
    if not text:
        return {"kind": "error", "code": "nospeech"}

    # --- Case A: answering a follow-up question for an existing draft ---
    if req.draft is not None and req.field is not None:
        # The user replied to a question about a specific field.
        draft = dict(req.draft)   # defensive copy

        # Check for cancellation signals in the answer.
        draft = rules.apply_answer(draft, req.field, text, db.get_all_products(uid))
        if draft.get("_cancel"):
            return {"kind": "error", "code": "cancelled"}

        # Re-run validation with updated draft.
        customers = db.get_all_customers(uid)
        products  = db.get_all_products(uid)
        issue = rules.validate_draft(draft, customers, products)
        return {"kind": "draft", "draft": draft, "issue": issue}

    # --- Case B: brand-new transcript — run full NLU ---
    nlu_result = nlu.run_nlu(text)
    intent     = nlu_result["intent"]
    confidence = nlu_result["confidence"]
    slots      = nlu_result["slots"]

    # Persist the voice log scoped to this user.
    db.log_voice(text, intent, confidence, uid)

    # Guard: low confidence or unknown intent.
    if confidence is None or confidence < 0.6 or intent == "other":
        return {"kind": "error", "code": "unclear"}

    # --- Query intents — read-only DB lookups, return plain text answer ---

    if intent == "balance_query":
        return _handle_balance_query(slots, uid)

    if intent == "stock_query":
        return _handle_stock_query(slots, uid)

    if intent == "today_sales":
        return _handle_today_sales(uid)

    # --- Transactional intents (sale / payment) — build draft, validate ---

    if intent in ("sale", "payment"):
        draft     = rules.build_draft(intent, slots)
        customers = db.get_all_customers(uid)
        products  = db.get_all_products(uid)
        issue     = rules.validate_draft(draft, customers, products)
        return {"kind": "draft", "draft": draft, "issue": issue}

    # Fallback — shouldn't reach here with a trained model, but be safe.
    return {"kind": "error", "code": "unclear"}


# ---------------------------------------------------------------------------
# Query helpers (called from interpret; no writes)
# ---------------------------------------------------------------------------

def _handle_balance_query(slots: dict, user_id: int) -> dict:
    """
    Answer 'How much does [customer] owe?'
    If no customer is in the slots, list all customers with non-zero balances.
    """
    if "CUSTOMER" in slots:
        name = slots["CUSTOMER"].strip()
        customer = db.get_customer_by_name(name, user_id)
        if customer:
            bal = customer["balance"]
            if bal == 0:
                answer = f"{customer['name']} has no pending balance."
            else:
                answer = f"{customer['name']} owes you {bal:.0f} rupees."
            return {"kind": "query", "answer": answer}
        # Name not found — list everyone.
        return {"kind": "query", "answer": _all_balances_text(user_id)}
    return {"kind": "query", "answer": _all_balances_text(user_id)}


def _all_balances_text(user_id: int) -> str:
    """Return a readable summary of all non-zero customer balances for this user."""
    customers = db.get_all_customers(user_id)
    debtors = [c for c in customers if c["balance"] > 0]
    if not debtors:
        return "No pending balances."
    lines = [f"{c['name']}: {c['balance']:.0f} rupees" for c in debtors]
    return "Pending balances — " + "; ".join(lines) + "."


def _handle_stock_query(slots: dict, user_id: int) -> dict:
    """
    Answer 'How much [item] is in stock?'
    If no item is specified, list all items with stock below 10 (low stock alert).
    """
    if "ITEM" in slots:
        raw_item = slots["ITEM"].strip().lower()
        # Apply alias table before looking up.
        canonical = rules.ITEM_ALIASES.get(raw_item, raw_item)
        product = db.get_product_by_name(canonical, user_id)
        if product:
            answer = (
                f"{product['name'].title()} stock: "
                f"{product['stock']} {product['unit']}."
            )
            return {"kind": "query", "answer": answer}

    # No specific item — show low-stock alert.
    low = db.get_low_stock_products(threshold=10, user_id=user_id)
    if not low:
        return {"kind": "query", "answer": "All items are well stocked."}
    lines = [f"{p['name'].title()} ({p['stock']} {p['unit']})" for p in low]
    return {"kind": "query", "answer": "Low stock: " + ", ".join(lines) + "."}


def _handle_today_sales(user_id: int) -> dict:
    """Return today's total sales amount and count for this user."""
    txns  = db.get_todays_transactions(user_id)
    sales = [t for t in txns if t["kind"] == "sale"]
    total = sum(t["amount"] or 0 for t in sales)
    if not sales:
        return {"kind": "query", "answer": "No sales recorded today."}
    return {
        "kind": "query",
        "answer": f"Today's sales: {len(sales)} transactions, total ₹{total:.0f}.",
    }


# ---------------------------------------------------------------------------
# 3. Confirm — commit a draft to the database
# ---------------------------------------------------------------------------

@app.post("/api/confirm")
def confirm(req: ConfirmRequest, user: dict = Depends(auth.get_current_user)):
    """
    Re-validate the draft server-side, then persist it atomically.

    Steps:
      1. Re-run validate_draft — reject if anything is still missing.
      2. Look up customer and product IDs from their names, scoped to this user.
      3. Call db.save_transaction_atomic, which:
         - Inserts the transaction row.
         - Deducts stock (if sale).
         - Updates balance (baaki → add; payment → subtract).
         All in one SQLite transaction; rolls back on any error.
      4. Return {kind:'saved', state} with fresh dashboard data.
    """
    uid       = user["id"]
    draft     = dict(req.draft)
    customers = db.get_all_customers(uid)
    products  = db.get_all_products(uid)

    # Re-validate on the server so the client can't skip questions.
    issue = rules.validate_draft(draft, customers, products)
    if issue:
        raise HTTPException(
            status_code=422,
            detail={"message": "Draft has unresolved issues.", "issue": issue},
        )

    # Reject incomplete drafts that lack required IDs.
    if not draft.get("customer"):
        raise HTTPException(status_code=422, detail="customer is required")
    if draft["intent"] == "sale" and not draft.get("item"):
        raise HTTPException(status_code=422, detail="item is required for sales")
    if draft.get("amount") is None:
        raise HTTPException(status_code=422, detail="amount is required")
    if float(draft["amount"]) <= 0:
        raise HTTPException(status_code=422, detail="amount must be greater than zero")

    # Resolve customer name → ID, scoped to this user.
    customer = db.get_customer_by_name(draft["customer"], uid)
    if not customer:
        raise HTTPException(status_code=404, detail=f"Customer '{draft['customer']}' not found")

    # Resolve product name → ID (None for payments, which have no item).
    product    = None
    product_id = None
    if draft.get("item"):
        product = db.get_product_by_name(draft["item"], uid)
        if not product:
            raise HTTPException(status_code=404, detail=f"Product '{draft['item']}' not found")
        product_id = product["id"]

    # Reject non-positive quantities for sales (which require a product).
    if draft["intent"] == "sale":
        qty = draft.get("qty")
        if qty is None or float(qty) <= 0:
            raise HTTPException(status_code=422, detail="qty must be greater than zero for sales")

    # Persist atomically, scoped to this user.
    try:
        db.save_transaction_atomic(
            user_id     = uid,
            kind        = draft["intent"],
            customer_id = customer["id"],
            product_id  = product_id,
            qty         = draft.get("qty"),
            amount      = float(draft["amount"]),
            status      = draft.get("status") or "paid",
        )
    except Exception as e:
        raise HTTPException(status_code=500, detail="An internal error occurred while saving the transaction.")

    # Return fresh state so the UI can update without a separate /state call.
    return {"kind": "saved", "state": _build_state(uid)}


# ---------------------------------------------------------------------------
# 4. State — dashboard snapshot
# ---------------------------------------------------------------------------

@app.get("/api/state")
def state(user: dict = Depends(auth.get_current_user)):
    """
    Return a comprehensive snapshot for the shop dashboard:
      • customers       — all customers with their current balances
      • products        — all products with current stock and price
      • today_total     — sum of all sales amounts today
      • pending_total   — sum of all 'baaki' transaction amounts ever
      • low_stock       — products with stock < 10
      • recent_txns     — last 10 transactions (newest first)
    """
    return _build_state(user["id"])


def _build_state(user_id: int) -> dict:
    """Assemble the state dict (shared by /state and /confirm responses)."""
    customers    = db.get_all_customers(user_id)
    products     = db.get_all_products(user_id)
    todays_txns  = db.get_todays_transactions(user_id)
    recent_txns  = db.get_recent_transactions(10, user_id)
    low_stock    = db.get_low_stock_products(10, user_id)

    today_total   = sum(t["amount"] or 0 for t in todays_txns if t["kind"] == "sale")
    pending_total = sum(c["balance"] for c in customers)

    return {
        "customers":    customers,
        "products":     products,
        "today_total":  today_total,
        "pending_total": pending_total,
        "low_stock":    low_stock,
        "recent_txns":  recent_txns,
    }


# ---------------------------------------------------------------------------
# 5. Reset — restore seed data
# ---------------------------------------------------------------------------

@app.post("/api/reset")
def reset(req: ResetRequest, user: dict = Depends(auth.require_owner)):
    """
    Wipe all transactions / voice_logs and restore the original seed data
    for the authenticated owner's account only.
    Requires owner role. Users table is intentionally preserved.
    Useful for hackathon demos and integration tests.

    F-13: The request body must contain {"confirm": true} to protect against
    accidental invocation (e.g. a stray curl command or a UI bug).
    """
    if not req.confirm:
        raise HTTPException(
            status_code=400,
            detail="Destructive operation requires {\"confirm\": true} in the request body.",
        )
    db.reset_db(user["id"])
    return {"kind": "reset", "message": "Database restored to seed data."}
