# VoiceLedger

Voice-first ledger backend and web interface for a kirana shop. Runs locally with Docker using a single command—no API keys or `.env` file required.

## Quick Start (Docker)

From the repository root:

```bash
docker compose up --build
```

Once both containers are running:

- **Web app:** http://localhost:3000
- **API health check:** http://localhost:3000/api/health

To stop the stack:

```bash
docker compose down
```

SQLite data is persisted in the `vl-data` Docker volume mounted at `/data` in the `api` container. To wipe the database volume as well:

```bash
docker compose down -v
```

## Architecture

| Service | Build Context | Port | Purpose |
| --- | --- | --- | --- |
| `api` | `./api` | `8000` (internal) | FastAPI backend, SQLite (`/data/voiceledger.db`), and NLP inference (`api/models/*.joblib`) |
| `web` | `./deploy/web` | `3000:3000` | Nginx serving static web files from `/usr/share/nginx/html` and proxying `/api/` to `http://api:8000` |

## Retraining the NLP Models

The API loads two trained models from `api/models/`:

- `api/models/intent.joblib` — TF-IDF + LogisticRegression intent classifier
- `api/models/slots.joblib` — `sklearn-crfsuite` CRF slot tagger

To generate fresh synthetic training data and retrain both models:

1. Ensure Python dependencies matching `api/requirements.txt` are installed in your virtual environment (`scikit-learn==1.9.1`, `sklearn-crfsuite==0.5.0`, `joblib`).
2. Generate the dataset (`ml/data/train.jsonl` and `ml/data/test.jsonl`):
   ```bash
   python ml/make_data.py
   ```
3. Train and save the updated `.joblib` files into `api/models/`:
   ```bash
   python ml/train.py
   ```
4. Rebuild and restart the Docker stack so the `api` container picks up the new models:
   ```bash
   docker compose up --build
   ```
