# ANYTHING — Milestone & Task Tracker

Status legend: `[ ]` Pending · `[~]` In Progress · `[x]` Done & Verified · `[!]` Blocked / Needs Action

## M0 — Environment, SDKs, Docs & Scaffold
- [x] Install project-local Flutter 3.50.4 / Dart 3.14.4 into `.flutter-sdk/` (global Flutter 3.29.3 untouched)
- [x] Install official Android `cmdline-tools;latest` (global `JAVA_HOME` untouched; project uses Android Studio JBR JDK 21)
- [x] Verify Sarvam AI official pricing & EmbeddingGemma 2 endpoint (`POST /v2/embeddings`, `embeddinggemma-2`, 768-dim)
- [x] Verify `a2ui_flutter 0.8.0` / `a2ui_core 0.12.0` / `material_ui` pub.dev metadata
- [x] Initialize local Git repo, `.gitignore`, `.vscode/settings.json`, `.env.example`, `AGENTS.md`, `ARCHITECTURE.md`
- [x] Write shared schema `schemas/anything_spec_v1.json` and opt-in `samples/`

## M1 — Working Vertical Slice (Official A2UI + Drift + Local Mode) [P0]
- [x] Bootstrap `mobile/` using `.flutter-sdk/` with project-local JDK 21 Gradle config
- [x] Add `a2ui_flutter 0.8.0`, `a2ui_core 0.12.0`, `material_ui`, `flutter_riverpod 3.5.0`, `drift 2.36.0`, `drift_flutter 0.3.1`, `go_router`, `fl_chart`, `image_picker`, `file_picker`
- [x] Implement progressive Drift DB schema (10 focused tables) + SQLite WASM assets for Web
- [x] Implement `AnythingSpec` models, validator, deterministic calculator, reusable app definitions
- [x] Implement single A2UI v1.0 compiler & custom Anything catalog on official `a2ui_flutter`
- [x] Paste text -> extract -> `AnythingSpec` -> validate -> persist -> A2UI render -> edit -> restore verified in tests + live Web UI
- [x] Build Android debug APK (`mobile\build\app\outputs\flutter-apk\app-debug.apk` built cleanly with JDK 21 + NDK `28.2.13676358`)

## M2 — FastAPI Backend, Budget Ledger & Sarvam Adapters [P0]
- [x] Bootstrap `backend/` with Python 3.12 + `uv` (`fastapi`, `pydantic`, `sarvamai 0.1.52`, `pypdf`, `httpx`, `pytest`, `ruff`)
- [x] Implement SQLite atomic API usage & budget ledger (₹60 dev cap, ₹40 reserve, per-product caps, reconciliation, reasoning tokens, safety margin)
- [x] Implement smart routing policy (dedup -> local -> schema reuse -> Prism -> 105B -> Doc AI w/ page selection)
- [x] Implement real `SarvamProvider` (`105b`, `prism`, `doc-ai`, `embeddinggemma-2`, `saaras:v4`, `bulbul:v4-flash`, `mayura:v1`/`sarvam-translate:v1`)
- [x] 20 mocked/local unit & API tests passing + 1 live opt-in skipped + `ruff check` clean
- [x] Connect Flutter capture (text/CSV/PDF cost-preview/photo) + honest `LOCAL`/`SARVAM` mode indicator + budget ledger UI

## M3 — Organization, Incremental Updates & Memory [P0]
- [x] Index hierarchical groups (search, sort, pin, rename, merge preview, archive, delete confirm)
- [x] SHA-256 dedup & incremental append/update reusing saved definitions (receipt #2 -> receipt #1)
- [x] Manual-edit protection (`manuallyEdited = true`)
- [x] Hybrid retrieval engine (exact + keyword + cosine similarity cache key) — UI wired for local keyword/exact search

## M4 — Adaptive Components, Contextual Comments & Undo [P0/P1]
- [x] Official A2UI catalog widgets (`AnythingColumn`, `AnythingRow`, `AnythingMetric`, `AnythingTable`, `AnythingChart` Bar/Pie/Line, `AnythingSchedule`, `AnythingChecklist`, `AnythingProgress`, `AnythingList`)
- [x] Contextual comment frame (long-press + `⋮`: Comment, Add record, Pin, Change viz, View source, Undo, Remove)
- [x] Targeted component modification & deterministic revision/undo history

## M5 — Themes, Localization (en/te/hi) & Voice [P0/P1]
- [x] Light / Dark / AMOLED / System + 7 accents (luminance-aware WCAG contrast) + density + font scale + corner radius + grid toggle
- [x] Flutter ARB `en`, `te`, `hi` (0 API credits) + Indian `₹` formatting; verified live switching
- [x] Natural language UI customization bar & backend Translate endpoint (cached)
- [!] Client voice recording/playback UI (backend `/v1/voice/transcribe` + `/v1/voice/speak` adapters implemented & tested with safety gates; live client recorder not yet added)

## M6 — Cross-Workspace Intelligence & Automation [P1]
- [x] Schedule overlap / conflict detection & available study slot finder
- [x] Cross-workspace link (exam syllabus <-> college timetable -> suggested study slots)
- [x] Safe persistent automation rule engine & Settings viewer

## M7 — Verification, Builds, Screenshots & Delivery
- [x] `dart format`, `flutter analyze` (0 issues), `flutter test` (12/12 passed), `uv run pytest` (20 passed, 1 skipped), `uv run ruff check` (clean)
- [x] Flutter Web build (`build\web`) + live browser verification & screenshots
- [x] Android debug APK build (`build\app\outputs\flutter-apk\app-debug.apk`)
- [x] Secret scan clean (0 leaks in source/docs/samples)
- [x] `README.md`, `docs/DEMO_GUIDE.md`, `walkthrough.md`

## Phase 2 — Real Generative Intelligence, FreeLLMAPI & Memory
- [x] Integrate local OpenAI-compatible `FreeLLMAPIProvider` (`POST /v1/chat/completions`, fallback model, `raw_decode` JSON extraction, bounded repair loop, telemetry, zero silent local fallback)
- [x] Add `LOCAL` / `FREELLMAPI` / `SARVAM` mode selector & FreeLLMAPI gateway diagnostics in Settings + live `FREELLMAPI` badge and dynamic calculation summaries on Home
- [x] Wire Flutter Capture (`/v1/plan`), Reinterpret with AI (preview dialog preserving sources/manual edits/revisions), and multi-op Contextual Comments (`/v1/comment` with partial patch merging, `max_tokens=6144`, honest `effective_change`)
- [x] Expand `DeterministicCalculator` (`argmin`, `argmax`, `difference`, `percentage_change`, `date_difference`, `ranking`, null-last sort, formulas, conditional formatting, precision-preserving `formatNumber`)
- [x] Upgrade Drift SQLite to schema v3 (`Entities`, `DocumentChunks`, idempotent `beforeOpen` migration guard + LIFO `rowid` undo tie-breaker)
- [x] Update `AnythingCatalog` / `AnythingA2uiView` (`AnythingDetail`, sort indicator chip, green row/bar conditional highlight, tight baseline Y-axis scaling, null rendered as `—`)
- [x] Mocked 10-domain test suite (`backend/tests/test_ten_domains_mocked.py`) + Phase 2 Flutter tests (`mobile/test/phase2_test.dart`): backend `37 passed, 2 skipped` (`ruff` clean), Flutter `17/17` (`16` full run + `phase2_test.dart` `5/5` incl. v1→v3 migration test), `flutter analyze` clean
- [x] Live FreeLLMAPI smoke test (`test_live_freellmapi.py` passed `1/1` via fallback to `auto`) + 10-domain held-out live eval (`7/10` passed; 2 transient upstream 429/502; 1 empty records list)
- [x] Live LATTICE E2E browser flow on clean origin `http://127.0.0.1:8788`: `CREATE` (4 rows, `BitLSTM 1.6554`) → `APPEND` (`V29 1.6123`, 5 rows in 1 workspace) → contextual comment (`V29` green row + bar, muted other bars) → hard refresh persistence → Undo restoration
- [x] Rebuild Flutter Web (`build\web`) and Android debug APK (`app-debug.apk`, 222.4 MB) + clean secret/hardcoding scan
- [!] Upstream note: `nemotron-3-ultra-550b` returns HTTP 404 (stale catalog entry on `kilo/nvidia/nemotron-3-ultra-550b-a55b:free`); requests automatically fail over to `auto` (`kilo-auto/free`, `openrouter/free`, `Mistral-Small-3.2-24B-Instruct-2506`)
- [!] No embedding model exposed on current FreeLLMAPI gateway (keyword & entity-graph retrieval active)
