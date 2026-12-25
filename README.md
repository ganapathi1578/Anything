# ANYTHING

> **Give it information. It becomes the application you need.**

Built for the **Sarvam AI Year-End Hackathon**, **ANYTHING** is a mobile-first, self-organizing application powered by **Flutter** (official `a2ui_flutter` + `a2ui_core`), **Riverpod**, **Drift/SQLite**, **FastAPI**, and **Sarvam AI**.

## Highlights
- **No chat-bot dependency**: Paste text, import CSV, pick documents/photos, or record voice; ANYTHING infers structured collections, validates declarative **`AnythingSpec` v1.0**, persists to SQLite, compiles to **A2UI v1.0**, and renders interactive native Flutter widgets via **`a2ui_flutter`**.
- **Reusable application definitions**: Similar inputs (e.g., a second restaurant receipt) reuse the existing workspace schema and append records rather than generating duplicate apps.
- **Deterministic math & safety**: Totals, balances, completion ratios, schedule overlaps, and free study slots run in pure Dart. Models emit allowlisted declarative JSON only — zero arbitrary code execution.
- **₹100 Sarvam credit protection**: Centralized SQLite atomic budget ledger enforcing a **₹60 dev ceiling** and **₹40 demo reserve**, per-product caps, safety margin, SHA-256 response cache, reasoning-token tracking, and manual dashboard reconciliation.
- **Zero-credit local mode**: Full offline workflow without requiring any API key.
- **Themes & Languages**: Light / Dark / AMOLED / System, custom accent, density, font scale, corner radius, and instant **English / తెలుగు / हिन्दी** UI switching via local ARB resources (₹0 API cost).

## Repository Layout
```text
anything/
  mobile/     # Flutter app (Android primary, Web & Windows compatible)
  backend/    # FastAPI AI orchestration gateway & Sarvam budget ledger
  schemas/    # Shared AnythingSpec v1.0 JSON Schema
  samples/    # Opt-in acceptance test inputs (never auto-loaded)
  docs/       # Demo guide and documentation
```

## Windows Setup

### Prerequisites (already isolated in this repo)
- **Project-local Flutter SDK**: `.flutter-sdk/` (keeps any global Flutter installation untouched).
- **Project-local JDK for Android**: Android Studio bundled JBR JDK 21 (configured in `mobile/android/gradle.properties`, leaves global `JAVA_HOME` untouched).
- **Python 3.12 + `uv`** for the FastAPI backend.

### Run the Backend (Optional in LOCAL MODE)
```powershell
cd backend
uv sync --dev
uv run pytest -v
uv run uvicorn app.main:app --host 127.0.0.1 --port 8000
```

To enable live **Sarvam AI Mode**, copy `.env.example` to `backend/.env`, add your `SARVAM_API_KEY` locally (never commit it), and set `ANYTHING_MODE=sarvam` + `ANYTHING_ALLOW_LIVE_SARVAM=true`.

### Run the Flutter App
```powershell
cd mobile
..\.flutter-sdk\bin\flutter.bat pub get
..\.flutter-sdk\bin\dart.bat run build_runner build --delete-conflicting-outputs
..\.flutter-sdk\bin\flutter.bat test
..\.flutter-sdk\bin\flutter.bat run -d chrome
```

### Build Android Debug APK
```powershell
cd mobile
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
..\.flutter-sdk\bin\flutter.bat build apk --debug
```

See [docs/DEMO_GUIDE.md](docs/DEMO_GUIDE.md) for the step-by-step hackathon walkthrough and [ARCHITECTURE.md](ARCHITECTURE.md) for the full design and Sarvam routing policy.
