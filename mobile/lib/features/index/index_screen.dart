import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../data/repositories/anything_repository.dart';
import '../../l10n/app_localizations.dart';

class IndexScreen extends ConsumerStatefulWidget {
  const IndexScreen({super.key});

  @override
  ConsumerState<IndexScreen> createState() => _IndexScreenState();
}

class _IndexScreenState extends ConsumerState<IndexScreen> {
  String _filter = '';
  String _sortBy = 'updated'; // updated | title

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final wsAsync = ref.watch(workspacesStreamProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.navIndex,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.sort),
            tooltip: 'Sort',
            onSelected: (v) => setState(() => _sortBy = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'updated', child: Text('Recently updated')),
              PopupMenuItem(value: 'title', child: Text('Alphabetical')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              prefs.contentPadding,
              0,
              prefs.contentPadding,
              10,
            ),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.filter_list),
                hintText: l10n.searchHint,
              ),
              onChanged: (v) =>
                  setState(() => _filter = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: wsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Error: $err')),
              data: (all) {
                var filtered = all
                    .where(
                      (w) =>
                          _filter.isEmpty ||
                          w.title.toLowerCase().contains(_filter) ||
                          w.domainSignature.toLowerCase().contains(_filter),
                    )
                    .toList();
                if (_sortBy == 'title') {
                  filtered.sort(
                    (a, b) =>
                        a.title.toLowerCase().compareTo(b.title.toLowerCase()),
                  );
                }
                if (filtered.isEmpty) {
                  return Center(child: Text(l10n.noResults));
                }

                // Self-organizing groups by domain archetype.
                final groups = <String, List<DecodedWorkspace>>{};
                for (final ws in filtered) {
                  final label = _groupTitle(ws.domainSignature);
                  groups.putIfAbsent(label, () => []).add(ws);
                }

                return ListView(
                  padding: EdgeInsets.symmetric(
                    horizontal: prefs.contentPadding,
                  ),
                  children: [
                    for (final entry in groups.entries)
                      Card(
                        margin: EdgeInsets.only(bottom: prefs.itemSpacing),
                        child: ExpansionTile(
                          initiallyExpanded: true,
                          shape: const Border(),
                          title: Text(
                            '${entry.key} (${entry.value.length})',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          children: [
                            for (final ws in entry.value)
                              ListTile(
                                leading: Icon(
                                  ws.isPinned
                                      ? Icons.push_pin
                                      : Icons.folder_outlined,
                                  color: theme.colorScheme.primary,
                                ),
                                title: Text(ws.title),
                                subtitle: Text(
                                  ws.spec.collections
                                      .map((c) => c.name)
                                      .join(', '),
                                ),
                                trailing: PopupMenuButton<String>(
                                  onSelected: (op) =>
                                      _handleWorkspaceOp(context, ws, all, op),
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'pin',
                                      child: Text(
                                        ws.isPinned
                                            ? l10n.menuUnpin
                                            : l10n.menuPin,
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'rename',
                                      child: Text('Rename'),
                                    ),
                                    if (all.length >= 2)
                                      const PopupMenuItem(
                                        value: 'merge',
                                        child: Text('Merge into…'),
                                      ),
                                    const PopupMenuItem(
                                      value: 'archive',
                                      child: Text('Archive'),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(
                                        l10n.delete,
                                        style: TextStyle(
                                          color: theme.colorScheme.error,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                onTap: () =>
                                    context.push('/workspace/${ws.id}'),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 80),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleWorkspaceOp(
    BuildContext context,
    DecodedWorkspace ws,
    List<DecodedWorkspace> all,
    String op,
  ) async {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(repositoryProvider);
    switch (op) {
      case 'pin':
        await repo.togglePinWorkspace(ws.id, !ws.isPinned);
      case 'rename':
        final ctrl = TextEditingController(text: ws.title);
        final next = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Rename workspace'),
            content: TextField(controller: ctrl, autofocus: true),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text),
                child: Text(l10n.save),
              ),
            ],
          ),
        );
        if (next != null && next.trim().isNotEmpty) {
          await repo.renameWorkspace(ws.id, next);
        }
      case 'merge':
        final others = all.where((o) => o.id != ws.id).toList();
        final target = await showDialog<DecodedWorkspace>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Merge "${ws.title}" into…'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Preview: All records will move into the chosen workspace and this one will be archived.',
                ),
                const SizedBox(height: 10),
                for (final o in others)
                  ListTile(
                    title: Text(o.title),
                    subtitle: Text(o.domainSignature),
                    onTap: () => Navigator.pop(ctx, o),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
            ],
          ),
        );
        if (target != null) {
          await repo.mergeWorkspaces(
            sourceWorkspaceId: ws.id,
            targetWorkspaceId: target.id,
          );
        }
      case 'archive':
        await repo.archiveWorkspace(ws.id, true);
      case 'delete':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.confirmDeleteTitle),
            content: Text(l10n.confirmDeleteBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.delete),
              ),
            ],
          ),
        );
        if (confirm == true) await repo.deleteWorkspace(ws.id);
    }
  }

  String _groupTitle(String signature) => switch (signature) {
    'expense_tracker' => 'Finance & Expenses',
    'ledger_register' => 'Business & Ledgers',
    'weekly_schedule' => 'Schedules & Timetables',
    'exam_syllabus' || 'checklist' => 'Study & Checklists',
    _ when signature.startsWith('table_') => 'Structured Tables',
    _ => 'Notes & General',
  };
}
