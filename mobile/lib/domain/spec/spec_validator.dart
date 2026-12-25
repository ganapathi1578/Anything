import 'anything_spec.dart';

class SpecValidationException implements Exception {
  const SpecValidationException(this.message);
  final String message;

  @override
  String toString() => 'SpecValidationException: $message';
}

/// Client-side defense-in-depth validation before persisting or compiling.
AnythingSpec validateAnythingSpec(AnythingSpec spec) {
  if (spec.specVersion != '1.0') {
    throw SpecValidationException(
      'Unsupported spec_version: ${spec.specVersion}',
    );
  }
  if (spec.workspaceId.trim().isEmpty || spec.title.trim().isEmpty) {
    throw const SpecValidationException('workspace_id and title are required.');
  }

  final collectionIds = <String>{};
  for (final col in spec.collections) {
    if (!collectionIds.add(col.id)) {
      throw SpecValidationException('Duplicate collection id: ${col.id}');
    }
    final fieldIds = <String>{};
    for (final field in col.fields) {
      if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(field.id)) {
        throw SpecValidationException('Invalid field id: ${field.id}');
      }
      if (!kAllowedFieldTypes.contains(field.type)) {
        throw SpecValidationException('Disallowed field type: ${field.type}');
      }
      if (!fieldIds.add(field.id)) {
        throw SpecValidationException(
          'Duplicate field id ${field.id} in ${col.id}',
        );
      }
    }
  }

  final viewIds = <String>{};
  for (final view in spec.views) {
    if (!viewIds.add(view.id)) {
      throw SpecValidationException('Duplicate view id: ${view.id}');
    }
    if (!collectionIds.contains(view.collectionId)) {
      throw SpecValidationException(
        'View ${view.id} references unknown collection ${view.collectionId}',
      );
    }
  }

  final compMap = <String, ComponentSpec>{};
  for (final comp in spec.components) {
    if (!kAllowedComponentTypes.contains(comp.type)) {
      throw SpecValidationException('Disallowed component type: ${comp.type}');
    }
    if (compMap.containsKey(comp.id)) {
      throw SpecValidationException('Duplicate component id: ${comp.id}');
    }
    if (comp.collectionId != null &&
        !collectionIds.contains(comp.collectionId)) {
      throw SpecValidationException(
        'Component ${comp.id} references unknown collection ${comp.collectionId}',
      );
    }
    if (comp.viewId != null && !viewIds.contains(comp.viewId)) {
      throw SpecValidationException(
        'Component ${comp.id} references unknown view ${comp.viewId}',
      );
    }
    for (final action in comp.actions) {
      if (!kAllowedActions.contains(action.name)) {
        throw SpecValidationException('Disallowed action: ${action.name}');
      }
    }
    compMap[comp.id] = comp;
  }

  for (final comp in spec.components) {
    for (final childId in comp.children) {
      if (!compMap.containsKey(childId)) {
        throw SpecValidationException(
          'Component ${comp.id} references missing child $childId',
        );
      }
    }
  }

  final visiting = <String>{};
  final visited = <String>{};

  void dfs(String id) {
    if (visiting.contains(id)) {
      throw SpecValidationException('Cycle detected at component $id');
    }
    if (visited.contains(id)) return;
    visiting.add(id);
    for (final child in compMap[id]!.children) {
      dfs(child);
    }
    visiting.remove(id);
    visited.add(id);
  }

  for (final id in compMap.keys) {
    dfs(id);
  }
  return spec;
}
