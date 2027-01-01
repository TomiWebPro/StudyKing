import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();

/// Hand-written fake whose [save] future only completes when the test
/// releases [saveGate], so a test can tap completion twice while the
/// session write is still in flight.
class _GatedSessionRepository extends FakeSessionRepository {
  int saveAttempts = 0;
  Completer<void>? saveGate;

  @override
  Future<Result<void>> save(String key, Session session) async {
    saveAttempts++;
    final gate = saveGate;
    if (gate != null) await gate.future;
    sessions.add(session);
    return Result.success(null);
  }
}

/// Hand-written fake whose [recordAttempt] can be toggled between success
/// and failure, so a test can assert the failure path and then retry.
class _ToggleMasteryRecorder extends MasteryRecorder {
  _ToggleMasteryRecorder()
      : super(
          masteryGraphService: FakeMasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: FakeAttemptRepository(),
          questionRepo: FakeQuestionRepository(Result.success(const [])),
        );

  bool shouldFail = false;
  int attempts = 0;

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
    String? attemptId,
  }) async {
    attempts++;
    if (shouldFail) return Result.failure('mastery write failed');
    return Result.success(null);
  }
}

/// Records what a completed practice session reports to the plan so a test
/// can assert skipped questions are never credited to the daily target.
class _RecordingPlanOrchestrator extends PlanAdherenceOrchestrator {
  int? lastActualQuestions;
  int? lastActualMinutes;

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
    Set<AdherenceDimension>? reportedDimensions,
  }) async {
    lastActualMinutes = actualMinutes;
    lastActualQuestions = actualQuestions;
    return Result.success(null);
  }
}

/// Hand-written fake whose [recordAttempt] only completes when the test
/// releases [gate], so a test can confirm exit while the mastery write is
/// still in flight.
class _GatedMasteryRecorder extends MasteryRecorder {
  _GatedMasteryRecorder()
      : super(
          masteryGraphService: FakeMasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: FakeAttemptRepository(),
          questionRepo: FakeQuestionRepository(Result.success(const [])),
        );

  final Completer<void> gate = Completer<void>();
  int attempts = 0;

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
    String? attemptId,
  }) async {
    attempts++;
    await gate.future;
    return Result.success(null);
  }
}

Future<void> _openSession(WidgetTester tester) async {
  await tester.tap(find.text('Open Session'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _answerTyped(WidgetTester tester, String answer) async {
  await tester.enterText(find.byType(TextField).first, answer);
  await tester.pump();
  await tester.ensureVisible(find.text(_l10n.submitAnswer));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.submitAnswer));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _tapNext(WidgetTester tester) async {
  await tester.ensureVisible(find.text(_l10n.next));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.next));
  await tester.pumpAndSettle();
}

void main() {
  group('practice session guards (#451, #452, #453)', () {
    testWidgets(
      'back restores the previous question own answer and never double-counts',
      (tester) async {
        final sessionRepo = FakeSessionRepository();
        final questions = [
          question(
            id: 'q1',
            text: 'First question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
          question(
            id: 'q2',
            text: 'Second question',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1', 'q2'],
          sessionRepo: sessionRepo,
        ));
        await _openSession(tester);

        // Answer q1 correctly, move to q2, answer it incorrectly.
        await _answerTyped(tester, 'a');
        expect(find.text(_l10n.correctFeedback), findsWidgets);
        await _tapNext(tester);
        expect(find.text('Second question'), findsOneWidget);
        await _answerTyped(tester, 'wrong');
        expect(find.text(_l10n.incorrectFeedback), findsWidgets);

        // Back must show q1 with its own answer and feedback, not q2's.
        await tester.ensureVisible(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        expect(find.text('First question'), findsOneWidget);
        expect(find.text(_l10n.correctFeedback), findsWidgets);
        expect(find.text(_l10n.incorrectFeedback), findsNothing);

        // Forward again: q2 still shows its own submitted state ...
        await _tapNext(tester);
        expect(find.text('Second question'), findsOneWidget);
        expect(find.text(_l10n.incorrectFeedback), findsWidgets);
        expect(find.text(_l10n.correctFeedback), findsNothing);

        // ... and finishing counts each question exactly once.
        await _tapNext(tester);
        await tester.pumpAndSettle();
        expect(sessionRepo.sessions, hasLength(1));
        expect(sessionRepo.sessions.first.questionsAnswered, 2);
        expect(sessionRepo.sessions.first.correctAnswers, 1);
      },
    );

    testWidgets(
      'skipped questions are not persisted or credited as answered',
      (tester) async {
        final sessionRepo = FakeSessionRepository();
        final orchestrator = _RecordingPlanOrchestrator();
        final questions = [
          question(
            id: 'q1',
            text: 'First question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
          question(
            id: 'q2',
            text: 'Second question',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1', 'q2'],
          sessionRepo: sessionRepo,
          planOrchestrator: orchestrator,
        ));
        await _openSession(tester);

        // Answer only the first question, then skip the second one.
        await _answerTyped(tester, 'a');
        await _tapNext(tester);
        expect(find.text('Second question'), findsOneWidget);
        await tester.ensureVisible(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.skip));
        await tester.pumpAndSettle();

        expect(sessionRepo.sessions, hasLength(1));
        expect(
          sessionRepo.sessions.first.questionsAnswered,
          1,
          reason: 'the skipped question was never answered',
        );
        expect(orchestrator.lastActualQuestions, 1,
            reason: 'adherence must credit only answered questions');
      },
    );

    testWidgets(
      'concurrent double-tap on Next persists exactly one session',
      (tester) async {
        final sessionRepo = _GatedSessionRepository();
        final questions = [
          question(
            id: 'q1',
            text: 'Only question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1'],
          sessionRepo: sessionRepo,
        ));
        await _openSession(tester);
        await _answerTyped(tester, 'a');

        // Hold the session write open, then tap Next twice: the second
        // tap arrives while the first save is still in flight.
        sessionRepo.saveGate = Completer<void>();
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump();
        await tester.tap(find.text(_l10n.next));
        await tester.pump();

        expect(sessionRepo.saveAttempts, 1);

        sessionRepo.saveGate!.complete();
        await tester.pump();
        await tester.pumpAndSettle();

        expect(sessionRepo.saveAttempts, 1);
        expect(sessionRepo.sessions, hasLength(1));
        expect(sessionRepo.sessions.first.correctAnswers, 1);
        expect(find.text(_l10n.practiceComplete), findsOneWidget);

        // The results screen must stay past the old exit delay; leaving
        // it pops the route, and the pop must not trigger another save.
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(find.text(_l10n.practiceComplete), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        expect(find.text('Open Session'), findsOneWidget);
        expect(sessionRepo.saveAttempts, 1);
        expect(sessionRepo.sessions, hasLength(1));
      },
    );

    // #1728: two Next taps dispatched before the rebuild (same frame)
    // must advance exactly once. Invoke the button callback twice
    // synchronously — no pump between the taps.
    testWidgets(
      'double-tap Next on the penultimate question does not skip the last question',
      (tester) async {
        final sessionRepo = FakeSessionRepository();
        final questions = [
          question(
            id: 'q1',
            text: 'First question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
          question(
            id: 'q2',
            text: 'Second question',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
          question(
            id: 'q3',
            text: 'Third question',
            type: QuestionType.typedAnswer,
            markschemeText: 'c',
          ),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1', 'q2', 'q3'],
          sessionRepo: sessionRepo,
        ));
        await _openSession(tester);

        await _answerTyped(tester, 'a');
        await _tapNext(tester);
        expect(find.text('Second question'), findsOneWidget);

        await _answerTyped(tester, 'b');
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();

        // Two taps in the same frame: the second must be ignored by the
        // synchronous re-entry guard, leaving q3 on screen (not completing
        // the session before the last question is shown).
        final nextButton =
            tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, _l10n.next));
        nextButton.onPressed!();
        nextButton.onPressed!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        // Finish the outgoing card's 100ms transition before typing:
        // during it the previous (disabled) answer field is still mounted.
        await tester.pumpAndSettle();

        expect(find.text('Third question'), findsOneWidget);
        expect(find.text(_l10n.practiceComplete), findsNothing);
        expect(sessionRepo.sessions, isEmpty);

        // Single-tap navigation still completes the session afterwards.
        await _answerTyped(tester, 'c');
        await _tapNext(tester);
        expect(find.text(_l10n.practiceComplete), findsOneWidget);
        expect(sessionRepo.sessions, hasLength(1));
      },
    );

    // #1727: clearing a typed answer emits null, so Submit disables and
    // Skip reappears instead of recording an empty wrong attempt.
    testWidgets(
      'clearing a typed answer disables Submit and re-shows Skip',
      (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Only question',
              type: QuestionType.typedAnswer,
              markschemeText: 'a',
            ),
          ]),
          orderedQuestionIds: const ['q1'],
        ));
        await _openSession(tester);

        FilledButton submitButton() => tester.widget<FilledButton>(
              find.widgetWithText(FilledButton, _l10n.submitAnswer),
            );

        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();
        expect(submitButton().onPressed, isNotNull);
        expect(find.text(_l10n.skip), findsNothing);

        await tester.enterText(find.byType(TextField).first, '');
        await tester.pump();
        expect(submitButton().onPressed, isNull);
        expect(find.text(_l10n.skip), findsOneWidget);

        // A whitespace-only answer cannot be submitted either.
        await tester.enterText(find.byType(TextField).first, '   ');
        await tester.pump();
        expect(submitButton().onPressed, isNull);
        expect(find.text(_l10n.skip), findsOneWidget);
      },
    );

    testWidgets(
      'exit during an in-flight mastery write saves counts that include the attempt',
      (tester) async {
        final recorder = _GatedMasteryRecorder();
        final sessionRepo = FakeSessionRepository();
        final questions = [
          question(
            id: 'q1',
            text: 'Only question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1'],
          sessionRepo: sessionRepo,
          masteryRecorder: recorder,
        ));
        await _openSession(tester);

        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();

        expect(recorder.attempts, 1);

        // Confirm exit while the mastery write is still in flight.
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text(_l10n.exit));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // The session must not be persisted before the attempt counts.
        expect(sessionRepo.sessions, isEmpty);

        recorder.gate.complete();
        await tester.pumpAndSettle();

        // Saved counts match the recorded attempt instead of missing it.
        expect(sessionRepo.sessions, hasLength(1));
        expect(sessionRepo.sessions.first.questionsAnswered, 1);
        expect(sessionRepo.sessions.first.correctAnswers, 1);
        // And the confirmed exit still leaves in one action.
        expect(find.text('Open Session'), findsOneWidget);
      },
    );

    testWidgets(
      'failed mastery write is not counted and submit can be retried',
      (tester) async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        try {
          final recorder = _ToggleMasteryRecorder()..shouldFail = true;
          final sessionRepo = FakeSessionRepository();
          final questions = [
            question(
              id: 'q1',
              text: 'Only question',
              type: QuestionType.typedAnswer,
              markschemeText: 'a',
            ),
          ];

          await tester.pumpWidget(sessionApp(
            result: Result.success(questions),
            orderedQuestionIds: const ['q1'],
            sessionRepo: sessionRepo,
            masteryRecorder: recorder,
          ));
          await _openSession(tester);

          await tester.enterText(find.byType(TextField).first, 'a');
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();

          // The failure is logged and surfaced, but nothing is counted:
          // no feedback is shown and Submit stays enabled for a retry.
          expect(
            logs.where((l) =>
                l.contains('[W]') &&
                l.contains('Failed to record mastery attempt')),
            isNotEmpty,
          );
          expect(find.byType(SnackBar), findsOneWidget);
          expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
          expect(find.text(_l10n.correctFeedback), findsNothing);
          expect(find.text(_l10n.incorrectFeedback), findsNothing);
          final submit = tester.widget<FilledButton>(find.byType(FilledButton));
          expect(submit.onPressed, isNotNull);
          expect(recorder.attempts, 1);

          // Retry with a healthy recorder: the attempt is recorded once
          // and the session completes with a single correct answer.
          recorder.shouldFail = false;
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();

          expect(recorder.attempts, 2);
          expect(find.text(_l10n.correctFeedback), findsWidgets);

          // Let the failure snackbar auto-dismiss so it cannot cover Next.
          await tester.pump(const Duration(seconds: 5));
          await _tapNext(tester);
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pumpAndSettle();

          expect(sessionRepo.sessions, hasLength(1));
          expect(sessionRepo.sessions.first.correctAnswers, 1);
        } finally {
          debugPrint = original;
        }
      },
    );
  });
}
