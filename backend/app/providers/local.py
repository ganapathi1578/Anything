"""Deterministic offline provider (0 API credits, clearly labeled local)."""

from __future__ import annotations

import csv
import io
import re
import uuid
from typing import Any

from app.models.anything_spec import (
    ActionSpec,
    AnythingSpec,
    CalculationSpec,
    CollectionSpec,
    CommentPatchResponse,
    CommentRequest,
    ComponentSpec,
    ExistingWorkspaceSummary,
    ExtractedRecord,
    FieldSpec,
    PlanRequest,
    PlanResponse,
    ViewSpec,
)
from app.validation.spec_validator import validate_anything_spec

_INR_AMOUNT_RE = re.compile(r"(?:₹|rs\.?|inr)\s*([\d,]+(?:\.\d{1,2})?)", re.IGNORECASE)
_ISO_DATE_RE = re.compile(r"\b(\d{4}-\d{2}-\d{2})\b")
_TIMETABLE_ROW_RE = re.compile(
    r"^(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)\s*\|\s*"
    r"(\d{1,2}:\d{2})\s*-\s*(\d{1,2}:\d{2})\s*\|\s*([^|]+)(?:\|\s*([^|]+))?(?:\|\s*([^|]+))?",
    re.IGNORECASE,
)
_KHATA_ROW_RE = re.compile(
    r"^(\d{4}-\d{2}-\d{2})\s*\|\s*([^|]+)\|\s*([^|]+)\|\s*Debit:\s*(?:₹|rs\.?)?\s*([\d,]+(?:\.\d{1,2})?)"
    r"\s*\|\s*Credit:\s*(?:₹|rs\.?)?\s*([\d,]+(?:\.\d{1,2})?)",
    re.IGNORECASE,
)
_CHECKBOX_RE = re.compile(r"^\s*-\s*\[([ xX])\]\s+(.+)$")


def _slugify(value: str) -> str:
    cleaned = re.sub(r"[^a-z0-9]+", "_", value.strip().lower()).strip("_")
    if not cleaned or not cleaned[0].isalpha():
        cleaned = f"f_{cleaned or 'field'}"
    return cleaned[:40]


def _find_workspace_by_signature(
    existing: list[ExistingWorkspaceSummary],
    signature: str,
) -> ExistingWorkspaceSummary | None:
    for ws in existing:
        if ws.domain_signature == signature:
            return ws
    return None


def _parse_number(raw: str) -> float:
    return float(raw.replace(",", "").strip())


def plan_locally(request: PlanRequest) -> PlanResponse:
    """Deterministically inspect text/CSV and produce validated AnythingSpec + records."""
    text = request.text.strip()
    lines = [ln.rstrip() for ln in text.splitlines() if ln.strip()]

    # 1. Timetable detection
    timetable_rows = [_TIMETABLE_ROW_RE.match(ln.strip()) for ln in lines]
    timetable_matches = [m for m in timetable_rows if m]
    if len(timetable_matches) >= 2:
        ws_id = request.preferred_workspace_id or f"ws_{uuid.uuid4().hex[:8]}"
        col_id = "classes"
        records = [
            ExtractedRecord(
                collection_id=col_id,
                source_locator=f"line:{i + 1}",
                confidence=0.95,
                data={
                    "day": m.group(1).title(),
                    "start_time": m.group(2),
                    "end_time": m.group(3),
                    "subject": m.group(4).strip(),
                    "room": (m.group(5) or "").strip(),
                    "instructor": (m.group(6) or "").strip(),
                },
            )
            for i, m in enumerate(timetable_matches)
        ]
        existing = _find_workspace_by_signature(request.existing_workspaces, "weekly_schedule")
        if existing:
            return PlanResponse(
                provider="local",
                model_used="deterministic-parser-v1",
                operation="APPEND",
                target_workspace_id=existing.workspace_id,
                confidence=0.92,
                reasoning_summary=f"Matched existing schedule '{existing.title}'.",
                records=records,
            )
        title = lines[0][:80] if not _TIMETABLE_ROW_RE.match(lines[0]) else "Weekly Schedule"
        spec = validate_anything_spec(
            AnythingSpec(
                workspace_id=ws_id,
                domain_signature="weekly_schedule",
                title=title,
                description="Extracted weekly timetable with conflict detection.",
                icon="calendar_today",
                language=request.language,
                collections=[
                    CollectionSpec(
                        id=col_id,
                        name="Classes",
                        primary_field="subject",
                        fields=[
                            FieldSpec(id="day", label="Day", type="category", required=True),
                            FieldSpec(id="start_time", label="Start", type="string", required=True),
                            FieldSpec(id="end_time", label="End", type="string", required=True),
                            FieldSpec(id="subject", label="Subject", type="string", required=True),
                            FieldSpec(id="room", label="Room", type="string"),
                            FieldSpec(id="instructor", label="Instructor", type="string"),
                        ],
                        calculations=[
                            CalculationSpec(id="total_classes", label="Classes", operation="count"),
                            CalculationSpec(
                                id="conflicts", label="Conflicts", operation="conflict_count"
                            ),
                        ],
                    )
                ],
                views=[
                    ViewSpec(
                        id="v_schedule",
                        title="Weekly View",
                        collection_id=col_id,
                        view_type="schedule",
                    ),
                    ViewSpec(
                        id="v_table", title="All Sessions", collection_id=col_id, view_type="table"
                    ),
                ],
                components=[
                    ComponentSpec(id="root", type="Column", children=["kpis", "sched", "tbl"]),
                    ComponentSpec(id="kpis", type="Row", children=["m_count", "m_conflicts"]),
                    ComponentSpec(
                        id="m_count",
                        type="Metric",
                        title="Sessions",
                        collection_id=col_id,
                        binding={"calculation_id": "total_classes"},
                    ),
                    ComponentSpec(
                        id="m_conflicts",
                        type="Metric",
                        title="Overlaps",
                        collection_id=col_id,
                        binding={"calculation_id": "conflicts"},
                    ),
                    ComponentSpec(
                        id="sched",
                        type="WeeklySchedule",
                        title="Weekly Timetable",
                        collection_id=col_id,
                        view_id="v_schedule",
                    ),
                    ComponentSpec(
                        id="tbl",
                        type="EditableTable",
                        title="Schedule Records",
                        collection_id=col_id,
                        view_id="v_table",
                    ),
                ],
                source_ids=[request.source_id],
            )
        )
        return PlanResponse(
            provider="local",
            model_used="deterministic-parser-v1",
            operation="CREATE",
            target_workspace_id=ws_id,
            confidence=0.94,
            reasoning_summary=f"Extracted {len(records)} schedule sessions locally.",
            spec=spec,
            records=records,
        )

    # 2. Khata / shop register detection
    khata_matches = [m for ln in lines if (m := _KHATA_ROW_RE.match(ln.strip()))]
    if len(khata_matches) >= 1:
        ws_id = request.preferred_workspace_id or f"ws_{uuid.uuid4().hex[:8]}"
        col_id = "ledger"
        records = [
            ExtractedRecord(
                collection_id=col_id,
                source_locator=f"line:{i + 1}",
                confidence=0.93,
                data={
                    "date": m.group(1),
                    "customer": m.group(2).strip(),
                    "note": m.group(3).strip(),
                    "debit": _parse_number(m.group(4)),
                    "credit": _parse_number(m.group(5)),
                },
            )
            for i, m in enumerate(khata_matches)
        ]
        existing = _find_workspace_by_signature(request.existing_workspaces, "ledger_register")
        if existing:
            return PlanResponse(
                provider="local",
                model_used="deterministic-parser-v1",
                operation="APPEND",
                target_workspace_id=existing.workspace_id,
                confidence=0.91,
                reasoning_summary=(
                    f"Appended {len(records)} register entries to '{existing.title}'."
                ),
                records=records,
            )
        title = lines[0][:80] if not _KHATA_ROW_RE.match(lines[0]) else "Business Ledger"
        spec = validate_anything_spec(
            AnythingSpec(
                workspace_id=ws_id,
                domain_signature="ledger_register",
                title=title,
                description="Editable customer register with deterministic outstanding balance.",
                icon="account_balance_wallet",
                language=request.language,
                collections=[
                    CollectionSpec(
                        id=col_id,
                        name="Transactions",
                        primary_field="customer",
                        fields=[
                            FieldSpec(id="date", label="Date", type="date", required=True),
                            FieldSpec(
                                id="customer", label="Customer", type="string", required=True
                            ),
                            FieldSpec(id="note", label="Note", type="string"),
                            FieldSpec(id="debit", label="Debit", type="currency", required=True),
                            FieldSpec(id="credit", label="Credit", type="currency", required=True),
                        ],
                        calculations=[
                            CalculationSpec(
                                id="outstanding",
                                label="Outstanding",
                                operation="balance",
                                debit_field_id="debit",
                                credit_field_id="credit",
                            ),
                            CalculationSpec(
                                id="total_debit",
                                label="Total Billed",
                                operation="sum",
                                field_id="debit",
                            ),
                            CalculationSpec(
                                id="total_credit",
                                label="Total Paid",
                                operation="sum",
                                field_id="credit",
                            ),
                        ],
                    )
                ],
                views=[
                    ViewSpec(
                        id="v_ledger",
                        title="Ledger",
                        collection_id=col_id,
                        view_type="table",
                        sort_by="date",
                        sort_desc=True,
                    ),
                ],
                components=[
                    ComponentSpec(id="root", type="Column", children=["kpis", "tbl"]),
                    ComponentSpec(id="kpis", type="Row", children=["m_due", "m_paid"]),
                    ComponentSpec(
                        id="m_due",
                        type="Metric",
                        title="Outstanding",
                        collection_id=col_id,
                        binding={"calculation_id": "outstanding"},
                    ),
                    ComponentSpec(
                        id="m_paid",
                        type="Metric",
                        title="Collected",
                        collection_id=col_id,
                        binding={"calculation_id": "total_credit"},
                    ),
                    ComponentSpec(
                        id="tbl",
                        type="EditableTable",
                        title="Register Entries",
                        collection_id=col_id,
                        view_id="v_ledger",
                    ),
                ],
                source_ids=[request.source_id],
            )
        )
        return PlanResponse(
            provider="local",
            model_used="deterministic-parser-v1",
            operation="CREATE",
            target_workspace_id=ws_id,
            confidence=0.92,
            reasoning_summary=f"Created ledger workspace with {len(records)} entries.",
            spec=spec,
            records=records,
        )

    # 3. Receipt / expense detection
    amounts = [_parse_number(m.group(1)) for m in _INR_AMOUNT_RE.finditer(text)]
    if amounts and any(
        kw in text.lower() for kw in ("total", "receipt", "gst", "payment", "మొత్తం", "రసీదు", "बिल")
    ):
        total_match = re.search(
            r"(?:total|మొత్తం|कुल)\s*[:\-]?\s*(?:₹|rs\.?|inr)?\s*([\d,]+(?:\.\d{1,2})?)",
            text,
            re.IGNORECASE,
        )
        amount = _parse_number(total_match.group(1)) if total_match else max(amounts)
        date_match = _ISO_DATE_RE.search(text)
        date_val = date_match.group(1) if date_match else "2026-12-25"
        cat_match = re.search(r"(?:category|వర్గం)\s*[:\-]\s*(.+)", text, re.IGNORECASE)
        category = cat_match.group(1).strip() if cat_match else "General"
        merchant = next(
            (
                ln.strip()
                for ln in lines
                if not re.match(r"^(date|receipt|category|తేదీ)", ln.strip(), re.I)
            ),
            "Merchant",
        )
        record = ExtractedRecord(
            collection_id="expenses",
            source_locator="line:1",
            confidence=0.88,
            data={
                "date": date_val,
                "merchant": merchant[:80],
                "category": category[:40],
                "amount": amount,
                "payment_method": "UPI"
                if "upi" in text.lower()
                else ("Card" if "card" in text.lower() else "Unknown"),
            },
        )
        existing = _find_workspace_by_signature(request.existing_workspaces, "expense_tracker")
        if existing:
            return PlanResponse(
                provider="local",
                model_used="deterministic-parser-v1",
                operation="APPEND",
                target_workspace_id=existing.workspace_id,
                confidence=0.90,
                reasoning_summary=f"Reused existing expense collection in '{existing.title}'.",
                records=[record],
            )
        ws_id = request.preferred_workspace_id or f"ws_{uuid.uuid4().hex[:8]}"
        spec = validate_anything_spec(
            AnythingSpec(
                workspace_id=ws_id,
                domain_signature="expense_tracker",
                title="Expenses",
                description="Automatically organized receipt and expense tracker.",
                icon="receipt_long",
                language=request.language,
                collections=[
                    CollectionSpec(
                        id="expenses",
                        name="Expenses",
                        primary_field="merchant",
                        fields=[
                            FieldSpec(id="date", label="Date", type="date", required=True),
                            FieldSpec(
                                id="merchant", label="Merchant", type="string", required=True
                            ),
                            FieldSpec(id="category", label="Category", type="category"),
                            FieldSpec(id="amount", label="Amount", type="currency", required=True),
                            FieldSpec(id="payment_method", label="Payment", type="category"),
                        ],
                        calculations=[
                            CalculationSpec(
                                id="total_spend",
                                label="Total Spent",
                                operation="sum",
                                field_id="amount",
                            ),
                            CalculationSpec(id="tx_count", label="Transactions", operation="count"),
                        ],
                    )
                ],
                views=[
                    ViewSpec(
                        id="v_list",
                        title="Transactions",
                        collection_id="expenses",
                        view_type="table",
                        sort_by="date",
                        sort_desc=True,
                    ),
                    ViewSpec(
                        id="v_chart",
                        title="By Category",
                        collection_id="expenses",
                        view_type="chart",
                        group_by="category",
                    ),
                ],
                components=[
                    ComponentSpec(id="root", type="Column", children=["kpis", "chart", "tbl"]),
                    ComponentSpec(id="kpis", type="Row", children=["m_total", "m_count"]),
                    ComponentSpec(
                        id="m_total",
                        type="Metric",
                        title="Total Spent",
                        collection_id="expenses",
                        binding={"calculation_id": "total_spend"},
                    ),
                    ComponentSpec(
                        id="m_count",
                        type="Metric",
                        title="Entries",
                        collection_id="expenses",
                        binding={"calculation_id": "tx_count"},
                    ),
                    ComponentSpec(
                        id="chart",
                        type="BarChart",
                        title="Spend by Category",
                        collection_id="expenses",
                        view_id="v_chart",
                        props={"group_by": "category", "value_field": "amount"},
                    ),
                    ComponentSpec(
                        id="tbl",
                        type="EditableTable",
                        title="Transaction History",
                        collection_id="expenses",
                        view_id="v_list",
                    ),
                ],
                source_ids=[request.source_id],
            )
        )
        return PlanResponse(
            provider="local",
            model_used="deterministic-parser-v1",
            operation="CREATE",
            target_workspace_id=ws_id,
            confidence=0.89,
            reasoning_summary="Created expense tracker from receipt text.",
            spec=spec,
            records=[record],
        )

    # 4. Checklist / syllabus detection
    tasks: list[ExtractedRecord] = []
    current_subject = ""
    current_chapter = ""
    for i, ln in enumerate(lines):
        if ln.lower().startswith("subject:"):
            current_subject = ln.split(":", 1)[1].strip()
        elif ln.strip().lower().startswith("chapter"):
            current_chapter = ln.strip()
        elif m := _CHECKBOX_RE.match(ln):
            tasks.append(
                ExtractedRecord(
                    collection_id="items",
                    source_locator=f"line:{i + 1}",
                    confidence=0.92,
                    data={
                        "title": m.group(2).strip(),
                        "done": m.group(1).lower() == "x",
                        "subject": current_subject or "General",
                        "chapter": current_chapter or "Overview",
                    },
                )
            )
    if tasks:
        ws_id = request.preferred_workspace_id or f"ws_{uuid.uuid4().hex[:8]}"
        title = lines[0][:80] if not _CHECKBOX_RE.match(lines[0]) else "Checklist"
        spec = validate_anything_spec(
            AnythingSpec(
                workspace_id=ws_id,
                domain_signature="checklist_syllabus",
                title=title,
                description="Structured checklist with completion tracking.",
                icon="checklist",
                language=request.language,
                collections=[
                    CollectionSpec(
                        id="items",
                        name="Checklist Items",
                        primary_field="title",
                        fields=[
                            FieldSpec(id="title", label="Item", type="string", required=True),
                            FieldSpec(id="done", label="Done", type="boolean", required=True),
                            FieldSpec(id="subject", label="Group", type="category"),
                            FieldSpec(id="chapter", label="Section", type="string"),
                        ],
                        calculations=[
                            CalculationSpec(
                                id="progress",
                                label="Completion",
                                operation="completion_ratio",
                                field_id="done",
                            ),
                            CalculationSpec(id="count_all", label="Topics", operation="count"),
                        ],
                    )
                ],
                views=[
                    ViewSpec(
                        id="v_check",
                        title="Checklist",
                        collection_id="items",
                        view_type="checklist",
                        group_by="subject",
                    )
                ],
                components=[
                    ComponentSpec(id="root", type="Column", children=["prog", "chk"]),
                    ComponentSpec(
                        id="prog",
                        type="ProgressTracker",
                        title="Progress",
                        collection_id="items",
                        binding={"calculation_id": "progress"},
                    ),
                    ComponentSpec(
                        id="chk",
                        type="Checklist",
                        title=title,
                        collection_id="items",
                        view_id="v_check",
                    ),
                ],
                source_ids=[request.source_id],
            )
        )
        return PlanResponse(
            provider="local",
            model_used="deterministic-parser-v1",
            operation="CREATE",
            target_workspace_id=ws_id,
            confidence=0.91,
            reasoning_summary=f"Extracted {len(tasks)} checklist items locally.",
            spec=spec,
            records=tasks,
        )

    # 5. CSV or pipe-separated generic table (handles unknown domains!)
    first_has_pipe = "|" in lines[0] if lines else False
    second_has_pipe = len(lines) >= 3 and "|" in lines[1] and "|" in lines[2]
    is_csv_like = request.source_kind == "csv" or (len(lines) >= 2 and lines[0].count(",") >= 2)
    if is_csv_like or first_has_pipe or second_has_pipe:
        delimiter = (
            "|" if (request.source_kind != "csv" and (first_has_pipe or second_has_pipe)) else ","
        )
        start_idx = 1 if (delimiter == "|" and not first_has_pipe and second_has_pipe) else 0
        title = lines[0][:80] if start_idx == 1 else "Structured Data"
        reader = csv.reader(io.StringIO("\n".join(lines[start_idx:])), delimiter=delimiter)
        parsed = [[cell.strip() for cell in row] for row in reader if any(c.strip() for c in row)]
        if len(parsed) >= 2:
            headers = parsed[0]
            data_rows = parsed[1:]
            fields: list[FieldSpec] = []
            used_ids: set[str] = set()
            for idx, hdr in enumerate(headers):
                fid = _slugify(hdr or f"col_{idx + 1}")
                while fid in used_ids:
                    fid = f"{fid}_{idx + 1}"
                used_ids.add(fid)
                sample_vals = [r[idx] for r in data_rows if idx < len(r) and r[idx]]
                ftype: Any = "string"
                if sample_vals and all(re.fullmatch(r"\d{4}-\d{2}-\d{2}", v) for v in sample_vals):
                    ftype = "date"
                elif sample_vals and all(re.fullmatch(r"-?\d+", v) for v in sample_vals):
                    ftype = "integer"
                elif sample_vals and all(
                    re.fullmatch(r"-?\d+(?:\.\d+)?", v.replace(",", "")) for v in sample_vals
                ):
                    ftype = (
                        "currency"
                        if "amount" in fid or "price" in fid or "total" in fid
                        else "decimal"
                    )
                fields.append(FieldSpec(id=fid, label=hdr or fid, type=ftype))

            records = []
            for r_idx, row in enumerate(data_rows):
                item: dict[str, Any] = {}
                for c_idx, field in enumerate(fields):
                    raw = row[c_idx] if c_idx < len(row) else ""
                    if field.type == "integer":
                        item[field.id] = int(raw) if raw else 0
                    elif field.type in ("decimal", "currency"):
                        item[field.id] = _parse_number(raw) if raw else 0.0
                    else:
                        item[field.id] = raw
                records.append(
                    ExtractedRecord(
                        collection_id="records",
                        source_locator=f"row:{r_idx + 1}",
                        confidence=0.88,
                        data=item,
                    )
                )
            ws_id = request.preferred_workspace_id or f"ws_{uuid.uuid4().hex[:8]}"
            calcs = [CalculationSpec(id="cnt", label="Records", operation="count")]
            num_field = next(
                (f for f in fields if f.type in ("currency", "decimal", "integer")), None
            )
            if num_field and num_field.type == "currency":
                calcs.append(
                    CalculationSpec(
                        id="sum_amt",
                        label=f"Total {num_field.label}",
                        operation="sum",
                        field_id=num_field.id,
                    )
                )
            spec = validate_anything_spec(
                AnythingSpec(
                    workspace_id=ws_id,
                    domain_signature=f"table_{'_'.join(f.id for f in fields[:3])}",
                    title=title,
                    description="Inferred tabular collection from uploaded data.",
                    icon="table_chart",
                    language=request.language,
                    collections=[
                        CollectionSpec(
                            id="records",
                            name=title[:60],
                            primary_field=fields[0].id,
                            fields=fields,
                            calculations=calcs,
                        )
                    ],
                    views=[
                        ViewSpec(
                            id="v_tbl", title="Table", collection_id="records", view_type="table"
                        )
                    ],
                    components=[
                        ComponentSpec(id="root", type="Column", children=["m_cnt", "tbl"]),
                        ComponentSpec(
                            id="m_cnt",
                            type="Metric",
                            title="Records",
                            collection_id="records",
                            binding={"calculation_id": "cnt"},
                        ),
                        ComponentSpec(
                            id="tbl",
                            type="EditableTable",
                            title=title,
                            collection_id="records",
                            view_id="v_tbl",
                        ),
                    ],
                    source_ids=[request.source_id],
                )
            )
            return PlanResponse(
                provider="local",
                model_used="deterministic-parser-v1",
                operation="CREATE",
                target_workspace_id=ws_id,
                confidence=0.88,
                reasoning_summary=(
                    f"Inferred schema with {len(fields)} fields and {len(records)} rows."
                ),
                spec=spec,
                records=records,
            )

    # 6. Generic notes fallback (never fails on unfamiliar text!)
    ws_id = request.preferred_workspace_id or f"ws_{uuid.uuid4().hex[:8]}"
    title = lines[0][:60] if lines else "Captured Information"
    body_lines = lines[1:] if len(lines) > 1 else lines
    records = [
        ExtractedRecord(
            collection_id="notes",
            source_locator=f"line:{i + 1}",
            confidence=0.75,
            data={"entry": ln.strip().lstrip("-*• "), "source_tag": request.source_kind},
        )
        for i, ln in enumerate(body_lines)
    ]
    spec = validate_anything_spec(
        AnythingSpec(
            workspace_id=ws_id,
            domain_signature="generic_notes",
            title=title,
            description="Generic structured capture; refine anytime with comments or AI.",
            icon="notes",
            language=request.language,
            collections=[
                CollectionSpec(
                    id="notes",
                    name="Entries",
                    primary_field="entry",
                    fields=[
                        FieldSpec(id="entry", label="Entry", type="string", required=True),
                        FieldSpec(id="source_tag", label="Type", type="category"),
                    ],
                    calculations=[CalculationSpec(id="cnt", label="Entries", operation="count")],
                )
            ],
            views=[ViewSpec(id="v_list", title="Entries", collection_id="notes", view_type="list")],
            components=[
                ComponentSpec(id="root", type="Column", children=["m_cnt", "lst"]),
                ComponentSpec(
                    id="m_cnt",
                    type="Metric",
                    title="Entries",
                    collection_id="notes",
                    binding={"calculation_id": "cnt"},
                ),
                ComponentSpec(
                    id="lst",
                    type="SearchableList",
                    title=title,
                    collection_id="notes",
                    view_id="v_list",
                    actions=[ActionSpec(name="add_record", label="Add entry")],
                ),
            ],
            source_ids=[request.source_id],
        )
    )
    return PlanResponse(
        provider="local",
        model_used="deterministic-parser-v1",
        operation="CREATE",
        target_workspace_id=ws_id,
        confidence=0.72,
        reasoning_summary="Created generic searchable collection locally (no API credits spent).",
        spec=spec,
        records=records,
    )


def apply_comment_locally(request: CommentRequest) -> CommentPatchResponse:
    """Handle common theme, layout, and view modification comments deterministically."""
    low = request.comment_text.lower()
    prefs: dict[str, Any] = {}
    if "dark" in low and "amoled" not in low:
        prefs["theme_mode"] = "dark"
    elif "amoled" in low or "pure black" in low:
        prefs["theme_mode"] = "amoled"
    elif "light" in low:
        prefs["theme_mode"] = "light"
    for color_name, hex_val in {
        "blue": "#2563EB",
        "indigo": "#3B5BDB",
        "teal": "#0F766E",
        "green": "#15803D",
        "orange": "#C2410C",
        "purple": "#7C3AED",
        "red": "#B91C1C",
    }.items():
        if color_name in low:
            prefs["accent_color"] = hex_val
            break
    if "larger" in low or "bigger" in low:
        prefs["font_scale"] = 1.15
    elif "smaller" in low:
        prefs["font_scale"] = 0.9
    if "compact" in low:
        prefs["density"] = "compact"
    elif "comfortable" in low or "spacious" in low:
        prefs["density"] = "comfortable"

    updated_components: list[ComponentSpec] = []
    updated_views: list[ViewSpec] = []
    target_ids: list[str] = []

    if request.scope_type == "component":
        comp = next((c for c in request.current_spec.components if c.id == request.scope_id), None)
        if comp:
            new_type = comp.type
            if "table" in low:
                new_type = "EditableTable"
            elif "pie" in low:
                new_type = "PieChart"
            elif "line" in low:
                new_type = "LineChart"
            elif "bar" in low or "chart" in low:
                new_type = "BarChart"
            elif "list" in low:
                new_type = "List"
            elif "checklist" in low:
                new_type = "Checklist"
            pinned = comp.pinned or ("top" in low or "pin" in low)
            hidden = comp.hidden or ("hide" in low or "remove" in low)
            if new_type != comp.type or pinned != comp.pinned or hidden != comp.hidden:
                updated_components.append(
                    comp.model_copy(update={"type": new_type, "pinned": pinned, "hidden": hidden})
                )
                target_ids.append(comp.id)
    elif "table" in low:
        for comp in request.current_spec.components:
            if comp.type in ("List", "SearchableList"):
                updated_components.append(comp.model_copy(update={"type": "EditableTable"}))
                target_ids.append(comp.id)
                break

    if "merge" in low:
        return CommentPatchResponse(
            provider="local",
            model_used="deterministic-comment-v1",
            summary="Merge requested — explicit confirmation required before combining workspaces.",
            requires_confirmation=True,
            target_component_ids=target_ids,
            preference_updates=prefs,
        )

    summary_parts = []
    if prefs:
        summary_parts.append(f"updated preferences ({', '.join(prefs.keys())})")
    if updated_components:
        summary_parts.append(f"updated component(s) {', '.join(target_ids)}")
    if not summary_parts:
        summary_parts.append("no local rule matched; switch to Sarvam mode for complex edits")

    return CommentPatchResponse(
        provider="local",
        model_used="deterministic-comment-v1",
        summary="Applied locally: " + "; ".join(summary_parts) + ".",
        target_component_ids=target_ids,
        updated_components=updated_components,
        updated_views=updated_views,
        preference_updates=prefs,
    )
