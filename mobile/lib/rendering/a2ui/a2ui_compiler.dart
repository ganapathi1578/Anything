import '../../data/repositories/anything_repository.dart';
import '../../domain/calculator.dart';
import '../../domain/spec/anything_spec.dart';

/// Single A2UI v1.0 compiler: transforms AnythingSpec + live records into
/// official A2UI v1.0 wire messages consumed by `a2ui_core` MessageProcessor
/// and rendered by `a2ui_flutter` A2uiSurface.
///
/// Structural messages (`updateComponents`) stay cleanly separated from data
/// updates (`updateDataModel`) so editing one record never rebuilds the UI.
class AnythingA2uiCompiler {
  const AnythingA2uiCompiler._();

  static const String catalogId = 'https://anything.app/a2ui/catalog/v1.0';
  static const String protocolVersion = '1.0';

  static String surfaceIdFor(String workspaceId) => 'surface_$workspaceId';

  static List<Map<String, dynamic>> compileInitialSurface({
    required AnythingSpec spec,
    required List<DecodedRecord> records,
    required String locale,
  }) {
    final surfaceId = surfaceIdFor(spec.workspaceId);
    return [
      {
        'version': protocolVersion,
        'createSurface': {'surfaceId': surfaceId, 'catalogId': catalogId},
      },
      compileStructureUpdate(spec: spec),
      compileDataUpdate(spec: spec, records: records, locale: locale),
    ];
  }

  static Map<String, dynamic> compileStructureUpdate({
    required AnythingSpec spec,
  }) {
    final surfaceId = surfaceIdFor(spec.workspaceId);
    final visibleComponents = spec.components.where((c) => !c.hidden).toList();
    final visibleIds = visibleComponents.map((c) => c.id).toSet();

    final a2uiComponents = <Map<String, dynamic>>[];
    final hasRoot = visibleIds.contains('root');
    if (!hasRoot) {
      a2uiComponents.add({
        'id': 'root',
        'component': 'AnythingColumn',
        'children': visibleComponents.map((c) => c.id).toList(),
      });
    }

    for (final comp in visibleComponents) {
      final validChildren = comp.children.where(visibleIds.contains).toList();
      final view = comp.viewId != null ? spec.viewById(comp.viewId!) : null;
      a2uiComponents.add({
        'id': comp.id,
        'component': _catalogName(comp.type),
        'specType': comp.type,
        'title': comp.title ?? '',
        'collectionId': comp.collectionId ?? '',
        'viewId': comp.viewId ?? '',
        'pinned': comp.pinned,
        'children': validChildren,
        'props': {
          ...comp.props,
          if (view?.sortBy != null && !comp.props.containsKey('sort_by'))
            'sort_by': view!.sortBy,
          if (view != null && !comp.props.containsKey('sort_desc'))
            'sort_desc': view.sortDesc,
          if (view != null &&
              view.conditionalFormat.isNotEmpty &&
              !comp.props.containsKey('conditional_format'))
            'conditional_format': view.conditionalFormat,
        },
        'binding': comp.binding,
        'actions': comp.actions.map((a) => a.toJson()).toList(),
        'dataPath': {'@path': '/workspace'},
      });
    }

    return {
      'version': protocolVersion,
      'updateComponents': {
        'surfaceId': surfaceId,
        'components': a2uiComponents,
      },
    };
  }

  static Map<String, dynamic> compileDataUpdate({
    required AnythingSpec spec,
    required List<DecodedRecord> records,
    required String locale,
  }) {
    final surfaceId = surfaceIdFor(spec.workspaceId);
    final recordsByCollection = <String, List<Map<String, dynamic>>>{};
    final calcsByCollection = <String, Map<String, dynamic>>{};

    for (final col in spec.collections) {
      final colRecords = records
          .where((r) => r.collectionId == col.id)
          .toList();
      recordsByCollection[col.id] = colRecords
          .map(
            (r) => {
              'id': r.id,
              'source_id': r.sourceId,
              'source_locator': r.sourceLocator,
              'manually_edited': r.manuallyEdited,
              'data': r.data,
            },
          )
          .toList();

      final rawMaps = colRecords.map((r) => r.data).toList();
      final computed = <String, dynamic>{};
      for (final calc in col.calculations) {
        final isCurr = col.fields.any(
          (f) => f.id == calc.fieldId && f.type == 'currency',
        );
        computed[calc.id] = {
          'label': calc.label,
          'operation': calc.operation,
          'value': DeterministicCalculator.evaluate(calc, rawMaps),
          'formatted': DeterministicCalculator.evaluateFormatted(
            calc,
            rawMaps,
            locale: locale,
            isCurrency: isCurr,
          ),
        };
      }
      calcsByCollection[col.id] = computed;
    }

    return {
      'version': protocolVersion,
      'updateDataModel': {
        'surfaceId': surfaceId,
        'path': '/workspace',
        'value': {
          'workspace_id': spec.workspaceId,
          'title': spec.title,
          'revision': spec.revisionNumber,
          'locale': locale,
          'records_by_collection': recordsByCollection,
          'calculations': calcsByCollection,
        },
      },
    };
  }

  static String _catalogName(String specType) {
    switch (specType) {
      case 'Column':
        return 'AnythingColumn';
      case 'Row':
        return 'AnythingRow';
      case 'Metric':
        return 'AnythingMetric';
      case 'EditableTable':
        return 'AnythingTable';
      case 'BarChart':
      case 'PieChart':
      case 'LineChart':
        return 'AnythingChart';
      case 'WeeklySchedule':
      case 'Calendar':
      case 'Timeline':
        return 'AnythingSchedule';
      case 'Checklist':
      case 'TaskList':
        return 'AnythingChecklist';
      case 'ProgressTracker':
      case 'ProgressIndicator':
        return 'AnythingProgress';
      case 'RecordDetail':
        return 'AnythingDetail';
      default:
        return 'AnythingList';
    }
  }
}
