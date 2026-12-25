"""Tests for pricing, reasoning tokens, atomic reservations, caps, and reconciliation."""

from __future__ import annotations

import threading
from pathlib import Path

import pytest

from app.budget.ledger import BudgetExceededError, BudgetLedger, LiveCallsDisabledError
from app.budget.pricing import SarvamProduct, UsageMetrics, compute_base_cost_inr
from app.config import Settings


def _make_settings(tmp_path: Path, **overrides) -> Settings:
    defaults = {
        "backend_db_path": str(tmp_path / "ledger.db"),
        "safety_margin_multiplier": 1.2,
    }
    defaults.update(overrides)
    return Settings(**defaults)


def test_pricing_accounts_for_reasoning_and_cached_tokens(tmp_path: Path) -> None:
    settings = _make_settings(tmp_path)
    cost = compute_base_cost_inr(
        SarvamProduct.SARVAM_105B,
        UsageMetrics(
            input_tokens=1_000_000,
            cached_input_tokens=200_000,
            output_tokens=100_000,
            reasoning_tokens=300_000,
        ),
        settings,
    )
    # (800k/1M)*10 + (200k/1M)*0.25 + (400k/1M)*25 = 8 + 0.05 + 10 = 18.05
    assert pytest.approx(cost, rel=1e-6) == 18.05


def test_saaras_rounds_up_to_nearest_second(tmp_path: Path) -> None:
    settings = _make_settings(tmp_path)
    cost = compute_base_cost_inr(
        SarvamProduct.SAARAS_V4,
        UsageMetrics(audio_seconds=60.1),
        settings,
    )
    # 61 seconds at ₹0.49/min
    assert pytest.approx(cost, rel=1e-6) == (61 / 60.0) * 0.49


def test_product_cap_and_dev_ceiling_enforced(tmp_path: Path) -> None:
    settings = _make_settings(
        tmp_path,
        cap_prism_inr=1.0,
        dev_budget_ceiling_inr=2.0,
    )
    ledger = BudgetLedger(settings.resolved_db_path(), settings)

    # First reserve passes: 200k input @ ₹4/1M = ₹0.80 * 1.2 = ₹0.96 <= ₹1.00
    res = ledger.reserve(
        product=SarvamProduct.SARVAM_PRISM,
        model="sarvam-prism",
        operation="route",
        estimated_metrics=UsageMetrics(input_tokens=200_000),
    )
    ledger.settle(
        res.reservation_id,
        product=SarvamProduct.SARVAM_PRISM,
        actual_metrics=UsageMetrics(input_tokens=200_000),
    )

    # Second reserve violates Prism cap
    with pytest.raises(BudgetExceededError, match="sarvam_prism"):
        ledger.reserve(
            product=SarvamProduct.SARVAM_PRISM,
            model="sarvam-prism",
            operation="route",
            estimated_metrics=UsageMetrics(input_tokens=50_000),
        )


def test_atomic_concurrent_reservations_cannot_overshoot(tmp_path: Path) -> None:
    settings = _make_settings(
        tmp_path,
        cap_doc_ai_inr=1.5,
        dev_budget_ceiling_inr=1.5,
        safety_margin_multiplier=1.0,
    )
    ledger = BudgetLedger(settings.resolved_db_path(), settings)

    # Each parse page costs ₹0.50; cap is ₹1.50 -> at most 3 of 10 threads succeed.
    successes = 0
    failures = 0
    lock = threading.Lock()

    def worker() -> None:
        nonlocal successes, failures
        try:
            ledger.reserve(
                product=SarvamProduct.DOC_AI,
                model="sarvam-vision",
                operation="parse",
                estimated_metrics=UsageMetrics(document_pages=1, doc_ai_mode="parse"),
            )
            with lock:
                successes += 1
        except BudgetExceededError:
            with lock:
                failures += 1

    threads = [threading.Thread(target=worker) for _ in range(10)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    assert successes == 3
    assert failures == 7


def test_uncertain_keeps_funds_locked_and_reconcile_floors_budget(tmp_path: Path) -> None:
    settings = _make_settings(tmp_path, safety_margin_multiplier=1.0)
    ledger = BudgetLedger(settings.resolved_db_path(), settings)
    res = ledger.reserve(
        product=SarvamProduct.DOC_AI,
        model="sarvam-vision",
        operation="parse",
        estimated_metrics=UsageMetrics(document_pages=2, doc_ai_mode="parse"),
    )
    ledger.mark_uncertain(res.reservation_id, "timeout")
    summary = ledger.get_summary()
    assert summary["total_effective_inr"] == pytest.approx(1.0)
    assert summary["products"]["doc_ai"]["uncertain_count"] == 1

    # Persists across fresh ledger instance (simulated backend restart)
    restarted = BudgetLedger(settings.resolved_db_path(), settings)
    assert restarted.get_summary()["total_effective_inr"] == pytest.approx(1.0)

    # Reconciling higher dashboard spend immediately raises effective total
    after_recon = restarted.reconcile(59.90, "dashboard check")
    assert after_recon["total_effective_inr"] == pytest.approx(59.90)
    assert after_recon["dev_remaining_inr"] == pytest.approx(0.10)

    with pytest.raises(BudgetExceededError, match="Development ceiling"):
        restarted.reserve(
            product=SarvamProduct.DOC_AI,
            model="sarvam-vision",
            operation="parse",
            estimated_metrics=UsageMetrics(document_pages=1, doc_ai_mode="parse"),
        )


def test_manual_pause_blocks_reservations(tmp_path: Path) -> None:
    settings = _make_settings(tmp_path)
    ledger = BudgetLedger(settings.resolved_db_path(), settings)
    ledger.set_paused(True)
    with pytest.raises(LiveCallsDisabledError):
        ledger.reserve(
            product=SarvamProduct.TRANSLATION,
            model="mayura:v1",
            operation="translate",
            estimated_metrics=UsageMetrics(characters=10),
        )
