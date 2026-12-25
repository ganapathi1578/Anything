import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../data/repositories/anything_repository.dart';
import '../../domain/calculator.dart';
import '../../l10n/app_localizations.dart';
import '../../services/sample_data.dart';
import '../capture/capture_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final wsAsync = ref.watch(workspacesStreamProvider);
    final statusAsync = ref.watch(backendStatusProvider);
    final theme = Theme.of(context);

    final status = statusAsync.value;
    final isLiveAi =
        (status?.freellmapiReady ?? false) && prefs.aiMode == 'freellmapi' ||
        ((status?.liveSarvamEnabled ?? false) &&
            prefs.aiMode == 'sarvam' &&
            prefs.allowPaidSarvam);
    final modeLabel = prefs.aiMode == 'local' || !(status?.reachable ?? false)
        ? l10n.modeLocal
        : status!.displayModeLabel;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.appTitle,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                isLiveAi
                    ? Icons.cloud_done_outlined
                    : Icons.offline_bolt_outlined,
                size: 16,
                color: isLiveAi
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              label: Text(modeLabel),
              onPressed: () => context.go('/settings'),
            ),
          ),
        ],
      ),
      body: wsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) =>
            Center(child: Text('Error loading workspaces: $err')),
        data: (workspaces) {
          if (workspaces.isEmpty) {
            return _EmptyHome(
              onCapture: () async {
                final wsId = await showCaptureSheet(context, ref);
                if (wsId != null && context.mounted) {
                  context.push('/workspace/$wsId');
                }
              },
              onLoadSample: () async {
                final s = kSampleInputs.firstWhere((e) => e.id == 'receipt_1');
                final out = await ref
                    .read(repositoryProvider)
                    .ingestText(
                      text: s.content,
                      sourceKind: s.sourceKind,
                      titleHint: s.title,
                      language: prefs.languageCode,
                      isSample: true,
                    );
                if (context.mounted) {
                  context.push('/workspace/${out.workspaceId}');
                }
              },
            );
          }

          final pinned = workspaces.where((w) => w.isPinned).toList();
          return ListView(
            padding: EdgeInsets.all(prefs.contentPadding),
            children: [
              if (pinned.isNotEmpty) ...[
                Text(
                  l10n.pinnedComponents,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: prefs.itemSpacing),
                for (final ws in pinned)
                  Padding(
                    padding: EdgeInsets.only(bottom: prefs.itemSpacing),
                    child: _WorkspaceCard(workspace: ws),
                  ),
                const SizedBox(height: 8),
              ],
              Text(
                l10n.recentWorkspaces,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: prefs.itemSpacing),
              if (prefs.preferGrid)
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: workspaces.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: MediaQuery.sizeOf(context).width > 640
                        ? 3
                        : 2,
                    crossAxisSpacing: prefs.itemSpacing,
                    mainAxisSpacing: prefs.itemSpacing,
                    childAspectRatio: 1.25,
                  ),
                  itemBuilder: (_, i) =>
                      _WorkspaceCard(workspace: workspaces[i]),
                )
              else
                for (final ws in workspaces)
                  Padding(
                    padding: EdgeInsets.only(bottom: prefs.itemSpacing),
                    child: _WorkspaceCard(workspace: ws),
                  ),
              const SizedBox(height: 80),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome({required this.onCapture, required this.onLoadSample});

  final VoidCallback onCapture;
  final VoidCallback onLoadSample;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Icon(
                    Icons.layers_outlined,
                    size: 36,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  l10n.emptyTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.emptySubtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  onPressed: onCapture,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.emptyCta),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 14,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: onLoadSample,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: Text(l10n.trySamples),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceCard extends ConsumerWidget {
  const _WorkspaceCard({required this.workspace});

  final DecodedWorkspace workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final records =
        ref.watch(recordsStreamProvider(workspace.id)).value ??
        const <DecodedRecord>[];

    // Dynamically summarize real stored records using the workspace's own declared calculations.
    String? liveSummary;
    if (workspace.spec.collections.isNotEmpty) {
      final col = workspace.spec.collections.first;
      final colRows = records
          .where((r) => r.collectionId == col.id)
          .map((r) => r.data)
          .toList();
      if (col.calculations.isNotEmpty && colRows.isNotEmpty) {
        final primaryCalc =
            col.calculations.where((c) => c.operation != 'count').firstOrNull ??
            col.calculations.first;
        final isCurr = col.fields.any(
          (f) => f.id == primaryCalc.fieldId && f.type == 'currency',
        );
        final formatted = DeterministicCalculator.evaluateFormatted(
          primaryCalc,
          colRows,
          locale: prefs.languageCode,
          isCurrency: isCurr,
        );
        liveSummary =
            '${primaryCalc.label}: $formatted · ${colRows.length} ${colRows.length == 1 ? 'item' : 'items'}';
      } else if (colRows.isNotEmpty) {
        liveSummary = '${colRows.length} records';
      }
    }

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(prefs.cardRadius),
        onTap: () => context.push('/workspace/${workspace.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _iconFor(workspace.icon),
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        if (workspace.isPinned) ...[
                          Icon(
                            Icons.push_pin,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            workspace.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (workspace.isSample)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              l10n.sampleBadge,
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    if (liveSummary != null)
                      Text(
                        liveSummary,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Text(
                        workspace.description.isNotEmpty
                            ? workspace.description
                            : workspace.domainSignature.replaceAll('_', ' '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _iconFor(String name) => switch (name) {
  'receipt_long' => Icons.receipt_long_outlined,
  'calendar_today' => Icons.calendar_today_outlined,
  'checklist' => Icons.checklist,
  'account_balance_wallet' => Icons.account_balance_wallet_outlined,
  'table_chart' => Icons.table_chart_outlined,
  'science' => Icons.science_outlined,
  'bar_chart' => Icons.bar_chart_outlined,
  'notes' => Icons.notes,
  _ => Icons.apps_outlined,
};
