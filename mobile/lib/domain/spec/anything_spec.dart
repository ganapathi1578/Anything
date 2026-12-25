/// Declarative AnythingSpec v1.0 models matching schemas/anything_spec_v1.json.
///
/// Kept free of Flutter/UI imports so domain logic stays fast and testable.
library;

const kAllowedFieldTypes = <String>{
  'string',
  'integer',
  'decimal',
  'currency',
  'boolean',
  'date',
  'datetime',
  'duration',
  'category',
  'reference',
  'list',
  'object',
};

const kAllowedComponentTypes = <String>{
  'Column',
  'Row',
  'Grid',
  'Card',
  'Tabs',
  'Section',
  'Text',
  'Heading',
  'Image',
  'Badge',
  'Metric',
  'SourceReference',
  'List',
  'EditableTable',
  'RecordDetail',
  'SearchableList',
  'BarChart',
  'LineChart',
  'PieChart',
  'ProgressIndicator',
  'Calendar',
  'WeeklySchedule',
  'Timeline',
  'Countdown',
  'Button',
  'TextInput',
  'NumberInput',
  'DatePicker',
  'Dropdown',
  'Checkbox',
  'Filter',
  'Checklist',
  'TaskList',
  'Reminder',
  'ProgressTracker',
  'InsightCard',
  'ClarificationCard',
  'SuggestedAction',
};

const kAllowedActions = <String>{
  'create_collection',
  'add_record',
  'update_record',
  'archive_record',
  'filter_records',
  'sort_records',
  'aggregate_values',
  'group_records',
  'create_view',
  'modify_view',
  'create_task',
  'update_task_status',
  'detect_schedule_conflicts',
  'find_available_slots',
  'link_entities',
  'export_csv',
  'export_json',
  'update_preference',
  'merge_workspaces',
  'open_source',
  'open_comment',
  'toggle_check',
};

class FieldSpec {
  const FieldSpec({
    required this.id,
    required this.label,
    required this.type,
    this.required = false,
    this.currencyCode = 'INR',
    this.options = const [],
    this.targetCollectionId,
    this.unit,
    this.formula,
  });

  final String id;
  final String label;
  final String type;
  final bool required;
  final String currencyCode;
  final List<String> options;
  final String? targetCollectionId;
  final String? unit;
  final Map<String, dynamic>? formula;

  factory FieldSpec.fromJson(Map<String, dynamic> json) => FieldSpec(
    id: json['id'] as String,
    label: json['label'] as String,
    type: json['type'] as String,
    required: json['required'] as bool? ?? false,
    currencyCode: json['currency_code'] as String? ?? 'INR',
    options: (json['options'] as List<dynamic>? ?? const []).cast<String>(),
    targetCollectionId: json['target_collection_id'] as String?,
    unit: json['unit'] as String?,
    formula: json['formula'] is Map
        ? Map<String, dynamic>.from(json['formula'] as Map)
        : null,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'type': type,
    'required': required,
    'currency_code': currencyCode,
    'options': options,
    if (targetCollectionId != null) 'target_collection_id': targetCollectionId,
    if (unit != null) 'unit': unit,
    if (formula != null) 'formula': formula,
  };
}

class CalculationSpec {
  const CalculationSpec({
    required this.id,
    required this.label,
    required this.operation,
    this.fieldId,
    this.labelFieldId,
    this.secondaryFieldId,
    this.debitFieldId,
    this.creditFieldId,
    this.goal,
    this.filter = const {},
  });

  final String id;
  final String label;
  final String operation;
  final String? fieldId;
  final String? labelFieldId;
  final String? secondaryFieldId;
  final String? debitFieldId;
  final String? creditFieldId;
  final String? goal; // min | max
  final Map<String, dynamic> filter;

  factory CalculationSpec.fromJson(Map<String, dynamic> json) =>
      CalculationSpec(
        id: json['id'] as String,
        label: json['label'] as String,
        operation: json['operation'] as String,
        fieldId: json['field_id'] as String?,
        labelFieldId: json['label_field_id'] as String?,
        secondaryFieldId: json['secondary_field_id'] as String?,
        debitFieldId: json['debit_field_id'] as String?,
        creditFieldId: json['credit_field_id'] as String?,
        goal: json['goal'] as String?,
        filter: Map<String, dynamic>.from(json['filter'] as Map? ?? const {}),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'operation': operation,
    if (fieldId != null) 'field_id': fieldId,
    if (labelFieldId != null) 'label_field_id': labelFieldId,
    if (secondaryFieldId != null) 'secondary_field_id': secondaryFieldId,
    if (debitFieldId != null) 'debit_field_id': debitFieldId,
    if (creditFieldId != null) 'credit_field_id': creditFieldId,
    if (goal != null) 'goal': goal,
    'filter': filter,
  };
}

class CollectionSpec {
  const CollectionSpec({
    required this.id,
    required this.name,
    this.description = '',
    this.primaryField,
    required this.fields,
    this.extractionHints = const [],
    this.calculations = const [],
  });

  final String id;
  final String name;
  final String description;
  final String? primaryField;
  final List<FieldSpec> fields;
  final List<String> extractionHints;
  final List<CalculationSpec> calculations;

  FieldSpec? fieldById(String id) {
    for (final f in fields) {
      if (f.id == id) {
        return f;
      }
    }
    return null;
  }

  CollectionSpec copyWith({
    List<FieldSpec>? fields,
    List<CalculationSpec>? calculations,
  }) => CollectionSpec(
    id: id,
    name: name,
    description: description,
    primaryField: primaryField,
    fields: fields ?? this.fields,
    extractionHints: extractionHints,
    calculations: calculations ?? this.calculations,
  );

  factory CollectionSpec.fromJson(Map<String, dynamic> json) => CollectionSpec(
    id: json['id'] as String,
    name: json['name'] as String,
    description: json['description'] as String? ?? '',
    primaryField: json['primary_field'] as String?,
    fields: (json['fields'] as List<dynamic>)
        .map((e) => FieldSpec.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    extractionHints: (json['extraction_hints'] as List<dynamic>? ?? const [])
        .cast<String>(),
    calculations: (json['calculations'] as List<dynamic>? ?? const [])
        .map(
          (e) => CalculationSpec.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    if (primaryField != null) 'primary_field': primaryField,
    'fields': fields.map((f) => f.toJson()).toList(),
    'extraction_hints': extractionHints,
    'calculations': calculations.map((c) => c.toJson()).toList(),
  };
}

class RelationSpec {
  const RelationSpec({
    required this.id,
    required this.fromCollectionId,
    required this.toCollectionId,
    required this.relationType,
    this.label = '',
  });

  final String id;
  final String fromCollectionId;
  final String toCollectionId;
  final String relationType;
  final String label;

  factory RelationSpec.fromJson(Map<String, dynamic> json) => RelationSpec(
    id: json['id'] as String,
    fromCollectionId: json['from_collection_id'] as String,
    toCollectionId: json['to_collection_id'] as String,
    relationType: json['relation_type'] as String,
    label: json['label'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'from_collection_id': fromCollectionId,
    'to_collection_id': toCollectionId,
    'relation_type': relationType,
    'label': label,
  };
}

class ViewSpec {
  const ViewSpec({
    required this.id,
    required this.title,
    required this.collectionId,
    required this.viewType,
    this.filters = const {},
    this.sortBy,
    this.sortDesc = false,
    this.groupBy,
    this.conditionalFormat = const [],
  });

  final String id;
  final String title;
  final String collectionId;
  final String viewType;
  final Map<String, dynamic> filters;
  final String? sortBy;
  final bool sortDesc;
  final String? groupBy;
  final List<Map<String, dynamic>> conditionalFormat;

  ViewSpec copyWith({
    String? title,
    String? viewType,
    Map<String, dynamic>? filters,
    String? sortBy,
    bool? sortDesc,
    String? groupBy,
    List<Map<String, dynamic>>? conditionalFormat,
  }) => ViewSpec(
    id: id,
    title: title ?? this.title,
    collectionId: collectionId,
    viewType: viewType ?? this.viewType,
    filters: filters ?? this.filters,
    sortBy: sortBy ?? this.sortBy,
    sortDesc: sortDesc ?? this.sortDesc,
    groupBy: groupBy ?? this.groupBy,
    conditionalFormat: conditionalFormat ?? this.conditionalFormat,
  );

  factory ViewSpec.fromJson(Map<String, dynamic> json) => ViewSpec(
    id: json['id'] as String,
    title: json['title'] as String,
    collectionId: json['collection_id'] as String,
    viewType: json['view_type'] as String,
    filters: Map<String, dynamic>.from(json['filters'] as Map? ?? const {}),
    sortBy: json['sort_by'] as String?,
    sortDesc: json['sort_desc'] as bool? ?? false,
    groupBy: json['group_by'] as String?,
    conditionalFormat:
        (json['conditional_format'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'collection_id': collectionId,
    'view_type': viewType,
    'filters': filters,
    if (sortBy != null) 'sort_by': sortBy,
    'sort_desc': sortDesc,
    if (groupBy != null) 'group_by': groupBy,
    'conditional_format': conditionalFormat,
  };
}

class ActionSpec {
  const ActionSpec({
    required this.name,
    this.label = '',
    this.params = const {},
  });

  final String name;
  final String label;
  final Map<String, dynamic> params;

  factory ActionSpec.fromJson(Map<String, dynamic> json) => ActionSpec(
    name: json['name'] as String,
    label: json['label'] as String? ?? '',
    params: Map<String, dynamic>.from(json['params'] as Map? ?? const {}),
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'label': label,
    'params': params,
  };
}

class ComponentSpec {
  const ComponentSpec({
    required this.id,
    required this.type,
    this.title,
    this.collectionId,
    this.viewId,
    this.children = const [],
    this.props = const {},
    this.binding = const {},
    this.actions = const [],
    this.pinned = false,
    this.hidden = false,
  });

  final String id;
  final String type;
  final String? title;
  final String? collectionId;
  final String? viewId;
  final List<String> children;
  final Map<String, dynamic> props;
  final Map<String, dynamic> binding;
  final List<ActionSpec> actions;
  final bool pinned;
  final bool hidden;

  ComponentSpec copyWith({
    String? type,
    String? title,
    String? collectionId,
    String? viewId,
    List<String>? children,
    Map<String, dynamic>? props,
    Map<String, dynamic>? binding,
    List<ActionSpec>? actions,
    bool? pinned,
    bool? hidden,
  }) => ComponentSpec(
    id: id,
    type: type ?? this.type,
    title: title ?? this.title,
    collectionId: collectionId ?? this.collectionId,
    viewId: viewId ?? this.viewId,
    children: children ?? this.children,
    props: props ?? this.props,
    binding: binding ?? this.binding,
    actions: actions ?? this.actions,
    pinned: pinned ?? this.pinned,
    hidden: hidden ?? this.hidden,
  );

  factory ComponentSpec.fromJson(Map<String, dynamic> json) => ComponentSpec(
    id: json['id'] as String,
    type: json['type'] as String,
    title: json['title'] as String?,
    collectionId: json['collection_id'] as String?,
    viewId: json['view_id'] as String?,
    children: (json['children'] as List<dynamic>? ?? const []).cast<String>(),
    props: Map<String, dynamic>.from(json['props'] as Map? ?? const {}),
    binding: Map<String, dynamic>.from(json['binding'] as Map? ?? const {}),
    actions: (json['actions'] as List<dynamic>? ?? const [])
        .map((e) => ActionSpec.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    pinned: json['pinned'] as bool? ?? false,
    hidden: json['hidden'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    if (title != null) 'title': title,
    if (collectionId != null) 'collection_id': collectionId,
    if (viewId != null) 'view_id': viewId,
    'children': children,
    'props': props,
    'binding': binding,
    'actions': actions.map((a) => a.toJson()).toList(),
    'pinned': pinned,
    'hidden': hidden,
  };
}

class RuleSpec {
  const RuleSpec({
    required this.id,
    required this.name,
    required this.trigger,
    this.conditions = const {},
    this.operations = const [],
    this.requiresConfirmation = false,
  });

  final String id;
  final String name;
  final String trigger;
  final Map<String, dynamic> conditions;
  final List<Map<String, dynamic>> operations;
  final bool requiresConfirmation;

  factory RuleSpec.fromJson(Map<String, dynamic> json) => RuleSpec(
    id: json['id'] as String,
    name: json['name'] as String,
    trigger: json['trigger'] as String,
    conditions: Map<String, dynamic>.from(
      json['conditions'] as Map? ?? const {},
    ),
    operations: (json['operations'] as List<dynamic>? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList(),
    requiresConfirmation: json['requires_confirmation'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'trigger': trigger,
    'conditions': conditions,
    'operations': operations,
    'requires_confirmation': requiresConfirmation,
  };
}

class AnythingSpec {
  const AnythingSpec({
    this.specVersion = '1.0',
    required this.workspaceId,
    this.appDefinitionId,
    this.domainSignature = 'generic',
    this.intent = '',
    required this.title,
    this.description = '',
    this.icon = 'apps',
    this.accentColor,
    this.language = 'en',
    this.revisionNumber = 1,
    required this.collections,
    this.relations = const [],
    required this.views,
    required this.components,
    this.rules = const [],
    this.sourceIds = const [],
  });

  final String specVersion;
  final String workspaceId;
  final String? appDefinitionId;
  final String domainSignature;
  final String intent;
  final String title;
  final String description;
  final String icon;
  final String? accentColor;
  final String language;
  final int revisionNumber;
  final List<CollectionSpec> collections;
  final List<RelationSpec> relations;
  final List<ViewSpec> views;
  final List<ComponentSpec> components;
  final List<RuleSpec> rules;
  final List<String> sourceIds;

  CollectionSpec? collectionById(String id) {
    for (final c in collections) {
      if (c.id == id) {
        return c;
      }
    }
    return null;
  }

  ViewSpec? viewById(String id) {
    for (final v in views) {
      if (v.id == id) {
        return v;
      }
    }
    return null;
  }

  ComponentSpec? componentById(String id) {
    for (final c in components) {
      if (c.id == id) {
        return c;
      }
    }
    return null;
  }

  AnythingSpec copyWith({
    String? title,
    String? description,
    String? intent,
    String? accentColor,
    String? language,
    int? revisionNumber,
    List<CollectionSpec>? collections,
    List<RelationSpec>? relations,
    List<ViewSpec>? views,
    List<ComponentSpec>? components,
    List<RuleSpec>? rules,
    List<String>? sourceIds,
  }) => AnythingSpec(
    specVersion: specVersion,
    workspaceId: workspaceId,
    appDefinitionId: appDefinitionId,
    domainSignature: domainSignature,
    intent: intent ?? this.intent,
    title: title ?? this.title,
    description: description ?? this.description,
    icon: icon,
    accentColor: accentColor ?? this.accentColor,
    language: language ?? this.language,
    revisionNumber: revisionNumber ?? this.revisionNumber,
    collections: collections ?? this.collections,
    relations: relations ?? this.relations,
    views: views ?? this.views,
    components: components ?? this.components,
    rules: rules ?? this.rules,
    sourceIds: sourceIds ?? this.sourceIds,
  );

  factory AnythingSpec.fromJson(Map<String, dynamic> json) => AnythingSpec(
    specVersion: json['spec_version'] as String? ?? '1.0',
    workspaceId: json['workspace_id'] as String,
    appDefinitionId: json['app_definition_id'] as String?,
    domainSignature: json['domain_signature'] as String? ?? 'generic',
    intent: json['intent'] as String? ?? '',
    title: json['title'] as String,
    description: json['description'] as String? ?? '',
    icon: json['icon'] as String? ?? 'apps',
    accentColor: json['accent_color'] as String?,
    language: json['language'] as String? ?? 'en',
    revisionNumber: json['revision_number'] as int? ?? 1,
    collections: (json['collections'] as List<dynamic>)
        .map(
          (e) => CollectionSpec.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
    relations: (json['relations'] as List<dynamic>? ?? const [])
        .map((e) => RelationSpec.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    views: (json['views'] as List<dynamic>)
        .map((e) => ViewSpec.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    components: (json['components'] as List<dynamic>)
        .map((e) => ComponentSpec.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    rules: (json['rules'] as List<dynamic>? ?? const [])
        .map((e) => RuleSpec.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    sourceIds: (json['source_ids'] as List<dynamic>? ?? const [])
        .cast<String>(),
  );

  Map<String, dynamic> toJson() => {
    'spec_version': specVersion,
    'workspace_id': workspaceId,
    if (appDefinitionId != null) 'app_definition_id': appDefinitionId,
    'domain_signature': domainSignature,
    'intent': intent,
    'title': title,
    'description': description,
    'icon': icon,
    if (accentColor != null) 'accent_color': accentColor,
    'language': language,
    'revision_number': revisionNumber,
    'collections': collections.map((c) => c.toJson()).toList(),
    'relations': relations.map((r) => r.toJson()).toList(),
    'views': views.map((v) => v.toJson()).toList(),
    'components': components.map((c) => c.toJson()).toList(),
    'rules': rules.map((r) => r.toJson()).toList(),
    'source_ids': sourceIds,
  };
}
