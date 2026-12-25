import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/theme/theme_preferences.dart';
import '../../domain/comments/local_comment_patcher.dart';
import '../../domain/spec/anything_spec.dart';
import '../../l10n/app_localizations.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _nlCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();
  final _reconCtrl = TextEditingController();
  bool _urlInitialized = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final statusAsync = ref.watch(backendStatusProvider);
    final rulesAsync = ref.watch(rulesStreamProvider);
    final theme = Theme.of(context);

    if (!_urlInitialized) {
      _urlCtrl.text = prefs.backendUrl;
      _urlInitialized = true;
    }

    Future<void> updatePrefs(ThemePreferences next) =>
        ref.read(preferencesProvider.notifier).update(next);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.navSettings,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.all(prefs.contentPadding),
        children: [
          // Natural language customization bar
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Customize with language',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _nlCtrl,
                          decoration: InputDecoration(
                            hintText: l10n.nlCustomizeHint,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final dummy = const AnythingSpec(
                            workspaceId: 'app',
                            title: 'App',
                            collections: [],
                            views: [],
                            components: [],
                          );
                          final res = LocalCommentPatcher.apply(
                            scopeType: 'app',
                            scopeId: 'app',
                            commentText: _nlCtrl.text,
                            currentSpec: dummy,
                            currentPrefs: prefs,
                          );
                          if (res.updatedPreferences != null) {
                            await updatePrefs(res.updatedPreferences!);
                          }
                          _nlCtrl.clear();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(res.summary)),
                            );
                          }
                        },
                        child: const Text('Apply'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Appearance
          Text(
            l10n.settingsAppearance,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.settingsThemeMode,
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final (choice, lbl) in [
                        (AppThemeChoice.system, l10n.themeSystem),
                        (AppThemeChoice.light, l10n.themeLight),
                        (AppThemeChoice.dark, l10n.themeDark),
                        (AppThemeChoice.amoled, l10n.themeAmoled),
                      ])
                        ChoiceChip(
                          label: Text(lbl),
                          selected: prefs.mode == choice,
                          onSelected: (_) =>
                              updatePrefs(prefs.copyWith(mode: choice)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(l10n.accentColor, style: theme.textTheme.labelLarge),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final (name, hex) in kAccentSwatches)
                        Tooltip(
                          message: name,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => updatePrefs(
                              prefs.copyWith(accentColorHex: hex),
                            ),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Color(
                                  int.parse('FF${hex.substring(1)}', radix: 16),
                                ),
                                shape: BoxShape.circle,
                                border:
                                    prefs.accentColorHex.toUpperCase() ==
                                        hex.toUpperCase()
                                    ? Border.all(
                                        color: theme.colorScheme.onSurface,
                                        width: 3,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(l10n.density, style: theme.textTheme.labelLarge),
                  const SizedBox(height: 8),
                  SegmentedButton<AppDensity>(
                    segments: [
                      ButtonSegment(
                        value: AppDensity.compact,
                        label: Text(l10n.densityCompact),
                      ),
                      ButtonSegment(
                        value: AppDensity.normal,
                        label: Text(l10n.densityNormal),
                      ),
                      ButtonSegment(
                        value: AppDensity.comfortable,
                        label: Text(l10n.densityComfortable),
                      ),
                    ],
                    selected: {prefs.density},
                    onSelectionChanged: (s) =>
                        updatePrefs(prefs.copyWith(density: s.first)),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(l10n.fontScale, style: theme.textTheme.labelLarge),
                      Text('${(prefs.fontScale * 100).round()}%'),
                    ],
                  ),
                  Slider(
                    value: prefs.fontScale,
                    min: 0.85,
                    max: 1.35,
                    divisions: 10,
                    onChanged: (v) => updatePrefs(prefs.copyWith(fontScale: v)),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(l10n.cardRadius, style: theme.textTheme.labelLarge),
                      Text('${prefs.cardRadius.round()} px'),
                    ],
                  ),
                  Slider(
                    value: prefs.cardRadius,
                    min: 4,
                    max: 26,
                    divisions: 11,
                    onChanged: (v) =>
                        updatePrefs(prefs.copyWith(cardRadius: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Grid view on Home'),
                    value: prefs.preferGrid,
                    onChanged: (v) =>
                        updatePrefs(prefs.copyWith(preferGrid: v)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Language (0 API credits)
          Text(
            l10n.settingsLanguage,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (code, label) in const [
                        ('en', 'English'),
                        ('te', 'తెలుగు'),
                        ('hi', 'हिन्दी'),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: prefs.languageCode == code,
                          onSelected: (_) =>
                              updatePrefs(prefs.copyWith(languageCode: code)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Local ARB resources — switching consumes ₹0.00 and preserves all data.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // AI & Credit Budget Ledger
          Text(
            l10n.settingsAiBudget,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _urlCtrl,
                          decoration: InputDecoration(
                            labelText: l10n.backendUrl,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          updatePrefs(
                            prefs.copyWith(backendUrl: _urlCtrl.text.trim()),
                          );
                          ref.invalidate(backendStatusProvider);
                        },
                        child: const Text('Check'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('AI Provider Mode', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'local', label: Text('LOCAL')),
                      ButtonSegment(
                        value: 'freellmapi',
                        label: Text('FREELLMAPI'),
                      ),
                      ButtonSegment(value: 'sarvam', label: Text('SARVAM')),
                    ],
                    selected: {prefs.aiMode},
                    onSelectionChanged: (s) {
                      updatePrefs(prefs.copyWith(aiMode: s.first));
                      ref.invalidate(backendStatusProvider);
                    },
                  ),
                  const SizedBox(height: 10),
                  statusAsync.when(
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => Text('Error: $e'),
                    data: (st) {
                      if (!st.reachable) {
                        return Text(
                          st.errorMessage ?? 'Backend unreachable — offline deterministic parser only.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        );
                      }
                      final budget = st.budget;
                      final spent =
                          (budget?['total_effective_inr'] as num?)
                              ?.toDouble() ??
                          0.0;
                      final ceiling =
                          (budget?['dev_ceiling_inr'] as num?)?.toDouble() ??
                          60.0;
                      final reserve =
                          (budget?['reserved_demo_inr'] as num?)?.toDouble() ??
                          40.0;
                      final paused =
                          budget?['paid_calls_paused'] as bool? ?? false;
                      final embedStatus = st.freellmapiEmbeddingModels.isEmpty
                          ? 'None exposed (keyword & graph retrieval active)'
                          : st.freellmapiEmbeddingModels.join(', ');
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Active gateway mode: ${st.displayModeLabel} (backend: ${st.mode.toUpperCase()})',
                            style: theme.textTheme.labelLarge,
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'FreeLLMAPI (Local OpenAI-compatible)',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Reachable: ${st.freellmapiReachable ? 'Yes' : 'No'} · Live enabled: ${st.freellmapiLiveEnabled ? 'Yes' : 'No'} · Models: ${st.freellmapiAvailableCount}',
                                  style: theme.textTheme.bodySmall,
                                ),
                                Text(
                                  'Primary: ${st.freellmapiModel.isEmpty ? 'unset' : st.freellmapiModel} (${st.freellmapiModelAvailable ? 'available' : 'unavailable'}) · Fallback: ${st.freellmapiFallbackModel.isEmpty ? 'none' : st.freellmapiFallbackModel}',
                                  style: theme.textTheme.bodySmall,
                                ),
                                Text(
                                  'Embeddings: $embedStatus',
                                  style: theme.textTheme.bodySmall,
                                ),
                                if (st.freellmapiError != null)
                                  Text(
                                    'Error: ${st.freellmapiError}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Allow paid Sarvam calls (opt-in)',
                            ),
                            subtitle: const Text(
                              'Paused during Phase 2. Backend key configured: '
                              'check below.',
                            ),
                            value: prefs.allowPaidSarvam,
                            onChanged: (v) =>
                                updatePrefs(prefs.copyWith(allowPaidSarvam: v)),
                          ),
                          Text(
                            'Sarvam key configured: ${st.sarvamConfigured ? 'Yes' : 'No'} · Live: ${st.liveSarvamEnabled ? 'Yes' : 'No'}',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: ceiling > 0
                                ? (spent / ceiling).clamp(0, 1)
                                : 0,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Dev spend: ₹${spent.toStringAsFixed(4)} / ₹${ceiling.toStringAsFixed(2)} · Demo reserve: ₹${reserve.toStringAsFixed(2)}',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              OutlinedButton(
                                onPressed: () async {
                                  await ref
                                      .read(backendClientProvider)
                                      .setPaused(!paused);
                                  ref.invalidate(backendStatusProvider);
                                },
                                child: Text(
                                  paused
                                      ? 'Resume paid calls'
                                      : 'Pause paid calls',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _reconCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    hintText: 'Dashboard ₹',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                onPressed: () async {
                                  final v = double.tryParse(
                                    _reconCtrl.text.trim(),
                                  );
                                  if (v == null) {
                                    return;
                                  }
                                  await ref
                                      .read(backendClientProvider)
                                      .reconcileBudget(v, 'UI reconcile');
                                  ref.invalidate(backendStatusProvider);
                                  _reconCtrl.clear();
                                },
                                child: const Text('Reconcile'),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Automation rules
          Text(
            'Automation Rules',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: rulesAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(14),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) =>
                  Padding(padding: const EdgeInsets.all(14), child: Text('$e')),
              data: (rules) => rules.isEmpty
                  ? const ListTile(
                      title: Text('No custom rules yet'),
                      subtitle: Text(
                        'Default schema reuse automatically appends matching receipts, timetables, and ledgers.',
                      ),
                    )
                  : Column(
                      children: [
                        for (final r in rules)
                          SwitchListTile(
                            title: Text(r.name),
                            subtitle: Text('Trigger: ${r.trigger}'),
                            value: r.isEnabled,
                            onChanged: (v) => ref
                                .read(repositoryProvider)
                                .toggleRule(r.id, v),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 16),

          // Data & Samples
          Text(
            l10n.settingsData,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: Text(l10n.removeSamples),
              subtitle: const Text(
                'Removes only opt-in sample workspaces, keeping your data untouched.',
              ),
              onTap: () async {
                await ref.read(repositoryProvider).removeAllSampleData();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Sample data removed.')),
                  );
                }
              },
            ),
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}
