"""FastAPI endpoint contract tests running cleanly in LOCAL MODE."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


def _client(tmp_path: Path) -> TestClient:
    settings = Settings(
        mode="local",
        SARVAM_API_KEY="",
        allow_live_sarvam=False,
        backend_db_path=str(tmp_path / "api.db"),
    )
    return TestClient(create_app(settings))


def test_health_never_exposes_api_key(tmp_path: Path) -> None:
    resp = _client(tmp_path).get("/health")
    assert resp.status_code == 200
    body = resp.json()
    assert body["mode"] == "local"
    assert body["live_sarvam_enabled"] is False
    assert "sarvam_api_key" not in body
    assert body["budget"]["dev_ceiling_inr"] == 60.0
    assert body["budget"]["reserved_demo_inr"] == 40.0


def test_plan_endpoint_works_offline_with_zero_spend(tmp_path: Path) -> None:
    client = _client(tmp_path)
    resp = client.post(
        "/v1/plan",
        json={
            "source_id": "s1",
            "content_hash": "h1",
            "source_kind": "text",
            "text": "Tea Stall\nDate: 2026-12-25\nTotal: ₹45\nPayment: UPI",
        },
    )
    assert resp.status_code == 200
    data = resp.json()
    assert data["provider"] == "local"
    assert data["estimated_cost_inr"] == 0.0
    assert data["spec"]["domain_signature"] == "expense_tracker"
    assert client.get("/v1/usage").json()["total_effective_inr"] == 0.0


def test_paid_endpoints_fail_honestly_without_key(tmp_path: Path) -> None:
    client = _client(tmp_path)
    resp = client.post(
        "/v1/embeddings",
        json={"texts": ["hello"], "task": "query", "allow_paid_ai": True},
    )
    assert resp.status_code == 402
