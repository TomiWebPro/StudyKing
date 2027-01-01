import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/practice_performance_card.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget widget, {Locale? locale}) {
  return MaterialApp(
    locale: locale,
    home: Scaffold(body: widget),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
  );
}

FocusSession _createSession({
  double accuracy = 0.85,
  int questionsAnswered = 20,
  int correctAnswers = 17,
  Map<String, TopicPerformance> topicBreakdown = const {},
}) {
  return FocusSession(
    id: 'session-1',
    studentId: 'student-1',
    startTime: DateTime(2025, 1, 15, 10, 0),
    durationMinutes: 30,
    questionsAnswered: questionsAnswered,
    correctAnswers: correctAnswers,
    accuracy: accuracy,
    sessionType: FocusSessionType.spacedRepetition,
    topicBreakdown: topicBreakdown,
  );
}

void main() {
  testWidgets("each breakdown row names its topic (#4279)", (tester) async {
    TopicPerformance same(String id) => TopicPerformance(
      topicId: id, correct: 1, total: 2,
      accuracyPercent: 50, masteryDelta: 0,
    );
    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(
        session: _createSession(
          topicBreakdown: {"t1": same("t1"), "t2": same("t2")},
        ),
        topicTitles: const {"t1": "Algebra", "t2": "Optics"},
      ),
    ));

    expect(find.text("Algebra"), findsOneWidget);
    expect(find.text("Optics"), findsOneWidget);
    expect(find.text("1/2 (50%)"), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders practice performance card with session data', (tester) async {
    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: _createSession()),
    ));

    expect(find.text('17/20'), findsOneWidget);
    expect(find.text('20'), findsWidgets);
  });

  testWidgets('renders in compact mode', (tester) async {
    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: _createSession(), compact: true),
    ));

    expect(find.text('20'), findsWidgets);
    expect(find.text('17/20'), findsOneWidget);
  });

  testWidgets('renders topic breakdown when present', (tester) async {
    final topicBreakdown = {
      'topic-1': TopicPerformance(
        topicId: 'topic-1', correct: 10, total: 10,
        accuracyPercent: 100.0, masteryDelta: 0.05,
      ),
      'topic-2': TopicPerformance(
        topicId: 'topic-2', correct: 7, total: 10,
        accuracyPercent: 70.0, masteryDelta: -0.02,
      ),
    };

    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: _createSession(topicBreakdown: topicBreakdown)),
    ));

    // Each topic's legend label renders correct/total and accuracy.
    expect(find.text('10/10 (100%)'), findsOneWidget);
    expect(find.text('7/10 (70%)'), findsOneWidget);
    // Mastery deltas render signed, one decimal.
    expect(find.text('+5.0%'), findsOneWidget);
    expect(find.text('-2.0%'), findsOneWidget);
  });

  testWidgets('renders mastery changes with resolved topic titles', (tester) async {
    final session = FocusSession(
      id: 'session-1',
      studentId: 'student-1',
      startTime: DateTime(2025, 1, 15, 10, 0),
      durationMinutes: 30,
      questionsAnswered: 20,
      correctAnswers: 17,
      accuracy: 0.85,
      masteryChanges: const {'topic-uuid-1': 0.3, 'topic-uuid-2': -0.1},
      sessionType: FocusSessionType.spacedRepetition,
    );

    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(
        session: session,
        topicTitles: const {
          'topic-uuid-1': 'Fractions',
          'topic-uuid-2': 'Algebra',
        },
      ),
    ));

    expect(find.text('Fractions: +30.0%'), findsOneWidget);
    expect(find.text('Algebra: -10.0%'), findsOneWidget);
    expect(find.textContaining('topic-uuid-1'), findsNothing);
    expect(find.textContaining('topic-uuid-2'), findsNothing);
  });

  testWidgets('falls back to the topic id when no title is known', (tester) async {
    final session = FocusSession(
      id: 'session-1',
      studentId: 'student-1',
      startTime: DateTime(2025, 1, 15, 10, 0),
      durationMinutes: 30,
      questionsAnswered: 20,
      correctAnswers: 17,
      accuracy: 0.85,
      masteryChanges: const {'topic-uuid-1': 0.3},
      sessionType: FocusSessionType.spacedRepetition,
    );

    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: session),
    ));

    expect(find.text('topic-uuid-1: +30.0%'), findsOneWidget);
  });

  testWidgets('compact mode hides mastery changes', (tester) async {
    final session = FocusSession(
      id: 'session-1',
      studentId: 'student-1',
      startTime: DateTime(2025, 1, 15, 10, 0),
      durationMinutes: 30,
      questionsAnswered: 20,
      correctAnswers: 17,
      accuracy: 0.85,
      masteryChanges: {'physics': 0.05},
      sessionType: FocusSessionType.spacedRepetition,
    );

    // The full layout renders the mastery change...
    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: session),
    ));
    expect(find.textContaining('physics:'), findsOneWidget);

    // ...compact mode hides it.
    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: session, compact: true),
    ));
    expect(find.textContaining('physics:'), findsNothing);
    expect(find.text('17/20'), findsOneWidget);
  });

  testWidgets('formats counts with the es locale grouping', (tester) async {
    final session = _createSession(
      questionsAnswered: 1234,
      correctAnswers: 1200,
      accuracy: 0.97,
      topicBreakdown: {
        'topic-1': TopicPerformance(
          topicId: 'topic-1', correct: 1234, total: 1500,
          accuracyPercent: 82.3, masteryDelta: 0.05,
        ),
      },
    );

    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: session),
      locale: const Locale('es'),
    ));

    // es groups thousands with a period; raw `$int` would render 1234.
    expect(find.text('1.234'), findsWidgets);
    expect(find.text('1.200/1.234'), findsOneWidget);
    expect(find.textContaining('1.234/1.500'), findsOneWidget);
    expect(find.text('1234'), findsNothing);
  });

  testWidgets('formats counts with the en locale grouping', (tester) async {
    final session = _createSession(
      questionsAnswered: 1234,
      correctAnswers: 1200,
      accuracy: 0.97,
    );

    await tester.pumpWidget(_buildTestApp(
      PracticePerformanceCard(session: session),
      locale: const Locale('en'),
    ));

    expect(find.text('1,234'), findsWidgets);
    expect(find.text('1,200/1,234'), findsOneWidget);
  });
}
