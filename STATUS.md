# VoiceLedger — Setup & Verification Status

## 1. What Is All Done

### Docker & Repository Configuration
- `docker-compose.yml` — Two services:
  - `api`: builds `./api`, sets `DB_PATH=/data/voiceledger.db`, mounts named volume `vl-data` at `/data`.
  - `web`: builds `./deploy/web`, exposes `3000:3000`, `depends_on: api`.
- `api/Dockerfile` — `python:3.12-slim`, installs `gcc`, runs `pip install -r requirements.txt`, copies code, creates `/data`, sets `ENV DB_PATH=/data/voiceledger.db`, runs `uvicorn main:app --host 0.0.0.0 --port 8000`.
- `deploy/web/Dockerfile` — `nginx:alpine`, copies `nginx.conf` and `site/` to `/usr/share/nginx/html/`, exposes `3000`.
- `deploy/web/nginx.conf` — Listens on `3000`, serves `/usr/share/nginx/html` with `try_files $uri $uri/ /index.html`, proxies `/api/` to `http://api:8000`.
- `.env.example` — Placeholders only (`DB_PATH=/data/voiceledger.db`); no keys or `.env` file required.
- `.gitignore` — Does **not** ignore `deploy/web/site` or `api/models/*.joblib`.
- `README.md` — Run steps (`docker compose up --build`) and model retraining steps (`ml/make_data.py` + `ml/train.py`).

### ML Models (`api/models/`)
- `api/models/intent.joblib` (245,564 bytes) — Placed.
- `api/models/slots.joblib` (128,546 bytes) — Placed.

### Flutter App (`app/`)
- `app/pubspec.yaml` — Uses `http`, `speech_to_text`, and `flutter_tts` (plain `setState`, no state-management packages).
- `app/lib/main.dart` — High-contrast Material 3 theme with `>= 56 px` buttons.
- `app/lib/services/api_service.dart` — `const apiBase = String.fromEnvironment('API_BASE', defaultValue: '');`, `/api/interpret`, `/api/confirm`, `/api/state`, `/api/reset`, and read-only `offlineParse` fallback.
- `app/lib/services/speech_service.dart` — `speech_to_text` wrapper (no audio stored).
- `app/lib/services/tts_service.dart` — `flutter_tts` wrapper with `awaitSpeakCompletion(true)`.
- `app/lib/services/wake_word.dart` — `stripWake(String heard)` for `Munimji` (`munimji`, `munim ji`, `munim`, `muneem`, `muneem ji`, `monimji`) with fillers `hey`, `ok`, `arre`.
- `app/lib/screens/home_screen.dart` — Large `Tap and speak` button, type-instead box, Hands-free `Munimji` switch (off by default, `Listening for Munimji` indicator + one-tap off switch, 300 ms loop, `Haan ji?` prompt), 3 dashboard cards (Today's Sales, Pending Payments, Low Stock), offline fallback preview.
- `app/lib/screens/listening_screen.dart` — `"I'm listening..."` with progress indicator and unavailable-voice fallback.
- `app/lib/screens/question_screen.dart` — Displays and speaks the single follow-up question with big option buttons.
- `app/lib/screens/review_screen.dart` — Reads draft aloud, listens for `'haan'` / `'nahi'` only for 8 seconds after read-back, plus `Confirm`, `Edit`, and `Cancel` buttons.
- `app/lib/screens/ledger_screen.dart` — Customers with balances, stock list, recent entries, refresh & reset.
- `app/lib/screens/test_speech_screen.dart` — Tappable sample sentences and `Test wake word` tester.

---

## 2. Will This Work? (Verification Status)

- **Verified:**
  - `docker compose config` exited with code `0`.
  - Both `api/models/intent.joblib` and `api/models/slots.joblib` are in place.
- **Not Yet Run:**
  - `flutter pub get` and `flutter build web --release` (Flutter was not yet installed in the terminal).
  - `docker compose up --build` (waiting for the Flutter web build in `deploy/web/site/`).

---

## 3. What Still Needs to Be Done

1. **Install Flutter** (in PowerShell):
   ```powershell
   git clone https://github.com/flutter/flutter.git -b stable C:\src\flutter
   [Environment]::SetEnvironmentVariable("Path", [Environment]::GetEnvironmentVariable("Path", "User") + ";C:\src\flutter\bin", "User")
   ```
   Open a **new PowerShell window** and run:
   ```powershell
   flutter doctor
   ```

2. **Build the Flutter web app and copy to `deploy/web/site/`**:
   ```powershell
   cd "C:\Users\Sujay l patil\.gemini\antigravity\scratch\voiceledger\app"
   flutter pub get
   flutter build web --release
   Copy-Item build\web\* ..\deploy\web\site\ -Recurse -Force
   ```

3. **Start everything with Docker on port `3000`**:
   ```powershell
   cd "C:\Users\Sujay l patil\.gemini\antigravity\scratch\voiceledger"
   docker compose up --build
   ```
   Open `http://localhost:3000` in your browser.
