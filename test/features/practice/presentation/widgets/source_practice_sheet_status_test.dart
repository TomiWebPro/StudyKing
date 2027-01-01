import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/practice/presentation/widgets/source_practice_sheet.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('SourcePracticeSheet status labels', () {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets('status and count wrap at 2x text on a 320 dp phone, $locale '
          '(#4202)', (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final l10n = await AppLocalizations.delegate.load(locale);
        const status = ProcessingStatus.generatingFlashcards;
        await tester.pumpWidget(MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: child!,
          ),
          home: Scaffold(
            body: SourcePracticeSheet(
              sources: const [
                SourceItemData(
                  id: 's1',
                  title: 'Notes',
                  questionCount: 12,
                  status: status,
                ),
              ],
              onSourceSelected: (_, __) {},
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text(l10n.generatingFlashcards), findsOneWidget);
        expect(find.text(l10n.questionsCount(12)), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('shows pending status label', (tester) async {
      final sources = [
        const SourceItemData(id: 's1', title: 'Source 1', questionCount: 0, status: ProcessingStatus.pending),
      ];
      await tester.pumpWidget(_buildTestApp(
        SourcePracticeSheet(sources: sources, onSourceSelected: (_, __) {}),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Pending'), findsOneWidget);
    });

    testWidgets('shows extracting status label', (tester) async {
      final sources = [
        const SourceItemData(id: 's1', title: 'Source 1', questionCount: 0, status: ProcessingStatus.extracting),
      ];
      await tester.pumpWidget(_buildTestApp(
        SourcePracticeSheet(sources: sources, onSourceSelected: (_, __) {}),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Extracting'), findsOneWidget);
    });

    testWidgets('shows generating questions status label', (tester) async {
      final sources = [
        const SourceItemData(id: 's1', title: 'Source 1', questionCount: 0, status: ProcessingStatus.generatingQuestions),
      ];
      await tester.pumpWidget(_buildTestApp(
        SourcePracticeSheet(sources: sources, onSourceSelected: (_, __) {}),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Generating Questions'), findsOneWidget);
    });

    testWidgets('shows summarizing status label', (tester) async {
      final sources = [
        const SourceItemData(id: 's1', title: 'Source 1', questionCount: 0, status: ProcessingStatus.summarizing),
      ];
      await tester.pumpWidget(_buildTestApp(
        SourcePracticeSheet(sources: sources, onSourceSelected: (_, __) {}),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Summarizing'), findsOneWidget);
    });

    testWidgets('shows validating status label', (tester) async {
      final sources = [
        const SourceItemData(id: 's1', title: 'Source 1', questionCount: 0, status: ProcessingStatus.validating),
      ];
      await tester.pumpWidget(_buildTestApp(
        SourcePracticeSheet(sources: sources, onSourceSelected: (_, __) {}),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Validating...'), findsOneWidget);
    });
  });
}
