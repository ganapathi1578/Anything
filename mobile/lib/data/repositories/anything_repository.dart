import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme/theme_preferences.dart';
import '../../domain/rules/rule_engine.dart';
import '../../domain/spec/anything_spec.dart';
import '../../domain/spec/spec_validator.dart';
import '../../services/local_extractor.dart';
import '../db/app_database.dart';

class IngestOutcome {
  const IngestOutcome({
    required this.duplicate,
    required this.operation,
    required this.workspaceId,
    required this.title,
    required this.summary,
    required this.recordCount,
    this.provider = 'local',
    this.modelUsed = 'deterministic-parser-v1',
  });

  final bool duplicate;
  final String operation;
  final String workspaceId;
  final String title;
  final String summary;
  final int recordCount;
  final String provider;
  final String modelUsed;
}

class DecodedRecord {
  const DecodedRecord({
    required this.id,
    required this.workspaceId,
    required this.collectionId,
    required this.data,
    required this.sourceId,
    required this.sourceLocator,
    required this.manuallyEdited,
    required this.isSample,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String collectionId;
  final Map<String, dynamic> data;
  final String? sourceId;
  final String sourceLocator;
  final bool manuallyEdited;
  final bool isSample;
  final DateTime updatedAt;
}

class DecodedWorkspace {
  const DecodedWorkspace({
    required this.id,
    required this.parentId,
    required this.domainSignature,
    required this.title,
    required this.description,
    required this.icon,
    required this.isPinned,
    required this.isArchived,
    required this.isSample,
    required this.spec,
    required this.updatedAt,
  });

  final String id;
  final String? parentId;
  final String domainSignature;
  final String title;
  final String description;
  final String icon;
  final bool isPinned;
  final bool isArchived;
  final bool isSample;
  final AnythingSpec spec;
  final DateTime updatedAt;
}

class PatchOutcome {
  const PatchOutcome({required this.effectiveChange, required this.summary});
  final bool effectiveChange;
  final String summary;
}

/// Central repository owning all Drift SQLite transactions, knowledge-graph
/// entities/relations, chunking, context packaging, schema evolution, dedup,
/// revisions, and manual-edit protection.
class AnythingRepository {
  AnythingRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();
  static const _prefsKey = 'user_theme_and_app_prefs_v1';
  static const _savedSearchesKey = 'saved_search_views_v1';

  Future<ThemePreferences> loadPreferences() async {
    final row = await (_db.select(
      _db.preferences,
    )..where((t) => t.prefKey.equals(_prefsKey))).getSingleOrNull();
    if (row == null) {
      return const ThemePreferences();
    }
    try {
      return ThemePreferences.fromJsonString(row.valueJson);
    } catch (_) {
      return const ThemePreferences();
    }
  }

  Future<void> savePreferences(ThemePreferences prefs) async {
    await _db
        .into(_db.preferences)
        .insertOnConflictUpdate(
          PreferencesCompanion.insert(
            prefKey: _prefsKey,
            valueJson: prefs.toJsonString(),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  Future<List<String>> loadSavedSearches() async {
    final row = await (_db.select(
      _db.preferences,
    )..where((t) => t.prefKey.equals(_savedSearchesKey))).getSingleOrNull();
    if (row == null) {
      return const [];
    }
    try {
      return (jsonDecode(row.valueJson) as List<dynamic>).cast<String>();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveSearchQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final current = List<String>.from(await loadSavedSearches());
    if (!current.contains(trimmed)) {
      current.insert(0, trimmed);
    }
    await _db
        .into(_db.preferences)
        .insertOnConflictUpdate(
          PreferencesCompanion.insert(
            prefKey: _savedSearchesKey,
            valueJson: jsonEncode(current.take(20).toList()),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  Stream<List<DecodedWorkspace>> watchWorkspaces({
    bool includeArchived = false,
  }) {
    final q = _db.select(_db.workspaces);
    if (!includeArchived) {
      q.where((t) => t.isArchived.equals(false));
    }
    q.orderBy([
      (t) => OrderingTerm(expression: t.isPinned, mode: OrderingMode.desc),
      (t) => OrderingTerm(expression: t.updatedAt, mode: OrderingMode.desc),
    ]);
    return q.watch().map((rows) => rows.map(_decodeWorkspace).toList());
  }

  Stream<DecodedWorkspace?> watchWorkspace(String workspaceId) {
    return (_db.select(_db.workspaces)..where((t) => t.id.equals(workspaceId)))
        .watchSingleOrNull()
        .map((r) => r == null ? null : _decodeWorkspace(r));
  }

  Stream<List<DecodedRecord>> watchRecords(String workspaceId) {
    return (_db.select(_db.appRecords)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) & t.isArchived.equals(false),
          )
          ..orderBy([
            (t) =>
                OrderingTerm(expression: t.updatedAt, mode: OrderingMode.desc),
          ]))
        .watch()
        .map((rows) => rows.map(_decodeRecord).toList());
  }

  Future<List<DecodedRecord>> getRecordsForWorkspace(String workspaceId) async {
    final rows =
        await (_db.select(_db.appRecords)..where(
              (t) =>
                  t.workspaceId.equals(workspaceId) &
                  t.isArchived.equals(false),
            ))
            .get();
    return rows.map(_decodeRecord).toList();
  }

  Future<List<DecodedRecord>> getAllRecords() async {
    final rows = await (_db.select(
      _db.appRecords,
    )..where((t) => t.isArchived.equals(false))).get();
    return rows.map(_decodeRecord).toList();
  }

  Future<Source?> getSourceById(String sourceId) {
    return (_db.select(
      _db.sources,
    )..where((t) => t.id.equals(sourceId))).getSingleOrNull();
  }

  Future<Source?> findSourceByHash(String contentHash) {
    return (_db.select(
      _db.sources,
    )..where((t) => t.contentHash.equals(contentHash))).getSingleOrNull();
  }

  Future<List<String>> getPersistentInstructions() async {
    final rows =
        await (_db.select(_db.comments)
              ..where((t) => t.isPersistent.equals(true))
              ..orderBy([
                (t) => OrderingTerm(
                  expression: t.createdAt,
                  mode: OrderingMode.desc,
                ),
              ])
              ..limit(10))
            .get();
    return rows.map((c) => c.commentText).toList();
  }

  Future<List<Source>> getSourcesForWorkspace(AnythingSpec spec) async {
    final out = <Source>[];
    for (final sid in spec.sourceIds) {
      final s = await getSourceById(sid);
      if (s != null) {
        out.add(s);
      }
    }
    return out;
  }

  Stream<List<Revision>> watchRevisions(String workspaceId) {
    return (_db.select(_db.revisions)
          ..where((t) => t.scopeId.equals(workspaceId))
          ..orderBy([
            (t) =>
                OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
            (t) => OrderingTerm(
              expression: const CustomExpression<int>('rowid'),
              mode: OrderingMode.desc,
            ),
          ]))
        .watch();
  }

  Stream<List<Comment>> watchComments(String scopeId) {
    return (_db.select(_db.comments)
          ..where((t) => t.scopeId.equals(scopeId))
          ..orderBy([
            (t) =>
                OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
          ]))
        .watch();
  }

  Stream<List<Rule>> watchRules() {
    return (_db.select(_db.rules)..orderBy([
          (t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
        ]))
        .watch();
  }

  Future<void> addRule({
    required String name,
    required String domainSignature,
    required String targetWorkspaceId,
  }) async {
    await _db
        .into(_db.rules)
        .insert(
          RulesCompanion.insert(
            id: 'rule_${_uuid.v4().substring(0, 8)}',
            name: name,
            trigger: 'on_ingest',
            conditionsJson: Value(
              jsonEncode({'domain_signature': domainSignature}),
            ),
            targetWorkspaceId: Value(targetWorkspaceId),
            createdAt: DateTime.now().toUtc(),
          ),
        );
  }

  Future<void> toggleRule(String ruleId, bool enabled) async {
    await (_db.update(_db.rules)..where((t) => t.id.equals(ruleId))).write(
      RulesCompanion(isEnabled: Value(enabled)),
    );
  }

  Future<void> deleteRule(String ruleId) async {
    await (_db.delete(_db.rules)..where((t) => t.id.equals(ruleId))).go();
  }

  /// Build a compact, bounded context package for AI planning (never dumps full DB).
  Future<Map<String, dynamic>> buildContextPackage({
    required String inputText,
    String? preferredWorkspaceId,
  }) async {
    final wsRows = await (_db.select(
      _db.workspaces,
    )..where((t) => t.isArchived.equals(false))).get();
    final tokens = inputText
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 3)
        .toSet();

    final summaries = <Map<String, dynamic>>[];
    for (final w in wsRows.take(10)) {
      final spec = AnythingSpec.fromJson(
        jsonDecode(w.specJson) as Map<String, dynamic>,
      );
      final recs = await getRecordsForWorkspace(w.id);
      summaries.add({
        'workspace_id': w.id,
        'title': w.title,
        'domain_signature': w.domainSignature,
        'intent': spec.intent,
        'collection_ids': spec.collections.map((c) => c.id).toList(),
        'field_map': {
          for (final c in spec.collections)
            c.id: c.fields.map((f) => f.id).toList(),
        },
        'sample_records': recs.take(4).map((r) => r.data).toList(),
        'app_definition_id': w.appDefinitionId,
      });
    }

    // Retrieve matching knowledge-graph entities by normalized name / alias / token.
    final entRows = await _db.select(_db.entities).get();
    final relatedEntities = <Map<String, dynamic>>[];
    for (final e in entRows) {
      final nameLow = e.canonicalName.toLowerCase();
      final aliases = (jsonDecode(e.aliasesJson) as List<dynamic>)
          .map((a) => a.toString().toLowerCase())
          .toList();
      final hit =
          tokens.any((t) => nameLow.contains(t)) ||
          aliases.any((a) => tokens.any(a.contains));
      if (hit || e.workspaceId == preferredWorkspaceId) {
        relatedEntities.add({
          'id': e.id,
          'name': e.canonicalName,
          'type': e.entityType,
          'workspace_id': e.workspaceId,
          'aliases': aliases,
        });
      }
      if (relatedEntities.length >= 15) {
        break;
      }
    }

    // Retrieve matching persistent instructions from comments.
    final persistentComments =
        await (_db.select(_db.comments)
              ..where((t) => t.isPersistent.equals(true))
              ..orderBy([
                (t) => OrderingTerm(
                  expression: t.createdAt,
                  mode: OrderingMode.desc,
                ),
              ])
              ..limit(10))
            .get();

    // Retrieve relevant source excerpts.
    final chunks = await (_db.select(_db.documentChunks)..limit(40)).get();
    final excerpts = <String>[];
    for (final ch in chunks) {
      final low = ch.chunkText.toLowerCase();
      if (tokens.any(low.contains)) {
        excerpts.add(
          ch.chunkText.length > 260
              ? ch.chunkText.substring(0, 260)
              : ch.chunkText,
        );
      }
      if (excerpts.length >= 5) {
        break;
      }
    }

    return {
      'existing_workspaces': summaries,
      'related_entities': relatedEntities,
      'relevant_excerpts': excerpts,
      'persistent_instructions': persistentComments
          .map((c) => c.commentText)
          .toList(),
    };
  }

  /// Apply an AI-generated PlanResponse JSON from backend (CREATE / APPEND / UPDATE / CLARIFY).
  Future<IngestOutcome> applyAiPlan({
    required String sourceId,
    required String contentHash,
    required String sourceKind,
    required String rawText,
    required String language,
    required Map<String, dynamic> planJson,
    String? titleHint,
    bool isSample = false,
  }) async {
    final op = (planJson['operation']?.toString() ?? 'CREATE').toUpperCase();
    final provider = planJson['provider']?.toString() ?? 'freellmapi';
    final modelUsed = planJson['model_used']?.toString() ?? 'unknown';
    final summary =
        planJson['reasoning_summary']?.toString() ?? 'Organized by AI.';
    final rawRecords = (planJson['records'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final newFieldsMap =
        planJson['new_fields'] as Map<String, dynamic>? ?? const {};
    final entitiesList = (planJson['entities'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final relationsList =
        (planJson['proposed_relations'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

    if (op == 'CLARIFY') {
      final opts = (planJson['clarification_options'] as List<dynamic>? ?? [])
          .join(', ');
      return IngestOutcome(
        duplicate: false,
        operation: 'CLARIFY',
        workspaceId: '',
        title: titleHint ?? 'Needs clarification',
        summary: '$summary Options: $opts',
        recordCount: 0,
        provider: provider,
        modelUsed: modelUsed,
      );
    }

    final now = DateTime.now().toUtc();
    return _db.transaction(() async {
      final existingSrc = await (_db.select(
        _db.sources,
      )..where((t) => t.contentHash.equals(contentHash))).getSingleOrNull();
      final effectiveSourceId = existingSrc?.id ?? sourceId;
      if (existingSrc == null) {
        await _db
            .into(_db.sources)
            .insert(
              SourcesCompanion.insert(
                id: sourceId,
                kind: sourceKind,
                contentHash: contentHash,
                title:
                    titleHint ??
                    (planJson['spec']?['title']?.toString() ?? 'Capture'),
                rawText: Value(rawText),
                detectedLanguage: Value(language),
                isSample: Value(isSample),
                createdAt: now,
              ),
            );
        await _insertChunks(sourceId, rawText, now);
      }

      String finalWsId;
      String finalTitle;

      final targetWsId = planJson['target_workspace_id']?.toString();
      final existingTarget = targetWsId != null
          ? await (_db.select(
              _db.workspaces,
            )..where((t) => t.id.equals(targetWsId))).getSingleOrNull()
          : null;

      if (existingTarget != null && (op == 'APPEND' || op == 'UPDATE')) {
        finalWsId = existingTarget.id;
        finalTitle = existingTarget.title;
        var currentSpec = AnythingSpec.fromJson(
          jsonDecode(existingTarget.specJson) as Map<String, dynamic>,
        );
        // Safe schema evolution: add genuinely new fields without destroying existing ones.
        if (newFieldsMap.isNotEmpty) {
          final updatedCols = currentSpec.collections.map((col) {
            final extraRaw = newFieldsMap[col.id];
            if (extraRaw is! List || extraRaw.isEmpty) {
              return col;
            }
            final existingIds = col.fields.map((f) => f.id).toSet();
            final extras = extraRaw
                .whereType<Map>()
                .map((m) => FieldSpec.fromJson(Map<String, dynamic>.from(m)))
                .where((f) => !existingIds.contains(f.id))
                .toList();
            return extras.isEmpty
                ? col
                : col.copyWith(fields: [...col.fields, ...extras]);
          }).toList();
          currentSpec = currentSpec.copyWith(collections: updatedCols);
        }
        final nextSources = currentSpec.sourceIds.contains(effectiveSourceId)
            ? currentSpec.sourceIds
            : [...currentSpec.sourceIds, effectiveSourceId];
        final evolved = validateAnythingSpec(
          currentSpec.copyWith(
            sourceIds: nextSources,
            revisionNumber: currentSpec.revisionNumber + 1,
          ),
        );
        await _db
            .into(_db.revisions)
            .insert(
              RevisionsCompanion.insert(
                id: 'rev_${_uuid.v4().substring(0, 8)}',
                scopeType: 'workspace',
                scopeId: finalWsId,
                summary: 'Appended ${rawRecords.length} record(s) ($modelUsed)',
                beforeSpecJson: existingTarget.specJson,
                afterSpecJson: jsonEncode(evolved.toJson()),
                canUndo: const Value(true),
                createdAt: now,
              ),
            );
        await (_db.update(
          _db.workspaces,
        )..where((t) => t.id.equals(finalWsId))).write(
          WorkspacesCompanion(
            specJson: Value(jsonEncode(evolved.toJson())),
            specVersion: Value(evolved.revisionNumber),
            updatedAt: Value(now),
          ),
        );
      } else {
        final rawSpec = Map<String, dynamic>.from(planJson['spec'] as Map);
        final spec = validateAnythingSpec(AnythingSpec.fromJson(rawSpec));
        finalWsId = spec.workspaceId;
        finalTitle = spec.title;
        await _db
            .into(_db.workspaces)
            .insertOnConflictUpdate(
              WorkspacesCompanion.insert(
                id: finalWsId,
                appDefinitionId: Value(spec.appDefinitionId),
                domainSignature: spec.domainSignature,
                title: spec.title,
                description: Value(spec.description),
                icon: Value(spec.icon),
                specJson: jsonEncode(spec.toJson()),
                specVersion: Value(spec.revisionNumber),
                isSample: Value(isSample),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _db
            .into(_db.revisions)
            .insert(
              RevisionsCompanion.insert(
                id: 'rev_${_uuid.v4().substring(0, 8)}',
                scopeType: 'workspace',
                scopeId: finalWsId,
                summary: 'Generated by $modelUsed',
                beforeSpecJson: jsonEncode(spec.toJson()),
                afterSpecJson: jsonEncode(spec.toJson()),
                canUndo: const Value(false),
                createdAt: now,
              ),
            );
      }

      // Insert records respecting manual-edit protection on updates.
      for (final r in rawRecords) {
        final colId = r['collection_id']?.toString() ?? 'records';
        final data = Map<String, dynamic>.from(r['data'] as Map? ?? const {});
        final locator = r['source_locator']?.toString() ?? 'ai';
        final conf = (r['confidence'] as num?)?.toDouble() ?? 0.9;
        await _db
            .into(_db.appRecords)
            .insert(
              AppRecordsCompanion.insert(
                id: 'rec_${_uuid.v4().substring(0, 8)}',
                workspaceId: finalWsId,
                collectionId: colId,
                dataJson: jsonEncode(data),
                sourceId: Value(effectiveSourceId),
                sourceLocator: Value(locator),
                confidence: Value(conf),
                isSample: Value(isSample),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      // Resolve & store knowledge-graph entities/relations (skip low-confidence merges).
      await _upsertEntitiesAndRelations(
        workspaceId: finalWsId,
        sourceId: effectiveSourceId,
        entities: entitiesList,
        relations: relationsList,
        now: now,
      );

      return IngestOutcome(
        duplicate: false,
        operation: op,
        workspaceId: finalWsId,
        title: finalTitle,
        summary: summary,
        recordCount: rawRecords.length,
        provider: provider,
        modelUsed: modelUsed,
      );
    });
  }

  /// Replace an existing workspace's structure & extracted records while keeping
  /// original sources intact and saving the previous version in Revisions for undo.
  Future<IngestOutcome> reinterpretWorkspace({
    required String workspaceId,
    required Map<String, dynamic> planJson,
  }) async {
    final currentRow = await (_db.select(
      _db.workspaces,
    )..where((t) => t.id.equals(workspaceId))).getSingle();
    final oldSpec = AnythingSpec.fromJson(
      jsonDecode(currentRow.specJson) as Map<String, dynamic>,
    );
    final rawSpec = Map<String, dynamic>.from(planJson['spec'] as Map)
      ..['workspace_id'] = workspaceId
      ..['source_ids'] = oldSpec.sourceIds
      ..['revision_number'] = oldSpec.revisionNumber + 1;
    final nextSpec = validateAnythingSpec(AnythingSpec.fromJson(rawSpec));
    final rawRecords = (planJson['records'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final modelUsed = planJson['model_used']?.toString() ?? 'unknown';
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      await _db
          .into(_db.revisions)
          .insert(
            RevisionsCompanion.insert(
              id: 'rev_${_uuid.v4().substring(0, 8)}',
              scopeType: 'workspace',
              scopeId: workspaceId,
              summary: 'Reinterpreted with AI ($modelUsed)',
              beforeSpecJson: currentRow.specJson,
              afterSpecJson: jsonEncode(nextSpec.toJson()),
              canUndo: const Value(true),
              createdAt: now,
            ),
          );
      // Archive old unedited AI/local records (never silently wipe manually edited rows!).
      await (_db.update(_db.appRecords)..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.manuallyEdited.equals(false),
          ))
          .write(
            AppRecordsCompanion(
              isArchived: const Value(true),
              updatedAt: Value(now),
            ),
          );
      for (final r in rawRecords) {
        await _db
            .into(_db.appRecords)
            .insert(
              AppRecordsCompanion.insert(
                id: 'rec_${_uuid.v4().substring(0, 8)}',
                workspaceId: workspaceId,
                collectionId:
                    r['collection_id']?.toString() ??
                    nextSpec.collections.first.id,
                dataJson: jsonEncode(
                  Map<String, dynamic>.from(r['data'] as Map? ?? const {}),
                ),
                sourceId: Value(
                  oldSpec.sourceIds.isNotEmpty ? oldSpec.sourceIds.first : null,
                ),
                sourceLocator: Value(
                  r['source_locator']?.toString() ?? 'reinterpret',
                ),
                confidence: Value((r['confidence'] as num?)?.toDouble() ?? 0.9),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
      await (_db.update(
        _db.workspaces,
      )..where((t) => t.id.equals(workspaceId))).write(
        WorkspacesCompanion(
          title: Value(nextSpec.title),
          description: Value(nextSpec.description),
          domainSignature: Value(nextSpec.domainSignature),
          icon: Value(nextSpec.icon),
          specJson: Value(jsonEncode(nextSpec.toJson())),
          specVersion: Value(nextSpec.revisionNumber),
          updatedAt: Value(now),
        ),
      );
    });

    return IngestOutcome(
      duplicate: false,
      operation: 'UPDATE',
      workspaceId: workspaceId,
      title: nextSpec.title,
      summary:
          planJson['reasoning_summary']?.toString() ??
          'Reinterpreted with $modelUsed.',
      recordCount: rawRecords.length,
      provider: planJson['provider']?.toString() ?? 'freellmapi',
      modelUsed: modelUsed,
    );
  }

  /// Apply a full multi-op CommentPatchResponse JSON cleanly and truthfully.
  Future<PatchOutcome> applyCommentPatch({
    required String workspaceId,
    required String scopeType,
    required String scopeId,
    required String commentText,
    required bool persistent,
    required Map<String, dynamic> patchJson,
  }) async {
    final effective = patchJson['effective_change'] as bool? ?? true;
    final summary =
        patchJson['summary']?.toString() ??
        patchJson['error_message']?.toString() ??
        'No change applied.';
    if (!effective) {
      return PatchOutcome(effectiveChange: false, summary: summary);
    }

    final currentRow = await (_db.select(
      _db.workspaces,
    )..where((t) => t.id.equals(workspaceId))).getSingle();
    var spec = AnythingSpec.fromJson(
      jsonDecode(currentRow.specJson) as Map<String, dynamic>,
    );
    var changed = false;

    final rename = patchJson['rename_workspace']?.toString();
    if (rename != null && rename.trim().isNotEmpty && rename != spec.title) {
      spec = spec.copyWith(title: rename.trim());
      changed = true;
    }

    // Schema evolution: calculated columns or new fields
    final newFields =
        patchJson['new_fields'] as Map<String, dynamic>? ?? const {};
    if (newFields.isNotEmpty) {
      final cols = spec.collections.map((c) {
        final list = newFields[c.id];
        if (list is! List || list.isEmpty) {
          return c;
        }
        final ids = c.fields.map((f) => f.id).toSet();
        final extras = list
            .whereType<Map>()
            .map((m) => FieldSpec.fromJson(Map<String, dynamic>.from(m)))
            .where((f) => !ids.contains(f.id))
            .toList();
        if (extras.isEmpty) {
          return c;
        }
        changed = true;
        return c.copyWith(fields: [...c.fields, ...extras]);
      }).toList();
      spec = spec.copyWith(collections: cols);
    }

    // Updated calculations
    final updatedCalcs =
        patchJson['updated_calculations'] as Map<String, dynamic>? ?? const {};
    if (updatedCalcs.isNotEmpty) {
      final cols = spec.collections.map((c) {
        final raw = updatedCalcs[c.id];
        if (raw is! List || raw.isEmpty) {
          return c;
        }
        changed = true;
        return c.copyWith(
          calculations: raw
              .whereType<Map>()
              .map(
                (m) => CalculationSpec.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList(),
        );
      }).toList();
      spec = spec.copyWith(collections: cols);
    }

    // Updated views (sort, group, filters, conditional_format)
    final updatedViewsRaw =
        patchJson['updated_views'] as List<dynamic>? ?? const [];
    if (updatedViewsRaw.isNotEmpty) {
      final viewMap = {for (final v in spec.views) v.id: v};
      for (final rv in updatedViewsRaw.whereType<Map>()) {
        final v = ViewSpec.fromJson(Map<String, dynamic>.from(rv));
        viewMap[v.id] = v;
        changed = true;
      }
      spec = spec.copyWith(views: viewMap.values.toList());
    }

    // Updated, added, and removed components
    final compMap = {for (final c in spec.components) c.id: c};
    final updatedCompsRaw =
        patchJson['updated_components'] as List<dynamic>? ?? const [];
    for (final rc in updatedCompsRaw.whereType<Map>()) {
      final c = ComponentSpec.fromJson(Map<String, dynamic>.from(rc));
      compMap[c.id] = c;
      changed = true;
    }
    final addCompsRaw =
        patchJson['add_components'] as List<dynamic>? ?? const [];
    for (final rc in addCompsRaw.whereType<Map>()) {
      final c = ComponentSpec.fromJson(Map<String, dynamic>.from(rc));
      compMap[c.id] = c;
      changed = true;
    }
    final removeIds =
        (patchJson['remove_component_ids'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toSet();
    if (removeIds.isNotEmpty) {
      for (final rid in removeIds) {
        if (compMap.containsKey(rid)) {
          compMap[rid] = compMap[rid]!.copyWith(hidden: true);
          changed = true;
        }
      }
    }
    if (updatedCompsRaw.isNotEmpty ||
        addCompsRaw.isNotEmpty ||
        removeIds.isNotEmpty) {
      spec = spec.copyWith(components: compMap.values.toList());
    }

    if (!changed) {
      final hasPrefs =
          (patchJson['preference_updates'] as Map?)?.isNotEmpty ?? false;
      if (!hasPrefs) {
        return const PatchOutcome(
          effectiveChange: false,
          summary: 'AI returned no effective specification change.',
        );
      }
      return PatchOutcome(effectiveChange: true, summary: summary);
    }

    spec = spec.copyWith(revisionNumber: spec.revisionNumber + 1);
    await applySpecRevision(
      workspaceId: workspaceId,
      nextSpec: spec,
      summary: summary,
      commentScopeType: scopeType,
      commentScopeId: scopeId,
      commentText: commentText,
      commentPersistent: persistent,
    );
    return PatchOutcome(effectiveChange: true, summary: summary);
  }

  /// Core offline ingestion pipeline: hash -> dedup -> rules -> local extract -> validate -> commit.
  Future<IngestOutcome> ingestText({
    required String text,
    String sourceKind = 'text',
    String? titleHint,
    String language = 'en',
    String? preferredWorkspaceId,
    bool isSample = false,
  }) async {
    final hash = LocalExtractor.contentHash(text);
    final existingSource = await (_db.select(
      _db.sources,
    )..where((t) => t.contentHash.equals(hash))).getSingleOrNull();
    if (existingSource != null) {
      final ws = await (_db.select(_db.workspaces)..limit(1)).getSingleOrNull();
      return IngestOutcome(
        duplicate: true,
        operation: 'IGNORE',
        workspaceId: ws?.id ?? '',
        title: existingSource.title,
        summary:
            'Exact duplicate detected — skipped creating duplicate records.',
        recordCount: 0,
      );
    }

    final existingWsRows = await (_db.select(
      _db.workspaces,
    )..where((t) => t.isArchived.equals(false))).get();
    final existingMatches = existingWsRows.map((w) {
      final spec = AnythingSpec.fromJson(
        jsonDecode(w.specJson) as Map<String, dynamic>,
      );
      return ExistingAppMatch(
        workspaceId: w.id,
        title: w.title,
        domainSignature: w.domainSignature,
        collectionIds: spec.collections.map((c) => c.id).toList(),
      );
    }).toList();

    final sourceId = 'src_${_uuid.v4().substring(0, 8)}';
    final extracted = LocalExtractor.extract(
      sourceId: sourceId,
      text: text,
      sourceKind: sourceKind,
      language: language,
      existing: existingMatches,
      preferredWorkspaceId: preferredWorkspaceId,
    );

    final activeRules = await (_db.select(
      _db.rules,
    )..where((t) => t.isEnabled.equals(true))).get();
    final ruleMatch = RuleEngine.evaluateIngest(
      rules: activeRules
          .map(
            (r) => AutomationRule(
              id: r.id,
              name: r.name,
              trigger: r.trigger,
              conditions: Map<String, dynamic>.from(
                jsonDecode(r.conditionsJson) as Map,
              ),
              targetWorkspaceId: r.targetWorkspaceId,
              isEnabled: r.isEnabled,
            ),
          )
          .toList(),
      domainSignature: extracted.domainSignature,
      sourceKind: sourceKind,
      text: text,
    );

    final effectiveTargetId =
        ruleMatch?.targetWorkspaceId ?? extracted.targetWorkspaceId;
    final existingTarget = await (_db.select(
      _db.workspaces,
    )..where((t) => t.id.equals(effectiveTargetId))).getSingleOrNull();

    final now = DateTime.now().toUtc();
    return _db.transaction(() async {
      await _db
          .into(_db.sources)
          .insert(
            SourcesCompanion.insert(
              id: sourceId,
              kind: sourceKind,
              contentHash: hash,
              title:
                  titleHint ??
                  (extracted.spec?.title ?? existingTarget?.title ?? 'Capture'),
              rawText: Value(text),
              detectedLanguage: Value(language),
              isSample: Value(isSample),
              createdAt: now,
            ),
          );
      await _insertChunks(sourceId, text, now);

      String finalWsId;
      String finalTitle;
      String op = extracted.operation;

      if (existingTarget != null && (op == 'APPEND' || ruleMatch != null)) {
        finalWsId = existingTarget.id;
        finalTitle = existingTarget.title;
        final currentSpec = AnythingSpec.fromJson(
          jsonDecode(existingTarget.specJson) as Map<String, dynamic>,
        );
        final evolvedSpec = validateAnythingSpec(
          currentSpec.copyWith(
            sourceIds: [...currentSpec.sourceIds, sourceId],
            revisionNumber: currentSpec.revisionNumber + 1,
          ),
        );
        await (_db.update(
          _db.workspaces,
        )..where((t) => t.id.equals(finalWsId))).write(
          WorkspacesCompanion(
            specJson: Value(jsonEncode(evolvedSpec.toJson())),
            specVersion: Value(evolvedSpec.revisionNumber),
            updatedAt: Value(now),
          ),
        );
        op = 'APPEND';
      } else {
        final spec = validateAnythingSpec(extracted.spec!);
        finalWsId = spec.workspaceId;
        finalTitle = spec.title;
        await _db
            .into(_db.workspaces)
            .insert(
              WorkspacesCompanion.insert(
                id: finalWsId,
                appDefinitionId: Value(spec.appDefinitionId),
                domainSignature: spec.domainSignature,
                title: spec.title,
                description: Value(spec.description),
                icon: Value(spec.icon),
                specJson: jsonEncode(spec.toJson()),
                specVersion: Value(spec.revisionNumber),
                isSample: Value(isSample),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _db
            .into(_db.revisions)
            .insert(
              RevisionsCompanion.insert(
                id: 'rev_${_uuid.v4().substring(0, 8)}',
                scopeType: 'workspace',
                scopeId: finalWsId,
                summary: 'Initial workspace generated',
                beforeSpecJson: jsonEncode(spec.toJson()),
                afterSpecJson: jsonEncode(spec.toJson()),
                canUndo: const Value(false),
                createdAt: now,
              ),
            );
      }

      for (final row in extracted.records) {
        await _db
            .into(_db.appRecords)
            .insert(
              AppRecordsCompanion.insert(
                id: 'rec_${_uuid.v4().substring(0, 8)}',
                workspaceId: finalWsId,
                collectionId: row.collectionId,
                dataJson: jsonEncode(row.data),
                sourceId: Value(sourceId),
                sourceLocator: Value(row.sourceLocator),
                confidence: Value(row.confidence),
                isSample: Value(isSample),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      return IngestOutcome(
        duplicate: false,
        operation: op,
        workspaceId: finalWsId,
        title: finalTitle,
        summary: extracted.summary,
        recordCount: extracted.records.length,
      );
    });
  }

  Future<void> addManualRecord({
    required String workspaceId,
    required String collectionId,
    required Map<String, dynamic> data,
  }) async {
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await _db
          .into(_db.appRecords)
          .insert(
            AppRecordsCompanion.insert(
              id: 'rec_${_uuid.v4().substring(0, 8)}',
              workspaceId: workspaceId,
              collectionId: collectionId,
              dataJson: jsonEncode(data),
              sourceLocator: const Value('manual'),
              manuallyEdited: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await (_db.update(_db.workspaces)..where((t) => t.id.equals(workspaceId)))
          .write(WorkspacesCompanion(updatedAt: Value(now)));
    });
  }

  Future<void> updateRecord({
    required String recordId,
    required Map<String, dynamic> data,
  }) async {
    final now = DateTime.now().toUtc();
    await (_db.update(
      _db.appRecords,
    )..where((t) => t.id.equals(recordId))).write(
      AppRecordsCompanion(
        dataJson: Value(jsonEncode(data)),
        manuallyEdited: const Value(true),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> archiveRecord(String recordId) async {
    await (_db.update(
      _db.appRecords,
    )..where((t) => t.id.equals(recordId))).write(
      AppRecordsCompanion(
        isArchived: const Value(true),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  Future<void> applySpecRevision({
    required String workspaceId,
    required AnythingSpec nextSpec,
    required String summary,
    String? commentScopeType,
    String? commentScopeId,
    String? commentText,
    bool commentPersistent = false,
  }) async {
    final validated = validateAnythingSpec(nextSpec);
    final current = await (_db.select(
      _db.workspaces,
    )..where((t) => t.id.equals(workspaceId))).getSingle();
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await _db
          .into(_db.revisions)
          .insert(
            RevisionsCompanion.insert(
              id: 'rev_${_uuid.v4().substring(0, 8)}',
              scopeType: 'workspace',
              scopeId: workspaceId,
              summary: summary,
              beforeSpecJson: current.specJson,
              afterSpecJson: jsonEncode(validated.toJson()),
              canUndo: const Value(true),
              createdAt: now,
            ),
          );
      await (_db.update(
        _db.workspaces,
      )..where((t) => t.id.equals(workspaceId))).write(
        WorkspacesCompanion(
          title: Value(validated.title),
          specJson: Value(jsonEncode(validated.toJson())),
          specVersion: Value(validated.revisionNumber),
          updatedAt: Value(now),
        ),
      );
      if (commentText != null && commentText.isNotEmpty) {
        await _db
            .into(_db.comments)
            .insert(
              CommentsCompanion.insert(
                id: 'cmt_${_uuid.v4().substring(0, 8)}',
                scopeType: commentScopeType ?? 'workspace',
                scopeId: commentScopeId ?? workspaceId,
                commentText: commentText,
                isPersistent: Value(commentPersistent),
                summary: Value(summary),
                createdAt: now,
              ),
            );
      }
    });
  }

  Future<bool> undoLastRevision(String workspaceId) async {
    final latest =
        await (_db.select(_db.revisions)
              ..where(
                (t) => t.scopeId.equals(workspaceId) & t.canUndo.equals(true),
              )
              ..orderBy([
                (t) => OrderingTerm(
                  expression: t.createdAt,
                  mode: OrderingMode.desc,
                ),
                // Deterministic LIFO tie-breaker when multiple revisions happen in the same ms.
                (t) => OrderingTerm(
                  expression: const CustomExpression<int>('rowid'),
                  mode: OrderingMode.desc,
                ),
              ])
              ..limit(1))
            .getSingleOrNull();
    if (latest == null) {
      return false;
    }
    final restored = AnythingSpec.fromJson(
      jsonDecode(latest.beforeSpecJson) as Map<String, dynamic>,
    );
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await (_db.update(
        _db.workspaces,
      )..where((t) => t.id.equals(workspaceId))).write(
        WorkspacesCompanion(
          title: Value(restored.title),
          specJson: Value(latest.beforeSpecJson),
          specVersion: Value(restored.revisionNumber),
          updatedAt: Value(now),
        ),
      );
      await (_db.update(_db.revisions)..where((t) => t.id.equals(latest.id)))
          .write(const RevisionsCompanion(canUndo: Value(false)));
    });
    return true;
  }

  Future<void> renameWorkspace(String workspaceId, String title) async {
    final row = await (_db.select(
      _db.workspaces,
    )..where((t) => t.id.equals(workspaceId))).getSingle();
    final spec = AnythingSpec.fromJson(
      jsonDecode(row.specJson) as Map<String, dynamic>,
    );
    await applySpecRevision(
      workspaceId: workspaceId,
      nextSpec: spec.copyWith(
        title: title.trim(),
        revisionNumber: spec.revisionNumber + 1,
      ),
      summary: 'Renamed to "${title.trim()}"',
    );
  }

  Future<void> togglePinWorkspace(String workspaceId, bool pinned) async {
    await (_db.update(_db.workspaces)..where((t) => t.id.equals(workspaceId)))
        .write(WorkspacesCompanion(isPinned: Value(pinned)));
  }

  Future<void> archiveWorkspace(String workspaceId, bool archived) async {
    await (_db.update(_db.workspaces)..where((t) => t.id.equals(workspaceId)))
        .write(WorkspacesCompanion(isArchived: Value(archived)));
  }

  Future<void> deleteWorkspace(String workspaceId) async {
    await _db.transaction(() async {
      await (_db.delete(
        _db.appRecords,
      )..where((t) => t.workspaceId.equals(workspaceId))).go();
      await (_db.delete(
        _db.entities,
      )..where((t) => t.workspaceId.equals(workspaceId))).go();
      await (_db.delete(
        _db.revisions,
      )..where((t) => t.scopeId.equals(workspaceId))).go();
      await (_db.delete(
        _db.workspaces,
      )..where((t) => t.id.equals(workspaceId))).go();
    });
  }

  Future<void> mergeWorkspaces({
    required String sourceWorkspaceId,
    required String targetWorkspaceId,
  }) async {
    if (sourceWorkspaceId == targetWorkspaceId) {
      return;
    }
    final srcRow = await (_db.select(
      _db.workspaces,
    )..where((t) => t.id.equals(sourceWorkspaceId))).getSingle();
    final tgtRow = await (_db.select(
      _db.workspaces,
    )..where((t) => t.id.equals(targetWorkspaceId))).getSingle();
    final tgtSpec = AnythingSpec.fromJson(
      jsonDecode(tgtRow.specJson) as Map<String, dynamic>,
    );
    final targetColId = tgtSpec.collections.first.id;
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await (_db.update(
        _db.appRecords,
      )..where((t) => t.workspaceId.equals(sourceWorkspaceId))).write(
        AppRecordsCompanion(
          workspaceId: Value(targetWorkspaceId),
          collectionId: Value(targetColId),
          updatedAt: Value(now),
        ),
      );
      await _db
          .into(_db.relations)
          .insert(
            RelationsCompanion.insert(
              id: 'rel_${_uuid.v4().substring(0, 8)}',
              fromType: 'workspace',
              fromId: sourceWorkspaceId,
              toType: 'workspace',
              toId: targetWorkspaceId,
              relationType: 'merged_into',
              createdAt: now,
            ),
          );
      await (_db.update(_db.workspaces)
            ..where((t) => t.id.equals(sourceWorkspaceId)))
          .write(const WorkspacesCompanion(isArchived: Value(true)));
      await (_db.update(
        _db.workspaces,
      )..where((t) => t.id.equals(targetWorkspaceId))).write(
        WorkspacesCompanion(
          description: Value(
            '${tgtRow.description} (Merged with ${srcRow.title})'.trim(),
          ),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<void> removeAllSampleData() async {
    await _db.transaction(() async {
      await (_db.delete(
        _db.appRecords,
      )..where((t) => t.isSample.equals(true))).go();
      await (_db.delete(
        _db.workspaces,
      )..where((t) => t.isSample.equals(true))).go();
      await (_db.delete(
        _db.sources,
      )..where((t) => t.isSample.equals(true))).go();
    });
  }

  Future<void> linkWorkspaces(
    String fromWsId,
    String toWsId,
    String relationType,
  ) async {
    await _db
        .into(_db.relations)
        .insert(
          RelationsCompanion.insert(
            id: 'rel_${_uuid.v4().substring(0, 8)}',
            fromType: 'workspace',
            fromId: fromWsId,
            toType: 'workspace',
            toId: toWsId,
            relationType: relationType,
            createdAt: DateTime.now().toUtc(),
          ),
        );
  }

  Future<void> _insertChunks(String sourceId, String text, DateTime now) async {
    final blocks = text
        .split(RegExp(r'\r?\n\r?\n+'))
        .map((b) => b.trim())
        .where((b) => b.isNotEmpty)
        .toList();
    for (var i = 0; i < blocks.length && i < 20; i++) {
      await _db
          .into(_db.documentChunks)
          .insert(
            DocumentChunksCompanion.insert(
              id: 'chk_${_uuid.v4().substring(0, 8)}',
              sourceId: sourceId,
              chunkIndex: i,
              locator: Value('block:${i + 1}'),
              chunkText: blocks[i],
              createdAt: now,
            ),
          );
    }
  }

  Future<void> _upsertEntitiesAndRelations({
    required String workspaceId,
    required String sourceId,
    required List<Map<String, dynamic>> entities,
    required List<Map<String, dynamic>> relations,
    required DateTime now,
  }) async {
    final existing = await (_db.select(
      _db.entities,
    )..where((t) => t.workspaceId.equals(workspaceId))).get();
    final nameToId = <String, String>{};
    for (final e in existing) {
      nameToId[e.canonicalName.toLowerCase()] = e.id;
      for (final a in (jsonDecode(e.aliasesJson) as List<dynamic>)) {
        nameToId[a.toString().toLowerCase()] = e.id;
      }
    }

    for (final e in entities) {
      final name = e['name']?.toString().trim() ?? '';
      if (name.isEmpty) {
        continue;
      }
      final conf = (e['confidence'] as num?)?.toDouble() ?? 0.85;
      final existingId = nameToId[name.toLowerCase()];
      if (existingId != null && conf >= 0.75) {
        continue;
      }
      final id = 'ent_${_uuid.v4().substring(0, 8)}';
      await _db
          .into(_db.entities)
          .insert(
            EntitiesCompanion.insert(
              id: id,
              workspaceId: workspaceId,
              canonicalName: name,
              entityType: Value(e['entity_type']?.toString() ?? 'concept'),
              aliasesJson: Value(
                jsonEncode((e['aliases'] as List<dynamic>? ?? const [])),
              ),
              attributesJson: Value(
                jsonEncode(
                  Map<String, dynamic>.from(
                    e['attributes'] as Map? ?? const {},
                  ),
                ),
              ),
              sourceId: Value(sourceId),
              confidence: Value(conf),
              createdAt: now,
            ),
          );
      nameToId[name.toLowerCase()] = id;
    }

    for (final rel in relations) {
      final fromId = nameToId[rel['from_name']?.toString().toLowerCase() ?? ''];
      final toId = nameToId[rel['to_name']?.toString().toLowerCase() ?? ''];
      final conf = (rel['confidence'] as num?)?.toDouble() ?? 0.8;
      if (fromId == null || toId == null || conf < 0.6) {
        continue;
      }
      await _db
          .into(_db.relations)
          .insert(
            RelationsCompanion.insert(
              id: 'rel_${_uuid.v4().substring(0, 8)}',
              fromType: 'entity',
              fromId: fromId,
              toType: 'entity',
              toId: toId,
              relationType: rel['relation_type']?.toString() ?? 'related_to',
              confidence: Value(conf),
              createdAt: now,
            ),
          );
    }
  }

  DecodedWorkspace _decodeWorkspace(Workspace row) => DecodedWorkspace(
    id: row.id,
    parentId: row.parentId,
    domainSignature: row.domainSignature,
    title: row.title,
    description: row.description,
    icon: row.icon,
    isPinned: row.isPinned,
    isArchived: row.isArchived,
    isSample: row.isSample,
    spec: AnythingSpec.fromJson(
      jsonDecode(row.specJson) as Map<String, dynamic>,
    ),
    updatedAt: row.updatedAt,
  );

  DecodedRecord _decodeRecord(AppRecord row) => DecodedRecord(
    id: row.id,
    workspaceId: row.workspaceId,
    collectionId: row.collectionId,
    data: Map<String, dynamic>.from(jsonDecode(row.dataJson) as Map),
    sourceId: row.sourceId,
    sourceLocator: row.sourceLocator,
    manuallyEdited: row.manuallyEdited,
    isSample: row.isSample,
    updatedAt: row.updatedAt,
  );
}
