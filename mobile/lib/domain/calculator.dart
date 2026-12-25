import 'package:intl/intl.dart';

import 'spec/anything_spec.dart';

/// Deterministic calculation & declarative expression engine.
/// Authoritative math never relies on an LLM.
class DeterministicCalculator {
  const DeterministicCalculator._();

  static double? tryToDouble(Object? raw) {
    if (raw == null) {
      return null;
    }
    if (raw is num) {
      return raw.toDouble();
    }
    final cleaned = raw.toString().replaceAll(RegExp(r'[,₹\s]'), '');
    if (cleaned.isEmpty || cleaned.toLowerCase() == 'null') {
      return null;
    }
    return double.tryParse(cleaned);
  }

  static double toDouble(Object? raw) => tryToDouble(raw) ?? 0;

  /// Preserve meaningful decimal precision (e.g. `1.6554` stays `1.6554`).
  static String formatNumber(num value) {
    if (value == value.roundToDouble()) {
      return value.round().toString();
    }
    final raw = value.toStringAsFixed(6).replaceAll(RegExp(r'0+$'), '');
    return raw.endsWith('.') ? raw.substring(0, raw.length - 1) : raw;
  }

  static bool matchesFilter(
    Map<String, dynamic> record,
    Map<String, dynamic> filter,
  ) {
    for (final entry in filter.entries) {
      final key = entry.key;
      final expected = entry.value;
      if (key.startsWith('exclude_')) {
        final field = key.substring('exclude_'.length);
        final actual = record[field]?.toString().toLowerCase() ?? '';
        if (expected is List) {
          if (expected.any((e) => e.toString().toLowerCase() == actual)) {
            return false;
          }
        } else if (actual == expected.toString().toLowerCase()) {
          return false;
        }
      } else {
        final actual = record[key]?.toString().toLowerCase() ?? '';
        if (actual != expected.toString().toLowerCase()) {
          return false;
        }
      }
    }
    return true;
  }

  static List<Map<String, dynamic>> sortMaps(
    List<Map<String, dynamic>> records, {
    required String? sortBy,
    bool sortDesc = false,
  }) {
    if (sortBy == null || sortBy.isEmpty) {
      return records;
    }
    final copy = List<Map<String, dynamic>>.from(records);
    copy.sort((a, b) {
      final va = a[sortBy];
      final vb = b[sortBy];
      if (va == null && vb == null) {
        return 0;
      }
      if (va == null) {
        return 1; // Always push nulls to the end regardless of direction.
      }
      if (vb == null) {
        return -1;
      }
      final na = tryToDouble(va);
      final nb = tryToDouble(vb);
      final cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : va.toString().toLowerCase().compareTo(vb.toString().toLowerCase());
      return sortDesc ? -cmp : cmp;
    });
    return copy;
  }

  static Map<String, dynamic>? findExtremeRecord(
    List<Map<String, dynamic>> records, {
    required String fieldId,
    required bool findMin,
  }) {
    Map<String, dynamic>? best;
    double? bestVal;
    for (final r in records) {
      final v = tryToDouble(r[fieldId]);
      if (v == null) {
        continue;
      }
      if (bestVal == null || (findMin ? v < bestVal : v > bestVal)) {
        bestVal = v;
        best = r;
      }
    }
    return best;
  }

  /// Evaluate declarative conditional formatting rules (returns color token or null).
  static String? highlightColorFor({
    required Map<String, dynamic> record,
    required List<Map<String, dynamic>> allRecords,
    required List<Map<String, dynamic>> rules,
    String? fieldScope,
  }) {
    for (final rule in rules) {
      final field = rule['field_id']?.toString();
      if (field == null || field.isEmpty) {
        continue;
      }
      if (fieldScope != null && fieldScope != field) {
        continue;
      }
      final op = rule['rule']?.toString().toLowerCase() ?? '';
      final color = rule['color']?.toString().toLowerCase() ?? 'green';
      final actualNum = tryToDouble(record[field]);
      if (op == 'min' || op == 'max') {
        final extreme = findExtremeRecord(
          allRecords,
          fieldId: field,
          findMin: op == 'min',
        );
        final extremeNum = extreme != null ? tryToDouble(extreme[field]) : null;
        if (actualNum != null &&
            extremeNum != null &&
            actualNum == extremeNum) {
          return color;
        }
      } else if (op == 'gt') {
        final threshold = tryToDouble(rule['value']);
        if (actualNum != null && threshold != null && actualNum > threshold) {
          return color;
        }
      } else if (op == 'lt') {
        final threshold = tryToDouble(rule['value']);
        if (actualNum != null && threshold != null && actualNum < threshold) {
          return color;
        }
      } else if (op == 'eq') {
        if (record[field]?.toString().toLowerCase() ==
            rule['value']?.toString().toLowerCase()) {
          return color;
        }
      }
    }
    return null;
  }

  /// Evaluate a safe declarative calculated column formula (zero arbitrary code).
  static Object? evaluateFormula(
    Map<String, dynamic> formula,
    Map<String, dynamic> record,
  ) {
    final op = formula['operation']?.toString() ?? '';
    final left = tryToDouble(record[formula['left']?.toString() ?? '']);
    final right = tryToDouble(record[formula['right']?.toString() ?? '']);
    if (left == null || right == null) {
      return null;
    }
    return switch (op) {
      'difference' => left - right,
      'sum' => left + right,
      'ratio' => right == 0 ? null : left / right,
      'percentage_change' => right == 0 ? null : ((left - right) / right) * 100,
      _ => null,
    };
  }

  static String evaluateFormatted(
    CalculationSpec spec,
    List<Map<String, dynamic>> records, {
    String locale = 'en',
    bool isCurrency = false,
  }) {
    final filtered = spec.filter.isEmpty
        ? records
        : records.where((r) => matchesFilter(r, spec.filter)).toList();

    if (spec.operation == 'argmin' || spec.operation == 'argmax') {
      final field = spec.fieldId;
      if (field == null) {
        return '—';
      }
      final best = findExtremeRecord(
        filtered,
        fieldId: field,
        findMin: spec.operation == 'argmin',
      );
      if (best == null) {
        return '—';
      }
      final val = tryToDouble(best[field]);
      final lblField = spec.labelFieldId;
      final label = lblField != null ? best[lblField]?.toString() : null;
      final formattedVal = val != null ? formatNumber(val) : '—';
      return (label != null && label.isNotEmpty)
          ? '$label ($formattedVal)'
          : formattedVal;
    }

    if (spec.operation == 'ranking') {
      final field = spec.fieldId;
      if (field == null || filtered.isEmpty) {
        return '—';
      }
      final sorted = sortMaps(
        filtered,
        sortBy: field,
        sortDesc: spec.goal == 'max',
      );
      final lblField = spec.labelFieldId;
      return sorted
          .take(3)
          .map((r) => lblField != null ? '${r[lblField]}' : '${r[field]}')
          .join(' → ');
    }

    final val = evaluate(spec, filtered);
    if (isCurrency ||
        spec.operation == 'balance' ||
        spec.label.toLowerCase().contains('spent') ||
        spec.label.toLowerCase().contains('billed') ||
        spec.label.toLowerCase().contains('collected') ||
        spec.label.toLowerCase().contains('outstanding')) {
      return formatInr(val, locale: locale);
    }
    if (spec.operation == 'completion_ratio') {
      return '${(val * 100).round()}%';
    }
    if (spec.operation == 'percentage_change') {
      return '${formatNumber(val)}%';
    }
    if (spec.operation == 'date_difference') {
      return '${val.round()} d';
    }
    return formatNumber(val);
  }

  static double evaluate(
    CalculationSpec spec,
    List<Map<String, dynamic>> records,
  ) {
    final filtered = spec.filter.isEmpty
        ? records
        : records.where((r) => matchesFilter(r, spec.filter)).toList();

    switch (spec.operation) {
      case 'count':
        return filtered.length.toDouble();
      case 'sum':
        final field = spec.fieldId;
        if (field == null) {
          return 0;
        }
        return filtered.fold(
          0.0,
          (sum, r) => sum + (tryToDouble(r[field]) ?? 0),
        );
      case 'avg':
      case 'average':
        final field = spec.fieldId;
        if (field == null) {
          return 0;
        }
        final nums = filtered
            .map((r) => tryToDouble(r[field]))
            .whereType<double>()
            .toList();
        if (nums.isEmpty) {
          return 0;
        }
        return nums.reduce((a, b) => a + b) / nums.length;
      case 'min':
      case 'minimum':
      case 'argmin':
        final field = spec.fieldId;
        if (field == null) {
          return 0;
        }
        final nums = filtered
            .map((r) => tryToDouble(r[field]))
            .whereType<double>()
            .toList();
        return nums.isEmpty ? 0 : nums.reduce((a, b) => a < b ? a : b);
      case 'max':
      case 'maximum':
      case 'argmax':
        final field = spec.fieldId;
        if (field == null) {
          return 0;
        }
        final nums = filtered
            .map((r) => tryToDouble(r[field]))
            .whereType<double>()
            .toList();
        return nums.isEmpty ? 0 : nums.reduce((a, b) => a > b ? a : b);
      case 'difference':
        final field = spec.fieldId;
        if (field == null) {
          return 0;
        }
        final nums = filtered
            .map((r) => tryToDouble(r[field]))
            .whereType<double>()
            .toList();
        if (nums.length < 2) {
          return 0;
        }
        return nums.reduce((a, b) => a > b ? a : b) -
            nums.reduce((a, b) => a < b ? a : b);
      case 'percentage_change':
        final field = spec.fieldId;
        if (field == null) {
          return 0;
        }
        final nums = filtered
            .map((r) => tryToDouble(r[field]))
            .whereType<double>()
            .toList();
        if (nums.length < 2 || nums.first == 0) {
          return 0;
        }
        return ((nums.last - nums.first) / nums.first) * 100;
      case 'date_difference':
        final field = spec.fieldId;
        if (field == null) {
          return 0;
        }
        final dates =
            filtered
                .map((r) => DateTime.tryParse(r[field]?.toString() ?? ''))
                .whereType<DateTime>()
                .toList()
              ..sort();
        if (dates.length < 2) {
          return 0;
        }
        return dates.last.difference(dates.first).inDays.toDouble();
      case 'completion_ratio':
        final field = spec.fieldId ?? 'done';
        if (filtered.isEmpty) {
          return 0;
        }
        final done = filtered.where((r) => r[field] == true).length;
        return done / filtered.length;
      case 'balance':
        final debitField = spec.debitFieldId ?? 'debit';
        final creditField = spec.creditFieldId ?? 'credit';
        return filtered.fold(
          0.0,
          (sum, r) =>
              sum +
              (tryToDouble(r[debitField]) ?? 0) -
              (tryToDouble(r[creditField]) ?? 0),
        );
      case 'conflict_count':
        return detectScheduleConflicts(filtered).length.toDouble();
      default:
        return 0;
    }
  }

  static Map<String, double> groupSum(
    List<Map<String, dynamic>> records, {
    required String groupField,
    required String valueField,
    Map<String, dynamic> filter = const {},
  }) {
    final grouped = <String, double>{};
    for (final r in records) {
      if (filter.isNotEmpty && !matchesFilter(r, filter)) {
        continue;
      }
      final val = tryToDouble(r[valueField]);
      if (val == null) {
        continue;
      }
      final key = (r[groupField]?.toString().trim().isNotEmpty ?? false)
          ? r[groupField].toString().trim()
          : 'Other';
      grouped[key] = (grouped[key] ?? 0) + val;
    }
    return grouped;
  }

  static Map<String, double> customerBalances(
    List<Map<String, dynamic>> records,
  ) {
    final balances = <String, double>{};
    for (final r in records) {
      final customer = r['customer']?.toString().trim() ?? 'Unknown';
      final delta = toDouble(r['debit']) - toDouble(r['credit']);
      balances[customer] = (balances[customer] ?? 0) + delta;
    }
    return balances;
  }

  static int? parseMinutes(String? timeStr) {
    if (timeStr == null) {
      return null;
    }
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(timeStr.trim());
    if (match == null) {
      return null;
    }
    final h = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!);
    if (h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return h * 60 + m;
  }

  static String formatMinutes(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static List<ScheduleConflict> detectScheduleConflicts(
    List<Map<String, dynamic>> records,
  ) {
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final r in records) {
      final day = (r['day']?.toString() ?? '').trim().toLowerCase();
      if (day.isEmpty) {
        continue;
      }
      byDay.putIfAbsent(day, () => []).add(r);
    }

    final conflicts = <ScheduleConflict>[];
    for (final entry in byDay.entries) {
      final sessions = List<Map<String, dynamic>>.from(entry.value)
        ..sort(
          (a, b) => (parseMinutes(a['start_time']?.toString()) ?? 0).compareTo(
            parseMinutes(b['start_time']?.toString()) ?? 0,
          ),
        );
      for (var i = 0; i < sessions.length; i++) {
        final aStart = parseMinutes(sessions[i]['start_time']?.toString());
        final aEnd = parseMinutes(sessions[i]['end_time']?.toString());
        if (aStart == null || aEnd == null) {
          continue;
        }
        for (var j = i + 1; j < sessions.length; j++) {
          final bStart = parseMinutes(sessions[j]['start_time']?.toString());
          final bEnd = parseMinutes(sessions[j]['end_time']?.toString());
          if (bStart == null || bEnd == null) {
            continue;
          }
          if (bStart < aEnd && aStart < bEnd) {
            conflicts.add(
              ScheduleConflict(
                day: sessions[i]['day']?.toString() ?? entry.key,
                firstTitle: sessions[i]['subject']?.toString() ?? 'Session A',
                secondTitle: sessions[j]['subject']?.toString() ?? 'Session B',
                overlapStart: formatMinutes(bStart > aStart ? bStart : aStart),
                overlapEnd: formatMinutes(aEnd < bEnd ? aEnd : bEnd),
              ),
            );
          }
        }
      }
    }
    return conflicts;
  }

  static List<StudySlot> findAvailableSlots(
    List<Map<String, dynamic>> scheduleRecords, {
    int dayStartMin = 8 * 60,
    int dayEndMin = 20 * 60,
    int minSlotMinutes = 60,
  }) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];
    final slots = <StudySlot>[];
    for (final day in days) {
      final busy = <(int, int)>[];
      for (final r in scheduleRecords) {
        if ((r['day']?.toString() ?? '').toLowerCase() != day.toLowerCase()) {
          continue;
        }
        final s = parseMinutes(r['start_time']?.toString());
        final e = parseMinutes(r['end_time']?.toString());
        if (s != null && e != null && e > s) {
          busy.add((s, e));
        }
      }
      busy.sort((a, b) => a.$1.compareTo(b.$1));
      var cursor = dayStartMin;
      for (final interval in busy) {
        if (interval.$1 - cursor >= minSlotMinutes) {
          slots.add(
            StudySlot(
              day: day,
              startTime: formatMinutes(cursor),
              endTime: formatMinutes(interval.$1),
              durationMinutes: interval.$1 - cursor,
            ),
          );
        }
        if (interval.$2 > cursor) {
          cursor = interval.$2;
        }
      }
      if (dayEndMin - cursor >= minSlotMinutes) {
        slots.add(
          StudySlot(
            day: day,
            startTime: formatMinutes(cursor),
            endTime: formatMinutes(dayEndMin),
            durationMinutes: dayEndMin - cursor,
          ),
        );
      }
    }
    return slots;
  }

  static String formatInr(double value, {String locale = 'en'}) {
    final intlLocale = switch (locale) {
      'hi' => 'hi_IN',
      'te' => 'te_IN',
      _ => 'en_IN',
    };
    try {
      return NumberFormat.currency(
        locale: intlLocale,
        symbol: '₹',
        decimalDigits: value == value.roundToDouble() ? 0 : 2,
      ).format(value);
    } catch (_) {
      return '₹${value.toStringAsFixed(2)}';
    }
  }
}

class ScheduleConflict {
  const ScheduleConflict({
    required this.day,
    required this.firstTitle,
    required this.secondTitle,
    required this.overlapStart,
    required this.overlapEnd,
  });

  final String day;
  final String firstTitle;
  final String secondTitle;
  final String overlapStart;
  final String overlapEnd;
}

class StudySlot {
  const StudySlot({
    required this.day,
    required this.startTime,
    required this.endTime,
    required this.durationMinutes,
  });

  final String day;
  final String startTime;
  final String endTime;
  final int durationMinutes;
}
