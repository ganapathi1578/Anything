# ANYTHING — Repository Engineering Guide

## Project Vision
"Give it information. It becomes the application you need."
Mobile-first self-organizing application built with Flutter (official `a2ui_flutter` + `a2ui_core`), Riverpod, Drift/SQLite, and a Python FastAPI backend integrating Sarvam AI.

## Local Tooling (NEVER modify global SDKs)
- **Flutter SDK (project-local)**: `.flutter-sdk/bin/flutter.bat` (Flutter 3.50.4 / Dart 3.14.4). Global Flutter 3.29.3 stays untouched.
- **Android JDK (project-local)**: Android Studio JBR 21 (`C:\Program Files\Android\Android Studio\jbr`). Global `JAVA_HOME` stays untouched.
- **Python Backend**: Python 3.12 managed by `uv` inside `backend/.venv`.

## Ownership Boundaries
- **Flutter (`mobile/`) owns**: persistent Drift/SQLite storage, transactions, deterministic calculations, local search & vector similarity, official A2UI rendering (single compiler!), user preferences, revisions/undo, allowlisted local actions, offline mode, `en`/`te`/`hi` localization.
- **FastAPI (`backend/`) owns**: Sarvam AI API calls, smart API routing, document extraction, structured JSON planning, EmbeddingGemma 2 generation, centralized persistent SQLite API usage & budget ledger.

## Hard Rules
1. **Zero arbitrary code execution**: Models emit validated declarative JSON (`AnythingSpec` or allowlisted ops) only. Never `eval`/`exec`/dynamic SQL/shell.
2. **Sarvam credit discipline**: ₹100 total, ₹60 dev ceiling, ₹40 reserved demo. Never exceed product caps or total cap. Never retry 401/402 or unknown billable failures blindly. Automated tests MUST use mocks/fixtures unless explicitly opted into live mode.
3. **Secrets**: `SARVAM_API_KEY` belongs exclusively in `backend/.env` (gitignored). Never in Flutter code, APK, web bundle, logs, or commits.
4. **Honesty**: Never disguise mock/local responses as real Sarvam API outputs. Label `LOCAL` vs `SARVAM` mode clearly.
5. **No fake user data**: Fresh install starts empty; sample datasets are opt-in and removable.
6. **Preserve user edits**: Records flagged `manually_edited = true`, custom prefs, comments, and pinned components are never silently overwritten.
7. **One A2UI compiler**: Flutter compiles `AnythingSpec` → official A2UI v1.0 wire messages fed directly into `a2ui_core` `MessageProcessor` + `a2ui_flutter` `A2uiSurface`.
8. **Verification**: Run `dart format`, `flutter analyze`, `flutter test`, `uv run pytest`, `uv run ruff check`, and Android/Web builds regularly.
9. **No remote pushes or public deploys** without explicit user authorization.
