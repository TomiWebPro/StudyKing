import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/features/practice/presentation/widgets/mistake_review_widget.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();

/// Mirrors the real repository: a subject-scoped read only returns that
/// subject's questions, while an id read finds any question.
class _SubjectFilteringQuestionRepository extends FakeQuestionRepository {
  _SubjectFilteringQuestionRepository(super.result);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    final list = result.data ?? [];
    return Result.success(
      list.where((q) => q.subjectId == subjectId).toList(),
    );
  }
}

/// Hand-written fake that counts adherence writes, can be gated so a test
/// controls when the write completes, and remembers the question count.
class _FakePlanOrchestrator extends PlanAdherenceOrchestrator {
  int recordCalls = 0;
  int? lastActualQuestions;
  Completer<void>? gate;
  bool shouldFail = false;

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
    Set<AdherenceDimension>? reportedDimensions,
  }) async {
    recordCalls++;
    lastActualQuestions = actualQuestions;
    final pendingGate = gate;
    if (pendingGate != null) await pendingGate.future;
    if (shouldFail) return Result.failure('adherence write failed');
    return Result.success(null);
  }
}

/// Records the confidence that reaches the mastery write.
class _CapturingMasteryRecorder extends FakeMasteryRecorder {
  final List<int> confidences = [];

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
    confidences.add(confidence);
    return Result.success(null);
  }
}

/// Returns one reviewable mistake so the review sheet opens on completion.
class _OneMistakeReviewService extends FakeMistakeReviewService {
  _OneMistakeReviewService(this.mistake);

  final MistakeEntry mistake;

  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
    Set<String>? questionIds,
  }) async =>
      Result.success([mistake]);
}

Future<void> _openSession(WidgetTester tester) async {
  await tester.tap(find.text('Open Session'));
  await tester.pumpAndSettle();
}

Future<void> _answerTyped(WidgetTester tester, String answer) async {
  await tester.enterText(find.byType(TextField).first, answer);
  await tester.pump();
  await tester.ensureVisible(find.text(_l10n.submitAnswer));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.submitAnswer));
  await tester.pumpAndSettle();
}

Future<void> _tapNext(WidgetTester tester, {bool settle = true}) async {
  await tester.ensureVisible(find.text(_l10n.next));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.next));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('the next question opens at the top (#4139)', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 500);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(sessionApp(
      result: Result.success([
        for (final id in ['q-1', 'q-2'])
          question(
            id: id,
            text: '$id ${'A long question. ' * 30}',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
            subjectId: 'subject-math',
          ),
      ]),
      orderedQuestionIds: const ['q-1', 'q-2'],
      planOrchestrator: _FakePlanOrchestrator(),
    ));
    await _openSession(tester);
    double offset() => tester
        .state<ScrollableState>(find
            .ancestor(
                of: find.textContaining('A long question.'),
                matching: find.byType(Scrollable))
            .last)
        .position
        .pixels;

    await _answerTyped(tester, 'a');
    await tester.ensureVisible(find.text(_l10n.next));
    await tester.pumpAndSettle();
    expect(offset(), greaterThan(0));
    await tester.tap(find.text(_l10n.next));
    await tester.pumpAndSettle();

    expect(find.textContaining('q-2'), findsOneWidget);
    expect(offset(), 0);
  });

  testWidgets(
      'ordered session includes questions from every subject (#638)',
      (tester) async {
    final math = question(
      id: 'q-math',
      text: 'Math question',
      type: QuestionType.typedAnswer,
      markschemeText: 'a',
      subjectId: 'subject-math',
    );
    final physics = question(
      id: 'q-physics',
      text: 'Physics question',
      type: QuestionType.typedAnswer,
      markschemeText: 'b',
      subjectId: 'subject-physics',
    );

    await tester.pumpWidget(sessionApp(
      result: Result.success([math, physics]),
      orderedQuestionIds: const ['q-math', 'q-physics'],
      questionRepository:
          _SubjectFilteringQuestionRepository(Result.success([math, physics])),
      planOrchestrator: _FakePlanOrchestrator(),
    ));
    await _openSession(tester);

    expect(find.text('Math question'), findsOneWidget);
    await _answerTyped(tester, 'a');
    await _tapNext(tester);

    // The other subject's question must not be silently dropped.
    expect(find.text('Physics question'), findsOneWidget);
  });

  testWidgets(
      'skipped and never-reached questions are not saved as answered (#644)',
      (tester) async {
    final orchestrator = _FakePlanOrchestrator();
    final sessionRepo = FakeSessionRepository();
    final questions = [
      question(
          id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
      question(
          id: 'q2', text: 'Q2', type: QuestionType.typedAnswer, markschemeText: 'b'),
      question(
          id: 'q3', text: 'Q3', type: QuestionType.typedAnswer, markschemeText: 'c'),
    ];

    await tester.pumpWidget(sessionApp(
      result: Result.success(questions),
      orderedQuestionIds: const ['q1', 'q2', 'q3'],
      sessionRepo: sessionRepo,
      planOrchestrator: orchestrator,
    ));
    await _openSession(tester);

    // Answer q1, skip q2, never reach q3, then exit.
    await _answerTyped(tester, 'a');
    await _tapNext(tester);
    await tester.ensureVisible(find.text(_l10n.skip));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.skip));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.exit));
    await tester.pumpAndSettle();

    expect(sessionRepo.sessions, hasLength(1));
    expect(sessionRepo.sessions.single.questionsAnswered, 1);
    expect(sessionRepo.sessions.single.correctAnswers, 1);
    // Adherence follows attempted questions too.
    expect(orchestrator.lastActualQuestions, 1);
  });

  testWidgets('confidence picked before submit reaches the recorded attempt (#635)',
      (tester) async {
    final recorder = _CapturingMasteryRecorder();
    final q1 = question(
        id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a');

    await tester.pumpWidget(sessionApp(
      result: Result.success([q1]),
      orderedQuestionIds: const ['q1'],
      masteryRecorder: recorder,
      planOrchestrator: _FakePlanOrchestrator(),
    ));
    await _openSession(tester);

    // The rating is asked before submitting, not after the attempt was
    // already recorded with the default 3.
    await tester.ensureVisible(find.byType(ConfidenceSelector));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(ConfidenceSelector),
      matching: find.text('4'),
    ));
    await tester.pump();

    await _answerTyped(tester, 'a');

    expect(recorder.confidences, [4]);
  });

  testWidgets('failed adherence write is logged and surfaced (#1354)',
      (tester) async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
    try {
      final orchestrator = _FakePlanOrchestrator()..shouldFail = true;
      final q1 = question(
          id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a');

      await tester.pumpWidget(sessionApp(
        result: Result.success([q1]),
        orderedQuestionIds: const ['q1'],
        planOrchestrator: orchestrator,
      ));
      await _openSession(tester);
      await _answerTyped(tester, 'a');
      await _tapNext(tester);

      expect(
        logs.where((l) =>
            l.contains('[W]') && l.contains('Failed to record plan adherence')),
        isNotEmpty,
      );
      // Surfaced to the student instead of being dropped.
      expect(find.byType(SnackBar), findsOneWidget);
      expect(orchestrator.recordCalls, 1);
      // The session itself was saved, so the results screen still opens.
      expect(find.text(_l10n.practiceComplete), findsOneWidget);
    } finally {
      debugPrint = original;
    }
  });

  testWidgets('results wait for the adherence write to complete (#1354)',
      (tester) async {
    final orchestrator = _FakePlanOrchestrator()..gate = Completer<void>();
    final q1 = question(
        id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a');

    await tester.pumpWidget(sessionApp(
      result: Result.success([q1]),
      orderedQuestionIds: const ['q1'],
      planOrchestrator: orchestrator,
    ));
    await _openSession(tester);
    await _answerTyped(tester, 'a');
    await _tapNext(tester, settle: false);

    expect(orchestrator.recordCalls, 1);
    // The write is still in flight: the results screen must not open yet.
    expect(find.text(_l10n.practiceComplete), findsNothing);

    orchestrator.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.text(_l10n.practiceComplete), findsOneWidget);
  });

  testWidgets(
      'a second Next tap while completing opens only one review sheet (#1355)',
      (tester) async {
    final orchestrator = _FakePlanOrchestrator()..gate = Completer<void>();
    final q1 = question(
        id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a');

    await tester.pumpWidget(sessionApp(
      result: Result.success([q1]),
      orderedQuestionIds: const ['q1'],
      planOrchestrator: orchestrator,
      mistakeReviewService: _OneMistakeReviewService(
        MistakeEntry(question: q1, correctAnswer: 'a'),
      ),
    ));
    await _openSession(tester);
    await _answerTyped(tester, 'wrong');

    // First tap: the session save completes and the adherence write is
    // held open. Second tap lands in that window.
    await _tapNext(tester, settle: false);
    await _tapNext(tester, settle: false);

    expect(orchestrator.recordCalls, 1);

    orchestrator.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.byType(MistakeReviewWidget), findsOneWidget);
  });
}
