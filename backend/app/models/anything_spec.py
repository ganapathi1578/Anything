"""Pydantic v2 models matching schemas/anything_spec_v1.json and API contracts."""

from __future__ import annotations

from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field

FieldType = Literal[
    "string",
    "integer",
    "decimal",
    "currency",
    "boolean",
    "date",
    "datetime",
    "duration",
    "category",
    "reference",
    "list",
    "object",
]

ComponentType = Literal[
    "Column",
    "Row",
    "Grid",
    "Card",
    "Tabs",
    "Section",
    "Text",
    "Heading",
    "Image",
    "Badge",
    "Metric",
    "SourceReference",
    "List",
    "EditableTable",
    "RecordDetail",
    "SearchableList",
    "BarChart",
    "LineChart",
    "PieChart",
    "ProgressIndicator",
    "Calendar",
    "WeeklySchedule",
    "Timeline",
    "Countdown",
    "Button",
    "TextInput",
    "NumberInput",
    "DatePicker",
    "Dropdown",
    "Checkbox",
    "Filter",
    "Checklist",
    "TaskList",
    "Reminder",
    "ProgressTracker",
    "InsightCard",
    "ClarificationCard",
    "SuggestedAction",
]

AllowlistedAction = Literal[
    "create_collection",
    "add_record",
    "update_record",
    "archive_record",
    "filter_records",
    "sort_records",
    "aggregate_values",
    "group_records",
    "create_view",
    "modify_view",
    "create_task",
    "update_task_status",
    "detect_schedule_conflicts",
    "find_available_slots",
    "link_entities",
    "export_csv",
    "export_json",
    "update_preference",
    "merge_workspaces",
    "open_source",
    "open_comment",
    "toggle_check",
]

CalcOperation = Literal[
    "count",
    "sum",
    "avg",
    "average",
    "min",
    "minimum",
    "max",
    "maximum",
    "argmin",
    "argmax",
    "difference",
    "percentage_change",
    "date_difference",
    "completion_ratio",
    "ranking",
    "balance",
    "conflict_count",
]

OrgOperation = Literal[
    "CREATE",
    "APPEND",
    "UPDATE",
    "LINK",
    "MERGE",
    "IGNORE",
    "CLARIFY",
]


class FieldSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str = Field(pattern=r"^[a-z][a-z0-9_]*$")
    label: str = Field(min_length=1, max_length=80)
    type: FieldType
    required: bool = False
    currency_code: str = "INR"
    options: list[str] = Field(default_factory=list)
    target_collection_id: str | None = None
    unit: str | None = None
    formula: dict[str, Any] | None = None  # Declarative expression only (never code)


class CalculationSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str
    label: str
    operation: CalcOperation
    field_id: str | None = None
    label_field_id: str | None = None
    secondary_field_id: str | None = None
    debit_field_id: str | None = None
    credit_field_id: str | None = None
    goal: Literal["min", "max"] | None = None
    filter: dict[str, Any] = Field(default_factory=dict)


class CollectionSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str = Field(min_length=1)
    name: str = Field(min_length=1, max_length=100)
    description: str = ""
    primary_field: str | None = None
    fields: list[FieldSpec]
    extraction_hints: list[str] = Field(default_factory=list)
    calculations: list[CalculationSpec] = Field(default_factory=list)


class RelationSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str
    from_collection_id: str
    to_collection_id: str
    relation_type: str
    label: str = ""


class ViewSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str
    title: str
    collection_id: str
    view_type: Literal[
        "list",
        "table",
        "schedule",
        "calendar",
        "checklist",
        "chart",
        "timeline",
        "cards",
        "summary",
        "detail",
        "tree",
    ]
    filters: dict[str, Any] = Field(default_factory=dict)
    sort_by: str | None = None
    sort_desc: bool = False
    group_by: str | None = None
    conditional_format: list[dict[str, Any]] = Field(default_factory=list)


class ActionSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    name: AllowlistedAction
    label: str = ""
    params: dict[str, Any] = Field(default_factory=dict)


class ComponentSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str = Field(min_length=1)
    type: ComponentType
    title: str | None = None
    collection_id: str | None = None
    view_id: str | None = None
    children: list[str] = Field(default_factory=list)
    props: dict[str, Any] = Field(default_factory=dict)
    binding: dict[str, Any] = Field(default_factory=dict)
    actions: list[ActionSpec] = Field(default_factory=list)
    pinned: bool = False
    hidden: bool = False


class RuleSpec(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str
    name: str
    trigger: str
    conditions: dict[str, Any] = Field(default_factory=dict)
    operations: list[dict[str, Any]] = Field(default_factory=list)
    requires_confirmation: bool = False


class ProposedEntity(BaseModel):
    model_config = ConfigDict(extra="ignore")

    id: str | None = None
    name: str = Field(min_length=1, max_length=120)
    entity_type: str = Field(default="concept", max_length=60)
    aliases: list[str] = Field(default_factory=list)
    attributes: dict[str, Any] = Field(default_factory=dict)
    confidence: float = Field(default=0.85, ge=0.0, le=1.0)


class ProposedRelation(BaseModel):
    model_config = ConfigDict(extra="ignore")

    from_name: str
    to_name: str
    relation_type: str
    confidence: float = Field(default=0.8, ge=0.0, le=1.0)


class AnythingSpec(BaseModel):
    """Single declarative source of truth for an adaptive workspace."""

    model_config = ConfigDict(extra="ignore")

    spec_version: Literal["1.0"] = "1.0"
    workspace_id: str = Field(min_length=1)
    app_definition_id: str | None = None
    domain_signature: str = "generic"
    intent: str = ""
    title: str = Field(min_length=1, max_length=120)
    description: str = ""
    icon: str = "apps"
    accent_color: str | None = None
    language: str = "en"
    revision_number: int = Field(default=1, ge=1)
    collections: list[CollectionSpec]
    relations: list[RelationSpec] = Field(default_factory=list)
    views: list[ViewSpec]
    components: list[ComponentSpec]
    rules: list[RuleSpec] = Field(default_factory=list)
    source_ids: list[str] = Field(default_factory=list)


class ExtractedRecord(BaseModel):
    model_config = ConfigDict(extra="ignore")

    collection_id: str
    data: dict[str, Any]
    source_locator: str = "line:1"
    confidence: float = Field(default=0.85, ge=0.0, le=1.0)


class ExistingWorkspaceSummary(BaseModel):
    model_config = ConfigDict(extra="ignore")

    workspace_id: str
    title: str
    domain_signature: str
    intent: str = ""
    collection_ids: list[str]
    field_map: dict[str, list[str]] = Field(default_factory=dict)
    sample_records: list[dict[str, Any]] = Field(default_factory=list)
    app_definition_id: str | None = None


class RequestTelemetry(BaseModel):
    requested_model: str = ""
    actual_model: str = ""
    duration_ms: int = 0
    input_tokens: int = 0
    output_tokens: int = 0
    retry_count: int = 0
    repair_attempts: int = 0
    validation_errors: list[str] = Field(default_factory=list)
    outcome: str = "ok"


class PlanRequest(BaseModel):
    source_id: str
    content_hash: str
    source_kind: Literal["text", "csv", "image", "pdf", "audio", "manual"]
    text: str = Field(min_length=1, max_length=50_000)
    language: str = "en"
    existing_workspaces: list[ExistingWorkspaceSummary] = Field(default_factory=list)
    related_entities: list[dict[str, Any]] = Field(default_factory=list)
    relevant_excerpts: list[str] = Field(default_factory=list)
    persistent_instructions: list[str] = Field(default_factory=list)
    preferred_workspace_id: str | None = None
    force_ai: bool = False
    allow_paid_ai: bool = False
    provider_override: Literal["local", "freellmapi", "sarvam"] | None = None


class PlanResponse(BaseModel):
    provider: Literal["local", "freellmapi", "sarvam", "cache"]
    model_used: str
    operation: OrgOperation
    intent: str = ""
    target_workspace_id: str | None = None
    confidence: float = Field(ge=0.0, le=1.0)
    reasoning_summary: str
    spec: AnythingSpec | None = None
    records: list[ExtractedRecord] = Field(default_factory=list)
    new_fields: dict[str, list[FieldSpec]] = Field(default_factory=dict)
    entities: list[ProposedEntity] = Field(default_factory=list)
    proposed_relations: list[ProposedRelation] = Field(default_factory=list)
    missing_or_ambiguous: list[str] = Field(default_factory=list)
    clarification_options: list[str] = Field(default_factory=list)
    estimated_cost_inr: float = 0.0
    warnings: list[str] = Field(default_factory=list)
    telemetry: RequestTelemetry | None = None


class CommentRequest(BaseModel):
    scope_type: Literal["component", "record", "collection", "workspace", "index", "app"]
    scope_id: str
    comment_text: str = Field(min_length=1, max_length=2000)
    current_spec: AnythingSpec
    available_fields: dict[str, list[str]] = Field(default_factory=dict)
    sample_records: list[dict[str, Any]] = Field(default_factory=list)
    persistent_instructions: list[str] = Field(default_factory=list)
    persistent: bool = False
    force_ai: bool = False
    allow_paid_ai: bool = False
    provider_override: Literal["local", "freellmapi", "sarvam"] | None = None


class CommentPatchResponse(BaseModel):
    provider: Literal["local", "freellmapi", "sarvam", "cache"]
    model_used: str
    summary: str
    requires_confirmation: bool = False
    effective_change: bool = True
    rename_workspace: str | None = None
    target_component_ids: list[str] = Field(default_factory=list)
    updated_components: list[ComponentSpec] = Field(default_factory=list)
    add_components: list[ComponentSpec] = Field(default_factory=list)
    remove_component_ids: list[str] = Field(default_factory=list)
    updated_views: list[ViewSpec] = Field(default_factory=list)
    updated_calculations: dict[str, list[CalculationSpec]] = Field(default_factory=dict)
    new_fields: dict[str, list[FieldSpec]] = Field(default_factory=dict)
    preference_updates: dict[str, Any] = Field(default_factory=dict)
    persistent_rule_text: str | None = None
    error_message: str | None = None
    estimated_cost_inr: float = 0.0
    telemetry: RequestTelemetry | None = None


class EmbeddingRequest(BaseModel):
    texts: list[str] = Field(min_length=1, max_length=32)
    task: Literal["query", "document"] = "document"
    content_hashes: list[str] = Field(default_factory=list)
    allow_paid_ai: bool = False


class EmbeddingResponse(BaseModel):
    provider: Literal["sarvam", "freellmapi", "cache"]
    model_used: str
    embedding_version: str
    dimensions: int
    embeddings: list[list[float]]
    estimated_cost_inr: float = 0.0


class TranslateRequest(BaseModel):
    texts: list[str] = Field(min_length=1, max_length=50)
    source_language_code: str = "en-IN"
    target_language_code: str
    colloquial: bool = True
    allow_paid_ai: bool = False


class TranslateResponse(BaseModel):
    provider: Literal["sarvam", "cache", "local"]
    model_used: str
    translations: list[str]
    estimated_cost_inr: float = 0.0


class SpeakRequest(BaseModel):
    text: str = Field(min_length=1, max_length=1500)
    target_language_code: str = "en-IN"
    speaker: str = "anant"
    allow_paid_ai: bool = False


class ReconcileRequest(BaseModel):
    dashboard_spent_inr: float = Field(ge=0.0)
    notes: str = ""
