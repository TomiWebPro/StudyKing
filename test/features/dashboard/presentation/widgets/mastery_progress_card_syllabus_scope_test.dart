import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/dashboard/presentation/widgets/mastery_progress_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
    home: Scaffold(body: child),
  );
}

MasteryState _mastery(
  String topicId, {
  MasteryLevel level = MasteryLevel.novice,
  double accuracy = 0.0,
}) {
  final now = DateTime(2026, 12, 18);
  return MasteryState(
    studentId: 'student-1',
    topicId: topicId,
    masteryLevel: level,
    accuracy: accuracy,
    readinessScore: accuracy,
    lastAttempt: now,
    lastUpdated: now,
  );
}

void main() {
  group('MasteryProgressCard syllabus scope', () {
    // The syllabus has 50 topics but only 2 have mastery records, both
    // proficient. The card must report 2/50 = 4% (matching the syllabus
    // progress card), not 2/2 = 100% from the attempted-topic count.
    testWidgets('uses the full syllabus topic count as denominator', (
      tester,
    ) async {
      final mastery = [
        _mastery('t1', level: MasteryLevel.proficient, accuracy: 0.9),
        _mastery('t2', level: MasteryLevel.proficient, accuracy: 0.8),
      ];
      await tester.pumpWidget(
        _buildTestApp(
          MasteryProgressCard(
            syllabusMastery: mastery,
            syllabusTotalTopics: 50,
            subjectTitle: 'Biology',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, closeTo(0.04, 0.001));
      expect(find.text('50'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    // No mastery records yet, but the syllabus has topics: this is 0% of N,
    // not an empty state.
    testWidgets('shows 0% of N when there are no mastery records', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          const MasteryProgressCard(
            syllabusMastery: <MasteryState>[],
            syllabusTotalTopics: 50,
            subjectTitle: 'Biology',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No mastery data for this syllabus yet.'), findsNothing);
      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, 0.0);
      expect(find.text('50'), findsWidgets);
    });

    // Fallback: without a known syllabus topic count the old empty state
    // still applies, so a syllabus that has no topics is not misreported.
    testWidgets('keeps the empty state when the syllabus has no topics', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          const MasteryProgressCard(
            syllabusMastery: <MasteryState>[],
            subjectTitle: 'Biology',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No mastery data for this syllabus yet.'),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('weak areas still count only attempted mastery records', (
      tester,
    ) async {
      final mastery = [
        _mastery('t1', level: MasteryLevel.proficient, accuracy: 0.9),
        _mastery('t2', accuracy: 0.2),
        _mastery('t3', level: MasteryLevel.developing, accuracy: 0.5),
      ];
      await tester.pumpWidget(
        _buildTestApp(
          MasteryProgressCard(
            syllabusMastery: mastery,
            syllabusTotalTopics: 50,
            subjectTitle: 'Biology',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Weak Areas'), findsOneWidget);
      // 1 mastered, 2 weak (accuracy < 0.6), 3 attempted. In progress now
      // counts only attempted non-mastered topics (2) instead of the old
      // 50 - 1 - 2 = 47, which claimed the 47 never-attempted topics were in
      // progress (#3991). The weak stat shows the same 2.
      expect(find.text('47'), findsNothing);
      expect(find.text('2'), findsNWidgets(2));
    });
  });
}
