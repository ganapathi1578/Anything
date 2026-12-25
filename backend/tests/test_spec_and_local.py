"""Tests for AnythingSpec validation, prompt-injection rejection, and local provider."""

from __future__ import annotations

from pathlib import Path

import pytest
from pydantic import ValidationError

from app.models.anything_spec import (
    AnythingSpec,
    CollectionSpec,
    ComponentSpec,
    ExistingWorkspaceSummary,
    FieldSpec,
    PlanRequest,
    ViewSpec,
)
from app.providers.local import plan_locally
from app.validation.spec_validator import SpecValidationError, validate_anything_spec

SAMPLES_DIR = Path(__file__).resolve().parent.parent.parent / "samples"


def test_invalid_action_rejected_by_pydantic() -> None:
    with pytest.raises(ValidationError):
        AnythingSpec(
            workspace_id="ws_1",
            title="Bad",
            collections=[
                CollectionSpec(
                    id="c1",
                    name="Items",
                    fields=[FieldSpec(id="name", label="Name", type="string")],
                )
            ],
            views=[ViewSpec(id="v1", title="V", collection_id="c1", view_type="list")],
            components=[
                ComponentSpec(
                    id="root",
                    type="Column",
                    actions=[{"name": "exec_shell"}],  # type: ignore[list-item]
                )
            ],
        )


def test_component_cycle_rejected_by_validator() -> None:
    spec = AnythingSpec(
        workspace_id="ws_1",
        title="Cyclic",
        collections=[
            CollectionSpec(
                id="c1",
                name="Items",
                fields=[FieldSpec(id="name", label="Name", type="string")],
            )
        ],
        views=[ViewSpec(id="v1", title="V", collection_id="c1", view_type="list")],
        components=[
            ComponentSpec(id="a", type="Column", children=["b"]),
            ComponentSpec(id="b", type="Card", children=["a"]),
        ],
    )
    with pytest.raises(SpecValidationError, match="Cycle"):
        validate_anything_spec(spec)


def test_local_planner_handles_all_sample_domains() -> None:
    timetable = (SAMPLES_DIR / "college_timetable.txt").read_text(encoding="utf-8")
    res_tt = plan_locally(
        PlanRequest(source_id="s1", content_hash="h1", source_kind="text", text=timetable)
    )
    assert res_tt.provider == "local"
    assert res_tt.operation == "CREATE"
    assert res_tt.spec is not None
    assert len(res_tt.records) >= 10
    assert res_tt.spec.domain_signature == "weekly_schedule"

    r1 = (SAMPLES_DIR / "restaurant_receipt_1.txt").read_text(encoding="utf-8")
    res_r1 = plan_locally(
        PlanRequest(source_id="s2", content_hash="h2", source_kind="text", text=r1)
    )
    assert res_r1.operation == "CREATE"
    assert res_r1.records[0].data["amount"] == 309.75

    # Second receipt reuses existing expense workspace instead of creating a new one!
    r2 = (SAMPLES_DIR / "restaurant_receipt_2.txt").read_text(encoding="utf-8")
    res_r2 = plan_locally(
        PlanRequest(
            source_id="s3",
            content_hash="h3",
            source_kind="text",
            text=r2,
            existing_workspaces=[
                ExistingWorkspaceSummary(
                    workspace_id=res_r1.spec.workspace_id,
                    title="Expenses",
                    domain_signature="expense_tracker",
                    collection_ids=["expenses"],
                )
            ],
        )
    )
    assert res_r2.operation == "APPEND"
    assert res_r2.target_workspace_id == res_r1.spec.workspace_id
    assert res_r2.records[0].data["amount"] == 330.0

    # Unknown domain infers tabular schema
    seed_log = (SAMPLES_DIR / "unknown_domain_seed_log.txt").read_text(encoding="utf-8")
    res_seed = plan_locally(
        PlanRequest(source_id="s4", content_hash="h4", source_kind="text", text=seed_log)
    )
    assert res_seed.operation == "CREATE"
    assert res_seed.spec is not None
    assert len(res_seed.spec.collections[0].fields) == 7
    assert len(res_seed.records) == 5
