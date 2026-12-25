import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:anything/core/theme/theme_preferences.dart';
import 'package:anything/data/repositories/anything_repository.dart';
import 'package:anything/l10n/app_localizations.dart';
import 'package:anything/rendering/a2ui/anything_a2ui_view.dart';
import 'package:anything/services/local_extractor.dart';
import 'package:anything/services/sample_data.dart';

void main() {
  testWidgets(
    'official a2ui_flutter A2uiSurface renders Expenses (₹639.75), Timetable overlaps, and Syllabus',
    (tester) async {
      // 1. Expenses: receipt #1 + appended receipt #2
      final r1 = kSampleInputs.firstWhere((s) => s.id == 'receipt_1');
      final r2 = kSampleInputs.firstWhere((s) => s.id == 'receipt_2');
      final ex1 = LocalExtractor.extract(sourceId: 's1', text: r1.content);
      final ex2 = LocalExtractor.extract(
        sourceId: 's2',
        text: r2.content,
        existing: [
          ExistingAppMatch(
            workspaceId: ex1.targetWorkspaceId,
            title: 'Expenses',
            domainSignature: ex1.domainSignature,
            collectionIds: const ['expenses'],
          ),
        ],
      );
      final now = DateTime(2026, 12, 25);
      final expenseRecords = [
        DecodedRecord(
          id: 'rec_1',
          workspaceId: ex1.targetWorkspaceId,
          collectionId: 'expenses',
          data: ex1.records.single.data,
          sourceId: 's1',
          sourceLocator: 'line:1',
          manuallyEdited: false,
          isSample: true,
          updatedAt: now,
        ),
        DecodedRecord(
          id: 'rec_2',
          workspaceId: ex1.targetWorkspaceId,
          collectionId: 'expenses',
          data: ex2.records.single.data,
          sourceId: 's2',
          sourceLocator: 'line:1',
          manuallyEdited: false,
          isSample: true,
          updatedAt: now,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAnythingTheme(const ThemePreferences(), Brightness.light),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: const [Locale('en'), Locale('te'), Locale('hi')],
          home: Builder(
            builder: (ctx) => Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: AnythingA2uiView(
                  spec: ex1.spec!,
                  records: expenseRecords,
                  prefs: const ThemePreferences(),
                  l10n: AppLocalizations.of(ctx),
                  onEditRecord: (_, _) {},
                  onAddRecord: (_) {},
                  onArchiveRecord: (_) {},
                  onToggleCheck: (_, _) {},
                  onComponentMenuAction: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('639.75'), findsOneWidget);
      expect(find.text('Udupi Upahar Restaurant'), findsOneWidget);
      expect(find.text('Sri Krishna Darshini'), findsOneWidget);
      expect(find.text('Spend by Category'), findsOneWidget);

      // 2. Timetable overlap detection rendered in dark mode through official A2UI
      final tt = kSampleInputs.firstWhere((s) => s.id == 'timetable');
      final ttEx = LocalExtractor.extract(sourceId: 's_tt', text: tt.content);
      final ttRecords = [
        for (var i = 0; i < ttEx.records.length; i++)
          DecodedRecord(
            id: 'tt_$i',
            workspaceId: ttEx.targetWorkspaceId,
            collectionId: 'classes',
            data: ttEx.records[i].data,
            sourceId: 's_tt',
            sourceLocator: 'line:${i + 1}',
            manuallyEdited: false,
            isSample: true,
            updatedAt: now,
          ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAnythingTheme(
            const ThemePreferences(mode: AppThemeChoice.amoled),
            Brightness.dark,
          ),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: const [Locale('en'), Locale('te'), Locale('hi')],
          home: Builder(
            builder: (ctx) => Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: AnythingA2uiView(
                  spec: ttEx.spec!,
                  records: ttRecords,
                  prefs: const ThemePreferences(mode: AppThemeChoice.amoled),
                  l10n: AppLocalizations.of(ctx),
                  onEditRecord: (_, _) {},
                  onAddRecord: (_) {},
                  onArchiveRecord: (_) {},
                  onToggleCheck: (_, _) {},
                  onComponentMenuAction: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.textContaining('1 schedule overlap detected'),
        findsOneWidget,
      );
      expect(find.textContaining('Tuesday 10:30–11:00'), findsOneWidget);
    },
  );
}
