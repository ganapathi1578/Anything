import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme_preferences.dart';
import '../../data/repositories/anything_repository.dart';
import '../../domain/spec/anything_spec.dart';
import '../../l10n/app_localizations.dart';
import 'a2ui_compiler.dart';
import 'anything_catalog.dart';
import 'anything_surface_scope.dart';

/// Hosts the official `a2ui_core` `MessageProcessor` + `a2ui_flutter` `A2uiSurface`.
///
/// Separates structural updates (`updateComponents`) from record edits
/// (`updateDataModel`) so editing one record never rebuilds unrelated UI.
class AnythingA2uiView extends StatefulWidget {
  const AnythingA2uiView({
    super.key,
    required this.spec,
    required this.records,
    required this.prefs,
    required this.l10n,
    required this.onEditRecord,
    required this.onAddRecord,
    required this.onArchiveRecord,
    required this.onToggleCheck,
    required this.onComponentMenuAction,
    this.onFindStudySlots,
    this.hasUndo = false,
  });

  final AnythingSpec spec;
  final List<DecodedRecord> records;
  final ThemePreferences prefs;
  final AppLocalizations l10n;
  final void Function(DecodedRecord record, CollectionSpec collection)
  onEditRecord;
  final void Function(CollectionSpec collection) onAddRecord;
  final void Function(DecodedRecord record) onArchiveRecord;
  final void Function(DecodedRecord record, bool value) onToggleCheck;
  final void Function(ComponentSpec component, ComponentMenuAction action)
  onComponentMenuAction;
  final VoidCallback? onFindStudySlots;
  final bool hasUndo;

  @override
  State<AnythingA2uiView> createState() => _AnythingA2uiViewState();
}

class _AnythingA2uiViewState extends State<AnythingA2uiView> {
  late MessageProcessor<ComponentImplementation> _processor;
  SurfaceModel<ComponentImplementation>? _surface;
  late String _lastWorkspaceId;
  late int _lastSpecRevision;
  String? _renderError;

  @override
  void initState() {
    super.initState();
    _initProcessor();
  }

  void _initProcessor() {
    _processor = MessageProcessor<ComponentImplementation>(
      catalogs: [anythingCatalog(locale: widget.prefs.languageCode)],
      reportErrorsOnly: true,
    );
    _processor.model.onError.subscribe((err) {
      if (mounted) {
        setState(() => _renderError = 'A2UI error: ${err.message}');
      } else {
        _renderError = 'A2UI error: ${err.message}';
      }
    });
    _processor.model.onSurfaceCreated.subscribe((created) {
      if (mounted) {
        setState(() => _surface = created);
      } else {
        _surface = created;
      }
    });
    _lastWorkspaceId = widget.spec.workspaceId;
    _lastSpecRevision = widget.spec.revisionNumber;
    _sendInitial();
    final surfaceId = AnythingA2uiCompiler.surfaceIdFor(
      widget.spec.workspaceId,
    );
    _surface ??= _processor.model.getSurface(surfaceId);
  }

  void _sendInitial() {
    try {
      final messages = AnythingA2uiCompiler.compileInitialSurface(
        spec: widget.spec,
        records: widget.records,
        locale: widget.prefs.languageCode,
      );
      _processor.processMessages(messages);
      _renderError = null;
    } catch (e) {
      _renderError = 'Specification rejected safely: $e';
    }
  }

  @override
  void didUpdateWidget(AnythingA2uiView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.workspaceId != widget.spec.workspaceId) {
      _processor.dispose();
      _surface = null;
      _initProcessor();
      return;
    }
    try {
      if (oldWidget.spec.revisionNumber != widget.spec.revisionNumber ||
          oldWidget.spec.components != widget.spec.components ||
          oldWidget.spec.views != widget.spec.views ||
          oldWidget.spec.collections != widget.spec.collections) {
        _lastSpecRevision = widget.spec.revisionNumber;
        _processor.processMessages([
          AnythingA2uiCompiler.compileStructureUpdate(spec: widget.spec),
        ]);
      }
      // Always push reactive data updates separately from structure.
      _processor.processMessages([
        AnythingA2uiCompiler.compileDataUpdate(
          spec: widget.spec,
          records: widget.records,
          locale: widget.prefs.languageCode,
        ),
      ]);
      if (_lastWorkspaceId != widget.spec.workspaceId ||
          _lastSpecRevision != widget.spec.revisionNumber) {
        _lastWorkspaceId = widget.spec.workspaceId;
        _lastSpecRevision = widget.spec.revisionNumber;
      }
      _renderError = null;
    } catch (e) {
      _renderError = 'Update rejected safely: $e';
    }
  }

  @override
  void dispose() {
    _processor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_renderError != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                Icons.shield_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(_renderError!)),
            ],
          ),
        ),
      );
    }

    return AnythingSurfaceScope(
      spec: widget.spec,
      records: widget.records,
      prefs: widget.prefs,
      l10n: widget.l10n,
      onEditRecord: widget.onEditRecord,
      onAddRecord: widget.onAddRecord,
      onArchiveRecord: widget.onArchiveRecord,
      onToggleCheck: widget.onToggleCheck,
      onComponentMenuAction: widget.onComponentMenuAction,
      onFindStudySlots: widget.onFindStudySlots,
      hasUndo: widget.hasUndo,
      child: _surface != null
          ? A2uiSurface(surface: _surface!)
          : const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            ),
    );
  }
}
