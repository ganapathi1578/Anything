# ANYTHING — Architecture

## Core Principle
Modular monolith split strictly by responsibility between an offline-capable Flutter client (owner of state, data, math, rendering) and a lightweight FastAPI AI orchestration gateway (owner of Sarvam credentials, API routing, and budget enforcement).

## Data Flow

```text
User Input (Text / Photo / PDF / CSV / Voice / Manual)
  -> Flutter Ingestion (SHA-256 hash + private file store + exact dedup check)
  -> Local Deterministic Extraction / Schema Match (0 API credits)
       |-- sufficient --> Local Organizer -> AnythingSpec Delta
       |-- needs AI   --> FastAPI Smart Router (Budget Reservation + Cache)
                            |-- Image/PDF  --> Document AI Parse (page selection + cost preview)
                            |-- Audio      --> Saaras v4
                            |-- Ambiguous  --> Sarvam Prism (optional)
                            |-- Generative --> Sarvam 105B (strict JSON delta)
  -> Spec Validator & Allowlisted Operation Registry (zero executable code)
  -> Drift / SQLite Transaction (Revision snapshot + Source provenance)
  -> Single A2UI v1.0 Compiler (mobile/lib/rendering/a2ui/)
  -> Official a2ui_core MessageProcessor -> a2ui_flutter A2uiSurface
  -> Custom Anything Component Catalog (inherits active Theme + l10n)
```

## Ownership Split & Logical Modules

| Module | Owner | Location |
| :--- | :--- | :--- |
| Ingestion & Dedup | Flutter + FastAPI | `mobile/lib/services/ingestion_service.dart`, `backend/app/ingestion/` |
| Multimodal Extraction | FastAPI (Sarvam) / Flutter (Local) | `backend/app/providers/sarvam.py`, `mobile/lib/services/local_extractor.dart` |
| Structured Data & Deterministic Math | Flutter | `mobile/lib/domain/calculator.dart`, `mobile/lib/domain/spec/` |
| Persistent Memory & Schema Definitions | Flutter (Drift/SQLite) | `mobile/lib/data/db/app_database.dart` |
| Hybrid Retrieval (Exact + Keyword + Local Vector) | Flutter (vectors cached) + FastAPI (embeddings) | `mobile/lib/domain/retrieval/`, `backend/app/api/embeddings.py` |
| Automatic Organization & Reusable Apps | Flutter + FastAPI | `mobile/lib/domain/organization/`, `backend/app/planning/` |
| AI Routing & Budget Ledger | FastAPI | `backend/app/budget/ledger.py`, `backend/app/planning/router.py` |
| AnythingSpec Validation | Shared Schema (Pydantic + Dart) | `schemas/anything_spec_v1.json`, `mobile/lib/domain/spec/`, `backend/app/models/` |
| A2UI v1.0 Compilation & Rendering | Flutter (Single compiler) | `mobile/lib/rendering/a2ui/` (`a2ui_core` + `a2ui_flutter`) |
| Allowlisted Action Execution | Flutter | `mobile/lib/domain/actions/operation_registry.dart` |
| Contextual Comment Engine | Flutter + FastAPI | `mobile/lib/rendering/comments/`, `backend/app/planning/comment_planner.py` |
| Automation Rules & Revisions/Undo | Flutter | `mobile/lib/domain/rules/`, `mobile/lib/domain/revisions/` |
| Theme & Localization (`en`/`te`/`hi`) | Flutter (ARB, 0 credits) + FastAPI (cached translate) | `mobile/lib/core/theme/`, `mobile/lib/l10n/`, `backend/app/api/translate.py` |

## Sarvam AI Credit Guardrails (₹100 Total)
- Dev ceiling: **₹60.00** (hard stop). Demo/judging reserve: **₹40.00**.
- Per-product caps: 105B ₹25 | Prism ₹2 | EmbeddingGemma 2 ₹2 | Document AI ₹20 | Saaras v4 ₹6 | Bulbul v4 Flash ₹3 | Translation ₹2.
- All prices live in `backend/app/budget/pricing.py` (configurable via env), including safety margin for GST/estimation variance.
- Ledger uses SQLite `BEGIN IMMEDIATE` atomic reservations before outbound calls, tracks billed reasoning tokens, audio seconds, doc pages, TTS/translation chars, and supports manual dashboard reconciliation.
- Uncaught/timeout unknown outcomes on billable calls are recorded as `uncertain` and never blindly retried.
- `401`, `403`, and `402` (`insufficient_quota_error`) never retry.

## Reusable Application Definitions
Inferred workspace definitions persist schema, field types, extraction/validation rules, calculations, relationships, UI spec, and interactions. Subsequent matching inputs reuse the definition and emit minimal record append/update/schema-evolution deltas without regenerating the UI or overwriting manual edits.
