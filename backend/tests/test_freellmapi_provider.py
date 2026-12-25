"""Mocked tests for FreeLLMAPIProvider: JSON extraction, repair, fallback, errors."""

from __future__ import annotations

import json
from pathlib import Path

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.models.anything_spec import PlanRequest
from app.providers.freellmapi import (
    FreeLLMAPIError,
    FreeLLMAPIProvider,
    extract_json_object,
)


def _settings(tmp_path: Path, **overrides) -> Settings:
    defaults = {
        "mode": "freellmapi",
        "FREELLMAPI_BASE_URL": "http://127.0.0.1:31415/v1",
        "FREELLMAPI_API_KEY": "test-local-key",
        "FREELLMAPI_MODEL": "primary-model",
        "FREELLMAPI_FALLBACK_MODEL": "auto",
        "FREELLMAPI_LIVE_ENABLED": True,
        "FREELLMAPI_MAX_REPAIR_ATTEMPTS": 2,
        "backend_db_path": str(tmp_path / "free.db"),
    }
    defaults.update(overrides)
    return Settings(**defaults)


def test_extract_json_handles_think_tags_and_fences() -> None:
    raw = '<think>planning...</think>\n```json\n{"a": 1, "b": "ok"}\n```'
    assert extract_json_object(raw) == {"a": 1, "b": "ok"}


async def test_repair_loop_recovers_from_invalid_json(tmp_path: Path) -> None:
    attempts = 0
    valid_plan = {
        "operation": "CREATE",
        "intent": "compare items",
        "confidence": 0.9,
        "reasoning_summary": "Structured rows.",
        "spec": {
            "spec_version": "1.0",
            "workspace_id": "ws_dyn",
            "domain_signature": "numeric_comparison",
            "title": "Sample Comparison",
            "collections": [
                {
                    "id": "items",
                    "name": "Items",
                    "primary_field": "name",
                    "fields": [
                        {"id": "name", "label": "Name", "type": "string"},
                        {"id": "score", "label": "Score", "type": "decimal"},
                    ],
                    "calculations": [
                        {
                            "id": "best",
                            "label": "Best",
                            "operation": "argmin",
                            "field_id": "score",
                            "label_field_id": "name",
                            "goal": "min",
                        }
                    ],
                }
            ],
            "views": [
                {"id": "v_t", "title": "Table", "collection_id": "items", "view_type": "table"}
            ],
            "components": [
                {"id": "root", "type": "Column", "children": ["m1", "t1"]},
                {
                    "id": "m1",
                    "type": "Metric",
                    "title": "Best",
                    "collection_id": "items",
                    "binding": {"calculation_id": "best"},
                },
                {
                    "id": "t1",
                    "type": "EditableTable",
                    "title": "Items",
                    "collection_id": "items",
                    "view_id": "v_t",
                },
            ],
        },
        "records": [
            {"collection_id": "items", "data": {"name": "Alpha", "score": 2.5}},
            {"collection_id": "items", "data": {"name": "Beta", "score": 1.2}},
        ],
    }

    def handler(_request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        content = "not json {" if attempts == 1 else json.dumps(valid_plan)
        return httpx.Response(
            200,
            json={
                "model": "primary-model",
                "choices": [{"message": {"content": content}, "finish_reason": "stop"}],
                "usage": {"prompt_tokens": 120, "completion_tokens": 80},
            },
        )

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        provider = FreeLLMAPIProvider(_settings(tmp_path), http_client=client)
        res = await provider.plan(
            PlanRequest(
                source_id="s1",
                content_hash="h1",
                source_kind="text",
                text="Alpha: 2.5\nBeta: 1.2",
            )
        )

    assert attempts == 2
    assert res.provider == "freellmapi"
    assert res.telemetry is not None
    assert res.telemetry.repair_attempts == 1
    assert len(res.records) == 2


async def test_fallback_model_used_on_primary_503(tmp_path: Path) -> None:
    seen_models: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        seen_models.append(body["model"])
        if body["model"] == "primary-model":
            return httpx.Response(503, json={"error": "unavailable"})
        return httpx.Response(
            200,
            json={
                "model": "fallback-resolved",
                "choices": [
                    {
                        "message": {
                            "content": json.dumps(
                                {
                                    "operation": "APPEND",
                                    "target_workspace_id": "ws_1",
                                    "confidence": 0.9,
                                    "reasoning_summary": "Appended row.",
                                    "spec": None,
                                    "records": [{"collection_id": "c1", "data": {"x": 1}}],
                                }
                            )
                        },
                        "finish_reason": "stop",
                    }
                ],
                "usage": {"prompt_tokens": 10, "completion_tokens": 10},
            },
        )

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        provider = FreeLLMAPIProvider(_settings(tmp_path), http_client=client)
        res = await provider.plan(
            PlanRequest(source_id="s1", content_hash="h1", source_kind="text", text="x: 1")
        )

    assert seen_models == ["primary-model", "auto"]
    assert res.model_used == "fallback-resolved"
    assert res.telemetry is not None
    assert res.telemetry.retry_count == 1


async def test_freellmapi_mode_never_silently_returns_local_notes_on_failure(
    tmp_path: Path,
) -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(401, json={"error": "unauthorized"})

    settings = _settings(tmp_path)
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        provider = FreeLLMAPIProvider(settings, http_client=client)
        app = create_app(settings_override=settings, freellmapi_override=provider)
        tc = TestClient(app)
        resp = tc.post(
            "/v1/plan",
            json={
                "source_id": "s1",
                "content_hash": "h1",
                "source_kind": "text",
                "text": "Unfamiliar observation A: 1.23",
            },
        )

    assert resp.status_code == 401
    assert "invalid_api_key" in resp.text


async def test_live_disabled_blocks_requests_honestly(tmp_path: Path) -> None:
    settings = _settings(tmp_path, FREELLMAPI_LIVE_ENABLED=False)
    provider = FreeLLMAPIProvider(settings)
    with pytest.raises(FreeLLMAPIError, match="FREELLMAPI_LIVE_ENABLED"):
        await provider.plan(
            PlanRequest(source_id="s1", content_hash="h1", source_kind="text", text="hi")
        )


async def test_partial_comment_patch_merges_existing_component_and_view(tmp_path: Path) -> None:
    from app.models.anything_spec import AnythingSpec, CommentRequest

    spec = AnythingSpec.model_validate(
        {
            "workspace_id": "ws_1",
            "title": "Runs",
            "collections": [
                {
                    "id": "items",
                    "name": "Items",
                    "fields": [{"id": "val", "label": "Val", "type": "decimal"}],
                }
            ],
            "views": [
                {
                    "id": "v_1",
                    "title": "Main",
                    "collection_id": "items",
                    "view_type": "table",
                }
            ],
            "components": [
                {
                    "id": "c_tbl",
                    "type": "EditableTable",
                    "collection_id": "items",
                    "view_id": "v_1",
                    "props": {"page_size": 20},
                }
            ],
        }
    )

    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "model": "primary-model",
                "choices": [
                    {
                        "message": {
                            "content": json.dumps(
                                {
                                    "effective_change": True,
                                    "summary": "Sorted ascending and highlighted minimum green.",
                                    "updated_components": [
                                        {
                                            "id": "c_tbl",
                                            "props": {"sort_by": "val", "sort_desc": False},
                                        }
                                    ],
                                    "updated_views": [
                                        {
                                            "id": "v_1",
                                            "conditional_format": [
                                                {"field_id": "val", "rule": "min", "color": "green"}
                                            ],
                                        }
                                    ],
                                }
                            )
                        },
                        "finish_reason": "stop",
                    }
                ],
                "usage": {"prompt_tokens": 50, "completion_tokens": 40},
            },
        )

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        provider = FreeLLMAPIProvider(_settings(tmp_path), http_client=client)
        patch = await provider.plan_comment(
            CommentRequest(
                scope_type="workspace",
                scope_id="ws_1",
                comment_text="Sort by val and highlight lowest green",
                current_spec=spec,
            )
        )

    assert patch.effective_change is True
    assert patch.updated_components[0].type == "EditableTable"
    assert patch.updated_components[0].props["page_size"] == 20
    assert patch.updated_components[0].props["sort_by"] == "val"
    assert patch.updated_views[0].collection_id == "items"
    assert patch.updated_views[0].conditional_format[0]["color"] == "green"
