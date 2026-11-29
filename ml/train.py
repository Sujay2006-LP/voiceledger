"""
ml/train.py — Train and save both VoiceLedger NLP models
==========================================================
Run after make_data.py:
    python ml/make_data.py        # generate JSONL data
    python ml/train.py            # train + save models

Outputs (saved to api/models/):
    intent.joblib   — sklearn Pipeline: TfidfVectorizer → LogisticRegression
    slots.joblib    — sklearn-crfsuite CRF for BIO slot tagging

Dependencies (must match api/requirements.txt exactly):
    scikit-learn==1.9.1
    sklearn-crfsuite==0.5.0
    joblib
"""

import json
from pathlib import Path

import joblib
from sklearn.linear_model import LogisticRegression
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.metrics import classification_report
from sklearn.pipeline import Pipeline
import sklearn_crfsuite
from sklearn_crfsuite import metrics as crf_metrics

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------

ML_DIR     = Path(__file__).parent
DATA_DIR   = ML_DIR / "data"
MODELS_DIR = ML_DIR.parent / "api" / "models"

TRAIN_FILE = DATA_DIR / "train.jsonl"
TEST_FILE  = DATA_DIR / "test.jsonl"

# ---------------------------------------------------------------------------
# Data loader
# ---------------------------------------------------------------------------

def load_jsonl(path: Path) -> list[dict]:
    """Read a JSONL file and return a list of dicts (one per line)."""
    rows = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    return rows

# ---------------------------------------------------------------------------
# CRF feature function
# MUST be identical to the one in api/nlu.py so that predict_single()
# receives the same feature format the model was trained with.
# ---------------------------------------------------------------------------

def feats(t: list[str], i: int) -> dict:
    """
    Build a feature dict for token at index `i` in token list `t`.

    Features used:
      w      — the token in lowercase
      digit  — True if all characters are digits
      pre3   — first three characters (prefix)
      suf3   — last three characters (suffix)
      prev   — previous token lowercased (or '<s>' at start)
      next   — next token lowercased (or '</s>' at end)
    """
    w = t[i].lower()
    return {
        "w":     w,
        "digit": w.isdigit(),
        "pre3":  w[:3],
        "suf3":  w[-3:],
        "prev":  t[i - 1].lower() if i else "<s>",
        "next":  t[i + 1].lower() if i < len(t) - 1 else "</s>",
    }


def sentence_to_features(tokens: list[str]) -> list[dict]:
    """Return a list of feature dicts, one per token."""
    return [feats(tokens, i) for i in range(len(tokens))]

# ---------------------------------------------------------------------------
# Intent model (TF-IDF + LogisticRegression)
# ---------------------------------------------------------------------------

def train_intent(train: list[dict], test: list[dict]) -> Pipeline:
    """
    Train a text-classification pipeline on the 'text' and 'intent' fields.

    TF-IDF vectoriser:
      • sublinear_tf=True dampens the effect of very frequent words.
      • ngram_range=(1,2) captures word pairs like "baaki hai".
      • min_df=1 keeps rare words (small corpus).

    LogisticRegression:
      • max_iter=1000 for convergence on small data.
      • C=1.0 (default) is a reasonable starting regularisation.
    """
    print("\n=== Training intent classifier ===")

    X_train = [row["text"]   for row in train]
    y_train = [row["intent"] for row in train]
    X_test  = [row["text"]   for row in test]
    y_test  = [row["intent"] for row in test]

    pipe = Pipeline([
        ("tfidf", TfidfVectorizer(
            sublinear_tf=True,
            ngram_range=(1, 2),
            min_df=1,
            analyzer="word",
        )),
        ("clf", LogisticRegression(
            max_iter=1000,
            C=1.0,
            multi_class="auto",
        )),
    ])

    pipe.fit(X_train, y_train)

    # Evaluation.
    y_pred = pipe.predict(X_test)
    print(classification_report(y_test, y_pred, zero_division=0))

    return pipe


# ---------------------------------------------------------------------------
# Slot model (CRF)
# ---------------------------------------------------------------------------

def train_slots(train: list[dict], test: list[dict]) -> sklearn_crfsuite.CRF:
    """
    Train a CRF for token-level BIO slot tagging.

    CRF hyperparameters:
      • algorithm='lbfgs' — standard gradient-based optimiser.
      • c1=0.1, c2=0.1   — L1/L2 regularisation to prevent overfitting.
      • max_iterations=100 — fast enough for small datasets.
      • all_possible_transitions=True — learn even unseen label pairs.
    """
    print("\n=== Training slot CRF ===")

    X_train = [sentence_to_features(row["tokens"]) for row in train]
    y_train = [row["tags"] for row in train]
    X_test  = [sentence_to_features(row["tokens"]) for row in test]
    y_test  = [row["tags"] for row in test]

    crf = sklearn_crfsuite.CRF(
        algorithm="lbfgs",
        c1=0.1,
        c2=0.1,
        max_iterations=100,
        all_possible_transitions=True,
    )
    crf.fit(X_train, y_train)

    # Collect non-O labels for the report.
    labels = list(crf.classes_)
    labels.remove("O")

    y_pred = crf.predict(X_test)
    print(crf_metrics.flat_classification_report(
        y_test, y_pred, labels=labels, digits=3
    ))

    return crf


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    MODELS_DIR.mkdir(parents=True, exist_ok=True)

    if not TRAIN_FILE.exists() or not TEST_FILE.exists():
        raise FileNotFoundError(
            "Data files not found. Run  python ml/make_data.py  first."
        )

    train = load_jsonl(TRAIN_FILE)
    test  = load_jsonl(TEST_FILE)
    print(f"Loaded {len(train)} train / {len(test)} test examples.")

    # Train and save the intent model.
    intent_model = train_intent(train, test)
    intent_path  = MODELS_DIR / "intent.joblib"
    joblib.dump(intent_model, intent_path)
    print(f"\nSaved intent model → {intent_path}")

    # Train and save the slot CRF.
    slots_model = train_slots(train, test)
    slots_path  = MODELS_DIR / "slots.joblib"
    joblib.dump(slots_model, slots_path)
    print(f"Saved slots model  → {slots_path}")

    print("\n✅ Training complete.")


if __name__ == "__main__":
    main()
