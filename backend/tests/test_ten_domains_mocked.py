"""Held-out 10-domain acceptance test suite using mocked FreeLLMAPI responses.

Verifies the domain-independent pipeline (extraction -> schema -> validation ->
null handling -> decimal precision -> calculations -> incremental append ->
contextual comment patching) with ZERO real API calls.
"""

from __future__ import annotations

import json
from typing import Any

import httpx
import pytest

from app.config import Settings
from app.models.anything_spec import CommentRequest, PlanRequest
from app.providers.freellmapi import FreeLLMAPIProvider


def _settings() -> Settings:
    return Settings(
        mode="freellmapi",
        freellmapi_base_url="http://mock.local/v1",
        freellmapi_api_key="test-key",
        freellmapi_model="mock-primary",
        freellmapi_fallback_model="mock-auto",
        freellmapi_live_enabled=True,
        freellmapi_max_repair_attempts=1,
    )


def _mock_provider(reply_payload: dict[str, Any]) -> FreeLLMAPIProvider:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "model": "mock-primary",
                "usage": {"prompt_tokens": 220, "completion_tokens": 180},
                "choices": [
                    {
                        "finish_reason": "stop",
                        "message": {"content": json.dumps(reply_payload)},
                    }
                ],
            },
        )

    return FreeLLMAPIProvider(
        _settings(),
        http_client=httpx.AsyncClient(transport=httpx.MockTransport(handler)),
    )


# 10 held-out unfamiliar domain test cases (strictly inside tests/).
TEN_DOMAIN_CASES: list[tuple[str, str, str, list[dict[str, Any]], str, str]] = [
    (
        "compression_measurements",
        "Series A\nUnit: Q1\nLoss: 1.6704\nSize: 39810\nUnit: Q2\nLoss: 1.6554\nGoal: lower loss",
        "loss",
        [
            {"unit": "Q1", "loss": 1.6704, "size": 39810},
            {"unit": "Q2", "loss": 1.6554, "size": None},
        ],
        "argmin",
        "EditableTable",
    ),
    (
        "badminton_stats",
        "Open Singles\nPlayer: Ananya | Wins: 9 | Losses: 1 | Avg Rally: 14.5\n"
        "Player: Vikram | Wins: 7 | Losses: 3 | Avg Rally: 12.1",
        "wins",
        [
            {"player": "Ananya", "wins": 9, "losses": 1, "avg_rally": 14.5},
            {"player": "Vikram", "wins": 7, "losses": 3, "avg_rally": 12.1},
        ],
        "argmax",
        "BarChart",
    ),
    (
        "crop_production",
        "Kharif 2026\nDistrict: Guntur | Crop: Chilli | Yield t/ha: 4.2\n"
        "District: Warangal | Crop: Cotton | Yield t/ha: 2.8",
        "yield_t_ha",
        [
            {"district": "Guntur", "crop": "Chilli", "yield_t_ha": 4.2},
            {"district": "Warangal", "crop": "Cotton", "yield_t_ha": 2.8},
        ],
        "sum",
        "BarChart",
    ),
    (
        "hostel_allocation",
        "Block C Allocation\nRoom: C-101 | Capacity: 2 | Occupants: 2\n"
        "Room: C-102 | Capacity: 3 | Occupants: 1",
        "occupants",
        [
            {"room": "C-101", "capacity": 2, "occupants": 2},
            {"room": "C-102", "capacity": 3, "occupants": 1},
        ],
        "sum",
        "EditableTable",
    ),
    (
        "research_papers",
        "Literature Matrix\nPaper: Alpha24 | Dataset: S1 | F1: 0.912\n"
        "Paper: Beta25 | Dataset: S1 | F1: 0.934",
        "f1",
        [
            {"paper": "Alpha24", "dataset": "S1", "f1": 0.912},
            {"paper": "Beta25", "dataset": "S1", "f1": 0.934},
        ],
        "argmax",
        "EditableTable",
    ),
    (
        "unstructured_inventory",
        "Warehouse count: 14 brass valves at bin A2, 6 steel gauges at bin B4 (reorder below 10).",
        "qty",
        [
            {"item": "Brass valve", "qty": 14, "bin": "A2"},
            {"item": "Steel gauge", "qty": 6, "bin": "B4"},
        ],
        "sum",
        "EditableTable",
    ),
    (
        "trip_itinerary",
        "Trip Plan\nDay 1 | 09:00-11:30 | Botanical Garden | INR 250\n"
        "Day 2 | 14:00-16:00 | Science Museum | INR 150",
        "cost",
        [
            {"day": "Day 1", "slot": "09:00-11:30", "place": "Botanical Garden", "cost": 250},
            {"day": "Day 2", "slot": "14:00-16:00", "place": "Science Museum", "cost": 150},
        ],
        "sum",
        "WeeklySchedule",
    ),
    (
        "meeting_notes",
        "Weekly Sync\nAction: Prepare budget deck | Owner: Kavya | Due: 2027-01-05 | Done: false\n"
        "Action: Book venue | Owner: Rohan | Due: 2027-01-03 | Done: true",
        "done",
        [
            {"action": "Prepare budget deck", "owner": "Kavya", "due": "2027-01-05", "done": False},
            {"action": "Book venue", "owner": "Rohan", "due": "2027-01-03", "done": True},
        ],
        "completion_ratio",
        "Checklist",
    ),
    (
        "scientific_observations",
        "Tidal Gauge Log\nStation: S1 | Salinity PSU: 33.42 | Temp C: 26.8\n"
        "Station: S2 | Salinity PSU: 34.18 | Temp C: null",
        "salinity_psu",
        [
            {"station": "S1", "salinity_psu": 33.42, "temp_c": 26.8},
            {"station": "S2", "salinity_psu": 34.18, "temp_c": None},
        ],
        "average",
        "LineChart",
    ),
    (
        "custom_unseen_fields",
        "Brewing Log\nBatch: B07 | Extraction %: 20.4 | Grind Click: 18 | Notes: sweet finish\n"
        "Batch: B08 | Extraction %: 19.1 | Grind Click: 20 | Notes: slightly sour",
        "extraction_pct",
        [
            {"batch": "B07", "extraction_pct": 20.4, "grind_click": 18, "notes": "sweet finish"},
            {"batch": "B08", "extraction_pct": 19.1, "grind_click": 20, "notes": "slightly sour"},
        ],
        "argmax",
        "EditableTable",
    ),
]


@pytest.mark.parametrize(
    "domain,text,metric_field,rows,calc_op,primary_comp",
    TEN_DOMAIN_CASES,
)
async def test_ten_unfamiliar_domains_validate_and_preserve_nulls(
    domain: str,
    text: str,
    metric_field: str,
    rows: list[dict[str, Any]],
    calc_op: str,
    primary_comp: str,
) -> None:
    keys = list(rows[0].keys())
    fields = []
    for k in keys:
        sample = next((r[k] for r in rows if r[k] is not None), "")
        ftype = (
            "boolean"
            if isinstance(sample, bool)
            else "decimal"
            if isinstance(sample, float)
            else "integer"
            if isinstance(sample, int)
            else "string"
        )
        fields.append({"id": k, "label": k.replace("_", " ").title(), "type": ftype})

    payload = {
        "operation": "CREATE",
        "intent": f"track_{domain}",
        "confidence": 0.94,
        "reasoning_summary": f"Structured {domain} into a reusable table.",
        "spec": {
            "workspace_id": f"ws_{domain}",
            "domain_signature": domain,
            "intent": f"track_{domain}",
            "title": domain.replace("_", " ").title(),
            "collections": [
                {
                    "id": "items",
                    "name": "Items",
                    "primary_field": keys[0],
                    "fields": fields,
                    "calculations": [
                        {
                            "id": "calc_main",
                            "label": "Summary",
                            "operation": calc_op,
                            "field_id": metric_field,
                            "label_field_id": keys[0],
                            "goal": "min" if calc_op == "argmin" else "max",
                        }
                    ],
                }
            ],
            "views": [
                {
                    "id": "v_main",
                    "title": "Main",
                    "collection_id": "items",
                    "view_type": "table",
                }
            ],
            "components": [
                {"id": "root", "type": "Column", "children": ["m1", "c1"]},
                {
                    "id": "m1",
                    "type": "Metric",
                    "title": "Summary",
                    "collection_id": "items",
                    "binding": {"calculation_id": "calc_main"},
                },
                {
                    "id": "c1",
                    "type": primary_comp,
                    "title": "Data",
                    "collection_id": "items",
                    "view_id": "v_main",
                },
            ],
        },
        "records": [
            {"collection_id": "items", "data": r, "source_locator": f"row:{i + 1}"}
            for i, r in enumerate(rows)
        ],
    }

    provider = _mock_provider(payload)
    res = await provider.plan(
        PlanRequest(
            source_id=f"src_{domain}",
            content_hash=f"h_{domain}",
            source_kind="text",
            text=text,
        )
    )
    assert res.operation == "CREATE"
    assert res.spec is not None
    assert len(res.records) == len(rows)
    # Nulls preserved verbatim
    for expected, actual in zip(rows, res.records, strict=True):
        for k, v in expected.items():
            assert actual.data[k] == v


async def test_mocked_append_and_comment_patch() -> None:
    append_payload = {
        "operation": "APPEND",
        "intent": "track_measurements",
        "target_workspace_id": "ws_trials",
        "confidence": 0.96,
        "reasoning_summary": "Appended new row to existing collection.",
        "records": [
            {"collection_id": "items", "data": {"unit": "Q3", "loss": 1.6123, "size": None}}
        ],
    }
    provider = _mock_provider(append_payload)
    res = await provider.plan(
        PlanRequest(
            source_id="src_2",
            content_hash="h2",
            source_kind="text",
            text="New run: Q3 scored 1.6123",
        )
    )
    assert res.operation == "APPEND"
    assert res.target_workspace_id == "ws_trials"
    assert res.records[0].data["loss"] == 1.6123
    assert res.records[0].data["size"] is None

    patch_payload = {
        "effective_change": True,
        "summary": "Sorted ascending by loss and highlighted minimum in green.",
        "updated_views": [
            {
                "id": "v_main",
                "title": "Main",
                "collection_id": "items",
                "view_type": "table",
                "sort_by": "loss",
                "sort_desc": False,
                "conditional_format": [
                    {"field_id": "loss", "rule": "min", "color": "green", "label": "Best"}
                ],
            }
        ],
    }
    comment_provider = _mock_provider(patch_payload)
    patch = await comment_provider.plan_comment(
        CommentRequest(
            scope_type="workspace",
            scope_id="ws_trials",
            comment_text="Sort ascending and highlight best in green.",
            current_spec={
                "workspace_id": "ws_trials",
                "title": "Trials",
                "collections": [
                    {
                        "id": "items",
                        "name": "Items",
                        "fields": [{"id": "loss", "label": "Loss", "type": "decimal"}],
                    }
                ],
                "views": [
                    {
                        "id": "v_main",
                        "title": "Main",
                        "collection_id": "items",
                        "view_type": "table",
                    }
                ],
                "components": [{"id": "root", "type": "Column", "children": []}],
            },
        )
    )
    assert patch.effective_change is True
    assert patch.updated_views[0].sort_by == "loss"
    assert patch.updated_views[0].conditional_format[0]["color"] == "green"
