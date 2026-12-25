import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../domain/retrieval/hybrid_retriever.dart';
import '../../l10n/app_localizations.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _ctrl = TextEditingController();
  List<RetrievalResult> _results = const [];
  bool _searched = false;

  Future<void> _runSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _results = const [];
        _searched = false;
      });
      return;
    }
    final repo = ref.read(repositoryProvider);
    final workspaces = ref.read(workspacesStreamProvider).value ?? const [];
    final wsTitleMap = {for (final w in workspaces) w.id: w.title};
    final allRecords = await repo.getAllRecords();

    final candidates = [
      for (final w in workspaces)
        RetrievalCandidate(
          id: w.id,
          workspaceId: w.id,
          title: w.title,
          text: '${w.description} ${w.domainSignature}',
          updatedAtMs: w.updatedAt.millisecondsSinceEpoch,
        ),
      for (final r in allRecords)
        RetrievalCandidate(
          id: r.id,
          workspaceId: r.workspaceId,
          title: wsTitleMap[r.workspaceId] ?? r.collectionId,
          text: r.data.entries.map((e) => '${e.key}: ${e.value}').join(' · '),
          updatedAtMs: r.updatedAt.millisecondsSinceEpoch,
        ),
    ];

    final hits = HybridRetriever.search(query: trimmed, candidates: candidates);
    if (mounted) {
      setState(() {
        _results = hits;
        _searched = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final savedAsync = ref.watch(savedSearchesProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.navSearch,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (_ctrl.text.trim().isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined, size: 18),
              label: Text(l10n.saveSearchView),
              onPressed: () async {
                await ref.read(repositoryProvider).saveSearchQuery(_ctrl.text);
                ref.invalidate(savedSearchesProvider);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Saved search view.')),
                  );
                }
              },
            ),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.symmetric(horizontal: prefs.contentPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _ctrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: l10n.searchHint,
                suffixIcon: _ctrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _ctrl.clear();
                          _runSearch('');
                        },
                      )
                    : null,
              ),
              onChanged: _runSearch,
            ),
            const SizedBox(height: 10),
            savedAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (saved) => saved.isEmpty
                  ? const SizedBox.shrink()
                  : Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final q in saved)
                          ActionChip(
                            label: Text(q),
                            onPressed: () {
                              _ctrl.text = q;
                              _runSearch(q);
                            },
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: !_searched
                  ? Center(
                      child: Text(
                        'Search across all workspaces & records locally (₹0.00).',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : _results.isEmpty
                  ? Center(child: Text(l10n.noResults))
                  : ListView.separated(
                      itemCount: _results.length,
                      separatorBuilder: (_, _) =>
                          SizedBox(height: prefs.itemSpacing),
                      itemBuilder: (_, i) {
                        final hit = _results[i];
                        return Card(
                          child: ListTile(
                            title: Text(
                              hit.candidate.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              hit.candidate.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Chip(
                              label: Text(hit.matchKind),
                              visualDensity: VisualDensity.compact,
                            ),
                            onTap: () => context.push(
                              '/workspace/${hit.candidate.workspaceId}',
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
