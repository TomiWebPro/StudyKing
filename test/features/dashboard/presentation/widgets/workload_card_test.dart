import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/remaining_workload_estimator.dart';
import 'package:studyking/features/dashboard/presentation/widgets/workload_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

Widget _buildTestApp(Widget widget, {TestNavigatorObserver? navigatorObserver}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
    home: Scaffold(body: widget),
  );
}

TopicWorkload _topicWorkload({
  required String topicId,
  double masteryLevel = 0.2,
  int totalQuestions = 10,
  double estimatedLessonsRemaining = 1.25,
}) {
  final atRisk = masteryLevel < 0.5 ? totalQuestions : 0;
  final mastered = masteryLevel >= 0.7 ? totalQuestions : 0;
  return TopicWorkload(
    topicId: topicId,
    topicTitle: topicId,
    totalQuestions: totalQuestions,
    masteredQuestions: mastered,
    atRiskQuestions: atRisk,
    unattemptedQuestions: totalQuestions - mastered - atRisk,
    masteryLevel: masteryLevel,
    estimatedLessonsRemaining: estimatedLessonsRemaining,
  );
}

void main() {
  testWidgets('long workload range scales and wraps within the card', (tester) async {
    await tester.pumpWidget(_buildTestApp(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: WorkloadCard(
              workload: SubjectWorkload(
                subjectId: 's1',
                subjectTitle: 'Math',
                totalQuestions: 1000,
                masteredQuestions: 0,
                atRiskQuestions: 0,
                unattemptedQuestions: 1000,
                overallMasteryLevel: 0,
                estimatedLessonsRemaining: 230,
                estimatedLessonsMin: 120,
                estimatedLessonsMax: 340,
                topicWorkloads: [],
              ),
              resolveTopicName: (id) => id,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final range = find.text('~120-340 lessons', findRichText: true);
    expect(tester.getSize(range).width, lessThan(320));
    expect(tester.getSize(range).height, greaterThan(60));
    expect(tester.takeException(), isNull);
  });

  group('WorkloadCard', () {
    testWidgets('shows empty state when workload is null', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: null,
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(WorkloadCard), findsOneWidget);
    });

    testWidgets('shows workload info for novice topics', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 10,
            masteredQuestions: 0,
            atRiskQuestions: 10,
            unattemptedQuestions: 0,
            overallMasteryLevel: 0.3,
            estimatedLessonsRemaining: 1.25,
            topicWorkloads: [
              _topicWorkload(topicId: 'topic-1', masteryLevel: 0.2),
            ],
          ),
          resolveTopicName: (id) => id == 'topic-1' ? 'Algebra' : id,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Algebra'), findsOneWidget);
    });

    testWidgets('shows topics need attention count', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 30,
            masteredQuestions: 10,
            atRiskQuestions: 10,
            unattemptedQuestions: 10,
            overallMasteryLevel: 0.43,
            estimatedLessonsRemaining: 2.5,
            topicWorkloads: [
              _topicWorkload(topicId: 'topic-1', masteryLevel: 0.2, estimatedLessonsRemaining: 1.25),
              _topicWorkload(topicId: 'topic-2', masteryLevel: 0.4, estimatedLessonsRemaining: 1.25),
              _topicWorkload(topicId: 'topic-3', masteryLevel: 0.9, estimatedLessonsRemaining: 0),
            ],
          ),
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 topics need attention'), findsOneWidget);
    });

    testWidgets('shows 0 when all topics are developed or above', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 10,
            masteredQuestions: 10,
            atRiskQuestions: 0,
            unattemptedQuestions: 0,
            overallMasteryLevel: 0.9,
            estimatedLessonsRemaining: 0,
            topicWorkloads: [
              _topicWorkload(topicId: 'topic-dev', masteryLevel: 0.9, estimatedLessonsRemaining: 0),
            ],
          ),
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('0 topics need attention'), findsOneWidget);
    });

    testWidgets('limits listed topics to 5', (tester) async {
      final topicWorkloads = List.generate(
        7,
        (i) => _topicWorkload(topicId: 'topic-$i', estimatedLessonsRemaining: 1.25),
      );
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 70,
            masteredQuestions: 0,
            atRiskQuestions: 70,
            unattemptedQuestions: 0,
            overallMasteryLevel: 0.3,
            estimatedLessonsRemaining: 8.75,
            topicWorkloads: topicWorkloads,
          ),
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('7 topics need attention'), findsOneWidget);
    });

    testWidgets('shows individual topic rows with mastery labels', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 30,
            masteredQuestions: 10,
            atRiskQuestions: 10,
            unattemptedQuestions: 10,
            overallMasteryLevel: 0.3,
            estimatedLessonsRemaining: 3.0,
            topicWorkloads: [
              _topicWorkload(topicId: 't1', masteryLevel: 0.2, estimatedLessonsRemaining: 1.25),
              _topicWorkload(topicId: 't2', masteryLevel: 0.95, estimatedLessonsRemaining: 0.5),
            ],
          ),
          resolveTopicName: (id) => id == 't1' ? 'Algebra' : 'Geometry',
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
      expect(find.text('Novice'), findsOneWidget);
      expect(find.text('Expert'), findsOneWidget);
    });

    testWidgets('shows remaining lessons count', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 50,
            masteredQuestions: 0,
            atRiskQuestions: 50,
            unattemptedQuestions: 0,
            overallMasteryLevel: 0.3,
            estimatedLessonsRemaining: 5.0,
            topicWorkloads: [
              _topicWorkload(topicId: 't1', masteryLevel: 0.2, estimatedLessonsRemaining: 2.5),
            ],
          ),
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('5 lessons'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('rounds a fractional lesson estimate up instead of showing 0',
        (tester) async {
      // #2056: 0.625 lessons used to truncate to "~0 lessons" while the
      // same card still listed topics needing attention.
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 5,
            masteredQuestions: 0,
            atRiskQuestions: 5,
            unattemptedQuestions: 0,
            overallMasteryLevel: 0.2,
            estimatedLessonsRemaining: 0.625,
            topicWorkloads: [
              _topicWorkload(
                topicId: 't1',
                masteryLevel: 0.2,
                estimatedLessonsRemaining: 0.625,
              ),
            ],
          ),
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('~1 lesson'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('~0 lessons'), findsNothing);
    });

    testWidgets('shows the lessons range and the assumed-pace label', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 50,
            masteredQuestions: 0,
            atRiskQuestions: 50,
            unattemptedQuestions: 0,
            overallMasteryLevel: 0.3,
            estimatedLessonsRemaining: 5.0,
            estimatedLessonsMin: 3,
            estimatedLessonsMax: 5,
            paceIsAssumed: true,
            topicWorkloads: [
              _topicWorkload(topicId: 't1', masteryLevel: 0.2, estimatedLessonsRemaining: 2.5),
            ],
          ),
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('~3-5 lessons'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Assuming a typical pace'),
        findsOneWidget,
      );
    });

    testWidgets('shows mastery label for different levels', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 40,
            masteredQuestions: 20,
            atRiskQuestions: 10,
            unattemptedQuestions: 10,
            overallMasteryLevel: 0.5,
            estimatedLessonsRemaining: 2.0,
            topicWorkloads: [
              _topicWorkload(topicId: 't1', masteryLevel: 0.1, estimatedLessonsRemaining: 1.0),
              _topicWorkload(topicId: 't2', masteryLevel: 0.4, estimatedLessonsRemaining: 1.0),
              _topicWorkload(topicId: 't3', masteryLevel: 0.6, estimatedLessonsRemaining: 0.5),
              _topicWorkload(topicId: 't4', masteryLevel: 0.8, estimatedLessonsRemaining: 0.5),
              _topicWorkload(topicId: 't5', masteryLevel: 0.95, estimatedLessonsRemaining: 0.5),
            ],
          ),
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Novice'), findsOneWidget);
      expect(find.text('Browsing'), findsOneWidget);
      expect(find.text('Developing'), findsOneWidget);
      expect(find.text('Proficient'), findsOneWidget);
      expect(find.text('Expert'), findsOneWidget);
    });

    testWidgets('renders upload button when empty state', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: null,
          resolveTopicName: (id) => id,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.upload_file), findsOneWidget);
    });

    testWidgets('shows topic error icon for topics needing attention', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WorkloadCard(
          workload: SubjectWorkload(
            subjectId: 's1',
            subjectTitle: 'Subject 1',
            totalQuestions: 10,
            masteredQuestions: 0,
            atRiskQuestions: 10,
            unattemptedQuestions: 0,
            overallMasteryLevel: 0.2,
            estimatedLessonsRemaining: 2.0,
            topicWorkloads: [
              _topicWorkload(topicId: 't1', masteryLevel: 0.2, estimatedLessonsRemaining: 1.0),
            ],
          ),
          resolveTopicName: (id) => 'Algebra',
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });
  });
}
