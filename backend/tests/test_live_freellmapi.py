"""Opt-in live FreeLLMAPI smoke test (disabled by default)."""

from __future__ import annotations

import os
from pathlib import Path

import pytest

from app.config import Settings
from app.models.anything_spec import PlanRequest
from app.providers.freellmapi import FreeLLMAPIProvider

pytestmark = pytest.mark.skipif(
    os.getenv("ANYTHING_RUN_LIVE_FREELLMAPI_TESTS", "").lower() != "true",
    reason="Live FreeLLMAPI tests disabled by default.",
)


async def test_live_freellmapi_models_and_minimal_plan() -> None:
    env_file = Path(__file__).resolve().parent.parent / ".env"
    settings = Settings(_env_file=str(env_file))  # type: ignore[call-arg]
    provider = FreeLLMAPIProvider(settings)
    probe = await provider.probe_models()
    assert probe["reachable"] is True
    assert probe["configured_model_available"] is True

    res = await provider.plan(
        PlanRequest(
            source_id="smoke_1",
            content_hash="smoke_hash",
            source_kind="text",
            text="Item A | Cost: 12\nItem B | Cost: 8\nGoal: cheapest item",
        )
    )
    assert res.provider == "freellmapi"
    assert len(res.records) == 2
