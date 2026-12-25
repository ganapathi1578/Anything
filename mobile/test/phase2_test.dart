import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:anything/core/theme/theme_preferences.dart';
import 'package:anything/data/db/app_database.dart';
import 'package:anything/data/repositories/anything_repository.dart';
import 'package:anything/domain/calculator.dart';
import 'package:anything/domain/comments/local_comment_patcher.dart';
import 'package:anything/domain/spec/anything_spec.dart';
import 'package:anything/l10n/app_localizations.dart';
import 'package:anything/rendering/a2ui/anything_a2ui_view.dart';

AppDatabase _memDb() => AppDatabase(NativeDatabase.memory());

void main() {
  test('DeterministicCalculator handles precision, null-last sorting, argmin/argmax, formulas, and conditional formatting', () {
    final rows = <Map<String, dynamic>>[
      {'label': 'Trial A', 'score': 1.6704, 'extra': 39810, 'prev': 1.7000},
      {'label': 'Trial B', 'score': 1.6639, 'extra': null, 'prev': 1.6800},
      {'label': 'Trial C', 'score': 1.6554, 'extra': 12000, 'prev': 1.6600},
      {'label': 'Trial D', 'score': 1.6719, 'extra': null, 'prev': 1.6700},
    ];

    expect(DeterministicCalculator.formatNumber(1.6554), '1.6554');
    expect(
      DeterministicCalculator.evaluateFormatted(
        const CalculationSpec(
          id: 'best',
          label: 'Best',
          operation: 'argmin',
          fieldId: 'score',
          labelFieldId: 'label',
          goal: 'min',
        ),
        rows,
      ),
      'Trial C (1.6554)',
    );
    expect(
      DeterministicCalculator.evaluateFormatted(
        const CalculationSpec(
          id: 'worst',
          label: 'Highest',
          operation: 'argmax',
          fieldId: 'score',
          labelFieldId: 'label',
        ),
        rows,
      ),
      'Trial D (1.6719)',
    );
    expect(
      DeterministicCalculator.evaluate(
        const CalculationSpec(
          id: 'spread',
          label: 'Spread',
          operation: 'difference',
          fieldId: 'score',
        ),
        rows,
      ),
      closeTo(0.0165, 0.0001),
    );
    expect(
      DeterministicCalculator.evaluateFormatted(
        const CalculationSpec(
          id: 'rank',
          label: 'Top 3',
          operation: 'ranking',
          fieldId: 'score',
          labelFieldId: 'label',
          goal: 'min',
        ),
        rows,
      ),
      'Trial C → Trial B → Trial A',
    );

    // Nulls stay last on both ascending and descending sorts.
    final sortedAsc = DeterministicCalculator.sortMaps(
      rows,
      sortBy: 'extra',
      sortDesc: false,
    );
    expect(sortedAsc.first['label'], 'Trial C');
    expect(sortedAsc.last['extra'], isNull);

    final sortedDesc = DeterministicCalculator.sortMaps(
      rows,
      sortBy: 'extra',
      sortDesc: true,
    );
    expect(sortedDesc.first['label'], 'Trial A');
    expect(sortedDesc.last['extra'], isNull);

    // Formula evaluation
    final delta = DeterministicCalculator.evaluateFormula({
      'operation': 'difference',
      'left': 'score',
      'right': 'prev',
    }, rows.first);
    expect(delta as double, closeTo(-0.0296, 0.0001));

    // Conditional formatting
    final rules = <Map<String, dynamic>>[
      {'field_id': 'score', 'rule': 'min', 'color': 'green', 'label': 'Best'},
    ];
    expect(
      DeterministicCalculator.highlightColorFor(
        record: rows[2],
        allRecords: rows,
        rules: rules,
      ),
      'green',
    );
    expect(
      DeterministicCalculator.highlightColorFor(
        record: rows[0],
        allRecords: rows,
        rules: rules,
      ),
      isNull,
    );
  });

  test('Drift v2 persists Entities, Chunks, AI plans, schema evolution, reinterpret (protecting manual edits), and multi-op comments', () async {
    final db = _memDb();
    addTearDown(db.close);
    final repo = AnythingRepository(db);

    final createPlan = <String, dynamic>{
      'operation': 'CREATE',
      'provider': 'freellmapi',
      'model_used': 'mock-model',
      'reasoning_summary': 'Created measurements table.',
      'spec': {
        'workspace_id': 'ws_trials',
        'domain_signature': 'generic_trials',
        'title': 'Benchmarks',
        'source_ids': ['src_1'],
        'collections': [
          {
            'id': 'trials',
            'name': 'Trials',
            'primary_field': 'label',
            'fields': [
              {'id': 'label', 'label': 'Label', 'type': 'string'},
              {'id': 'score', 'label': 'Score', 'type': 'decimal'},
            ],
            'calculations': [
              {
                'id': 'best',
                'label': 'Best',
                'operation': 'argmin',
                'field_id': 'score',
                'label_field_id': 'label',
                'goal': 'min',
              },
            ],
          },
        ],
        'views': [
          {
            'id': 'v1',
            'title': 'Main',
            'collection_id': 'trials',
            'view_type': 'table',
          },
        ],
        'components': [
          {
            'id': 'root',
            'type': 'Column',
            'children': ['tbl', 'cht'],
          },
          {
            'id': 'tbl',
            'type': 'EditableTable',
            'title': 'Runs',
            'collection_id': 'trials',
            'view_id': 'v1',
          },
          {
            'id': 'cht',
            'type': 'BarChart',
            'title': 'Chart',
            'collection_id': 'trials',
            'view_id': 'v1',
            'props': {'x_field': 'label', 'value_field': 'score'},
          },
        ],
      },
      'records': [
        {
          'collection_id': 'trials',
          'data': {'label': 'Run 1', 'score': 2.5},
        },
        {
          'collection_id': 'trials',
          'data': {'label': 'Run 2', 'score': 2.1},
        },
      ],
      'entities': [
        {
          'name': 'Run 1',
          'entity_type': 'experiment',
          'aliases': ['R1'],
          'confidence': 0.9,
        },
      ],
    };

    final o1 = await repo.applyAiPlan(
      sourceId: 'src_1',
      contentHash: 'hash_1',
      sourceKind: 'text',
      rawText: 'Run 1: 2.5\n\nRun 2: 2.1',
      language: 'en',
      planJson: createPlan,
    );
    expect(o1.workspaceId, 'ws_trials');

    // Context package includes workspace + entity + chunk
    final ctx = await repo.buildContextPackage(inputText: 'Run 1 follow up');
    expect((ctx['existing_workspaces'] as List).length, 1);
    expect((ctx['related_entities'] as List).length, 1);
    expect((ctx['relevant_excerpts'] as List), isNotEmpty);

    // Append with safe schema evolution (adds new field 'notes')
    await repo.applyAiPlan(
      sourceId: 'src_2',
      contentHash: 'hash_2',
      sourceKind: 'text',
      rawText: 'Run 3: 1.9 Notes: baseline',
      language: 'en',
      planJson: {
        'operation': 'APPEND',
        'target_workspace_id': 'ws_trials',
        'model_used': 'mock-model',
        'new_fields': {
          'trials': [
            {'id': 'notes', 'label': 'Notes', 'type': 'string'},
          ],
        },
        'records': [
          {
            'collection_id': 'trials',
            'data': {'label': 'Run 3', 'score': 1.9, 'notes': 'baseline'},
          },
        ],
      },
    );
    final evolvedWs = (await repo.watchWorkspace('ws_trials').first)!;
    expect(evolvedWs.spec.collections.first.fields.length, 3);

    // Manually edit one row -> reinterpret must preserve it!
    final recs = await repo.getRecordsForWorkspace('ws_trials');
    final r1 = recs.firstWhere((r) => r.data['label'] == 'Run 1');
    await repo.updateRecord(
      recordId: r1.id,
      data: {'label': 'Run 1 Edited', 'score': 2.4},
    );
    await repo.reinterpretWorkspace(
      workspaceId: 'ws_trials',
      planJson: {
        'model_used': 'mock-model',
        'spec': evolvedWs.spec.copyWith(title: 'Benchmarks v2').toJson(),
        'records': [
          {
            'collection_id': 'trials',
            'data': {'label': 'Run A', 'score': 1.5},
          },
        ],
      },
    );
    final afterRe = await repo.getRecordsForWorkspace('ws_trials');
    expect(afterRe.any((r) => r.data['label'] == 'Run 1 Edited'), isTrue);
    expect(afterRe.any((r) => r.data['label'] == 'Run A'), isTrue);

    // No-op comment reports effectiveChange == false honestly
    final noop = await repo.applyCommentPatch(
      workspaceId: 'ws_trials',
      scopeType: 'workspace',
      scopeId: 'ws_trials',
      commentText: 'noop',
      persistent: false,
      patchJson: {'effective_change': false, 'summary': 'Unsupported.'},
    );
    expect(noop.effectiveChange, isFalse);

    // Multi-op comment patch renames + updates view sort & highlight, then undoes
    final applied = await repo.applyCommentPatch(
      workspaceId: 'ws_trials',
      scopeType: 'workspace',
      scopeId: 'ws_trials',
      commentText: 'Sort ascending and highlight best green',
      persistent: true,
      patchJson: {
        'effective_change': true,
        'summary': 'Sorted and highlighted.',
        'rename_workspace': 'Benchmarks Sorted',
        'updated_views': [
          {
            'id': 'v1',
            'title': 'Main',
            'collection_id': 'trials',
            'view_type': 'table',
            'sort_by': 'score',
            'sort_desc': false,
            'conditional_format': [
              {'field_id': 'score', 'rule': 'min', 'color': 'green'},
            ],
          },
        ],
      },
    );
    expect(applied.effectiveChange, isTrue);
    final patchedWs = (await repo.watchWorkspace('ws_trials').first)!;
    expect(patchedWs.title, 'Benchmarks Sorted');
    expect(patchedWs.spec.views.first.sortBy, 'score');
    expect(
      await repo.getPersistentInstructions(),
      contains('Sort ascending and highlight best green'),
    );

    expect(await repo.undoLastRevision('ws_trials'), isTrue);
    final undoneWs = (await repo.watchWorkspace('ws_trials').first)!;
    expect(undoneWs.title, 'Benchmarks v2');
    expect(undoneWs.spec.views.first.sortBy, isNull);
  });

  test('LocalCommentPatcher sorts, highlights min green without clobbering accent, and renames', () {
    const spec = AnythingSpec(
      workspaceId: 'ws',
      title: 'Runs',
      collections: [
        CollectionSpec(
          id: 'items',
          name: 'Items',
          primaryField: 'name',
          fields: [
            FieldSpec(id: 'name', label: 'Name', type: 'string'),
            FieldSpec(id: 'metric', label: 'Metric', type: 'decimal'),
          ],
          calculations: [
            CalculationSpec(
              id: 'best',
              label: 'Best',
              operation: 'argmin',
              fieldId: 'metric',
              goal: 'min',
            ),
          ],
        ),
      ],
      views: [
        ViewSpec(
          id: 'v1',
          title: 'V',
          collectionId: 'items',
          viewType: 'table',
        ),
      ],
      components: [
        ComponentSpec(
          id: 'tbl',
          type: 'EditableTable',
          collectionId: 'items',
          viewId: 'v1',
        ),
      ],
    );
    final res = LocalCommentPatcher.apply(
      scopeType: 'workspace',
      scopeId: 'ws',
      commentText: 'Sort by increasing metric and highlight the best in green',
      currentSpec: spec,
      currentPrefs: const ThemePreferences(accentColorHex: '#0F766E'),
    );
    expect(res.matched, isTrue);
    expect(res.updatedPreferences, isNull); // Did NOT clobber app accent color
    expect(res.updatedSpec!.views.first.sortBy, 'metric');
    expect(res.updatedSpec!.views.first.sortDesc, isFalse);
    expect(res.updatedSpec!.views.first.conditionalFormat.first['rule'], 'min');
    expect(
      res.updatedSpec!.views.first.conditionalFormat.first['color'],
      'green',
    );
  });

  testWidgets(
    'AnythingA2uiView visibly updates sort chip and restores on undo',
    (tester) async {
      final now = DateTime(2026, 12, 25);
      const baseSpec = AnythingSpec(
        workspaceId: 'ws_viz',
        title: 'Runs',
        collections: [
          CollectionSpec(
            id: 'items',
            name: 'Items',
            primaryField: 'name',
            fields: [
              FieldSpec(id: 'name', label: 'Name', type: 'string'),
              FieldSpec(id: 'score', label: 'Score', type: 'decimal'),
            ],
            calculations: [
              CalculationSpec(
                id: 'best',
                label: 'Best',
                operation: 'argmin',
                fieldId: 'score',
                labelFieldId: 'name',
                goal: 'min',
              ),
            ],
          ),
        ],
        views: [
          ViewSpec(
            id: 'v1',
            title: 'Main',
            collectionId: 'items',
            viewType: 'table',
          ),
        ],
        components: [
          ComponentSpec(id: 'root', type: 'Column', children: ['m1', 'tbl']),
          ComponentSpec(
            id: 'm1',
            type: 'Metric',
            title: 'Best',
            collectionId: 'items',
            binding: {'calculation_id': 'best'},
          ),
          ComponentSpec(
            id: 'tbl',
            type: 'EditableTable',
            title: 'Table',
            collectionId: 'items',
            viewId: 'v1',
          ),
        ],
      );
      final records = [
        DecodedRecord(
          id: 'r1',
          workspaceId: 'ws_viz',
          collectionId: 'items',
          data: {'name': 'Alpha', 'score': 1.8},
          sourceId: 's1',
          sourceLocator: '1',
          manuallyEdited: false,
          isSample: false,
          updatedAt: now,
        ),
        DecodedRecord(
          id: 'r2',
          workspaceId: 'ws_viz',
          collectionId: 'items',
          data: {'name': 'Beta', 'score': 1.4},
          sourceId: 's1',
          sourceLocator: '2',
          manuallyEdited: false,
          isSample: false,
          updatedAt: now,
        ),
      ];

      Widget wrap(AnythingSpec spec) => MaterialApp(
        theme: buildAnythingTheme(const ThemePreferences(), Brightness.light),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: const [Locale('en'), Locale('te'), Locale('hi')],
        home: Builder(
          builder: (ctx) => Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AnythingA2uiView(
                spec: spec,
                records: records,
                prefs: const ThemePreferences(),
                l10n: AppLocalizations.of(ctx),
                onEditRecord: (_, _) {},
                onAddRecord: (_) {},
                onArchiveRecord: (_) {},
                onToggleCheck: (_, _) {},
                onComponentMenuAction: (_, _) {},
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(wrap(baseSpec));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Beta (1.4)'), findsOneWidget);
      expect(find.text('Score ↑'), findsNothing);

      final patched = LocalCommentPatcher.apply(
        scopeType: 'workspace',
        scopeId: 'ws_viz',
        commentText: 'Sort by increasing score and highlight best in green',
        currentSpec: baseSpec,
        currentPrefs: const ThemePreferences(),
      ).updatedSpec!;

      await tester.pumpWidget(wrap(patched));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Score ↑'), findsOneWidget);

      // Undo back to baseSpec
      await tester.pumpWidget(wrap(baseSpec));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Score ↑'), findsNothing);
    },
  );

  test(
    'Drift v3 beforeOpen creates missing entities and document_chunks on pre-existing v1 DB',
    () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (rawDb) {
            rawDb.execute('PRAGMA user_version = 1;');
            rawDb.execute('''
              CREATE TABLE workspaces (
                id TEXT NOT NULL PRIMARY KEY,
                parent_id TEXT,
                app_definition_id TEXT,
                domain_signature TEXT NOT NULL,
                title TEXT NOT NULL,
                description TEXT NOT NULL DEFAULT '',
                icon TEXT NOT NULL DEFAULT 'apps',
                accent_color TEXT,
                language_override TEXT,
                spec_json TEXT NOT NULL,
                spec_version INTEGER NOT NULL DEFAULT 1,
                is_pinned INTEGER NOT NULL DEFAULT 0,
                is_archived INTEGER NOT NULL DEFAULT 0,
                is_sample INTEGER NOT NULL DEFAULT 0,
                sort_order INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
              );
            ''');
          },
        ),
      );
      addTearDown(db.close);

      final ents = await db.select(db.entities).get();
      final chunks = await db.select(db.documentChunks).get();
      expect(ents, isEmpty);
      expect(chunks, isEmpty);
    },
  );
}
