import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:anything/core/providers.dart';
import 'package:anything/core/theme/theme_preferences.dart';
import 'package:anything/data/db/app_database.dart';
import 'package:anything/data/repositories/anything_repository.dart';
import 'package:anything/domain/calculator.dart';
import 'package:anything/domain/comments/local_comment_patcher.dart';
import 'package:anything/domain/spec/anything_spec.dart';
import 'package:anything/l10n/app_localizations.dart';
import 'package:anything/main.dart';
import 'package:anything/services/backend_client.dart';
import 'package:anything/services/sample_data.dart';

AppDatabase _inMemoryDb() => AppDatabase(NativeDatabase.memory());

void main() {
  testWidgets('fresh start displays calm empty state with zero fake data', (
    tester,
  ) async {
    final db = _inMemoryDb();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          workspacesStreamProvider.overrideWith((_) => Stream.value(const [])),
          backendStatusProvider.overrideWith(
            (_) async => BackendStatus.offline,
          ),
        ],
        child: const AnythingApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Give it information.'), findsOneWidget);
    expect(find.text('Capture Information'), findsOneWidget);
    expect(find.text('LOCAL MODE'), findsOneWidget);
  });

  test('repository persists, reuses schema, deduplicates, edits, comments, and undoes', () async {
    final db = _inMemoryDb();
    addTearDown(db.close);
    final repo = AnythingRepository(db);

    final r1 = kSampleInputs.firstWhere((e) => e.id == 'receipt_1');
    final r2 = kSampleInputs.firstWhere((e) => e.id == 'receipt_2');

    // 1. Ingest receipt #1 -> creates Expenses workspace
    final o1 = await repo.ingestText(text: r1.content, titleHint: r1.title);
    expect(o1.duplicate, isFalse);
    expect(o1.operation, 'CREATE');

    // 2. Ingest receipt #2 -> reuses same Expenses workspace
    final o2 = await repo.ingestText(text: r2.content, titleHint: r2.title);
    expect(o2.duplicate, isFalse);
    expect(o2.operation, 'APPEND');
    expect(o2.workspaceId, o1.workspaceId);

    // 3. Re-ingest receipt #2 -> exact duplicate skipped
    final oDup = await repo.ingestText(text: r2.content, titleHint: r2.title);
    expect(oDup.duplicate, isTrue);
    expect(oDup.operation, 'IGNORE');

    final records = await repo.watchRecords(o1.workspaceId).first;
    expect(records.length, 2);

    final sum = DeterministicCalculator.evaluate(
      const CalculationSpec(
        id: 't',
        label: 'T',
        operation: 'sum',
        fieldId: 'amount',
      ),
      records.map((r) => r.data).toList(),
    );
    expect(sum, closeTo(639.75, 0.001));

    // 4. Edit one record -> marks manuallyEdited = true
    final firstRec = records.first;
    await repo.updateRecord(
      recordId: firstRec.id,
      data: Map<String, dynamic>.from(firstRec.data)..['amount'] = 500.0,
    );
    final afterEdit = await repo.watchRecords(o1.workspaceId).first;
    expect(
      afterEdit.firstWhere((r) => r.id == firstRec.id).manuallyEdited,
      isTrue,
    );

    // 5. Contextual comment modifies ONLY chart component -> undo restores BarChart
    final wsBefore = (await repo.watchWorkspace(o1.workspaceId).first)!;
    final patched = LocalCommentPatcher.apply(
      scopeType: 'component',
      scopeId: 'chart',
      commentText: 'Show this as a pie chart',
      currentSpec: wsBefore.spec,
      currentPrefs: const ThemePreferences(),
    );
    expect(patched.updatedSpec, isNotNull);
    await repo.applySpecRevision(
      workspaceId: wsBefore.id,
      nextSpec: patched.updatedSpec!,
      summary: patched.summary,
      commentScopeType: 'component',
      commentScopeId: 'chart',
      commentText: 'Show this as a pie chart',
    );
    final wsAfterComment = (await repo.watchWorkspace(o1.workspaceId).first)!;
    expect(wsAfterComment.spec.componentById('chart')!.type, 'PieChart');
    expect(wsAfterComment.spec.componentById('tbl')!.type, 'EditableTable');

    final undone = await repo.undoLastRevision(wsBefore.id);
    expect(undone, isTrue);
    final wsAfterUndo = (await repo.watchWorkspace(o1.workspaceId).first)!;
    expect(wsAfterUndo.spec.componentById('chart')!.type, 'BarChart');
  });

  testWidgets('Telugu and Hindi localizations load at zero API cost', (
    tester,
  ) async {
    for (final (code, expectedTitle) in const [
      ('te', 'సమాచారం ఇవ్వండి.'),
      ('hi', 'जानकारी दें।'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(code),
          supportedLocales: const [Locale('en'), Locale('te'), Locale('hi')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Builder(
            builder: (ctx) => Text(AppLocalizations.of(ctx).emptyTitle),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(expectedTitle), findsOneWidget);
    }
  });
}
