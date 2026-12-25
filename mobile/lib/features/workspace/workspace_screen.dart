import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/theme/theme_preferences.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/anything_repository.dart';
import '../../domain/calculator.dart';
import '../../domain/comments/local_comment_patcher.dart';
import '../../domain/spec/anything_spec.dart';
import '../../l10n/app_localizations.dart';
import '../../rendering/a2ui/anything_a2ui_view.dart';
import '../../rendering/a2ui/anything_surface_scope.dart';
import '../../services/backend_client.dart';
import '../../services/export_service.dart';
import '../../services/local_extractor.dart';

class WorkspaceScreen extends ConsumerWidget {
  const WorkspaceScreen({super.key, required this.workspaceId});

  final String workspaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final wsAsync = ref.watch(workspaceStreamProvider(workspaceId));
    final recAsync = ref.watch(recordsStreamProvider(workspaceId));
    final revAsync = ref.watch(revisionsStreamProvider(workspaceId));
    final allWs =
        ref.watch(workspacesStreamProvider).value ?? const <DecodedWorkspace>[];

    return wsAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (err, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Error: $err')),
      ),
      data: (ws) {
        if (ws == null) {
          return Scaffold(
            appBar: AppBar(title: Text(l10n.appTitle)),
            body: Center(child: Text(l10n.noResults)),
          );
        }
        final records = recAsync.value ?? const <DecodedRecord>[];
        final revisions = revAsync.value ?? const <Revision>[];
        final hasUndo = revisions.any((r) => r.canUndo);
        final timetableWs = allWs
            .where(
              (w) => w.domainSignature == 'weekly_schedule' && w.id != ws.id,
            )
            .firstOrNull;
        final canFindStudySlots =
            ws.domainSignature == 'exam_syllabus' && timetableWs != null;

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Flexible(
                  child: Text(ws.title, overflow: TextOverflow.ellipsis),
                ),
                if (ws.isSample) ...[
                  const SizedBox(width: 8),
                  Chip(
                    label: Text(l10n.sampleBadge),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ],
            ),
            actions: [
              if (hasUndo)
                IconButton(
                  tooltip: l10n.undo,
                  icon: const Icon(Icons.undo),
                  onPressed: () async {
                    final ok = await ref
                        .read(repositoryProvider)
                        .undoLastRevision(ws.id);
                    if (ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Restored previous workspace version.'),
                        ),
                      );
                    }
                  },
                ),
              IconButton(
                tooltip: 'Reinterpret with AI',
                icon: const Icon(Icons.auto_fix_high_outlined),
                onPressed: () => _reinterpretWithAi(context, ref, ws),
              ),
              IconButton(
                tooltip: 'Revision history',
                icon: const Icon(Icons.history),
                onPressed: () =>
                    _showRevisionsSheet(context, ref, ws, revisions),
              ),
              IconButton(
                tooltip: 'Export CSV / JSON',
                icon: const Icon(Icons.download_outlined),
                onPressed: () => _showExportSheet(context, ws, records),
              ),
              IconButton(
                tooltip: l10n.menuComment,
                icon: const Icon(Icons.tune),
                onPressed: () => _showCommentSheet(
                  context,
                  ref,
                  ws: ws,
                  records: records,
                  scopeType: 'workspace',
                  scopeId: ws.id,
                  scopeLabel: ws.title,
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: EdgeInsets.all(prefs.contentPadding),
              children: [
                if (ws.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      ws.description,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                AnythingA2uiView(
                  spec: ws.spec,
                  records: records,
                  prefs: prefs,
                  l10n: l10n,
                  hasUndo: hasUndo,
                  onEditRecord: (rec, col) =>
                      _showRecordEditor(context, ref, ws, col, existing: rec),
                  onAddRecord: (col) =>
                      _showRecordEditor(context, ref, ws, col),
                  onArchiveRecord: (rec) async {
                    await ref.read(repositoryProvider).archiveRecord(rec.id);
                  },
                  onToggleCheck: (rec, val) async {
                    final next = Map<String, dynamic>.from(rec.data)
                      ..['done'] = val;
                    await ref
                        .read(repositoryProvider)
                        .updateRecord(recordId: rec.id, data: next);
                  },
                  onFindStudySlots: canFindStudySlots
                      ? () =>
                            _showStudySlotsSheet(context, ref, timetableWs, ws)
                      : null,
                  onComponentMenuAction: (comp, action) =>
                      _handleComponentAction(
                        context,
                        ref,
                        ws,
                        records,
                        comp,
                        action,
                      ),
                ),
                const SizedBox(height: 80),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleComponentAction(
    BuildContext context,
    WidgetRef ref,
    DecodedWorkspace ws,
    List<DecodedRecord> records,
    ComponentSpec comp,
    ComponentMenuAction action,
  ) async {
    final repo = ref.read(repositoryProvider);
    switch (action) {
      case ComponentMenuAction.comment:
        await _showCommentSheet(
          context,
          ref,
          ws: ws,
          records: records,
          scopeType: 'component',
          scopeId: comp.id,
          scopeLabel: comp.title ?? comp.type,
        );
      case ComponentMenuAction.addRecord:
        final col = comp.collectionId != null
            ? ws.spec.collectionById(comp.collectionId!)
            : ws.spec.collections.first;
        if (col != null) {
          await _showRecordEditor(context, ref, ws, col);
        }
      case ComponentMenuAction.pinToggle:
        final next = ws.spec.components
            .map((c) => c.id == comp.id ? c.copyWith(pinned: !c.pinned) : c)
            .toList();
        await repo.applySpecRevision(
          workspaceId: ws.id,
          nextSpec: ws.spec.copyWith(
            revisionNumber: ws.spec.revisionNumber + 1,
            components: next,
          ),
          summary: comp.pinned ? 'Unpinned ${comp.id}' : 'Pinned ${comp.id}',
        );
      case ComponentMenuAction.changeViz:
        await _showVizPicker(context, ref, ws, comp);
      case ComponentMenuAction.viewSource:
        await _showSourceSheet(context, ref, ws);
      case ComponentMenuAction.undo:
        await repo.undoLastRevision(ws.id);
      case ComponentMenuAction.remove:
        final next = ws.spec.components
            .map((c) => c.id == comp.id ? c.copyWith(hidden: true) : c)
            .toList();
        await repo.applySpecRevision(
          workspaceId: ws.id,
          nextSpec: ws.spec.copyWith(
            revisionNumber: ws.spec.revisionNumber + 1,
            components: next,
          ),
          summary: 'Hidden ${comp.id}',
        );
    }
  }

  Future<void> _reinterpretWithAi(
    BuildContext context,
    WidgetRef ref,
    DecodedWorkspace ws,
  ) async {
    final repo = ref.read(repositoryProvider);
    final prefs = ref.read(preferencesProvider);
    final effectiveMode = prefs.aiMode == 'local' ? 'freellmapi' : prefs.aiMode;

    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Analyzing original sources with AI...')),
          ],
        ),
      ),
    ).then((_) => dialogOpen = false);

    void closeDialog() {
      if (dialogOpen && context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
      }
    }

    Future<void> showError(String title, String message) async {
      closeDialog();
      if (!context.mounted) {
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SelectableText(message),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }

    Map<String, dynamic> planJson;
    try {
      var sources = await repo.getSourcesForWorkspace(ws.spec);
      if (sources.isEmpty) {
        final recs = await repo.getRecordsForWorkspace(ws.id);
        final recSourceIds = recs
            .map((r) => r.sourceId)
            .whereType<String>()
            .where((id) => id.isNotEmpty)
            .toSet();
        for (final sid in recSourceIds) {
          final src = await repo.getSourceById(sid);
          if (src != null) {
            sources = [...sources, src];
          }
        }
      }
      final rawText = sources
          .map((s) => s.rawText.trim())
          .where((s) => s.isNotEmpty)
          .join('\n\n---\n\n');
      if (rawText.isEmpty) {
        await showError(
          'No original source text found',
          'Workspace "${ws.title}" has no stored source text '
              '(sourceIds: ${ws.spec.sourceIds.join(', ')}).',
        );
        return;
      }

      final ctxPkg = await repo.buildContextPackage(
        inputText: rawText,
        preferredWorkspaceId: ws.id,
      );
      planJson = await ref.read(backendClientProvider).plan({
        'source_id': sources.first.id,
        'content_hash': LocalExtractor.contentHash(rawText),
        'text': rawText,
        'source_kind': sources.first.kind,
        'language': prefs.languageCode,
        'preferred_workspace_id': ws.id,
        'allow_paid_ai': prefs.allowPaidSarvam,
        'force_ai': true,
        'provider_override': effectiveMode,
        ...ctxPkg,
      });
    } on BackendException catch (e) {
      await showError('Reinterpret failed', e.message);
      return;
    } catch (e) {
      await showError('Reinterpret failed', '$e');
      return;
    }

    closeDialog();
    if (!context.mounted) {
      return;
    }

    final rawSpec = planJson['spec'] as Map<String, dynamic>?;
    if (rawSpec == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            planJson['reasoning_summary']?.toString() ??
                'AI returned no replacement specification.',
          ),
        ),
      );
      return;
    }
    final nextSpec = AnythingSpec.fromJson(rawSpec);
    final recCount = (planJson['records'] as List<dynamic>? ?? const []).length;
    final modelUsed = planJson['model_used']?.toString() ?? effectiveMode;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apply AI Reinterpretation?'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Model: $modelUsed',
                  style: Theme.of(ctx).textTheme.labelMedium,
                ),
                const SizedBox(height: 8),
                Text('Title: ${ws.title} → ${nextSpec.title}'),
                Text(
                  'Collections: ${nextSpec.collections.map((c) => '${c.name} (${c.fields.map((f) => f.label).join(', ')})').join('; ')}',
                ),
                Text('Extracted records: $recCount'),
                Text(
                  'Components: ${nextSpec.components.where((c) => !c.hidden).map((c) => c.type).join(', ')}',
                ),
                const SizedBox(height: 10),
                Text(
                  'Original sources and manually edited records are preserved. '
                  'The previous structure is saved in Revision History for undo.',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply preview'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }

    final out = await repo.reinterpretWorkspace(
      workspaceId: ws.id,
      planJson: planJson,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${out.summary} [$modelUsed]')));
    }
  }

  Future<void> _showRevisionsSheet(
    BuildContext context,
    WidgetRef ref,
    DecodedWorkspace ws,
    List<Revision> revisions,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Revision History (${revisions.length})',
              style: Theme.of(ctx).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final rev in revisions)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  rev.canUndo ? Icons.restore : Icons.check_circle_outline,
                ),
                title: Text(rev.summary),
                subtitle: Text(
                  rev.createdAt.toLocal().toString().substring(0, 19),
                ),
                trailing: rev.canUndo && rev == revisions.first
                    ? TextButton(
                        onPressed: () async {
                          await ref
                              .read(repositoryProvider)
                              .undoLastRevision(ws.id);
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }
                        },
                        child: const Text('Undo'),
                      )
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showVizPicker(
    BuildContext context,
    WidgetRef ref,
    DecodedWorkspace ws,
    ComponentSpec comp,
  ) async {
    const options = [
      ('BarChart', 'Bar chart', Icons.bar_chart),
      ('PieChart', 'Pie chart', Icons.pie_chart_outline),
      ('LineChart', 'Line chart', Icons.show_chart),
      ('EditableTable', 'Editable table', Icons.table_chart_outlined),
      ('SearchableList', 'List view', Icons.view_list_outlined),
      ('RecordDetail', 'Record detail', Icons.article_outlined),
      ('Checklist', 'Checklist', Icons.checklist),
    ];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (type, label, icon) in options)
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                trailing: comp.type == type ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, type),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || chosen == comp.type) {
      return;
    }
    final next = ws.spec.components
        .map((c) => c.id == comp.id ? c.copyWith(type: chosen) : c)
        .toList();
    await ref
        .read(repositoryProvider)
        .applySpecRevision(
          workspaceId: ws.id,
          nextSpec: ws.spec.copyWith(
            revisionNumber: ws.spec.revisionNumber + 1,
            components: next,
          ),
          summary: 'Changed ${comp.id} to $chosen',
        );
  }

  Future<void> _showCommentSheet(
    BuildContext context,
    WidgetRef ref, {
    required DecodedWorkspace ws,
    required List<DecodedRecord> records,
    required String scopeType,
    required String scopeId,
    required String scopeLabel,
  }) async {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.read(preferencesProvider);
    final ctrl = TextEditingController();
    var persistent = false;

    final result = await showModalBottomSheet<(String, bool)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            MediaQuery.viewInsetsOf(ctx).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${l10n.menuComment} · $scopeLabel',
                      style: Theme.of(ctx).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      prefs.aiMode.toUpperCase(),
                      style: Theme.of(ctx).textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText:
                      'e.g. "Sort by lowest value and highlight the best in green", '
                      '"Convert to table", "Rename to ..."',
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Save as persistent preference'),
                value: persistent,
                onChanged: (v) => setModalState(() => persistent = v),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(ctx, (ctrl.text.trim(), persistent)),
                child: const Text('Apply targeted update'),
              ),
            ],
          ),
        ),
      ),
    );
    if (result == null || result.$1.isEmpty || !context.mounted) {
      return;
    }
    await _executeComment(
      context,
      ref,
      ws: ws,
      records: records,
      scopeType: scopeType,
      scopeId: scopeId,
      commentText: result.$1,
      persistent: result.$2,
    );
  }

  Future<void> _executeComment(
    BuildContext context,
    WidgetRef ref, {
    required DecodedWorkspace ws,
    required List<DecodedRecord> records,
    required String scopeType,
    required String scopeId,
    required String commentText,
    required bool persistent,
    bool forceLocal = false,
  }) async {
    final currentPrefs = ref.read(preferencesProvider);
    final repo = ref.read(repositoryProvider);

    if (forceLocal || currentPrefs.aiMode == 'local') {
      final patched = LocalCommentPatcher.apply(
        scopeType: scopeType,
        scopeId: scopeId,
        commentText: commentText,
        currentSpec: ws.spec,
        currentPrefs: currentPrefs,
      );
      if (patched.updatedPreferences != null) {
        await ref
            .read(preferencesProvider.notifier)
            .update(patched.updatedPreferences!);
      }
      if (patched.updatedSpec != null) {
        await repo.applySpecRevision(
          workspaceId: ws.id,
          nextSpec: patched.updatedSpec!,
          summary: patched.summary,
          commentScopeType: scopeType,
          commentScopeId: scopeId,
          commentText: commentText,
          commentPersistent: persistent,
        );
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              patched.matched
                  ? patched.summary
                  : 'No change: ${patched.summary}',
            ),
          ),
        );
      }
      return;
    }

    // AI mode: send full component/spec/fields/sample_records context to /v1/comment.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                'Applying comment via ${currentPrefs.aiMode.toUpperCase()}...',
              ),
            ),
          ],
        ),
      ),
    );

    Map<String, dynamic> patchJson;
    try {
      final persistentInstructions = await repo.getPersistentInstructions();
      patchJson = await ref.read(backendClientProvider).comment({
        'scope_type': scopeType,
        'scope_id': scopeId,
        'comment_text': commentText,
        'current_spec': ws.spec.toJson(),
        'available_fields': {
          for (final c in ws.spec.collections)
            c.id: c.fields.map((f) => f.id).toList(),
        },
        'sample_records': records.take(12).map((r) => r.data).toList(),
        'persistent': persistent,
        'persistent_instructions': persistentInstructions,
        'language': currentPrefs.languageCode,
        'allow_paid_ai': currentPrefs.allowPaidSarvam,
        'force_ai': true,
        'provider_override': currentPrefs.aiMode,
      });
    } on BackendException catch (e) {
      if (!context.mounted) {
        return;
      }
      Navigator.pop(context); // Dismiss loading dialog
      await _showCommentErrorDialog(
        context,
        ref,
        ws: ws,
        records: records,
        scopeType: scopeType,
        scopeId: scopeId,
        commentText: commentText,
        persistent: persistent,
        errorMessage: e.message,
      );
      return;
    } catch (e) {
      if (!context.mounted) {
        return;
      }
      Navigator.pop(context);
      await _showCommentErrorDialog(
        context,
        ref,
        ws: ws,
        records: records,
        scopeType: scopeType,
        scopeId: scopeId,
        commentText: commentText,
        persistent: persistent,
        errorMessage: '$e',
      );
      return;
    }

    if (!context.mounted) {
      return;
    }
    Navigator.pop(context); // Dismiss loading dialog

    if (patchJson['requires_confirmation'] == true) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm modification'),
          content: Text(
            patchJson['summary']?.toString() ??
                'This comment requires confirmation before applying.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (ok != true) {
        return;
      }
    }

    // Apply preference updates if returned by AI
    final prefMap = patchJson['preference_updates'] as Map<String, dynamic>?;
    if (prefMap != null && prefMap.isNotEmpty) {
      var nextPrefs = currentPrefs;
      final modeStr = prefMap['mode']?.toString();
      if (modeStr != null) {
        nextPrefs = nextPrefs.copyWith(
          mode: AppThemeChoice.values.firstWhere(
            (e) => e.name == modeStr,
            orElse: () => nextPrefs.mode,
          ),
        );
      }
      if (prefMap['accent_color_hex'] is String) {
        nextPrefs = nextPrefs.copyWith(
          accentColorHex: prefMap['accent_color_hex'] as String,
        );
      }
      final densityStr = prefMap['density']?.toString();
      if (densityStr != null) {
        nextPrefs = nextPrefs.copyWith(
          density: AppDensity.values.firstWhere(
            (e) => e.name == densityStr,
            orElse: () => nextPrefs.density,
          ),
        );
      }
      if (prefMap['font_scale'] is num) {
        nextPrefs = nextPrefs.copyWith(
          fontScale: (prefMap['font_scale'] as num).toDouble().clamp(
            0.85,
            1.35,
          ),
        );
      }
      if (prefMap['language_code'] is String) {
        nextPrefs = nextPrefs.copyWith(
          languageCode: prefMap['language_code'] as String,
        );
      }
      await ref.read(preferencesProvider.notifier).update(nextPrefs);
    }

    final patchOut = await repo.applyCommentPatch(
      workspaceId: ws.id,
      scopeType: scopeType,
      scopeId: scopeId,
      commentText: commentText,
      persistent: persistent,
      patchJson: patchJson,
    );
    final modelUsed =
        patchJson['model_used']?.toString() ?? currentPrefs.aiMode;
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            patchOut.effectiveChange
                ? '${patchOut.summary} [$modelUsed]'
                : 'No change applied: ${patchOut.summary}',
          ),
        ),
      );
    }
  }

  Future<void> _showCommentErrorDialog(
    BuildContext context,
    WidgetRef ref, {
    required DecodedWorkspace ws,
    required List<DecodedRecord> records,
    required String scopeType,
    required String scopeId,
    required String commentText,
    required bool persistent,
    required String errorMessage,
  }) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Comment AI failed'),
        content: Text(
          '$errorMessage\n\nNo modification was reported as applied.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'local'),
            child: const Text('Try local rules'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'retry'),
            child: const Text('Retry with AI'),
          ),
        ],
      ),
    );
    if (!context.mounted) {
      return;
    }
    if (choice == 'retry') {
      await _executeComment(
        context,
        ref,
        ws: ws,
        records: records,
        scopeType: scopeType,
        scopeId: scopeId,
        commentText: commentText,
        persistent: persistent,
      );
    } else if (choice == 'local') {
      await _executeComment(
        context,
        ref,
        ws: ws,
        records: records,
        scopeType: scopeType,
        scopeId: scopeId,
        commentText: commentText,
        persistent: persistent,
        forceLocal: true,
      );
    }
  }

  Future<void> _showRecordEditor(
    BuildContext context,
    WidgetRef ref,
    DecodedWorkspace ws,
    CollectionSpec col, {
    DecodedRecord? existing,
  }) async {
    final l10n = AppLocalizations.of(context);
    final controllers = <String, TextEditingController>{};
    final boolValues = <String, bool>{};
    for (final f in col.fields) {
      if (f.formula != null) {
        continue; // Calculated columns are derived deterministically.
      }
      if (f.type == 'boolean') {
        boolValues[f.id] = existing?.data[f.id] == true;
      } else {
        controllers[f.id] = TextEditingController(
          text: existing?.data[f.id]?.toString() ?? '',
        );
      }
    }

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(existing == null ? l10n.addRecord : l10n.menuEdit),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final f in col.fields)
                    if (f.formula != null)
                      const SizedBox.shrink()
                    else if (f.type == 'boolean')
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(f.label),
                        value: boolValues[f.id] ?? false,
                        onChanged: (v) =>
                            setState(() => boolValues[f.id] = v ?? false),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextField(
                          controller: controllers[f.id],
                          keyboardType:
                              (f.type == 'currency' ||
                                  f.type == 'decimal' ||
                                  f.type == 'integer')
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                              : TextInputType.text,
                          decoration: InputDecoration(
                            labelText: f.unit != null && f.unit!.isNotEmpty
                                ? '${f.label} (${f.unit})'
                                : f.label,
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'archive'),
                child: Text(
                  l10n.delete,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
    if (action == null) {
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (action == 'archive' && existing != null) {
      await repo.archiveRecord(existing.id);
      return;
    }

    final data = <String, dynamic>{};
    for (final f in col.fields) {
      if (f.formula != null) {
        continue;
      }
      if (f.type == 'boolean') {
        data[f.id] = boolValues[f.id] ?? false;
      } else {
        final raw = controllers[f.id]!.text.trim();
        if (raw.isEmpty) {
          data[f.id] = null; // Preserve missing values explicitly as null.
        } else if (f.type == 'integer') {
          data[f.id] = int.tryParse(raw.replaceAll(',', ''));
        } else if (f.type == 'decimal' || f.type == 'currency') {
          data[f.id] = double.tryParse(raw.replaceAll(',', ''));
        } else {
          data[f.id] = raw;
        }
      }
    }
    if (existing == null) {
      await repo.addManualRecord(
        workspaceId: ws.id,
        collectionId: col.id,
        data: data,
      );
    } else {
      await repo.updateRecord(recordId: existing.id, data: data);
    }
  }

  Future<void> _showSourceSheet(
    BuildContext context,
    WidgetRef ref,
    DecodedWorkspace ws,
  ) async {
    final sourceIds = ws.spec.sourceIds;
    final repo = ref.read(repositoryProvider);
    final texts = <String>[];
    for (final sid in sourceIds) {
      final src = await repo.getSourceById(sid);
      if (src != null) {
        texts.add(
          'Source (${src.kind} · ${src.detectedLanguage}):\n${src.rawText}',
        );
      }
    }
    if (!context.mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Original Sources (${sourceIds.length})',
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                if (texts.isEmpty)
                  const Text('Manual entries only.')
                else
                  for (final t in texts) ...[
                    SelectableText(t),
                    const Divider(height: 24),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showExportSheet(
    BuildContext context,
    DecodedWorkspace ws,
    List<DecodedRecord> records,
  ) async {
    final csv = ExportService.toCsv(ws.spec.collections.first, records);
    final jsonText = ExportService.toJson(ws.spec, records);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.table_view),
              title: const Text('Copy CSV'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: csv));
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('CSV copied.')));
              },
            ),
            ListTile(
              leading: const Icon(Icons.data_object),
              title: const Text('Copy JSON (Spec + Records)'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: jsonText));
                Navigator.pop(ctx);
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('JSON copied.')));
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showStudySlotsSheet(
    BuildContext context,
    WidgetRef ref,
    DecodedWorkspace timetableWs,
    DecodedWorkspace syllabusWs,
  ) async {
    final ttRecords =
        ref.read(recordsStreamProvider(timetableWs.id)).value ?? const [];
    final slots = DeterministicCalculator.findAvailableSlots(
      ttRecords.map((r) => r.data).toList(),
    );
    final syllabusRecords =
        ref.read(recordsStreamProvider(syllabusWs.id)).value ?? const [];
    final pendingTopics = syllabusRecords
        .where((r) => r.data['done'] != true)
        .map((r) => r.data['title']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();

    await ref
        .read(repositoryProvider)
        .linkWorkspaces(syllabusWs.id, timetableWs.id, 'study_slots_from');
    if (!context.mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.65,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Suggested Study Schedule',
                style: Theme.of(ctx).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                'Cross-linked "${syllabusWs.title}" with "${timetableWs.title}" (₹0.00 deterministic).',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < slots.length && i < 12; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    child: Text(slots[i].day.substring(0, 2)),
                  ),
                  title: Text(
                    '${slots[i].day} · ${slots[i].startTime}–${slots[i].endTime}',
                  ),
                  subtitle: Text(
                    i < pendingTopics.length
                        ? 'Focus: ${pendingTopics[i]}'
                        : 'Revision / buffer (${slots[i].durationMinutes} min)',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
