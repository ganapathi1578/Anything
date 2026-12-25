"""Explicitly opt-in live Sarvam smoke tests (skipped by default to protect ₹100 budget)."""

from __future__ import annotations

import os

import pytest

from app.budget.ledger import BudgetLedger
from app.config import Settings
from app.providers.sarvam import SarvamProvider

pytestmark = pytest.mark.live_sarvam


@pytest.mark.skipif(
    os.getenv("ANYTHING_RUN_LIVE_TESTS", "").lower() != "true",
    reason="Live Sarvam API tests disabled by default to protect ₹100 budget.",
)
async def test_live_embedding_smoke(tmp_path) -> None:
    settings = Settings(backend_db_path=str(tmp_path / "live.db"))
    ledger = BudgetLedger(settings.resolved_db_path(), settings)
    provider = SarvamProvider(settings, ledger)
    resp = await provider.embed_texts(
        texts=["anything smoke test"],
        task="query",
        caller_allow_paid=True,
    )
    assert resp.dimensions == 768
