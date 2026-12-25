import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../domain/spec/anything_spec.dart';
import '../domain/spec/spec_validator.dart';

class ExistingAppMatch {
  const ExistingAppMatch({
    required this.workspaceId,
    required this.title,
    required this.domainSignature,
    required this.collectionIds,
  });

  final String workspaceId;
  final String title;
  final String domainSignature;
  final List<String> collectionIds;
}

class ExtractedRow {
  const ExtractedRow({
    required this.collectionId,
    required this.data,
    required this.sourceLocator,
    this.confidence = 0.88,
  });

  final String collectionId;
  final Map<String, dynamic> data;
  final String sourceLocator;
  final double confidence;
}

class LocalExtractionResult {
  const LocalExtractionResult({
    required this.operation, // CREATE | APPEND | CLARIFY
    required this.targetWorkspaceId,
    required this.domainSignature,
    required this.confidence,
    required this.summary,
    this.spec,
    this.records = const [],
    this.clarificationOptions = const [],
  });

  final String operation;
  final String targetWorkspaceId;
  final String domainSignature;
  final double confidence;
  final String summary;
  final AnythingSpec? spec;
  final List<ExtractedRow> records;
  final List<String> clarificationOptions;
}

/// Pure-Dart offline deterministic extractor (0 API credits).
///
/// Mirrors the smart routing rule: reuse existing application definitions by
/// `domainSignature` whenever similar information arrives again.
class LocalExtractor {
  const LocalExtractor._();

  static const _uuid = Uuid();

  static String contentHash(String text) => sha256
      .convert(utf8.encode(text.trim().replaceAll('\r\n', '\n')))
      .toString();

  static final _inrAmountRe = RegExp(
    r'(?:₹|rs\.?|inr)\s*([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );
  static final _isoDateRe = RegExp(r'\b(\d{4}-\d{2}-\d{2})\b');
  static final _timetableRe = RegExp(
    r'^(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)\s*\|\s*(\d{1,2}:\d{2})\s*-\s*(\d{1,2}:\d{2})\s*\|\s*([^|]+)(?:\|\s*([^|]+))?(?:\|\s*([^|]+))?',
    caseSensitive: false,
  );
  static final _khataRe = RegExp(
    r'^(\d{4}-\d{2}-\d{2})\s*\|\s*([^|]+)\|\s*([^|]+)\|\s*Debit:\s*(?:₹|rs\.?)?\s*([\d,]+(?:\.\d{1,2})?)\s*\|\s*Credit:\s*(?:₹|rs\.?)?\s*([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );
  static final _checkboxRe = RegExp(r'^\s*-\s*\[([ xX])\]\s+(.+)$');

  static double _parseNum(String raw) =>
      double.tryParse(raw.replaceAll(',', '').trim()) ?? 0;

  static String _slug(String value) {
    final cleaned = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty || !RegExp(r'^[a-z]').hasMatch(cleaned)) {
      return 'f_${cleaned.isEmpty ? 'field' : cleaned}';
    }
    return cleaned.length > 40 ? cleaned.substring(0, 40) : cleaned;
  }

  static ExistingAppMatch? _matchSignature(
    List<ExistingAppMatch> existing,
    String sig,
  ) {
    for (final ws in existing) {
      if (ws.domainSignature == sig) return ws;
    }
    return null;
  }

  static LocalExtractionResult extract({
    required String sourceId,
    required String text,
    String sourceKind = 'text',
    String language = 'en',
    List<ExistingAppMatch> existing = const [],
    String? preferredWorkspaceId,
  }) {
    final trimmed = text.trim();
    final lines = trimmed
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trimRight())
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      throw const FormatException('Cannot organize empty input.');
    }

    // 1. Weekly timetable
    final ttMatches = lines
        .map((l) => _timetableRe.firstMatch(l.trim()))
        .whereType<RegExpMatch>()
        .toList();
    if (ttMatches.length >= 2) {
      final records = <ExtractedRow>[
        for (var i = 0; i < ttMatches.length; i++)
          ExtractedRow(
            collectionId: 'classes',
            sourceLocator: 'line:${i + 1}',
            confidence: 0.95,
            data: {
              'day': _titleCase(ttMatches[i].group(1)!),
              'start_time': ttMatches[i].group(2)!,
              'end_time': ttMatches[i].group(3)!,
              'subject': ttMatches[i].group(4)!.trim(),
              'room': (ttMatches[i].group(5) ?? '').trim(),
              'instructor': (ttMatches[i].group(6) ?? '').trim(),
            },
          ),
      ];
      final existingWs = _matchSignature(existing, 'weekly_schedule');
      if (existingWs != null && preferredWorkspaceId == null) {
        return LocalExtractionResult(
          operation: 'APPEND',
          targetWorkspaceId: existingWs.workspaceId,
          domainSignature: 'weekly_schedule',
          confidence: 0.93,
          summary:
              'Appended ${records.length} sessions to "${existingWs.title}".',
          records: records,
        );
      }
      final wsId = preferredWorkspaceId ?? 'ws_${_uuid.v4().substring(0, 8)}';
      final title = _timetableRe.hasMatch(lines.first.trim())
          ? 'Weekly Schedule'
          : lines.first.trim();
      final spec = validateAnythingSpec(
        AnythingSpec(
          workspaceId: wsId,
          appDefinitionId: 'def_weekly_schedule_v1',
          domainSignature: 'weekly_schedule',
          title: _clip(title, 80),
          description: 'Interactive weekly timetable with overlap detection.',
          icon: 'calendar_today',
          language: language,
          collections: const [
            CollectionSpec(
              id: 'classes',
              name: 'Classes',
              primaryField: 'subject',
              fields: [
                FieldSpec(
                  id: 'day',
                  label: 'Day',
                  type: 'category',
                  required: true,
                ),
                FieldSpec(
                  id: 'start_time',
                  label: 'Start',
                  type: 'string',
                  required: true,
                ),
                FieldSpec(
                  id: 'end_time',
                  label: 'End',
                  type: 'string',
                  required: true,
                ),
                FieldSpec(
                  id: 'subject',
                  label: 'Subject',
                  type: 'string',
                  required: true,
                ),
                FieldSpec(id: 'room', label: 'Room', type: 'string'),
                FieldSpec(
                  id: 'instructor',
                  label: 'Instructor',
                  type: 'string',
                ),
              ],
              calculations: [
                CalculationSpec(
                  id: 'total_classes',
                  label: 'Sessions',
                  operation: 'count',
                ),
                CalculationSpec(
                  id: 'conflicts',
                  label: 'Overlaps',
                  operation: 'conflict_count',
                ),
              ],
            ),
          ],
          views: const [
            ViewSpec(
              id: 'v_schedule',
              title: 'Weekly View',
              collectionId: 'classes',
              viewType: 'schedule',
            ),
            ViewSpec(
              id: 'v_table',
              title: 'All Sessions',
              collectionId: 'classes',
              viewType: 'table',
            ),
          ],
          components: const [
            ComponentSpec(
              id: 'root',
              type: 'Column',
              children: ['kpis', 'sched', 'tbl'],
            ),
            ComponentSpec(
              id: 'kpis',
              type: 'Row',
              children: ['m_count', 'm_conflicts'],
            ),
            ComponentSpec(
              id: 'm_count',
              type: 'Metric',
              title: 'Sessions',
              collectionId: 'classes',
              binding: {'calculation_id': 'total_classes'},
            ),
            ComponentSpec(
              id: 'm_conflicts',
              type: 'Metric',
              title: 'Overlaps',
              collectionId: 'classes',
              binding: {'calculation_id': 'conflicts'},
            ),
            ComponentSpec(
              id: 'sched',
              type: 'WeeklySchedule',
              title: 'Weekly Timetable',
              collectionId: 'classes',
              viewId: 'v_schedule',
            ),
            ComponentSpec(
              id: 'tbl',
              type: 'EditableTable',
              title: 'Sessions',
              collectionId: 'classes',
              viewId: 'v_table',
            ),
          ],
          sourceIds: [sourceId],
        ),
      );
      return LocalExtractionResult(
        operation: 'CREATE',
        targetWorkspaceId: wsId,
        domainSignature: 'weekly_schedule',
        confidence: 0.94,
        summary: 'Created weekly schedule with ${records.length} sessions.',
        spec: spec,
        records: records,
      );
    }

    // 2. Shop register / khata
    final khataMatches = lines
        .map((l) => _khataRe.firstMatch(l.trim()))
        .whereType<RegExpMatch>()
        .toList();
    if (khataMatches.isNotEmpty) {
      final records = <ExtractedRow>[
        for (var i = 0; i < khataMatches.length; i++)
          ExtractedRow(
            collectionId: 'ledger',
            sourceLocator: 'line:${i + 1}',
            confidence: 0.93,
            data: {
              'date': khataMatches[i].group(1)!,
              'customer': khataMatches[i].group(2)!.trim(),
              'note': khataMatches[i].group(3)!.trim(),
              'debit': _parseNum(khataMatches[i].group(4)!),
              'credit': _parseNum(khataMatches[i].group(5)!),
            },
          ),
      ];
      final existingWs = _matchSignature(existing, 'ledger_register');
      if (existingWs != null && preferredWorkspaceId == null) {
        return LocalExtractionResult(
          operation: 'APPEND',
          targetWorkspaceId: existingWs.workspaceId,
          domainSignature: 'ledger_register',
          confidence: 0.92,
          summary:
              'Appended ${records.length} ledger entries to "${existingWs.title}".',
          records: records,
        );
      }
      final wsId = preferredWorkspaceId ?? 'ws_${_uuid.v4().substring(0, 8)}';
      final title = _khataRe.hasMatch(lines.first.trim())
          ? 'Business Register'
          : lines.first.trim();
      final spec = validateAnythingSpec(
        AnythingSpec(
          workspaceId: wsId,
          appDefinitionId: 'def_ledger_register_v1',
          domainSignature: 'ledger_register',
          title: _clip(title, 80),
          description: 'Customer khata with deterministic outstanding balance.',
          icon: 'account_balance_wallet',
          language: language,
          collections: const [
            CollectionSpec(
              id: 'ledger',
              name: 'Transactions',
              primaryField: 'customer',
              fields: [
                FieldSpec(
                  id: 'date',
                  label: 'Date',
                  type: 'date',
                  required: true,
                ),
                FieldSpec(
                  id: 'customer',
                  label: 'Customer',
                  type: 'string',
                  required: true,
                ),
                FieldSpec(id: 'note', label: 'Note', type: 'string'),
                FieldSpec(
                  id: 'debit',
                  label: 'Debit',
                  type: 'currency',
                  required: true,
                ),
                FieldSpec(
                  id: 'credit',
                  label: 'Credit',
                  type: 'currency',
                  required: true,
                ),
              ],
              calculations: [
                CalculationSpec(
                  id: 'outstanding',
                  label: 'Outstanding',
                  operation: 'balance',
                  debitFieldId: 'debit',
                  creditFieldId: 'credit',
                ),
                CalculationSpec(
                  id: 'total_debit',
                  label: 'Billed',
                  operation: 'sum',
                  fieldId: 'debit',
                ),
                CalculationSpec(
                  id: 'total_credit',
                  label: 'Collected',
                  operation: 'sum',
                  fieldId: 'credit',
                ),
              ],
            ),
          ],
          views: const [
            ViewSpec(
              id: 'v_ledger',
              title: 'Ledger',
              collectionId: 'ledger',
              viewType: 'table',
              sortBy: 'date',
              sortDesc: true,
            ),
          ],
          components: const [
            ComponentSpec(
              id: 'root',
              type: 'Column',
              children: ['kpis', 'balances', 'tbl'],
            ),
            ComponentSpec(
              id: 'kpis',
              type: 'Row',
              children: ['m_due', 'm_paid'],
            ),
            ComponentSpec(
              id: 'm_due',
              type: 'Metric',
              title: 'Outstanding',
              collectionId: 'ledger',
              binding: {'calculation_id': 'outstanding'},
            ),
            ComponentSpec(
              id: 'm_paid',
              type: 'Metric',
              title: 'Collected',
              collectionId: 'ledger',
              binding: {'calculation_id': 'total_credit'},
            ),
            ComponentSpec(
              id: 'balances',
              type: 'BarChart',
              title: 'Customer Balances',
              collectionId: 'ledger',
              props: {'mode': 'customer_balance'},
            ),
            ComponentSpec(
              id: 'tbl',
              type: 'EditableTable',
              title: 'Register Entries',
              collectionId: 'ledger',
              viewId: 'v_ledger',
            ),
          ],
          sourceIds: [sourceId],
        ),
      );
      return LocalExtractionResult(
        operation: 'CREATE',
        targetWorkspaceId: wsId,
        domainSignature: 'ledger_register',
        confidence: 0.92,
        summary: 'Created business register with ${records.length} entries.',
        spec: spec,
        records: records,
      );
    }

    // 3. Receipt / expense (supports EN, Telugu, Hindi markers)
    final amounts = _inrAmountRe
        .allMatches(trimmed)
        .map((m) => _parseNum(m.group(1)!))
        .toList();
    final low = trimmed.toLowerCase();
    final looksLikeReceipt =
        amounts.isNotEmpty &&
        (low.contains('total') ||
            low.contains('receipt') ||
            low.contains('gst') ||
            low.contains('payment') ||
            trimmed.contains('మొత్తం') ||
            trimmed.contains('రసీదు') ||
            trimmed.contains('कुल'));
    if (looksLikeReceipt) {
      final totalMatch = RegExp(
        r'(?:total|మొత్తం|कुल)\s*[:\-]?\s*(?:₹|rs\.?|inr)?\s*([\d,]+(?:\.\d{1,2})?)',
        caseSensitive: false,
      ).firstMatch(trimmed);
      final amount = totalMatch != null
          ? _parseNum(totalMatch.group(1)!)
          : amounts.reduce((a, b) => a > b ? a : b);
      final dateMatch = _isoDateRe.firstMatch(trimmed);
      final catMatch = RegExp(
        r'(?:category|వర్గం)\s*[:\-]\s*(.+)',
        caseSensitive: false,
      ).firstMatch(trimmed);
      final merchant = lines.firstWhere(
        (l) => !RegExp(
          r'^(date|receipt|category|తేదీ)',
          caseSensitive: false,
        ).hasMatch(l.trim()),
        orElse: () => 'Merchant',
      );
      final record = ExtractedRow(
        collectionId: 'expenses',
        sourceLocator: 'line:1',
        confidence: 0.90,
        data: {
          'date':
              dateMatch?.group(1) ??
              DateTime.now().toIso8601String().substring(0, 10),
          'merchant': _clip(merchant.trim(), 80),
          'category': _clip(catMatch?.group(1)?.trim() ?? 'General', 40),
          'amount': amount,
          'payment_method': low.contains('upi')
              ? 'UPI'
              : (low.contains('card')
                    ? 'Card'
                    : (low.contains('cash') ? 'Cash' : 'Other')),
        },
      );
      final existingWs = _matchSignature(existing, 'expense_tracker');
      if (existingWs != null && preferredWorkspaceId == null) {
        return LocalExtractionResult(
          operation: 'APPEND',
          targetWorkspaceId: existingWs.workspaceId,
          domainSignature: 'expense_tracker',
          confidence: 0.92,
          summary:
              'Added ₹${amount.toStringAsFixed(2)} receipt to existing "${existingWs.title}".',
          records: [record],
        );
      }
      final wsId = preferredWorkspaceId ?? 'ws_${_uuid.v4().substring(0, 8)}';
      final spec = validateAnythingSpec(
        AnythingSpec(
          workspaceId: wsId,
          appDefinitionId: 'def_expense_tracker_v1',
          domainSignature: 'expense_tracker',
          title: 'Expenses',
          description: 'Reusable expense tracker updated automatically as receipts arrive.',
          icon: 'receipt_long',
          language: language,
          collections: const [
            CollectionSpec(
              id: 'expenses',
              name: 'Expenses',
              primaryField: 'merchant',
              fields: [
                FieldSpec(
                  id: 'date',
                  label: 'Date',
                  type: 'date',
                  required: true,
                ),
                FieldSpec(
                  id: 'merchant',
                  label: 'Merchant',
                  type: 'string',
                  required: true,
                ),
                FieldSpec(id: 'category', label: 'Category', type: 'category'),
                FieldSpec(
                  id: 'amount',
                  label: 'Amount',
                  type: 'currency',
                  required: true,
                ),
                FieldSpec(
                  id: 'payment_method',
                  label: 'Payment',
                  type: 'category',
                ),
              ],
              calculations: [
                CalculationSpec(
                  id: 'total_spend',
                  label: 'Total Spent',
                  operation: 'sum',
                  fieldId: 'amount',
                ),
                CalculationSpec(
                  id: 'tx_count',
                  label: 'Receipts',
                  operation: 'count',
                ),
              ],
            ),
          ],
          views: const [
            ViewSpec(
              id: 'v_tbl',
              title: 'Transactions',
              collectionId: 'expenses',
              viewType: 'table',
              sortBy: 'date',
              sortDesc: true,
            ),
            ViewSpec(
              id: 'v_chart',
              title: 'By Category',
              collectionId: 'expenses',
              viewType: 'chart',
              groupBy: 'category',
            ),
          ],
          components: const [
            ComponentSpec(
              id: 'root',
              type: 'Column',
              children: ['kpis', 'chart', 'tbl'],
            ),
            ComponentSpec(
              id: 'kpis',
              type: 'Row',
              children: ['m_total', 'm_count'],
            ),
            ComponentSpec(
              id: 'm_total',
              type: 'Metric',
              title: 'Total Spent',
              collectionId: 'expenses',
              binding: {'calculation_id': 'total_spend', 'format': 'currency'},
            ),
            ComponentSpec(
              id: 'm_count',
              type: 'Metric',
              title: 'Receipts',
              collectionId: 'expenses',
              binding: {'calculation_id': 'tx_count'},
            ),
            ComponentSpec(
              id: 'chart',
              type: 'BarChart',
              title: 'Spend by Category',
              collectionId: 'expenses',
              viewId: 'v_chart',
              props: {'group_by': 'category', 'value_field': 'amount'},
            ),
            ComponentSpec(
              id: 'tbl',
              type: 'EditableTable',
              title: 'Transaction History',
              collectionId: 'expenses',
              viewId: 'v_tbl',
            ),
          ],
          sourceIds: [sourceId],
        ),
      );
      return LocalExtractionResult(
        operation: 'CREATE',
        targetWorkspaceId: wsId,
        domainSignature: 'expense_tracker',
        confidence: 0.90,
        summary: 'Created Expenses tracker from receipt.',
        spec: spec,
        records: [record],
      );
    }

    // 4. Checklist / Exam syllabus
    final checklistRows = <ExtractedRow>[];
    var currentSubject = '';
    var currentChapter = '';
    for (var i = 0; i < lines.length; i++) {
      final ln = lines[i].trim();
      if (ln.toLowerCase().startsWith('subject:')) {
        currentSubject = ln.substring(ln.indexOf(':') + 1).trim();
      } else if (ln.toLowerCase().startsWith('chapter')) {
        currentChapter = ln;
      } else {
        final m = _checkboxRe.firstMatch(lines[i]);
        if (m != null) {
          checklistRows.add(
            ExtractedRow(
              collectionId: 'items',
              sourceLocator: 'line:${i + 1}',
              confidence: 0.92,
              data: {
                'title': m.group(2)!.trim(),
                'done': m.group(1)!.toLowerCase() == 'x',
                'subject': currentSubject.isEmpty ? 'General' : currentSubject,
                'chapter': currentChapter.isEmpty ? 'Overview' : currentChapter,
              },
            ),
          );
        }
      }
    }
    if (checklistRows.isNotEmpty) {
      final wsId = preferredWorkspaceId ?? 'ws_${_uuid.v4().substring(0, 8)}';
      final title = _checkboxRe.hasMatch(lines.first)
          ? 'Checklist'
          : lines.first.trim();
      final isSyllabus = low.contains('syllabus') || currentSubject.isNotEmpty;
      final spec = validateAnythingSpec(
        AnythingSpec(
          workspaceId: wsId,
          appDefinitionId: isSyllabus ? 'def_syllabus_v1' : 'def_checklist_v1',
          domainSignature: isSyllabus ? 'exam_syllabus' : 'checklist',
          title: _clip(title, 80),
          description: 'Hierarchical checklist with completion tracking.',
          icon: 'checklist',
          language: language,
          collections: const [
            CollectionSpec(
              id: 'items',
              name: 'Topics & Tasks',
              primaryField: 'title',
              fields: [
                FieldSpec(
                  id: 'title',
                  label: 'Topic',
                  type: 'string',
                  required: true,
                ),
                FieldSpec(
                  id: 'done',
                  label: 'Done',
                  type: 'boolean',
                  required: true,
                ),
                FieldSpec(id: 'subject', label: 'Subject', type: 'category'),
                FieldSpec(id: 'chapter', label: 'Chapter', type: 'string'),
              ],
              calculations: [
                CalculationSpec(
                  id: 'progress',
                  label: 'Progress',
                  operation: 'completion_ratio',
                  fieldId: 'done',
                ),
                CalculationSpec(
                  id: 'count_all',
                  label: 'Total',
                  operation: 'count',
                ),
              ],
            ),
          ],
          views: const [
            ViewSpec(
              id: 'v_check',
              title: 'Checklist',
              collectionId: 'items',
              viewType: 'checklist',
              groupBy: 'subject',
            ),
          ],
          components: [
            const ComponentSpec(
              id: 'root',
              type: 'Column',
              children: ['prog', 'chk'],
            ),
            const ComponentSpec(
              id: 'prog',
              type: 'ProgressTracker',
              title: 'Completion',
              collectionId: 'items',
              binding: {'calculation_id': 'progress'},
            ),
            ComponentSpec(
              id: 'chk',
              type: 'Checklist',
              title: _clip(title, 80),
              collectionId: 'items',
              viewId: 'v_check',
            ),
          ],
          sourceIds: [sourceId],
        ),
      );
      return LocalExtractionResult(
        operation: 'CREATE',
        targetWorkspaceId: wsId,
        domainSignature: spec.domainSignature,
        confidence: 0.91,
        summary: 'Created checklist with ${checklistRows.length} items.',
        spec: spec,
        records: checklistRows,
      );
    }

    // 5. CSV or pipe-delimited table (unknown domains!)
    final firstHasPipe = lines.first.contains('|');
    final secondHasPipe =
        lines.length >= 3 && lines[1].contains('|') && lines[2].contains('|');
    final isCsvLike =
        sourceKind == 'csv' ||
        (lines.length >= 2 && ','.allMatches(lines.first).length >= 2);
    if (isCsvLike || firstHasPipe || secondHasPipe) {
      final delimiter = (sourceKind != 'csv' && (firstHasPipe || secondHasPipe))
          ? '|'
          : ',';
      final startIdx = (delimiter == '|' && !firstHasPipe && secondHasPipe)
          ? 1
          : 0;
      final tableLines = lines.sublist(startIdx);
      final parsed = tableLines
          .map((l) => _splitCsvLine(l, delimiter))
          .where((r) => r.any((c) => c.isNotEmpty))
          .toList();
      if (parsed.length >= 2) {
        final headers = parsed.first;
        final dataRows = parsed.sublist(1);
        final fields = <FieldSpec>[];
        final used = <String>{};
        for (var i = 0; i < headers.length; i++) {
          var fid = _slug(headers[i].isEmpty ? 'col_${i + 1}' : headers[i]);
          while (!used.add(fid)) {
            fid = '${fid}_${i + 1}';
          }
          final samples = dataRows
              .where((r) => i < r.length && r[i].isNotEmpty)
              .map((r) => r[i])
              .toList();
          var ftype = 'string';
          if (samples.isNotEmpty &&
              samples.every(
                (v) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v),
              )) {
            ftype = 'date';
          } else if (samples.isNotEmpty &&
              samples.every((v) => RegExp(r'^-?\d+$').hasMatch(v))) {
            ftype = 'integer';
          } else if (samples.isNotEmpty &&
              samples.every(
                (v) =>
                    RegExp(r'^-?\d+(?:\.\d+)?$')
                        .hasMatch(v.replaceAll(',', '')),
              )) {
            ftype =
                (fid.contains('amount') ||
                    fid.contains('price') ||
                    fid.contains('total'))
                ? 'currency'
                : 'decimal';
          }
          fields.add(
            FieldSpec(
              id: fid,
              label: headers[i].isEmpty ? fid : headers[i],
              type: ftype,
            ),
          );
        }

        // Reuse existing expense tracker if CSV matches expense headers
        final fieldIds = fields.map((f) => f.id).toSet();
        if (fieldIds.contains('merchant') && fieldIds.contains('amount')) {
          final existingWs = _matchSignature(existing, 'expense_tracker');
          if (existingWs != null && preferredWorkspaceId == null) {
            final rows = _rowsFromTable(dataRows, fields, 'expenses');
            return LocalExtractionResult(
              operation: 'APPEND',
              targetWorkspaceId: existingWs.workspaceId,
              domainSignature: 'expense_tracker',
              confidence: 0.90,
              summary:
                  'Imported ${rows.length} CSV rows into "${existingWs.title}".',
              records: rows,
            );
          }
        }

        final colId =
            (fieldIds.contains('merchant') && fieldIds.contains('amount'))
            ? 'expenses'
            : 'records';
        final sig = colId == 'expenses'
            ? 'expense_tracker'
            : 'table_${fields.take(3).map((f) => f.id).join('_')}';
        final rows = _rowsFromTable(dataRows, fields, colId);
        final title = startIdx == 1
            ? lines.first.trim()
            : (colId == 'expenses' ? 'Expenses' : 'Structured Data');
        final calcs = <CalculationSpec>[
          const CalculationSpec(
            id: 'cnt',
            label: 'Records',
            operation: 'count',
          ),
        ];
        final currencyField = fields
            .where((f) => f.type == 'currency')
            .firstOrNull;
        if (currencyField != null) {
          calcs.add(
            CalculationSpec(
              id: 'total_spend',
              label: 'Total ${currencyField.label}',
              operation: 'sum',
              fieldId: currencyField.id,
            ),
          );
        }
        final wsId = preferredWorkspaceId ?? 'ws_${_uuid.v4().substring(0, 8)}';
        final components = <ComponentSpec>[
          ComponentSpec(
            id: 'root',
            type: 'Column',
            children: [
              'kpis',
              if (currencyField != null && fieldIds.contains('category'))
                'chart',
              'tbl',
            ],
          ),
          ComponentSpec(
            id: 'kpis',
            type: 'Row',
            children: [if (currencyField != null) 'm_sum', 'm_cnt'],
          ),
          if (currencyField != null)
            ComponentSpec(
              id: 'm_sum',
              type: 'Metric',
              title: 'Total ${currencyField.label}',
              collectionId: colId,
              binding: const {
                'calculation_id': 'total_spend',
                'format': 'currency',
              },
            ),
          ComponentSpec(
            id: 'm_cnt',
            type: 'Metric',
            title: 'Records',
            collectionId: colId,
            binding: const {'calculation_id': 'cnt'},
          ),
          if (currencyField != null && fieldIds.contains('category'))
            ComponentSpec(
              id: 'chart',
              type: 'BarChart',
              title: 'By Category',
              collectionId: colId,
              props: {'group_by': 'category', 'value_field': currencyField.id},
            ),
          ComponentSpec(
            id: 'tbl',
            type: 'EditableTable',
            title: _clip(title, 80),
            collectionId: colId,
            viewId: 'v_tbl',
          ),
        ];
        final spec = validateAnythingSpec(
          AnythingSpec(
            workspaceId: wsId,
            appDefinitionId: 'def_$sig',
            domainSignature: sig,
            title: _clip(title, 80),
            description: 'Automatically inferred tabular workspace.',
            icon: colId == 'expenses' ? 'receipt_long' : 'table_chart',
            language: language,
            collections: [
              CollectionSpec(
                id: colId,
                name: _clip(title, 60),
                primaryField: fields.first.id,
                fields: fields,
                calculations: calcs,
              ),
            ],
            views: [
              ViewSpec(
                id: 'v_tbl',
                title: 'Table',
                collectionId: colId,
                viewType: 'table',
              ),
            ],
            components: components,
            sourceIds: [sourceId],
          ),
        );
        return LocalExtractionResult(
          operation: 'CREATE',
          targetWorkspaceId: wsId,
          domainSignature: sig,
          confidence: 0.89,
          summary: 'Inferred ${fields.length} columns and ${rows.length} rows.',
          spec: spec,
          records: rows,
        );
      }
    }

    // 6. Generic searchable notes fallback
    final wsId = preferredWorkspaceId ?? 'ws_${_uuid.v4().substring(0, 8)}';
    final title = _clip(lines.first.trim(), 60);
    final bodyLines = lines.length > 1 ? lines.sublist(1) : lines;
    final rows = [
      for (var i = 0; i < bodyLines.length; i++)
        ExtractedRow(
          collectionId: 'notes',
          sourceLocator: 'line:${i + 1}',
          confidence: 0.75,
          data: {
            'entry': bodyLines[i].trim().replaceFirst(RegExp(r'^[-*•]\s*'), ''),
            'source_tag': sourceKind,
          },
        ),
    ];
    final spec = validateAnythingSpec(
      AnythingSpec(
        workspaceId: wsId,
        appDefinitionId: 'def_generic_notes_v1',
        domainSignature: 'generic_notes',
        title: title,
        description: 'Generic structured workspace; evolve anytime with edits or comments.',
        icon: 'notes',
        language: language,
        collections: const [
          CollectionSpec(
            id: 'notes',
            name: 'Entries',
            primaryField: 'entry',
            fields: [
              FieldSpec(
                id: 'entry',
                label: 'Entry',
                type: 'string',
                required: true,
              ),
              FieldSpec(id: 'source_tag', label: 'Source', type: 'category'),
            ],
            calculations: [
              CalculationSpec(id: 'cnt', label: 'Entries', operation: 'count'),
            ],
          ),
        ],
        views: const [
          ViewSpec(
            id: 'v_list',
            title: 'Entries',
            collectionId: 'notes',
            viewType: 'list',
          ),
        ],
        components: [
          const ComponentSpec(
            id: 'root',
            type: 'Column',
            children: ['m_cnt', 'lst'],
          ),
          const ComponentSpec(
            id: 'm_cnt',
            type: 'Metric',
            title: 'Entries',
            collectionId: 'notes',
            binding: {'calculation_id': 'cnt'},
          ),
          ComponentSpec(
            id: 'lst',
            type: 'SearchableList',
            title: title,
            collectionId: 'notes',
            viewId: 'v_list',
          ),
        ],
        sourceIds: [sourceId],
      ),
    );
    return LocalExtractionResult(
      operation: 'CREATE',
      targetWorkspaceId: wsId,
      domainSignature: 'generic_notes',
      confidence: 0.72,
      summary: 'Created searchable workspace locally (₹0.00 credits).',
      spec: spec,
      records: rows,
    );
  }

  static List<ExtractedRow> _rowsFromTable(
    List<List<String>> dataRows,
    List<FieldSpec> fields,
    String colId,
  ) {
    final rows = <ExtractedRow>[];
    for (var r = 0; r < dataRows.length; r++) {
      final item = <String, dynamic>{};
      for (var c = 0; c < fields.length; c++) {
        final raw = c < dataRows[r].length ? dataRows[r][c] : '';
        final f = fields[c];
        if (f.type == 'integer') {
          item[f.id] = int.tryParse(raw) ?? 0;
        } else if (f.type == 'decimal' || f.type == 'currency') {
          item[f.id] = _parseNum(raw);
        } else {
          item[f.id] = raw;
        }
      }
      rows.add(
        ExtractedRow(
          collectionId: colId,
          sourceLocator: 'row:${r + 1}',
          data: item,
        ),
      );
    }
    return rows;
  }

  static List<String> _splitCsvLine(String line, String delimiter) {
    final out = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if (ch == delimiter && !inQuotes) {
        out.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    out.add(buf.toString().trim());
    return out;
  }

  static String _titleCase(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

  static String _clip(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}
