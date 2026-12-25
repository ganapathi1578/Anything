import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme_preferences.dart';
import '../../data/repositories/anything_repository.dart';
import '../../domain/spec/anything_spec.dart';
import '../../l10n/app_localizations.dart';

enum ComponentMenuAction {
  comment,
  addRecord,
  pinToggle,
  changeViz,
  viewSource,
  undo,
  remove,
}

/// Provides live workspace actions, theme, localization, and spec metadata to
/// custom components inside the official `a2ui_flutter` `A2uiSurface`.
class AnythingSurfaceScope extends InheritedWidget {
  const AnythingSurfaceScope({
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
    required super.child,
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

  static AnythingSurfaceScope of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AnythingSurfaceScope>();
    assert(scope != null, 'AnythingSurfaceScope missing above A2uiSurface.');
    return scope!;
  }

  @override
  bool updateShouldNotify(AnythingSurfaceScope oldWidget) =>
      spec != oldWidget.spec ||
      spec.revisionNumber != oldWidget.spec.revisionNumber ||
      spec.components != oldWidget.spec.components ||
      spec.views != oldWidget.spec.views ||
      records != oldWidget.records ||
      prefs != oldWidget.prefs ||
      hasUndo != oldWidget.hasUndo;
}

/// Accessible frame giving every generated component long-press + `⋮` actions.
class AnythingComponentFrame extends StatelessWidget {
  const AnythingComponentFrame({
    super.key,
    required this.component,
    required this.child,
    this.showHeader = true,
    this.trailingExtra,
  });

  final ComponentSpec component;
  final Widget child;
  final bool showHeader;
  final Widget? trailingExtra;

  @override
  Widget build(BuildContext context) {
    final scope = AnythingSurfaceScope.of(context);
    final theme = Theme.of(context);
    final l10n = scope.l10n;
    final canChangeViz = const {
      'BarChart',
      'PieChart',
      'LineChart',
      'EditableTable',
      'List',
      'SearchableList',
      'Checklist',
    }.contains(component.type);

    void openMenu() {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheetCtx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  component.title?.isNotEmpty == true
                      ? component.title!
                      : component.type,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text('${component.type} · ${component.id}'),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.chat_bubble_outline),
                title: Text(l10n.menuComment),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  scope.onComponentMenuAction(
                    component,
                    ComponentMenuAction.comment,
                  );
                },
              ),
              if (component.collectionId != null)
                ListTile(
                  leading: const Icon(Icons.add_circle_outline),
                  title: Text(l10n.addRecord),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    scope.onComponentMenuAction(
                      component,
                      ComponentMenuAction.addRecord,
                    );
                  },
                ),
              ListTile(
                leading: Icon(
                  component.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                ),
                title: Text(component.pinned ? l10n.menuUnpin : l10n.menuPin),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  scope.onComponentMenuAction(
                    component,
                    ComponentMenuAction.pinToggle,
                  );
                },
              ),
              if (canChangeViz)
                ListTile(
                  leading: const Icon(Icons.bar_chart_outlined),
                  title: Text(l10n.menuChangeViz),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    scope.onComponentMenuAction(
                      component,
                      ComponentMenuAction.changeViz,
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(l10n.menuViewSource),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  scope.onComponentMenuAction(
                    component,
                    ComponentMenuAction.viewSource,
                  );
                },
              ),
              if (scope.hasUndo)
                ListTile(
                  leading: const Icon(Icons.undo),
                  title: Text(l10n.menuRestore),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    scope.onComponentMenuAction(
                      component,
                      ComponentMenuAction.undo,
                    );
                  },
                ),
              ListTile(
                leading: Icon(
                  Icons.visibility_off_outlined,
                  color: theme.colorScheme.error,
                ),
                title: Text(
                  l10n.menuRemove,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  scope.onComponentMenuAction(
                    component,
                    ComponentMenuAction.remove,
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onLongPress: openMenu,
      child: Card(
        child: Padding(
          padding: EdgeInsets.all(scope.prefs.contentPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showHeader)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      if (component.pinned) ...[
                        Icon(
                          Icons.push_pin,
                          size: 15,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          component.title ?? component.type,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ?trailingExtra,
                      IconButton(
                        icon: const Icon(Icons.more_vert, size: 18),
                        tooltip: l10n.menuComment,
                        visualDensity: VisualDensity.compact,
                        onPressed: openMenu,
                      ),
                    ],
                  ),
                ),
              child,
            ],
          ),
        ),
      ),
    );
  }
}
