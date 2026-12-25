"""Validation and safety checks for declarative AnythingSpec documents."""

from __future__ import annotations

from app.models.anything_spec import AnythingSpec


class SpecValidationError(ValueError):
    """Raised when a generated or submitted AnythingSpec fails invariants."""


def validate_anything_spec(spec: AnythingSpec) -> AnythingSpec:
    """Validate cross-references, cycles, and uniqueness inside an AnythingSpec.

    Pydantic already enforces field types, allowlisted component types, and
    allowlisted action names; this checks graph-level structural invariants.
    """
    collection_ids = [col.id for col in spec.collections]
    if len(collection_ids) != len(set(collection_ids)):
        raise SpecValidationError("Duplicate collection IDs detected in AnythingSpec.")
    collection_set = set(collection_ids)

    for col in spec.collections:
        field_ids = [f.id for f in col.fields]
        if len(field_ids) != len(set(field_ids)):
            raise SpecValidationError(f"Duplicate field IDs in collection '{col.id}'.")
        field_set = set(field_ids)
        if col.primary_field and col.primary_field not in field_set:
            raise SpecValidationError(
                f"primary_field '{col.primary_field}' missing from collection '{col.id}'."
            )
        for calc in col.calculations:
            if calc.field_id and calc.field_id not in field_set:
                raise SpecValidationError(
                    f"Calculation '{calc.id}' references missing field '{calc.field_id}'."
                )

    view_ids = [view.id for view in spec.views]
    if len(view_ids) != len(set(view_ids)):
        raise SpecValidationError("Duplicate view IDs detected in AnythingSpec.")
    view_set = set(view_ids)
    for view in spec.views:
        if view.collection_id not in collection_set:
            raise SpecValidationError(
                f"View '{view.id}' references unknown collection '{view.collection_id}'."
            )

    comp_ids = [comp.id for comp in spec.components]
    if len(comp_ids) != len(set(comp_ids)):
        raise SpecValidationError("Duplicate component IDs detected in AnythingSpec.")
    comp_map = {comp.id: comp for comp in spec.components}

    for comp in spec.components:
        if comp.collection_id and comp.collection_id not in collection_set:
            raise SpecValidationError(
                f"Component '{comp.id}' references unknown collection '{comp.collection_id}'."
            )
        if comp.view_id and comp.view_id not in view_set:
            raise SpecValidationError(
                f"Component '{comp.id}' references unknown view '{comp.view_id}'."
            )
        for child_id in comp.children:
            if child_id not in comp_map:
                raise SpecValidationError(
                    f"Component '{comp.id}' references missing child '{child_id}'."
                )

    # Detect cycles in component children graph.
    visiting: set[str] = set()
    visited: set[str] = set()

    def dfs(node_id: str) -> None:
        if node_id in visiting:
            raise SpecValidationError(f"Cycle detected in component tree at '{node_id}'.")
        if node_id in visited:
            return
        visiting.add(node_id)
        for child_id in comp_map[node_id].children:
            dfs(child_id)
        visiting.remove(node_id)
        visited.add(node_id)

    for comp_id in comp_map:
        dfs(comp_id)

    return spec
