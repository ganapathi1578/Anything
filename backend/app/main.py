"""FastAPI application entrypoint for ANYTHING AI orchestration & budget ledger."""

from __future__ import annotations

import io
import logging
from contextlib import asynccontextmanager
from typing import Any

from fastapi import Depends, FastAPI, File, Form, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from pypdf import PdfReader, PdfWriter

from app.budget.ledger import (
    BudgetExceededError,
    BudgetLedger,
    LiveCallsDisabledError,
)
from app.budget.pricing import SarvamProduct, UsageMetrics, estimate_cost_inr, estimate_tokens
from app.config import Settings, get_settings
from app.models.anything_spec import (
    CommentPatchResponse,
    CommentRequest,
    EmbeddingRequest,
    EmbeddingResponse,
    PlanRequest,
    PlanResponse,
    ReconcileRequest,
    SpeakRequest,
    TranslateRequest,
    TranslateResponse,
)
from app.providers.freellmapi import FreeLLMAPIError, FreeLLMAPIProvider
from app.providers.local import apply_comment_locally, plan_locally
from app.providers.sarvam import SarvamProvider, SarvamProviderError

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("anything-backend")


class AppState:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.ledger = BudgetLedger(settings.resolved_db_path(), settings)
        self.sarvam = SarvamProvider(settings, self.ledger)
        self.freellmapi = FreeLLMAPIProvider(settings)


def create_app(
    settings_override: Settings | None = None,
    freellmapi_override: FreeLLMAPIProvider | None = None,
) -> FastAPI:
    settings = settings_override or get_settings()
    state = AppState(settings)
    if freellmapi_override is not None:
        state.freellmapi = freellmapi_override

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        logger.info(
            "ANYTHING backend started | mode=%s | freellmapi_live=%s | sarvam_live=%s",
            settings.mode,
            settings.live_freellmapi_enabled,
            settings.live_sarvam_enabled,
        )
        yield

    app = FastAPI(
        title="ANYTHING AI Orchestration Gateway",
        version="0.2.0",
        lifespan=lifespan,
    )
    app.state.anything = state

    origins = [o.strip() for o in settings.allowed_origins.split(",") if o.strip()]
    app.add_middleware(
        CORSMiddleware,
        allow_origins=origins or ["*"],
        allow_credentials=False,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    def get_state() -> AppState:
        return app.state.anything

    @app.get("/health")
    async def health(st: AppState = Depends(get_state)) -> dict[str, Any]:
        freellm_status = await st.freellmapi.probe_models()
        return {
            "status": "ok",
            "mode": st.settings.mode,
            "freellmapi": freellm_status,
            "freellmapi_live_enabled": st.settings.live_freellmapi_enabled,
            "sarvam_configured": st.settings.sarvam_configured,
            "live_sarvam_enabled": st.settings.live_sarvam_enabled,
            "budget": st.ledger.get_summary(),
        }

    @app.get("/v1/models")
    async def models(st: AppState = Depends(get_state)) -> dict[str, Any]:
        return await st.freellmapi.probe_models()

    @app.get("/v1/usage")
    async def usage(st: AppState = Depends(get_state)) -> dict[str, Any]:
        return st.ledger.get_summary()

    @app.post("/v1/usage/pause")
    async def set_paused(paused: bool, st: AppState = Depends(get_state)) -> dict[str, Any]:
        st.ledger.set_paused(paused)
        return st.ledger.get_summary()

    @app.post("/v1/usage/reconcile")
    async def reconcile(
        payload: ReconcileRequest, st: AppState = Depends(get_state)
    ) -> dict[str, Any]:
        return st.ledger.reconcile(payload.dashboard_spent_inr, payload.notes)

    @app.post("/v1/plan", response_model=PlanResponse)
    async def plan(request: PlanRequest, st: AppState = Depends(get_state)) -> PlanResponse:
        effective_mode = request.provider_override or st.settings.mode

        # In FREELLMAPI mode, NEVER silently substitute local deterministic notes!
        if effective_mode == "freellmapi":
            try:
                return await st.freellmapi.plan(request)
            except FreeLLMAPIError as exc:
                raise HTTPException(
                    status_code=exc.status_code,
                    detail={
                        "error_code": exc.error_code,
                        "message": str(exc),
                        "telemetry": exc.telemetry.model_dump() if exc.telemetry else None,
                    },
                ) from exc

        local_result = plan_locally(request)
        if effective_mode == "local" or not (
            request.allow_paid_ai and st.settings.live_sarvam_enabled
        ):
            return local_result

        # Sarvam mode (credit-preserving smart routing; untouched during Phase 2)
        if local_result.confidence >= 0.88 and not request.force_ai:
            local_result.warnings.append(
                "Handled deterministically at ₹0.00 to preserve Sarvam credits."
            )
            return local_result

        try:
            if len(request.existing_workspaces) >= 2 and not request.preferred_workspace_id:
                choice, conf, prism_cost, _ = await st.sarvam.decide_routing(
                    text_preview=request.text,
                    workspace_titles=[
                        {"workspace_id": w.workspace_id, "title": w.title}
                        for w in request.existing_workspaces
                    ],
                    caller_allow_paid=request.allow_paid_ai,
                )
                if choice == "clarify" and conf < 0.6:
                    return PlanResponse(
                        provider="sarvam",
                        model_used="sarvam-prism",
                        operation="CLARIFY",
                        confidence=conf,
                        reasoning_summary="Ambiguous match across multiple workspaces.",
                        clarification_options=[w.title for w in request.existing_workspaces[:4]]
                        + ["Create new workspace"],
                        estimated_cost_inr=prism_cost,
                    )
                if choice not in ("create_new", "clarify"):
                    request = request.model_copy(update={"preferred_workspace_id": choice})

            return await st.sarvam.plan_with_105b(request)
        except (BudgetExceededError, LiveCallsDisabledError) as exc:
            raise HTTPException(status_code=402, detail=str(exc)) from exc
        except SarvamProviderError as exc:
            raise HTTPException(status_code=exc.status_code or 502, detail=str(exc)) from exc

    @app.post("/v1/comment", response_model=CommentPatchResponse)
    async def comment(
        request: CommentRequest, st: AppState = Depends(get_state)
    ) -> CommentPatchResponse:
        effective_mode = request.provider_override or st.settings.mode

        if effective_mode == "freellmapi":
            try:
                return await st.freellmapi.plan_comment(request)
            except FreeLLMAPIError as exc:
                raise HTTPException(
                    status_code=exc.status_code,
                    detail={
                        "error_code": exc.error_code,
                        "message": str(exc),
                        "telemetry": exc.telemetry.model_dump() if exc.telemetry else None,
                    },
                ) from exc

        local_patch = apply_comment_locally(request)
        if effective_mode == "local" or not (
            request.allow_paid_ai and st.settings.live_sarvam_enabled
        ):
            return local_patch
        if (
            local_patch.effective_change
            and not request.force_ai
            and (
                local_patch.updated_components
                or local_patch.preference_updates
                or local_patch.requires_confirmation
            )
        ):
            return local_patch
        try:
            return await st.sarvam.plan_comment_with_105b(request)
        except (BudgetExceededError, LiveCallsDisabledError) as exc:
            raise HTTPException(status_code=402, detail=str(exc)) from exc
        except SarvamProviderError as exc:
            raise HTTPException(status_code=exc.status_code or 502, detail=str(exc)) from exc

    @app.post("/v1/documents/estimate")
    async def estimate_document(
        file: UploadFile = File(...),
        selected_pages: str = Form(default=""),
        st: AppState = Depends(get_state),
    ) -> dict[str, Any]:
        raw = await file.read()
        total_pages = 1
        if (file.filename or "").lower().endswith(".pdf"):
            reader = PdfReader(io.BytesIO(raw))
            total_pages = len(reader.pages)
        pages = _parse_page_selection(selected_pages, total_pages)
        parse_est = estimate_cost_inr(
            SarvamProduct.DOC_AI,
            UsageMetrics(document_pages=len(pages), doc_ai_mode="parse"),
            st.settings,
        )
        llm_est = estimate_cost_inr(
            SarvamProduct.SARVAM_105B,
            UsageMetrics(input_tokens=estimate_tokens("x" * 1500 * len(pages)), output_tokens=1500),
            st.settings,
        )
        return {
            "filename": file.filename,
            "total_pages": total_pages,
            "selected_pages": pages,
            "requires_confirmation": len(pages) > st.settings.max_pdf_pages_without_confirm,
            "estimated_parse_inr": parse_est,
            "estimated_total_with_105b_inr": round(parse_est + llm_est, 6),
        }

    @app.post("/v1/documents/parse")
    async def parse_document(
        file: UploadFile = File(...),
        selected_pages: str = Form(default=""),
        language: str = Form(default="en-IN"),
        content_type: str = Form(default="mixed"),
        allow_paid_ai: bool = Form(default=False),
        st: AppState = Depends(get_state),
    ) -> dict[str, Any]:
        raw = await file.read()
        filename = file.filename or "document"
        page_count = 1
        if filename.lower().endswith(".pdf"):
            reader = PdfReader(io.BytesIO(raw))
            pages = _parse_page_selection(selected_pages, len(reader.pages))
            page_count = len(pages)
            if len(pages) != len(reader.pages):
                writer = PdfWriter()
                for p_num in pages:
                    writer.add_page(reader.pages[p_num - 1])
                buf = io.BytesIO()
                writer.write(buf)
                raw = buf.getvalue()
        try:
            text, cost = await st.sarvam.parse_document(
                file_bytes=raw,
                filename=filename,
                page_count=page_count,
                language=language,
                content_type=content_type,
                caller_allow_paid=allow_paid_ai,
            )
            return {
                "provider": "sarvam",
                "model_used": "sarvam-vision",
                "pages_processed": page_count,
                "markdown": text,
                "estimated_cost_inr": cost,
            }
        except (BudgetExceededError, LiveCallsDisabledError) as exc:
            raise HTTPException(status_code=402, detail=str(exc)) from exc
        except SarvamProviderError as exc:
            raise HTTPException(status_code=exc.status_code or 502, detail=str(exc)) from exc

    @app.post("/v1/embeddings", response_model=EmbeddingResponse)
    async def embeddings(
        request: EmbeddingRequest, st: AppState = Depends(get_state)
    ) -> EmbeddingResponse:
        if st.settings.mode == "freellmapi":
            probe = await st.freellmapi.probe_models()
            embed_models = probe.get("embedding_models") or []
            if embed_models:
                try:
                    return await st.freellmapi.embed_texts(
                        texts=request.texts, model=embed_models[0]
                    )
                except FreeLLMAPIError as exc:
                    raise HTTPException(status_code=exc.status_code, detail=str(exc)) from exc
            raise HTTPException(
                status_code=503,
                detail="No embedding model exposed by current FreeLLMAPI instance; "
                "using keyword and graph retrieval instead.",
            )
        try:
            return await st.sarvam.embed_texts(
                texts=request.texts,
                task=request.task,
                caller_allow_paid=request.allow_paid_ai,
            )
        except (BudgetExceededError, LiveCallsDisabledError) as exc:
            raise HTTPException(status_code=402, detail=str(exc)) from exc
        except SarvamProviderError as exc:
            raise HTTPException(status_code=exc.status_code or 502, detail=str(exc)) from exc

    @app.post("/v1/translate", response_model=TranslateResponse)
    async def translate(
        request: TranslateRequest, st: AppState = Depends(get_state)
    ) -> TranslateResponse:
        if request.source_language_code == request.target_language_code:
            return TranslateResponse(
                provider="local",
                model_used="identity",
                translations=request.texts,
            )
        try:
            return await st.sarvam.translate_texts(
                texts=request.texts,
                source_language_code=request.source_language_code,
                target_language_code=request.target_language_code,
                colloquial=request.colloquial,
                caller_allow_paid=request.allow_paid_ai,
            )
        except (BudgetExceededError, LiveCallsDisabledError) as exc:
            raise HTTPException(status_code=402, detail=str(exc)) from exc
        except SarvamProviderError as exc:
            raise HTTPException(status_code=exc.status_code or 502, detail=str(exc)) from exc

    @app.post("/v1/voice/transcribe")
    async def transcribe(
        file: UploadFile = File(...),
        duration_seconds: float = Form(...),
        language_code: str = Form(default=""),
        allow_paid_ai: bool = Form(default=False),
        st: AppState = Depends(get_state),
    ) -> dict[str, Any]:
        raw = await file.read()
        try:
            transcript, detected, cost = await st.sarvam.transcribe_audio(
                audio_bytes=raw,
                filename=file.filename or "audio.wav",
                duration_seconds=duration_seconds,
                language_code=language_code or None,
                caller_allow_paid=allow_paid_ai,
            )
            return {
                "provider": "sarvam",
                "model_used": "saaras:v4",
                "transcript": transcript,
                "language_code": detected,
                "estimated_cost_inr": cost,
            }
        except (BudgetExceededError, LiveCallsDisabledError) as exc:
            raise HTTPException(status_code=402, detail=str(exc)) from exc
        except SarvamProviderError as exc:
            raise HTTPException(status_code=exc.status_code or 502, detail=str(exc)) from exc

    @app.post("/v1/voice/speak")
    async def speak(request: SpeakRequest, st: AppState = Depends(get_state)) -> dict[str, Any]:
        try:
            audio_b64, cost, from_cache = await st.sarvam.synthesize_speech(
                text=request.text,
                target_language_code=request.target_language_code,
                speaker=request.speaker,
                caller_allow_paid=request.allow_paid_ai,
            )
            return {
                "provider": "cache" if from_cache else "sarvam",
                "model_used": "bulbul:v4-flash",
                "audio_base64": audio_b64,
                "estimated_cost_inr": cost,
            }
        except (BudgetExceededError, LiveCallsDisabledError) as exc:
            raise HTTPException(status_code=402, detail=str(exc)) from exc
        except SarvamProviderError as exc:
            raise HTTPException(status_code=exc.status_code or 502, detail=str(exc)) from exc

    return app


def _parse_page_selection(selection: str, total_pages: int) -> list[int]:
    """Parse 1-based page selection strings like '1,3-5' safely."""
    if not selection.strip():
        return list(range(1, max(1, total_pages) + 1))
    pages: set[int] = set()
    for part in selection.split(","):
        part = part.strip()
        if not part:
            continue
        if "-" in part:
            start_s, end_s = part.split("-", 1)
            start, end = int(start_s.strip()), int(end_s.strip())
            for p in range(max(1, start), min(total_pages, end) + 1):
                pages.add(p)
        else:
            p = int(part)
            if 1 <= p <= total_pages:
                pages.add(p)
    return sorted(pages) or list(range(1, max(1, total_pages) + 1))


app = create_app()
