# VoiceLedger (with Dora)

Voice-first ledger backend and Flutter app for a kirana shop. Runs locally with Docker using a single command—no API keys or `.env` file required.

## Quick Start (Docker)

From the repository root:

```bash
docker compose up --build
```

Once both containers are running:

- **Web app:** http://localhost:3000
- **API health check:** http://localhost:3000/api/health

> **Public Demo Account:** On first startup (when the `users` table is empty), the backend seeds a public demo owner account:
> - **Username:** `demo`
> - **Password:** `demo1234`
> - You can also tap **Continue as demo** on the Login screen. Do **not** use this demo account in production.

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
| `api` | `./api` | `8000` (internal) | FastAPI backend, SQLite (`/data/voiceledger.db`), auth, CRUD, and NLP inference (`api/models/*.joblib`) |
| `web` | `./deploy/web` | `3000:3000` | Nginx serving the compiled Flutter web app from `/usr/share/nginx/html` and proxying `/api/` to `http://api:8000` |

## Wake Word ("Hey Dora")

- **Name:** `Dora` (aliases: `dora`, `doora`, `dohra`, `dhora`, `dorra`)
- **Strict mode (on by default):** requires a filler (`hey`, `hi`, `hii`, `ok`, `okay`, `arre`) before `Dora`, e.g., `"Hey Dora, Ramesh ka kitna baaki hai"`.
- **Strict mode off:** `"Dora ..."` at the start of a sentence also works.
- **Voice Match (beta):** Optional 3-tap/3-speech enrollment in **More → Voice Match (beta)** that stores recognized text variants as extra aliases.

## Running Tests

### Backend (`pytest`)
```bash
python -m pytest -v
```

### Flutter (`flutter test` & `flutter analyze`)
```bash
cd app
flutter pub get
flutter analyze
flutter test
```

### WCAG Colour Contrast Check
```bash
python tools/contrast_check.py
```

## Building the App

### Web (updates `deploy/web/site/` for Docker)
```bash
cd app
flutter build web --release
```
Copy `app/build/web/*` into `deploy/web/site/`.

### Android
```bash
cd app
flutter build apk --debug
```
Requires the Android SDK and `ANDROID_HOME` configured on your machine.

### iOS
iOS **cannot** be built on Windows. To build for iOS, open `app/` on a **Mac with Xcode** installed and run:
```bash
cd app
flutter build ios
```

## PWA Install (Browser / Phone)

VoiceLedger ships as an installable Progressive Web App (`app/web/manifest.json` + service worker):
1. Start the stack (`docker compose up --build`) and open `http://localhost:3000` (or your LAN IP / HTTPS origin).
2. On **Chrome / Edge (Desktop or Android)**: click the **Install** prompt at the bottom-right (or the browser address bar's install icon) to add VoiceLedger as a standalone app.
3. On **iOS Safari**: tap **Share → Add to Home Screen**.

## Phone LAN Setup (Testing on a Real Phone)

To use VoiceLedger from a phone on the same Wi-Fi network as your computer:
1. Find your computer's local IPv4 address (e.g. `192.168.1.42` via `ipconfig` on Windows or `ifconfig` on macOS/Linux).
2. Ensure Docker is running (`docker compose up --build`) and Windows Firewall allows inbound TCP on port `3000`.
3. Open `http://<YOUR_PC_IP>:3000` in your phone's browser.
   - Note: Most mobile browsers restrict Web Speech API microphone access on plain `http://` non-localhost origins. For full mic/speech on a phone over LAN, either:
     - Use an HTTPS reverse proxy (e.g. Caddy/ngrok/Tailscale) in front of port `3000`, **or**
     - Build and install the Android APK (`flutter build apk --debug`) and point `ApiService._base` in `app/lib/services/api_service.dart` to `http://<YOUR_PC_IP>:3000` (cleartext LAN traffic is enabled in `AndroidManifest.xml` and `Info.plist`).

## Retraining the NLP Models

The API loads two trained models from `api/models/`:

- `api/models/intent.joblib` — TF-IDF + LogisticRegression intent classifier
- `api/models/slots.joblib` — `sklearn-crfsuite` CRF slot tagger

To generate fresh synthetic training data and retrain both models:

1. Ensure Python dependencies matching `api/requirements.txt` are installed (`scikit-learn==1.9.1`, `sklearn-crfsuite==0.5.0`, `joblib`).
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

## Translations Notice

UI strings for **Hindi (`hi`)**, **Kannada (`kn`)**, and **Tamil (`ta`)** in `app/lib/l10n/strings.dart` are **machine-drafted** and need review by a native speaker before production use. Corrections are welcome!

## Honest Limits

- **Synthetic training data:** The NLU models are trained on synthetic sentences generated by `ml/make_data.py`, not real shop recordings.
- **Hands-free scope:** `"Listening for Dora"` works only while the app is open and hands-free is turned on (off by default).
- **Speech recognition:** Audio is processed by the browser's or phone's built-in speech recognizer; VoiceLedger does not store audio.
- **Voice Match (beta):** Stores recognized text variants only—it is **not** secure authentication and can be fooled by a recording. Login and the confirmation card remain the real protections.
