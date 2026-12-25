import 'dart:math' as math;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:a2ui_flutter/basic_catalog.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/anything_repository.dart';
import '../../domain/calculator.dart';
import '../../domain/spec/anything_spec.dart';
import 'a2ui_compiler.dart';
import 'anything_surface_scope.dart';

/// Official `a2ui_flutter` catalog combining `BasicComponents.all` with
/// ANYTHING's themed, interactive, contextual-comment-enabled components.
CatalogImplementation anythingCatalog({String locale = 'en-IN'}) {
  final base = basicCatalog(locale: locale);
  return CatalogImplementation(
    id: AnythingA2uiCompiler.catalogId,
    components: [
      ...BasicComponents.all,
      _containerComponent('AnythingColumn', _buildAnythingColumn),
      _containerComponent('AnythingRow', _buildAnythingRow),
      _dataComponent('AnythingMetric', _buildMetric),
      _dataComponent('AnythingTable', _buildTable),
      _dataComponent('AnythingChart', _buildChart),
      _dataComponent('AnythingSchedule', _buildSchedule),
      _dataComponent('AnythingChecklist', _buildChecklist),
      _dataComponent('AnythingProgress', _buildProgress),
      _dataComponent('AnythingDetail', _buildDetail),
      _dataComponent('AnythingList', _buildList),
    ],
    functions: base.functions.values.toList(),
    protocolVersion: A2uiProtocolVersion.v1_0,
    title: 'Anything Adaptive Catalog',
    description: 'Extends the A2UI v1.0 basic catalog with data-bound productivity widgets.',
    definitions: BasicComponents.api.definitions,
  );
}

ComponentImplementation _containerComponent(
  String name,
  ComponentWidgetBuilder builder,
) {
  return ComponentImplementation(
    name: name,
    schema: Schema.fromMap(<String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': name},
        'children': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/ChildList',
        },
        'specType': <String, Object?>{'type': 'string'},
        'title': <String, Object?>{'type': 'string'},
        'collectionId': <String, Object?>{'type': 'string'},
        'viewId': <String, Object?>{'type': 'string'},
        'pinned': <String, Object?>{'type': 'boolean'},
        'props': <String, Object?>{'type': 'object'},
        'binding': <String, Object?>{'type': 'object'},
        'actions': <String, Object?>{'type': 'array'},
        'dataPath': <String, Object?>{},
      },
      'required': <Object?>['component', 'children'],
    }),
    builder: builder,
  );
}

ComponentImplementation _dataComponent(
  String name,
  ComponentWidgetBuilder builder,
) {
  return ComponentImplementation(
    name: name,
    schema: Schema.fromMap(<String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': name},
        'specType': <String, Object?>{'type': 'string'},
        'title': <String, Object?>{'type': 'string'},
        'collectionId': <String, Object?>{'type': 'string'},
        'viewId': <String, Object?>{'type': 'string'},
        'pinned': <String, Object?>{'type': 'boolean'},
        'children': <String, Object?>{'type': 'array'},
        'props': <String, Object?>{'type': 'object'},
        'binding': <String, Object?>{'type': 'object'},
        'actions': <String, Object?>{'type': 'array'},
        'dataPath': <String, Object?>{},
      },
      'required': <Object?>['component'],
    }),
    builder: builder,
  );
}

ComponentSpec _specFor(
  AnythingSurfaceScope scope,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
) {
  final existing = scope.spec.componentById(node.instanceId);
  if (existing != null) {
    return existing;
  }
  return ComponentSpec(
    id: node.instanceId,
    type: props.string('specType') ?? 'List',
    title: props.string('title'),
    collectionId: (props.string('collectionId')?.isNotEmpty ?? false)
        ? props.string('collectionId')
        : null,
  );
}

CollectionSpec? _collectionFor(AnythingSurfaceScope scope, ComponentSpec comp) {
  if (comp.collectionId != null) {
    final c = scope.spec.collectionById(comp.collectionId!);
    if (c != null) {
      return c;
    }
  }
  return scope.spec.collections.isNotEmpty
      ? scope.spec.collections.first
      : null;
}

ViewSpec? _viewFor(AnythingSurfaceScope scope, ComponentSpec comp) =>
    comp.viewId != null ? scope.spec.viewById(comp.viewId!) : null;

List<Map<String, dynamic>> _conditionalRules(
  ComponentSpec comp,
  ViewSpec? view,
) {
  final raw = comp.props['conditional_format'];
  if (raw is List && raw.isNotEmpty) {
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return view?.conditionalFormat ?? const [];
}

List<DecodedRecord> _recordsFor(
  AnythingSurfaceScope scope,
  CollectionSpec? col,
  ComponentSpec comp,
) {
  if (col == null) {
    return const [];
  }
  final view = _viewFor(scope, comp);
  final filterRaw = comp.props['filter'];
  final filterMap = filterRaw is Map
      ? Map<String, dynamic>.from(filterRaw)
      : (view?.filters ?? const <String, dynamic>{});

  final filtered = scope.records.where((r) {
    if (r.collectionId != col.id) {
      return false;
    }
    if (filterMap.isEmpty) {
      return true;
    }
    return DeterministicCalculator.matchesFilter(r.data, filterMap);
  }).toList();

  final sortBy = comp.props['sort_by']?.toString() ?? view?.sortBy;
  final sortDesc = comp.props['sort_desc'] as bool? ?? view?.sortDesc ?? false;
  if (sortBy != null && sortBy.isNotEmpty) {
    filtered.sort((a, b) {
      final va = a.data[sortBy];
      final vb = b.data[sortBy];
      if (va == null && vb == null) {
        return 0;
      }
      if (va == null) {
        return 1;
      }
      if (vb == null) {
        return -1;
      }
      final na = DeterministicCalculator.tryToDouble(va);
      final nb = DeterministicCalculator.tryToDouble(vb);
      final cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : va.toString().toLowerCase().compareTo(vb.toString().toLowerCase());
      return sortDesc ? -cmp : cmp;
    });
  }
  return filtered;
}

Color _highlightColor(String token, Color fallback) => switch (token) {
  'green' => const Color(0xFF15803D),
  'red' => const Color(0xFFB91C1C),
  'amber' => const Color(0xFFD97706),
  'blue' => const Color(0xFF2563EB),
  'teal' => const Color(0xFF0F766E),
  _ => fallback,
};

Widget _buildAnythingColumn(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final children = props.children('children');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) SizedBox(height: scope.prefs.itemSpacing),
        KeyedSubtree(
          key: NodeKey(children[i].instanceId),
          child: buildChild(children[i]),
        ),
      ],
    ],
  );
}

Widget _buildAnythingRow(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final children = props.children('children');
  if (children.isEmpty) {
    return const SizedBox.shrink();
  }
  return LayoutBuilder(
    builder: (ctx, constraints) {
      if (constraints.maxWidth < 340 || children.length > 3) {
        return Wrap(
          spacing: scope.prefs.itemSpacing,
          runSpacing: scope.prefs.itemSpacing,
          children: [
            for (final c in children)
              SizedBox(
                width: (constraints.maxWidth - scope.prefs.itemSpacing) / 2,
                child: KeyedSubtree(
                  key: NodeKey(c.instanceId),
                  child: buildChild(c),
                ),
              ),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(width: scope.prefs.itemSpacing),
            Expanded(
              child: KeyedSubtree(
                key: NodeKey(children[i].instanceId),
                child: buildChild(children[i]),
              ),
            ),
          ],
        ],
      );
    },
  );
}

Widget _buildMetric(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  final calcId = comp.binding['calculation_id']?.toString();

  String displayValue = '—';
  String label = comp.title ?? 'Metric';

  if (col != null && calcId != null) {
    final calc = col.calculations.where((c) => c.id == calcId).firstOrNull;
    if (calc != null) {
      final isCurr =
          comp.binding['format'] == 'currency' ||
          col.fields.any((f) => f.id == calc.fieldId && f.type == 'currency');
      displayValue = DeterministicCalculator.evaluateFormatted(
        calc,
        _recordsFor(scope, col, comp).map((r) => r.data).toList(),
        locale: scope.prefs.languageCode,
        isCurrency: isCurr,
      );
      label = comp.title ?? calc.label;
    }
  }

  final theme = Theme.of(context);
  final isWarning =
      calcId == 'conflicts' && displayValue != '0' && displayValue != '—';
  return AnythingComponentFrame(
    component: comp,
    showHeader: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isWarning)
              Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: theme.colorScheme.error,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          displayValue,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: isWarning
                ? theme.colorScheme.error
                : theme.colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );
}

Widget _buildTable(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  if (col == null) {
    return const SizedBox.shrink();
  }
  final view = _viewFor(scope, comp);
  final rows = _recordsFor(scope, col, comp);
  final rawAll = rows.map((r) => r.data).toList();
  final rules = _conditionalRules(comp, view);
  final theme = Theme.of(context);
  final sortBy = comp.props['sort_by']?.toString() ?? view?.sortBy;
  final sortDesc = comp.props['sort_desc'] as bool? ?? view?.sortDesc ?? false;

  return AnythingComponentFrame(
    component: comp,
    trailingExtra: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (sortBy != null && sortBy.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Chip(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              label: Text(
                '${col.fieldById(sortBy)?.label ?? sortBy} ${sortDesc ? '↓' : '↑'}',
                style: theme.textTheme.labelSmall,
              ),
            ),
          ),
        TextButton.icon(
          onPressed: () => scope.onAddRecord(col),
          icon: const Icon(Icons.add, size: 16),
          label: Text(scope.l10n.addRecord),
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
        ),
      ],
    ),
    child: rows.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              scope.l10n.noResults,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              showCheckboxColumn: false,
              headingRowHeight: 40,
              dataRowMinHeight: 42,
              dataRowMaxHeight: 54,
              columnSpacing: 18,
              horizontalMargin: 4,
              columns: [
                for (final field in col.fields)
                  DataColumn(
                    numeric:
                        field.type == 'currency' ||
                        field.type == 'integer' ||
                        field.type == 'decimal',
                    label: Text(
                      field.unit != null && field.unit!.isNotEmpty
                          ? '${field.label} (${field.unit})'
                          : field.label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const DataColumn(label: Text('')),
              ],
              rows: [
                for (final rec in rows)
                  () {
                    final hlToken = rules.isEmpty
                        ? null
                        : DeterministicCalculator.highlightColorFor(
                            record: rec.data,
                            allRecords: rawAll,
                            rules: rules,
                          );
                    final hlColor = hlToken != null
                        ? _highlightColor(hlToken, theme.colorScheme.primary)
                        : null;
                    return DataRow(
                      color: hlColor != null
                          ? WidgetStatePropertyAll(
                              hlColor.withValues(alpha: 0.16),
                            )
                          : null,
                      onSelectChanged: (_) => scope.onEditRecord(rec, col),
                      cells: [
                        for (final field in col.fields)
                          DataCell(
                            Text(
                              _formatCell(
                                field,
                                field.formula != null
                                    ? DeterministicCalculator.evaluateFormula(
                                        field.formula!,
                                        rec.data,
                                      )
                                    : rec.data[field.id],
                                scope.prefs.languageCode,
                              ),
                              style:
                                  hlColor != null &&
                                      field.id ==
                                          (col.primaryField ??
                                              col.fields.first.id)
                                  ? TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: hlColor,
                                    )
                                  : null,
                            ),
                          ),
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (rec.manuallyEdited)
                                Tooltip(
                                  message: 'Manually edited (protected)',
                                  child: Icon(
                                    Icons.verified_user_outlined,
                                    size: 15,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => scope.onEditRecord(rec, col),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }(),
              ],
            ),
          ),
  );
}

Widget _buildChart(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  if (col == null) {
    return const SizedBox.shrink();
  }
  final view = _viewFor(scope, comp);
  final recList = _recordsFor(scope, col, comp);
  final rawRows = recList.map((r) => r.data).toList();
  final rules = _conditionalRules(comp, view);
  final theme = Theme.of(context);
  final accent = theme.colorScheme.primary;

  // Determine whether this is a direct item comparison chart (x_field) or grouped sum (group_by).
  final xField = comp.props['x_field']?.toString();
  final groupField = comp.props['group_by']?.toString();
  final valField =
      comp.props['value_field']?.toString() ??
      col.fields
          .where(
            (f) =>
                f.type == 'decimal' ||
                f.type == 'currency' ||
                f.type == 'integer',
          )
          .firstOrNull
          ?.id;

  final entries = <(String label, double value, Color color)>[];
  final palette = <Color>[
    accent,
    const Color(0xFF3B5BDB),
    const Color(0xFFC2410C),
    const Color(0xFF15803D),
    const Color(0xFF7C3AED),
    const Color(0xFF0E7490),
  ];

  if (comp.props['mode'] == 'customer_balance') {
    final map = DeterministicCalculator.customerBalances(rawRows);
    var i = 0;
    for (final e in map.entries) {
      entries.add((e.key, e.value, palette[i++ % palette.length]));
    }
  } else if (xField != null && valField != null) {
    var i = 0;
    for (final r in rawRows) {
      final numVal = DeterministicCalculator.tryToDouble(r[valField]);
      if (numVal == null) {
        continue;
      }
      final hlToken = rules.isEmpty
          ? null
          : DeterministicCalculator.highlightColorFor(
              record: r,
              allRecords: rawRows,
              rules: rules,
            );
      final c = hlToken != null
          ? _highlightColor(hlToken, palette[i % palette.length])
          : (rules.isNotEmpty
                ? theme.colorScheme.outline
                : palette[i % palette.length]);
      entries.add((r[xField]?.toString() ?? 'Item ${i + 1}', numVal, c));
      i++;
    }
  } else if (valField != null) {
    final effectiveGroup =
        groupField ??
        col.primaryField ??
        col.fields
            .where((f) => f.type == 'category' || f.type == 'string')
            .firstOrNull
            ?.id ??
        col.fields.first.id;
    // Check if group field has unique values per row (e.g. comparison chart).
    final keys = rawRows
        .map((r) => r[effectiveGroup]?.toString() ?? '')
        .toList();
    if (keys.toSet().length == rawRows.length && rawRows.isNotEmpty) {
      var i = 0;
      for (final r in rawRows) {
        final numVal = DeterministicCalculator.tryToDouble(r[valField]);
        if (numVal == null) {
          continue;
        }
        final hlToken = rules.isEmpty
            ? null
            : DeterministicCalculator.highlightColorFor(
                record: r,
                allRecords: rawRows,
                rules: rules,
              );
        final c = hlToken != null
            ? _highlightColor(hlToken, palette[i % palette.length])
            : (rules.isNotEmpty
                  ? theme.colorScheme.outline
                  : palette[i % palette.length]);
        entries.add((
          r[effectiveGroup]?.toString() ?? 'Item ${i + 1}',
          numVal,
          c,
        ));
        i++;
      }
    } else {
      final grouped = DeterministicCalculator.groupSum(
        rawRows,
        groupField: effectiveGroup,
        valueField: valField,
      );
      var i = 0;
      for (final e in grouped.entries) {
        entries.add((e.key, e.value, palette[i++ % palette.length]));
      }
    }
  }

  if (entries.isEmpty) {
    return AnythingComponentFrame(
      component: comp,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(scope.l10n.noResults),
      ),
    );
  }

  Widget chartWidget;
  if (comp.type == 'PieChart') {
    final total = entries.fold(0.0, (s, e) => s + (e.$2 > 0 ? e.$2 : 0));
    chartWidget = Column(
      children: [
        SizedBox(
          height: 185,
          child: PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 36,
              sections: [
                for (final e in entries)
                  PieChartSectionData(
                    color: e.$3,
                    value: e.$2.abs().clamp(0.0001, double.infinity),
                    title: total > 0
                        ? '${((e.$2 / total) * 100).round()}%'
                        : '',
                    radius: 52,
                    titleStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            for (final e in entries)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: e.$3,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${e.$1}: ${DeterministicCalculator.formatNumber(e.$2)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  } else if (comp.type == 'LineChart') {
    chartWidget = SizedBox(
      height: 195,
      child: LineChart(
        LineChartData(
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 48,
                getTitlesWidget: (val, _) => Text(
                  DeterministicCalculator.formatNumber(val),
                  style: theme.textTheme.labelSmall,
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (val, _) {
                  final idx = val.toInt();
                  if (idx < 0 || idx >= entries.length) {
                    return const SizedBox.shrink();
                  }
                  final lbl = entries[idx].$1;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      lbl.length > 9 ? '${lbl.substring(0, 8)}…' : lbl,
                      style: theme.textTheme.labelSmall,
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              isCurved: true,
              color: accent,
              barWidth: 3,
              spots: [
                for (var i = 0; i < entries.length; i++)
                  FlSpot(i.toDouble(), entries[i].$2),
              ],
              belowBarData: BarAreaData(
                show: true,
                color: accent.withValues(alpha: 0.12),
              ),
            ),
          ],
        ),
      ),
    );
  } else {
    final values = entries.map((e) => e.$2).toList();
    final minVal = values.reduce(math.min);
    final maxVal = values.reduce(math.max);
    final range = maxVal - minVal;
    // Use tight baseline when positive values are tightly clustered so diffs are legible.
    final useTightScale = minVal > 0 && range > 0 && range < (maxVal * 0.25);
    final minY = useTightScale ? math.max(0.0, minVal - range * 0.8) : 0.0;
    final niceMaxY = useTightScale
        ? maxVal + range * 0.4
        : (maxVal <= 0
              ? 10.0
              : (maxVal < 10
                    ? maxVal * 1.2
                    : ((maxVal * 1.25) / 50).ceil() * 50.0));

    chartWidget = SizedBox(
      height: 205,
      child: Padding(
        padding: const EdgeInsets.only(top: 8, right: 8),
        child: BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            minY: minY,
            maxY: niceMaxY,
            gridData: const FlGridData(show: true, drawVerticalLine: false),
            borderData: FlBorderData(show: false),
            barTouchData: BarTouchData(
              enabled: true,
              touchTooltipData: BarTouchTooltipData(
                getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                  '${entries[group.x].$1}\n${DeterministicCalculator.formatNumber(rod.toY)}',
                  const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 54,
                  getTitlesWidget: (val, _) => Text(
                    useTightScale
                        ? val.toStringAsFixed(3)
                        : (val == val.roundToDouble()
                              ? val.round().toString()
                              : val.toStringAsFixed(1)),
                    style: theme.textTheme.labelSmall,
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 30,
                  getTitlesWidget: (val, _) {
                    final idx = val.toInt();
                    if (idx < 0 || idx >= entries.length) {
                      return const SizedBox.shrink();
                    }
                    final lbl = entries[idx].$1;
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        lbl.length > 10 ? '${lbl.substring(0, 9)}…' : lbl,
                        style: theme.textTheme.labelSmall,
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < entries.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      fromY: minY,
                      toY: entries[i].$2,
                      color: entries[i].$3,
                      width: 24,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  return AnythingComponentFrame(component: comp, child: chartWidget);
}

Widget _buildDetail(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  if (col == null) {
    return const SizedBox.shrink();
  }
  final rows = _recordsFor(scope, col, comp);
  final rec = rows.isNotEmpty ? rows.first : null;
  final theme = Theme.of(context);

  return AnythingComponentFrame(
    component: comp,
    child: rec == null
        ? Text(scope.l10n.noResults)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final f in col.fields)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 120,
                        child: Text(
                          f.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _formatCell(
                            f,
                            rec.data[f.id],
                            scope.prefs.languageCode,
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
  );
}

Widget _buildSchedule(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  if (col == null) {
    return const SizedBox.shrink();
  }
  final rows = _recordsFor(scope, col, comp);
  final conflicts = DeterministicCalculator.detectScheduleConflicts(
    rows.map((r) => r.data).toList(),
  );
  final theme = Theme.of(context);

  const dayOrder = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  final grouped = <String, List<DecodedRecord>>{};
  for (final r in rows) {
    final day = r.data['day']?.toString() ?? 'Other';
    grouped.putIfAbsent(day, () => []).add(r);
  }
  final orderedDays = grouped.keys.toList()
    ..sort((a, b) {
      final ia = dayOrder.indexOf(a);
      final ib = dayOrder.indexOf(b);
      return (ia == -1 ? 99 : ia).compareTo(ib == -1 ? 99 : ib);
    });

  return AnythingComponentFrame(
    component: comp,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (conflicts.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${conflicts.length} schedule overlap${conflicts.length == 1 ? '' : 's'} detected',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final c in conflicts)
                  Text(
                    '${c.day} ${c.overlapStart}–${c.overlapEnd}: ${c.firstTitle} vs ${c.secondTitle}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
              ],
            ),
          ),
        for (final day in orderedDays) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text(
              day,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          for (final rec
              in (grouped[day]!..sort(
                (a, b) =>
                    (DeterministicCalculator.parseMinutes(
                              a.data['start_time']?.toString(),
                            ) ??
                            0)
                        .compareTo(
                          DeterministicCalculator.parseMinutes(
                                b.data['start_time']?.toString(),
                              ) ??
                              0,
                        ),
              )))
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => scope.onEditRecord(rec, col),
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(
                        '${rec.data['start_time'] ?? ''}–${rec.data['end_time'] ?? ''}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rec.data['subject']?.toString() ?? '',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if ((rec.data['room']?.toString().isNotEmpty ??
                                  false) ||
                              (rec.data['instructor']?.toString().isNotEmpty ??
                                  false))
                            Text(
                              [rec.data['room'], rec.data['instructor']]
                                  .where(
                                    (x) => x != null && x.toString().isNotEmpty,
                                  )
                                  .join(' · '),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    ),
  );
}

Widget _buildChecklist(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  if (col == null) {
    return const SizedBox.shrink();
  }
  final rows = _recordsFor(scope, col, comp);
  final theme = Theme.of(context);

  final grouped = <String, List<DecodedRecord>>{};
  for (final r in rows) {
    final g = r.data['subject']?.toString() ?? 'General';
    grouped.putIfAbsent(g, () => []).add(r);
  }

  return AnythingComponentFrame(
    component: comp,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(
              entry.key,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          for (final rec in entry.value)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: rec.data['done'] == true,
              title: Text(
                rec.data['title']?.toString() ?? '',
                style: TextStyle(
                  decoration: rec.data['done'] == true
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
              subtitle: rec.data['chapter'] != null
                  ? Text(rec.data['chapter'].toString())
                  : null,
              onChanged: (val) => scope.onToggleCheck(rec, val ?? false),
            ),
        ],
      ],
    ),
  );
}

Widget _buildProgress(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  final rows = _recordsFor(scope, col, comp);
  final done = rows.where((r) => r.data['done'] == true).length;
  final ratio = rows.isEmpty ? 0.0 : done / rows.length;
  final theme = Theme.of(context);

  return AnythingComponentFrame(
    component: comp,
    trailingExtra: scope.onFindStudySlots != null
        ? TextButton.icon(
            onPressed: scope.onFindStudySlots,
            icon: const Icon(Icons.schedule, size: 16),
            label: const Text('Study slots'),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          )
        : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '$done of ${rows.length} completed',
              style: theme.textTheme.bodyMedium,
            ),
            Text(
              '${(ratio * 100).round()}%',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(value: ratio, minHeight: 10),
        ),
      ],
    ),
  );
}

Widget _buildList(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final scope = AnythingSurfaceScope.of(context);
  final comp = _specFor(scope, node, props);
  final col = _collectionFor(scope, comp);
  if (col == null) {
    return const SizedBox.shrink();
  }
  final rows = _recordsFor(scope, col, comp);
  final primary = col.primaryField ?? col.fields.first.id;
  final theme = Theme.of(context);

  return AnythingComponentFrame(
    component: comp,
    trailingExtra: TextButton.icon(
      onPressed: () => scope.onAddRecord(col),
      icon: const Icon(Icons.add, size: 16),
      label: Text(scope.l10n.addRecord),
      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
    ),
    child: rows.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(scope.l10n.noResults),
          )
        : Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(rows[i].data[primary]?.toString() ?? '—'),
                  subtitle: Text(
                    col.fields
                        .where((f) => f.id != primary)
                        .map(
                          (f) =>
                              '${f.label}: ${_formatCell(f, rows[i].data[f.id], scope.prefs.languageCode)}',
                        )
                        .join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => scope.onEditRecord(rows[i], col),
                ),
              ],
            ],
          ),
  );
}

String _formatCell(FieldSpec field, Object? value, String locale) {
  if (value == null) {
    return '—';
  }
  if (field.type == 'currency') {
    return DeterministicCalculator.formatInr(
      DeterministicCalculator.toDouble(value),
      locale: locale,
    );
  }
  if (field.type == 'decimal') {
    final d = DeterministicCalculator.tryToDouble(value);
    return d != null
        ? DeterministicCalculator.formatNumber(d)
        : value.toString();
  }
  return value.toString();
}
