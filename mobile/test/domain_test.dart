import 'package:flutter_test/flutter_test.dart';

import 'package:anything/domain/calculator.dart';
import 'package:anything/domain/retrieval/hybrid_retriever.dart';
import 'package:anything/domain/rules/rule_engine.dart';
import 'package:anything/domain/spec/anything_spec.dart';
import 'package:anything/domain/spec/spec_validator.dart';
import 'package:anything/services/local_extractor.dart';
import 'package:anything/services/sample_data.dart';

void main() {
  test('expenses receipt 1 creates tracker and receipt 2 appends cleanly', () {
    final r1 = kSampleInputs.firstWhere((s) => s.id == 'receipt_1');
    final r2 = kSampleInputs.firstWhere((s) => s.id == 'receipt_2');

    final res1 = LocalExtractor.extract(sourceId: 's1', text: r1.content);
    expect(res1.operation, 'CREATE');
    expect(res1.domainSignature, 'expense_tracker');
    expect(res1.records.single.data['amount'], 309.75);

    final res2 = LocalExtractor.extract(
      sourceId: 's2',
      text: r2.content,
      existing: [
        ExistingAppMatch(
          workspaceId: res1.targetWorkspaceId,
          title: 'Expenses',
          domainSignature: res1.domainSignature,
          collectionIds: const ['expenses'],
        ),
      ],
    );
    expect(res2.operation, 'APPEND');
    expect(res2.targetWorkspaceId, res1.targetWorkspaceId);
    expect(res2.records.single.data['amount'], 330.0);

    final total = DeterministicCalculator.evaluate(
      const CalculationSpec(
        id: 'total',
        label: 'Total',
        operation: 'sum',
        fieldId: 'amount',
      ),
      [res1.records.single.data, res2.records.single.data],
    );
    expect(total, closeTo(639.75, 0.001));
  });

  test('timetable detects Tuesday overlap and computes free study slots', () {
    final tt = kSampleInputs.firstWhere((s) => s.id == 'timetable');
    final res = LocalExtractor.extract(sourceId: 's_tt', text: tt.content);
    expect(res.operation, 'CREATE');
    final rows = res.records.map((r) => r.data).toList();
    final conflicts = DeterministicCalculator.detectScheduleConflicts(rows);
    expect(conflicts.length, 1);
    expect(conflicts.first.day, 'Tuesday');
    expect(conflicts.first.overlapStart, '10:30');
    expect(conflicts.first.overlapEnd, '11:00');

    final slots = DeterministicCalculator.findAvailableSlots(rows);
    expect(slots, isNotEmpty);
    expect(
      slots.any((s) => s.day == 'Monday' && s.startTime == '12:15'),
      isTrue,
    );
  });

  test('shop register calculates exact verified customer balances', () {
    final khata = kSampleInputs.firstWhere((s) => s.id == 'shop_register');
    final res = LocalExtractor.extract(sourceId: 's_k', text: khata.content);
    final rows = res.records.map((r) => r.data).toList();
    final balances = DeterministicCalculator.customerBalances(rows);
    expect(balances['Ramesh Kumar'], closeTo(350.0, 0.001));
    expect(balances['Sita Devi'], closeTo(500.0, 0.001));
    expect(balances['Arjun Patel'], closeTo(680.0, 0.001));
    expect(balances['Meena Rao'], closeTo(0.0, 0.001));
  });

  test('unknown seed log infers 7-field tabular schema', () {
    final seed = kSampleInputs.firstWhere((s) => s.id == 'seed_log');
    final res = LocalExtractor.extract(sourceId: 's_seed', text: seed.content);
    expect(res.operation, 'CREATE');
    expect(res.spec!.collections.first.fields.length, 7);
    expect(res.records.length, 5);
  });

  test('validator blocks cycles and disallowed actions', () {
    const cyclic = AnythingSpec(
      workspaceId: 'ws',
      title: 'Bad',
      collections: [
        CollectionSpec(
          id: 'c1',
          name: 'C',
          fields: [FieldSpec(id: 'name', label: 'Name', type: 'string')],
        ),
      ],
      views: [
        ViewSpec(id: 'v1', title: 'V', collectionId: 'c1', viewType: 'list'),
      ],
      components: [
        ComponentSpec(id: 'a', type: 'Column', children: ['b']),
        ComponentSpec(id: 'b', type: 'Card', children: ['a']),
      ],
    );
    expect(
      () => validateAnythingSpec(cyclic),
      throwsA(isA<SpecValidationException>()),
    );

    const badAction = AnythingSpec(
      workspaceId: 'ws',
      title: 'Bad',
      collections: [
        CollectionSpec(
          id: 'c1',
          name: 'C',
          fields: [FieldSpec(id: 'name', label: 'Name', type: 'string')],
        ),
      ],
      views: [
        ViewSpec(id: 'v1', title: 'V', collectionId: 'c1', viewType: 'list'),
      ],
      components: [
        ComponentSpec(
          id: 'a',
          type: 'Button',
          actions: [ActionSpec(name: 'drop_database')],
        ),
      ],
    );
    expect(
      () => validateAnythingSpec(badAction),
      throwsA(isA<SpecValidationException>()),
    );
  });

  test('hybrid retriever combines exact, keyword, and cosine similarity', () {
    final results = HybridRetriever.search(
      query: 'dosa',
      queryEmbedding: const [1, 0, 0],
      candidates: const [
        RetrievalCandidate(
          id: '1',
          workspaceId: 'ws',
          title: 'Breakfast',
          text: 'Masala dosa ₹140',
          embedding: [0.9, 0.1, 0],
        ),
        RetrievalCandidate(
          id: '2',
          workspaceId: 'ws',
          title: 'Books',
          text: 'Clean Code',
          embedding: [0, 0, 1],
        ),
      ],
    );
    expect(results.first.candidate.id, '1');
  });

  test('automation rule routes matching receipts to target workspace', () {
    final match = RuleEngine.evaluateIngest(
      rules: const [
        AutomationRule(
          id: 'r1',
          name: 'Route receipts',
          trigger: 'on_ingest',
          conditions: {'domain_signature': 'expense_tracker'},
          targetWorkspaceId: 'ws_expenses',
        ),
      ],
      domainSignature: 'expense_tracker',
      sourceKind: 'text',
      text: 'Total: ₹120',
    );
    expect(match?.targetWorkspaceId, 'ws_expenses');
  });

  test('exact content hash deduplicates whitespace normalization', () {
    expect(
      LocalExtractor.contentHash('hello\r\nworld  '),
      LocalExtractor.contentHash('hello\nworld'),
    );
  });
}
