"""Tests for PDF page selection, comment routing, and credit-saving smart routing."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import _parse_page_selection, create_app
from app.models.anything_spec import (
    AnythingSpec,
    CollectionSpec,
    CommentRequest,
    ComponentSpec,
    FieldSpec,
    ViewSpec,
)
from app.providers.local import apply_comment_locally


def test_parse_page_selection() -> None:
    assert _parse_page_selection("", 4) == [1, 2, 3, 4]
    assert _parse_page_selection("1,3-5,99", 6) == [1, 3, 4, 5]
    assert _parse_page_selection("2", 5) == [2]


def test_local_comment_handles_theme_viz_and_merge_confirm() -> None:
    spec = AnythingSpec(
        workspace_id="ws_exp",
        title="Expenses",
        collections=[
            CollectionSpec(
                id="expenses",
                name="Expenses",
                fields=[
                    FieldSpec(id="merchant", label="Merchant", type="string"),
                    FieldSpec(id="amount", label="Amount", type="currency"),
                ],
            )
        ],
        views=[ViewSpec(id="v1", title="List", collection_id="expenses", view_type="list")],
        components=[
            ComponentSpec(id="c_list", type="List", collection_id="expenses", view_id="v1")
        ],
    )

    patch_theme = apply_comment_locally(
        CommentRequest(
            scope_type="app",
            scope_id="app",
            comment_text="Make everything dark and use blue as my primary color",
            current_spec=spec,
        )
    )
    assert patch_theme.preference_updates["theme_mode"] == "dark"
    assert patch_theme.preference_updates["accent_color"] == "#2563EB"

    patch_viz = apply_comment_locally(
        CommentRequest(
            scope_type="component",
            scope_id="c_list",
            comment_text="Show this as a table and pin it to the top",
            current_spec=spec,
        )
    )
    assert patch_viz.updated_components[0].type == "EditableTable"
    assert patch_viz.updated_components[0].pinned is True
    assert patch_viz.target_component_ids == ["c_list"]

    patch_merge = apply_comment_locally(
        CommentRequest(
            scope_type="workspace",
            scope_id="ws_exp",
            comment_text="Merge these two workspaces",
            current_spec=spec,
        )
    )
    assert patch_merge.requires_confirmation is True


def test_smart_routing_uses_zero_credits_for_high_confidence_local(tmp_path: Path) -> None:
    # Even if live Sarvam is enabled, high-confidence structured input stays ₹0!
    settings = Settings(
        mode="sarvam",
        SARVAM_API_KEY="dummy-not-called",
        allow_live_sarvam=True,
        backend_db_path=str(tmp_path / "route.db"),
    )
    client = TestClient(create_app(settings))
    resp = client.post(
        "/v1/plan",
        json={
            "source_id": "s1",
            "content_hash": "h1",
            "source_kind": "text",
            "text": (
                "Monday | 09:00 - 10:00 | DSA | C-204 | Dr. Rao\n"
                "Tuesday | 10:00 - 11:00 | OS | C-201 | Prof. Nair"
            ),
            "allow_paid_ai": True,
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["provider"] == "local"
    assert body["estimated_cost_inr"] == 0.0
    assert client.get("/v1/usage").json()["total_effective_inr"] == 0.0
