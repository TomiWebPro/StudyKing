import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show planOrchestratorProvider, settingsProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdServiceProvider, voiceServiceProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/practice/presentation/screens/practice_session_screen.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show
        questionRepositoryProvider,
        questionVariantServiceProvider,
        sourceRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();

class _MutableClock implements Clock {
  DateTime current;
  _MutableClock(this.current);
  @override
  DateTime now() => current;
}

/// Records [recordActivity] calls; fails the first [failuresBeforeSuccess]
/// calls so the screen's guard-reset/retry behaviour is observable.
class _RecordingOrchestrator extends PlanAdherenceOrchestrator {
  _RecordingOrchestrator({this.failuresBeforeSuccess = 0});

  final int failuresBeforeSuccess;
  int calls = 0;
  final List<int> actualMinutes = [];

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  }) async {
    calls++;
    this.actualMinutes.add(actualMinutes);
    if (calls <= failuresBeforeSuccess) {
      return Result.failure('adherence write failed');
    }
    return Result.success(null);
  }
}

/// Returns a failure on the first lookup (so the session stays put and the
/// student can tap Next again), then an empty mistake list.
class _FlakyMistakeReviewService extends FakeMistakeReviewService {
  int calls = 0;

  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
  }) async {
    calls++;
    if (calls == 1) return Result.failure('mistake lookup failed');
    return Result.success(const []);
  }
}

Widget _harness({
  required List<Question> questions,
  String subjectId = 'subject-a',
  String? sourceId,
  List<String>? orderedQuestionIds,
  FakeSessionRepository? sessionRepo,
  _RecordingOrchestrator? orchestrator,
  _FlakyMistakeReviewService? mistakeReviewService,
  Clock? clock,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsController()),
      questionRepositoryProvider.overrideWithValue(
        FakeQuestionRepository(Result.success(questions)),
      ),
      sourceRepositoryProvider.overrideWithValue(FakeSourceRepository()),
      topicRepositoryProvider.overrideWithValue(FakeTopicRepository()),
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      masteryRecorderProvider.overrideWithValue(FakeMasteryRecorder()),
      mistakeReviewServiceProvider.overrideWithValue(
        mistakeReviewService ?? FakeMistakeReviewService(),
      ),
      questionVariantServiceProvider.overrideWithValue(
        FakeQuestionVariantService(),
      ),
      voiceServiceProvider.overrideWithValue(FakeVoiceService()),
      if (orchestrator != null)
        planOrchestratorProvider.overrideWithValue(orchestrator),
      attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
      sessionRepositoryProvider.overrideWithValue(
        sessionRepo ?? FakeSessionRepository(),
      ),
      if (clock != null) practiceClockProvider.overrideWithValue(clock),
      spacedRepetitionServiceProvider.overrideWithValue(
        FakeSpacedRepetitionService(),
      ),
      readinessScorerProvider.overrideWithValue(FakeReadinessScorer()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PracticeSessionScreen(
                    args: PracticeSessionArgs(
                      subjectId: subjectId,
                      sourceId: sourceId,
                      questionCount: 10,
                      orderedQuestionIds: orderedQuestionIds,
                    ),
                  ),
                ),
              ),
              child: const Text('Open Session'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _answerAndNext(WidgetTester tester, String answer) async {
  await tester.enterText(find.byType(TextField).first, answer);
  await tester.pump();
  await tester.ensureVisible(find.text(_l10n.submitAnswer));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.submitAnswer));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(_l10n.next));
  await tester.pumpAndSettle();
}

void main() {
  group('#2775 ordered ids from another subject', () {
    testWidgets('renders questions from both subjects in ordered session',
        (tester) async {
      final questions = [
        question(
          id: 'q1',
          text: 'Subject A question',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        ),
        question(
          id: 'q2',
          text: 'Subject B question',
          type: QuestionType.typedAnswer,
          markschemeText: 'b',
        ).copyWith(subjectId: 'subject-b'),
      ];

      await tester.pumpWidget(_harness(
        questions: questions,
        orderedQuestionIds: const ['q1', 'q2'],
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      expect(find.text('Subject A question'), findsOneWidget);

      await _answerAndNext(tester, 'a');
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();

      expect(find.text('Subject B question'), findsOneWidget);
    });
  });

  group('#2776 source practice honours sourceId', () {
    testWidgets('session contains only the selected source questions',
        (tester) async {
      final questions = [
        question(
          id: 'q1',
          text: 'Source one question',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        ).copyWith(sourceIds: const ['src-1']),
        question(
          id: 'q2',
          text: 'Source two question',
          type: QuestionType.typedAnswer,
          markschemeText: 'b',
        ).copyWith(sourceIds: const ['src-2']),
      ];

      await tester.pumpWidget(_harness(
        questions: questions,
        sourceId: 'src-1',
        orchestrator: _RecordingOrchestrator(),
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      expect(find.text('Source one question'), findsOneWidget);
      expect(find.text('Source two question'), findsNothing);

      // Completing the only source question finishes the session instead
      // of advancing into the other source's question.
      await _answerAndNext(tester, 'a');
      await tester.ensureVisible(find.text(_l10n.next));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.next));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.text('Source two question'), findsNothing);
            expect(find.text('Practice Complete!'), findsOneWidget);
    });
  });

  group('#2777 questionsAnswered counts answered only', () {
    testWidgets('exiting after 1 of 3 answered saves questionsAnswered == 1',
        (tester) async {
      final sessionRepo = FakeSessionRepository();
      final questions = [
        question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        question(id: 'q2', text: 'Q2', type: QuestionType.typedAnswer, markschemeText: 'b'),
        question(id: 'q3', text: 'Q3', type: QuestionType.typedAnswer, markschemeText: 'c'),
      ];

      await tester.pumpWidget(_harness(
        questions: questions,
        sessionRepo: sessionRepo,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      await _answerAndNext(tester, 'a');
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exit'));
      await tester.pumpAndSettle();

      expect(sessionRepo.sessions.length, 1);
      expect(sessionRepo.sessions.first.questionsAnswered, 1);
    });
  });

  group('#2779 adherence write awaited, checked, retried', () {
    testWidgets(
        'failing recordActivity resets guard so next completion retries '
        'and elapsed uses injected clock', (tester) async {
      final orchestrator = _RecordingOrchestrator(failuresBeforeSuccess: 1);
      final clock = _MutableClock(DateTime.now().add(const Duration(minutes: 30)));
      final questions = [
        question(
          id: 'q1',
          text: 'Q1',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        ),
      ];

      await tester.pumpWidget(_harness(
        questions: questions,
        orchestrator: orchestrator,
        mistakeReviewService: _FlakyMistakeReviewService(),
        clock: clock,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      // Wrong answer -> mistake path: adherence (fails) -> mistake lookup
      // fails -> session stays, student taps Next again.
      await _answerAndNext(tester, 'wrong');
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();

      expect(orchestrator.calls, 1);

      // The failure snackbar covers the nav buttons; let it expire.
      await tester.pump(const Duration(seconds: 5));
      await tester.ensureVisible(find.text(_l10n.next));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();

      // Guard was reset after the failure, so the retry re-records.
            expect(orchestrator.calls, 2);
      // ~30 minutes of elapsed time from the injected clock (real clock
      // would give ~0).
      expect(orchestrator.actualMinutes.first, inInclusiveRange(28, 32));
    });
  });
}
