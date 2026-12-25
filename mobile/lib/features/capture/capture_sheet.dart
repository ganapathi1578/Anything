import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../services/backend_client.dart';
import '../../services/local_extractor.dart';
import '../../services/sample_data.dart';

/// Opens the polished central Capture bottom sheet and returns the created/updated workspaceId.
Future<String?> showCaptureSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _CaptureSheet(),
  );
}

class _CaptureSheet extends ConsumerStatefulWidget {
  const _CaptureSheet();

  @override
  ConsumerState<_CaptureSheet> createState() => _CaptureSheetState();
}

class _CaptureSheetState extends ConsumerState<_CaptureSheet> {
  static const _uuid = Uuid();
  bool _busy = false;
  bool _preferAi = true;
  bool _modeInitialized = false;
  String? _statusMessage;

  Future<void> _pasteTextDialog({String initialText = ''}) async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: initialText);
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.capturePasteText),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: controller,
            maxLines: 10,
            autofocus: true,
            decoration: InputDecoration(hintText: l10n.captureHint),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(l10n.organizeAction),
          ),
        ],
      ),
    );
    if (submitted != null && submitted.trim().isNotEmpty) {
      await _ingest(submitted, sourceKind: 'text');
    }
  }

  Future<void> _importCsvOrTextFile({required bool isDocument}) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: isDocument
            ? ['pdf', 'txt', 'md', 'csv']
            : ['csv', 'txt'],
      );
      if (files.isEmpty) {
        return;
      }
      final file = files.first;
      final bytes = await file.readAsBytes();
      final name = file.name.toLowerCase();

      if (name.endsWith('.pdf')) {
        await _handlePdfWithCostPreview(bytes, file.name);
        return;
      }

      final text = utf8.decode(bytes, allowMalformed: true);
      await _ingest(
        text,
        sourceKind: name.endsWith('.csv') ? 'csv' : 'text',
        titleHint: file.name,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Could not read file: $e');
      }
    }
  }

  Future<void> _handlePdfWithCostPreview(
    Uint8List bytes,
    String filename,
  ) async {
    final prefs = ref.read(preferencesProvider);
    final client = ref.read(backendClientProvider);
    final pageCtrl = TextEditingController(text: '1');
    final health = await client.fetchHealth();

    if (!health.reachable ||
        !health.liveSarvamEnabled ||
        !prefs.allowPaidSarvam) {
      if (!mounted) {
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('PDF needs Sarvam Document AI'),
          content: const Text(
            'No API credits were spent. To parse scanned PDFs or handwritten registers, '
            'start the FastAPI backend with SARVAM_API_KEY in backend/.env, set '
            'ANYTHING_ALLOW_LIVE_SARVAM=true, and enable live Sarvam calls in Settings.\n\n'
            'Alternatively, paste extracted text or import CSV.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    final est = await client.estimateDocument(
      bytes: bytes,
      filename: filename,
      selectedPages: '1',
    );
    if (!mounted) {
      return;
    }
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Document AI Estimate · $filename'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total pages: ${est['total_pages']}'),
            Text(
              'Estimated Parse cost: ₹${(est['estimated_parse_inr'] as num).toStringAsFixed(3)}',
            ),
            Text(
              'With Sarvam 105B structuring: ₹${(est['estimated_total_with_105b_inr'] as num).toStringAsFixed(3)}',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pageCtrl,
              decoration: const InputDecoration(
                labelText: 'Pages to process (e.g. 1 or 1-2)',
                helperText:
                    'Defaulting to page 1 protects your ₹60 dev budget.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Parse Pages'),
          ),
        ],
      ),
    );
    if (proceed != true) {
      return;
    }

    setState(() {
      _busy = true;
      _statusMessage = 'Parsing selected pages with Sarvam Vision...';
    });
    try {
      final parsed = await client.parseDocument(
        bytes: bytes,
        filename: filename,
        selectedPages: pageCtrl.text.trim(),
        language: '${prefs.languageCode}-IN',
        allowPaidAi: true,
      );
      await _ingest(
        parsed['markdown'] as String,
        sourceKind: 'pdf',
        titleHint: filename,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusMessage = 'Document AI error: $e';
        });
      }
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: source, imageQuality: 85);
      if (xfile == null) {
        return;
      }
      final bytes = await xfile.readAsBytes();
      await _handlePdfWithCostPreview(bytes, xfile.name);
    } catch (e) {
      if (mounted) {
        setState(
          () => _statusMessage = 'Image capture unavailable on this device: $e',
        );
      }
    }
  }

  Future<void> _showSamplePicker() async {
    final l10n = AppLocalizations.of(context);
    final chosen = await showModalBottomSheet<SampleInput>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                l10n.trySamples,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              subtitle: const Text(
                'Clearly tagged as Sample; removable anytime in Settings.',
              ),
            ),
            const Divider(),
            for (final s in kSampleInputs)
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: Text(s.title),
                subtitle: Text(s.subtitle),
                onTap: () => Navigator.pop(ctx, s),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await _ingest(
        chosen.content,
        sourceKind: chosen.sourceKind,
        titleHint: chosen.title,
        isSample: true,
      );
    }
  }

  Future<void> _ingest(
    String text, {
    required String sourceKind,
    String? titleHint,
    bool isSample = false,
    bool forceLocal = false,
  }) async {
    final prefs = ref.read(preferencesProvider);
    final repo = ref.read(repositoryProvider);
    final useAi = !forceLocal && _preferAi && prefs.aiMode != 'local';

    if (!useAi) {
      setState(() {
        _busy = true;
        _statusMessage =
            'Organizing with offline deterministic parser (LOCAL)...';
      });
      try {
        final outcome = await repo.ingestText(
          text: text,
          sourceKind: sourceKind,
          titleHint: titleHint,
          language: prefs.languageCode,
          isSample: isSample,
        );
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('${outcome.summary} [LOCAL]')));
        Navigator.pop(
          context,
          outcome.workspaceId.isEmpty ? null : outcome.workspaceId,
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _busy = false;
            _statusMessage = 'Offline parse error: $e';
          });
        }
      }
      return;
    }

    // AI mode (FREELLMAPI or SARVAM): NEVER silently disguise local output as AI.
    setState(() {
      _busy = true;
      _statusMessage =
          'Planning structure with ${prefs.aiMode.toUpperCase()}...';
    });

    try {
      final hash = LocalExtractor.contentHash(text);
      final existingDup = await repo.findSourceByHash(hash);
      if (existingDup != null) {
        if (!mounted) {
          return;
        }
        setState(() {
          _busy = false;
          _statusMessage = 'Exact duplicate detected — skipped re-calling AI.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Exact duplicate detected — skipped API call.'),
          ),
        );
        return;
      }

      final ctx = await repo.buildContextPackage(inputText: text);
      final sourceId = 'src_${_uuid.v4().substring(0, 8)}';
      final client = ref.read(backendClientProvider);
      final planJson = await client.plan({
        'source_id': sourceId,
        'content_hash': hash,
        'text': text,
        'source_kind': sourceKind,
        'language': prefs.languageCode,
        'allow_paid_ai': prefs.allowPaidSarvam,
        'force_ai': true,
        'provider_override': prefs.aiMode,
        ...ctx,
      });

      final outcome = await repo.applyAiPlan(
        sourceId: sourceId,
        contentHash: hash,
        sourceKind: sourceKind,
        rawText: text,
        language: prefs.languageCode,
        planJson: planJson,
        titleHint: titleHint,
        isSample: isSample,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${outcome.summary} [${outcome.provider.toUpperCase()} · ${outcome.modelUsed}]',
          ),
        ),
      );
      Navigator.pop(
        context,
        outcome.workspaceId.isEmpty ? null : outcome.workspaceId,
      );
    } on BackendException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _statusMessage = '${prefs.aiMode.toUpperCase()} error: ${e.message}';
      });
      await _showAiRecoveryDialog(
        text: text,
        sourceKind: sourceKind,
        titleHint: titleHint,
        isSample: isSample,
        errorMessage: e.message,
      );
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _statusMessage = 'AI planning failed: $e';
      });
      await _showAiRecoveryDialog(
        text: text,
        sourceKind: sourceKind,
        titleHint: titleHint,
        isSample: isSample,
        errorMessage: '$e',
      );
    }
  }

  Future<void> _showAiRecoveryDialog({
    required String text,
    required String sourceKind,
    String? titleHint,
    required bool isSample,
    required String errorMessage,
  }) async {
    final prefs = ref.read(preferencesProvider);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${prefs.aiMode.toUpperCase()} generation failed'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(errorMessage),
                const SizedBox(height: 12),
                Text(
                  'Your input has been preserved safely. No local notes were silently substituted.',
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
            onPressed: () => Navigator.pop(ctx, 'edit'),
            child: const Text('Edit input'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'local'),
            child: const Text('Use local parser'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'retry'),
            child: const Text('Retry with AI'),
          ),
        ],
      ),
    );
    if (!mounted) {
      return;
    }
    if (choice == 'retry') {
      await _ingest(
        text,
        sourceKind: sourceKind,
        titleHint: titleHint,
        isSample: isSample,
      );
    } else if (choice == 'local') {
      await _ingest(
        text,
        sourceKind: sourceKind,
        titleHint: titleHint,
        isSample: isSample,
        forceLocal: true,
      );
    } else if (choice == 'edit') {
      await _pasteTextDialog(initialText: text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prefs = ref.watch(preferencesProvider);
    final statusAsync = ref.watch(backendStatusProvider);
    final theme = Theme.of(context);

    if (!_modeInitialized) {
      _preferAi = prefs.aiMode != 'local';
      _modeInitialized = true;
    }

    final statusLabel =
        statusAsync.value?.displayModeLabel ??
        (prefs.aiMode == 'local'
            ? 'LOCAL'
            : '${prefs.aiMode.toUpperCase()} (CHECKING)');

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.captureSheetTitle,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(statusLabel, style: theme.textTheme.labelSmall),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (prefs.aiMode != 'local')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('Organize with ${prefs.aiMode.toUpperCase()}'),
                  subtitle: Text(
                    _preferAi
                        ? 'Infers schema, records, calculations & adaptive UI.'
                        : 'Uses deterministic offline parser only (₹0.00).',
                  ),
                  value: _preferAi,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _preferAi = v),
                )
              else
                Text(
                  l10n.modeOfflineHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (_busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color:
                        _statusMessage!.toLowerCase().contains('error') ||
                            _statusMessage!.toLowerCase().contains('failed')
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _CaptureTile(
                    icon: Icons.content_paste_go,
                    label: l10n.capturePasteText,
                    emphasized: true,
                    onTap: _busy ? null : _pasteTextDialog,
                  ),
                  _CaptureTile(
                    icon: Icons.table_view_outlined,
                    label: l10n.captureImportCsv,
                    onTap: _busy
                        ? null
                        : () => _importCsvOrTextFile(isDocument: false),
                  ),
                  _CaptureTile(
                    icon: Icons.description_outlined,
                    label: l10n.captureSelectDocument,
                    onTap: _busy
                        ? null
                        : () => _importCsvOrTextFile(isDocument: true),
                  ),
                  _CaptureTile(
                    icon: Icons.photo_camera_outlined,
                    label: l10n.captureTakePhoto,
                    onTap: _busy ? null : () => _pickImage(ImageSource.camera),
                  ),
                  _CaptureTile(
                    icon: Icons.photo_library_outlined,
                    label: l10n.captureSelectPhoto,
                    onTap: _busy ? null : () => _pickImage(ImageSource.gallery),
                  ),
                  _CaptureTile(
                    icon: Icons.mic_none_outlined,
                    label: l10n.captureRecordVoice,
                    onTap: _busy
                        ? null
                        : () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Voice transcription uses Sarvam Saaras v4 (₹0.49/min). '
                                  'Configure SARVAM_API_KEY in backend/.env to enable.',
                                ),
                              ),
                            );
                          },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _busy ? null : _showSamplePicker,
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: Text(l10n.trySamples),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CaptureTile extends StatelessWidget {
  const _CaptureTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = (MediaQuery.sizeOf(context).width - 42) / 2;
    return SizedBox(
      width: width.clamp(140, 260),
      child: Material(
        color: emphasized
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  color: emphasized
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.primary,
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: emphasized
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurface,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
