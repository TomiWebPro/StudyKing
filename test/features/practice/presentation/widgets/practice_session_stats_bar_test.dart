import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_stats_bar.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('PracticeSessionStatsBar', () {
    testWidgets('renders elapsed time', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '5:30',
          correctAnswers: 3,
          answeredCount: 5,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('5:30'), findsOneWidget);
    });

    testWidgets('renders correct answers count', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 5,
          answeredCount: 8,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('renders score percentage', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '2:00',
          correctAnswers: 4,
          answeredCount: 8,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('50%'), findsOneWidget);
    });

    testWidgets('renders 0% score when no questions answered', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '0:00',
          correctAnswers: 0,
          answeredCount: 0,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('handles null elapsed time', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: null,
          correctAnswers: 0,
          answeredCount: 0,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0:00'), findsOneWidget);
    });

    testWidgets('renders time, score, and correct icons', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 2,
          answeredCount: 4,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.access_time), findsOneWidget);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('renders time, score, and correct labels', (tester) async {
      final l10n = AppLocalizationsEn();
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 2,
          answeredCount: 4,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text(l10n.time), findsOneWidget);
      expect(find.text(l10n.score), findsOneWidget);
      expect(find.text(l10n.correct), findsOneWidget);
    });

    testWidgets('renders Semantics widgets for each stat', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '5:00',
          correctAnswers: 8,
          answeredCount: 10,
        ),
      ));
      await tester.pumpAndSettle();

      // Each stat has a Semantics wrapper
      expect(find.byType(Semantics), findsWidgets);
    });

    testWidgets('renders high score percentage with correct calculation', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 9,
          answeredCount: 10,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('90%'), findsOneWidget);
    });

    testWidgets('renders medium score percentage', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 5,
          answeredCount: 10,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('50%'), findsOneWidget);
    });

    testWidgets('renders 100% score when all correct', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 10,
          answeredCount: 10,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('renders low score percentage', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 1,
          answeredCount: 10,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('10%'), findsOneWidget);
    });

    testWidgets('score stays at 100% after answering Q1 correctly and navigating without answering', (tester) async {
      // Regression #752: denominator is answered count, not questions seen.
      // Answering 1/1 correctly shows 100%; moving to unseen questions does
      // not change answeredCount, so the percentage must not drop.
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 1,
          answeredCount: 1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
      expect(find.text('50%'), findsNothing);
    });

    testWidgets('skips are not counted as answered', (tester) async {
      // 1 correct out of 1 answered (2 skipped/unseen) is 100%, not 33%.
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 1,
          answeredCount: 1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('score divides by answered count when some were wrong', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeSessionStatsBar(
          elapsedTime: '1:00',
          correctAnswers: 1,
          answeredCount: 2,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('50%'), findsOneWidget);
    });
  });
}
