import '../../core/theme/theme_preferences.dart';
import '../spec/anything_spec.dart';

class LocalCommentResult {
  const LocalCommentResult({
    required this.summary,
    this.updatedSpec,
    this.updatedPreferences,
    this.requiresConfirmation = false,
    this.matched = false,
    this.persistentRuleText,
  });

  final String summary;
  final AnythingSpec? updatedSpec;
  final ThemePreferences? updatedPreferences;
  final bool requiresConfirmation;
  final bool matched;
  final String? persistentRuleText;
}

/// Deterministic local handler for contextual comments (zero API credits).
///
/// Handles appearance, sorting, generic min/max conditional formatting,
/// visualization switching, pinning, hiding, and workspace renaming.
class LocalCommentPatcher {
  const LocalCommentPatcher._();

  static LocalCommentResult apply({
    required String scopeType,
    required String scopeId,
    required String commentText,
    required AnythingSpec currentSpec,
    required ThemePreferences currentPrefs,
  }) {
    final low = commentText.toLowerCase();
    var prefs = currentPrefs;
    var prefsChanged = false;

    if (RegExp(r'\bamoled\b').hasMatch(low) || low.contains('pure black')) {
      prefs = prefs.copyWith(mode: AppThemeChoice.amoled);
      prefsChanged = true;
    } else if (RegExp(r'\bdark\b').hasMatch(low)) {
      prefs = prefs.copyWith(mode: AppThemeChoice.dark);
      prefsChanged = true;
    } else if (RegExp(r'\blight\b').hasMatch(low)) {
      prefs = prefs.copyWith(mode: AppThemeChoice.light);
      prefsChanged = true;
    } else if (RegExp(r'\bsystem\b').hasMatch(low)) {
      prefs = prefs.copyWith(mode: AppThemeChoice.system);
      prefsChanged = true;
    }

    const colors = <String, String>{
      'blue': '#2563EB',
      'indigo': '#3B5BDB',
      'teal': '#0F766E',
      'green': '#15803D',
      'orange': '#C2410C',
      'purple': '#7C3AED',
      'red': '#B91C1C',
    };
    final isHighlight = low.contains('highlight') || low.contains('color best');
    if (!isHighlight) {
      for (final entry in colors.entries) {
        if (RegExp(r'\b' + entry.key + r'\b').hasMatch(low)) {
          prefs = prefs.copyWith(accentColorHex: entry.value);
          prefsChanged = true;
          break;
        }
      }
    }

    if (low.contains('larger') ||
        low.contains('bigger') ||
        low.contains('big text')) {
      prefs = prefs.copyWith(fontScale: 1.15);
      prefsChanged = true;
    } else if (low.contains('smaller')) {
      prefs = prefs.copyWith(fontScale: 0.9);
      prefsChanged = true;
    }

    if (low.contains('compact')) {
      prefs = prefs.copyWith(density: AppDensity.compact);
      prefsChanged = true;
    } else if (low.contains('comfortable') || low.contains('spacious')) {
      prefs = prefs.copyWith(density: AppDensity.comfortable);
      prefsChanged = true;
    }

    if (low.contains('telugu') || low.contains('తెలుగు')) {
      prefs = prefs.copyWith(languageCode: 'te');
      prefsChanged = true;
    } else if (low.contains('hindi') || low.contains('हिन्दी')) {
      prefs = prefs.copyWith(languageCode: 'hi');
      prefsChanged = true;
    } else if (low.contains('english')) {
      prefs = prefs.copyWith(languageCode: 'en');
      prefsChanged = true;
    }

    if (low.contains('merge')) {
      return const LocalCommentResult(
        summary: 'Merging workspaces requires explicit preview confirmation.',
        requiresConfirmation: true,
        matched: true,
      );
    }

    final changes = <String>[];
    if (prefsChanged) {
      changes.add('updated appearance preferences');
    }

    var nextSpec = currentSpec;
    var specChanged = false;

    // 1. Generic rename ("rename to X")
    final renameMatch = RegExp(
      r'rename(?:\s+this|\s+workspace)?\s+to\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(commentText.trim());
    if (renameMatch != null) {
      final newTitle = renameMatch
          .group(1)!
          .replaceAll(RegExp(r'^["\x27]|["\x27]$'), '')
          .trim();
      if (newTitle.isNotEmpty) {
        nextSpec = nextSpec.copyWith(title: newTitle);
        specChanged = true;
        changes.add('renamed workspace to "$newTitle"');
      }
    }

    // 2. Generic sorting by any matching field ID or label
    final wantsSort =
        low.contains('sort') ||
        low.contains('order by') ||
        low.contains('rank by');
    if (wantsSort && nextSpec.collections.isNotEmpty) {
      final col = nextSpec.collections.first;
      FieldSpec? sortField;
      for (final f in col.fields) {
        if (low.contains(f.id.toLowerCase()) ||
            low.contains(f.label.toLowerCase())) {
          sortField = f;
          break;
        }
      }
      sortField ??= col.fields
          .where(
            (f) =>
                f.type == 'decimal' ||
                f.type == 'currency' ||
                f.type == 'integer',
          )
          .firstOrNull;
      if (sortField != null) {
        final desc =
            low.contains('desc') ||
            low.contains('highest') ||
            low.contains('decreasing') ||
            low.contains('largest');
        final views = nextSpec.views
            .map((v) => v.copyWith(sortBy: sortField!.id, sortDesc: desc))
            .toList();
        final comps = nextSpec.components.map((c) {
          if (c.type == 'EditableTable' ||
              c.type == 'BarChart' ||
              c.type == 'LineChart' ||
              c.type == 'SearchableList' ||
              c.type == 'List') {
            final p = Map<String, dynamic>.from(c.props)
              ..['sort_by'] = sortField!.id
              ..['sort_desc'] = desc;
            return c.copyWith(props: p);
          }
          return c;
        }).toList();
        nextSpec = nextSpec.copyWith(views: views, components: comps);
        specChanged = true;
        changes.add(
          'sorted by ${sortField.label} (${desc ? 'descending' : 'ascending'})',
        );
      }
    }

    // 3. Generic highlight (min/max/best using collection calculations' goal)
    if (isHighlight && nextSpec.collections.isNotEmpty) {
      final col = nextSpec.collections.first;
      final extremeCalc = col.calculations
          .where((c) => c.operation == 'argmin' || c.operation == 'argmax')
          .firstOrNull;
      final targetField =
          extremeCalc?.fieldId ??
          col.fields
              .where(
                (f) =>
                    f.type == 'decimal' ||
                    f.type == 'currency' ||
                    f.type == 'integer',
              )
              .firstOrNull
              ?.id;
      if (targetField != null) {
        final rule =
            (low.contains('lowest') ||
                low.contains('minimum') ||
                (low.contains('best') &&
                    (extremeCalc?.operation == 'argmin' ||
                        extremeCalc?.goal == 'min')))
            ? 'min'
            : 'max';
        final color = colors.keys.firstWhere(
          (k) => RegExp(r'\b' + k + r'\b').hasMatch(low),
          orElse: () => 'green',
        );
        final fmtRule = <String, dynamic>{
          'field_id': targetField,
          'rule': rule,
          'color': color,
          'label': rule == 'min' ? 'Best (min)' : 'Best (max)',
        };
        final views = nextSpec.views
            .map((v) => v.copyWith(conditionalFormat: [fmtRule]))
            .toList();
        final comps = nextSpec.components.map((c) {
          if (c.type == 'EditableTable' ||
              c.type == 'BarChart' ||
              c.type == 'LineChart' ||
              c.type == 'SearchableList' ||
              c.type == 'List') {
            final p = Map<String, dynamic>.from(c.props)
              ..['conditional_format'] = [fmtRule];
            return c.copyWith(props: p);
          }
          return c;
        }).toList();
        nextSpec = nextSpec.copyWith(views: views, components: comps);
        specChanged = true;
        changes.add('highlighted $rule($targetField) in $color');
      }
    }

    // 4. Component-scoped modifications
    if (scopeType == 'component') {
      final idx = nextSpec.components.indexWhere((c) => c.id == scopeId);
      if (idx >= 0) {
        final target = nextSpec.components[idx];
        var nextType = target.type;
        if (low.contains('table')) {
          nextType = 'EditableTable';
        } else if (low.contains('pie')) {
          nextType = 'PieChart';
        } else if (low.contains('line')) {
          nextType = 'LineChart';
        } else if (low.contains('bar') || low.contains('chart')) {
          nextType = 'BarChart';
        } else if (low.contains('checklist')) {
          nextType = 'Checklist';
        } else if (low.contains('schedule')) {
          nextType = 'WeeklySchedule';
        } else if (low.contains('list')) {
          nextType = 'SearchableList';
        }
        final nextPinned = low.contains('unpin')
            ? false
            : (target.pinned || low.contains('pin') || low.contains('top'));
        final nextHidden = low.contains('show')
            ? false
            : (target.hidden || low.contains('hide') || low.contains('remove'));

        final props = Map<String, dynamic>.from(target.props);
        final excludeMatch = RegExp(r'exclude\s+([a-zA-Z0-9_]+)')
            .firstMatch(low);
        if (excludeMatch != null) {
          final excluded = excludeMatch.group(1)!.trim();
          final filter = Map<String, dynamic>.from(
            props['filter'] as Map? ?? const {},
          );
          filter['exclude_category'] = excluded;
          props['filter'] = filter;
          changes.add('excluded "$excluded"');
          specChanged = true;
        }
        if (nextType != target.type ||
            nextPinned != target.pinned ||
            nextHidden != target.hidden) {
          final updated = target.copyWith(
            type: nextType,
            pinned: nextPinned,
            hidden: nextHidden,
            props: props,
          );
          final nextList = List<ComponentSpec>.from(nextSpec.components);
          nextList[idx] = updated;
          nextSpec = nextSpec.copyWith(components: nextList);
          specChanged = true;
          if (nextType != target.type) {
            changes.add('changed view to $nextType');
          }
          if (nextPinned != target.pinned) {
            changes.add(nextPinned ? 'pinned' : 'unpinned');
          }
          if (nextHidden != target.hidden) {
            changes.add(nextHidden ? 'removed' : 'restored');
          }
        }
      }
    } else if (low.contains('remove') && low.contains('chart')) {
      final comps = nextSpec.components
          .map(
            (c) =>
                (c.type == 'BarChart' ||
                    c.type == 'PieChart' ||
                    c.type == 'LineChart')
                ? c.copyWith(hidden: true)
                : c,
          )
          .toList();
      nextSpec = nextSpec.copyWith(components: comps);
      specChanged = true;
      changes.add('removed chart');
    } else if (low.contains('table') && !specChanged) {
      final nextList = nextSpec.components.map((c) {
        if (c.type == 'List' || c.type == 'SearchableList') {
          changes.add('switched ${c.id} to EditableTable');
          return c.copyWith(type: 'EditableTable');
        }
        return c;
      }).toList();
      if (changes.isNotEmpty) {
        nextSpec = nextSpec.copyWith(components: nextList);
        specChanged = true;
      }
    }

    if (specChanged) {
      nextSpec = nextSpec.copyWith(
        revisionNumber: currentSpec.revisionNumber + 1,
      );
    }

    return LocalCommentResult(
      summary: changes.isEmpty
          ? 'No local rule matched this comment. Use FREELLMAPI mode for general AI edits.'
          : 'Applied locally: ${changes.join(', ')}.',
      updatedSpec: specChanged ? nextSpec : null,
      updatedPreferences: prefsChanged ? prefs : null,
      matched: changes.isNotEmpty,
    );
  }
}
