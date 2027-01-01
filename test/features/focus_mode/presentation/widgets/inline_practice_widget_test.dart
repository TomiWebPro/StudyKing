import '../../../../helpers/model_grader.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/inline_practice_widget.dart';
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_question_card.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart' show focusPracticeServiceProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart' show llmAnswerEvaluatorProvider, masteryRecorderProvider, spacedRepetitionServiceProvider, masteryGraphServiceProvider;
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/core/providers/service_providers.dart' show studentIdValueProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../../helpers/fakes.dart';

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    _attempts.add(attempt);
    return Result.success(null);
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success(_attempts.where((a) => a.studentId == studentId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getBySubject(String subjectId) async {
    return Result.success(_attempts.where((a) => a.subjectId == subjectId).toList());
  }
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  final QuestionRepository _fakeQRepo;
  bool failDueRead;
  int dueCallCount = 0;

  _FakeSpacedRepetitionService({required super.questionRepo, this.failDueRead = false})
      : _fakeQRepo = questionRepo,
        super(attemptRepo: _FakeAttemptRepository());

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) async {
    dueCallCount++;
    if (failDueRead) return Result.failure('due read failed');
    final allResult = await _fakeQRepo.getAll();
    final all = allResult.data ?? [];
    final reviewDate = asOf ?? DateTime.now();
    final due = all.where((q) => (q.nextReview ?? DateTime.now()).isBefore(reviewDate)).toList();
    return Result.success(due);
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions;
  _FakeQuestionRepository(this._questions);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(List.from(_questions));
}

class _FailingQuestionRepository extends QuestionRepository {
  @override
  Future<Result<List<Question>>> getAll() async => Result.failure('question read failed');
}

class _MutablePracticeService extends Fake implements FocusPracticeService {
  _MutablePracticeService(this.result);

  Result<List<Question>> result;

  @override
  Future<Result<List<Question>>> getQuestionsForSessionType({
    required FocusSessionType sessionType,
    required String studentId,
    List<String>? subjectIds,
    String? topicId,
    int limit = 10,
  }) async =>
      result;
}

/// Clock whose time only moves when the test advances it, so elapsed
/// per-question time is deterministic (#854).
class _MutableClock implements Clock {
  DateTime current;
  _MutableClock(this.current);

  @override
  DateTime now() => current;

  void advance(Duration d) => current = current.add(d);
}

/// Grader whose text-answer verdict stays in flight until the test
/// completes [gate], so grading latency can be simulated (#854).
class _GatedGrader extends WidgetTestGrader {
  final Completer<Result<EvaluationResult>> gate =
      Completer<Result<EvaluationResult>>();

  @override
  Future<Result<EvaluationResult>> evaluateTextAnswer({
    required String question,
    required String answer,
    required Markscheme markscheme,
    List<String> options = const [],
    String kind = 'written answer',
  }) {
    return gate.future;
  }
}

void _ignoreCompletion(int correct, int total, Map<String, TopicAccuracy> _) {}

class _FailingPracticeService extends Fake implements FocusPracticeService {
  @override
  Future<Result<List<Question>>> getQuestionsForSessionType({
    required FocusSessionType sessionType,
    required String studentId,
    List<String>? subjectIds,
    String? topicId,
    int limit = 10,
  }) async =>
      Result.failure('box closed');
}

class _FakeMasteryRecorder extends MasteryRecorder {
  int recordAttemptCallCount = 0;
  bool? lastIsCorrect;
  int? lastTimeSpentMs;
  final List<int> recordedConfidences = [];
  final List<String> recordedQuestionIds = [];
  Completer<void>? recordAttemptGate;

  _FakeMasteryRecorder()
      : super(
          masteryGraphService: InMemoryMasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: _FakeAttemptRepository(),
          questionRepo: _FakeQuestionRepository([]),
        );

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
    if (recordAttemptGate != null) {
      await recordAttemptGate!.future;
    }
    recordAttemptCallCount++;
    lastIsCorrect = isCorrect;
    lastTimeSpentMs = timeSpentMs;
    recordedConfidences.add(confidence);
    recordedQuestionIds.add(questionId);
    return Result.success(null);
  }
}

/// Holds the student's own due queue.
class _DueMasteryGraphService extends InMemoryMasteryGraphService {
  _DueMasteryGraphService(this.dueIds);

  final List<String> dueIds;

  @override
  Future<Result<List<QuestionMasteryState>>> getQuestionsDueForReview(
    String studentId, {
    DateTime? asOf,
  }) async {
    final now = DateTime.now();
    return Result.success([
      for (final id in dueIds)
        QuestionMasteryState(
          studentId: studentId,
          questionId: id,
          nextReview: now.subtract(const Duration(hours: 1)),
          lastAttempt: now,
        ),
    ]);
  }
}

Widget _buildTestApp(
  Widget child, {
  List<String> dueIds = const [],
  QuestionRepository? questionRepo,
  MasteryRecorder? masteryRecorder,
  _FakeSpacedRepetitionService? spacedRepetitionService,
  FocusPracticeService? focusPracticeService,
  LlmAnswerEvaluator? evaluator,
}) {
  final fakeQRepo = questionRepo ?? _FakeQuestionRepository([]);
  final srService = spacedRepetitionService ?? _FakeSpacedRepetitionService(questionRepo: fakeQRepo);
  final mgService = _DueMasteryGraphService(dueIds);
  return ProviderScope(
    overrides: [
      llmAnswerEvaluatorProvider.overrideWithValue(evaluator ?? WidgetTestGrader()),
      questionRepositoryProvider.overrideWithValue(fakeQRepo),
      masteryRecorderProvider.overrideWithValue(
        masteryRecorder ?? _FakeMasteryRecorder(),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(srService),
      masteryGraphServiceProvider.overrideWithValue(mgService),
      focusPracticeServiceProvider.overrideWithValue(
        focusPracticeService ??
            FocusPracticeService(
              masteryGraphService: mgService,
              questionRepository: fakeQRepo,
            ),
      ),
      studentIdValueProvider.overrideWithValue('test-student'),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

Question typedQuestion({
  required String id,
  String correctAnswer = 'Paris',
  String explanation = 'Paris is the capital of France.',
  DateTime? nextReview,
  String topicId = 'top-1',
  String text = 'What is the capital of France?',
}) {
  return Question(
    id: id,
    text: text,
    type: QuestionType.typedAnswer,
    subjectId: 'sub-1',
    topicId: topicId,
    markscheme: Markscheme(
      correctAnswer: correctAnswer,
      explanation: explanation,
    ),
    createdAt: DateTime(2026, 5, 19),
    updatedAt: DateTime(2026, 5, 19),
    nextReview: nextReview,
  );
}

Question canvasQuestion({
  required String id,
  String text = 'Draw your answer',
  String topicId = 'top-1',
}) {
  return Question(
    id: id,
    text: text,
    type: QuestionType.canvas,
    subjectId: 'sub-1',
    topicId: topicId,
    markscheme: Markscheme(correctAnswer: 'drawing'),
    createdAt: DateTime(2026, 5, 19),
    updatedAt: DateTime(2026, 5, 19),
  );
}

void _noopOnComplete(int correct, int total, Map<String, TopicAccuracy> accuracies) {}

void main() {
  group('InlinePracticeWidget', () {
    testWidgets('can be constructed with required parameters', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(InlinePracticeWidget), findsOneWidget);
    });

    testWidgets('shows CircularProgressIndicator while loading', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete),
      ));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('a failed load offers a retry (#620)', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          focusPracticeServiceProvider
              .overrideWithValue(_FailingPracticeService()),
          masteryRecorderProvider.overrideWithValue(_FakeMasteryRecorder()),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: InlinePracticeWidget(
              sessionType: FocusSessionType.quickPractice,
              onComplete: _ignoreCompletion,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No Questions Available'), findsNothing);
    });

    testWidgets('shows empty state when no questions available', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete),
      ));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
      expect(find.text('No Questions Available'), findsOneWidget);
    });

    testWidgets('renders PracticeSessionQuestionCard when questions available', (tester) async {
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(PracticeSessionQuestionCard), findsOneWidget);
    });

    testWidgets('loads due questions when not quick practice mode', (tester) async {
      final past = DateTime.now().subtract(const Duration(hours: 2));
      final future = DateTime.now().add(const Duration(days: 1));
      final questions = [
        typedQuestion(id: 'q1', nextReview: past, text: 'Due question'),
        typedQuestion(id: 'q2', nextReview: future, text: 'Future question'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.spacedRepetition),
        questionRepo: _FakeQuestionRepository(questions),
        dueIds: ['q1'],
      ));
      await tester.pumpAndSettle();

      // Only the due question is loaded: the future-dated one is filtered.
      expect(find.byType(PracticeSessionQuestionCard), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('Due question'), findsOneWidget);
      expect(find.text('Future question'), findsNothing);
    });

    testWidgets('shows LinearProgressIndicator with correct progress', (tester) async {
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();
      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, closeTo(0.5, 0.01));
    });

    testWidgets('shows answer count text with correct label', (tester) async {
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();
      expect(find.text('0 Correct'), findsOneWidget);
    });

    testWidgets('shows submit button before answering', (tester) async {
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Submit Answer'), findsOneWidget);
    });

    testWidgets('shows PracticeFeedbackWidget with Correct! after correct answer', (tester) async {
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.byType(PracticeFeedbackWidget), findsOneWidget);
      expect(find.text('Correct!'), findsOneWidget);
    });

    testWidgets('shows PracticeFeedbackWidget with Incorrect after wrong answer', (tester) async {
      final questions = [typedQuestion(id: 'q1', correctAnswer: 'Berlin')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'London');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.byType(PracticeFeedbackWidget), findsOneWidget);
      expect(find.text('Incorrect'), findsOneWidget);
    });

    testWidgets('shows explanation in feedback widget after correct answer', (tester) async {
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Paris is the capital of France.'), findsOneWidget);
    });

    testWidgets('shows Next button after correct answer when more questions remain', (tester) async {
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Next'), findsOneWidget);
    });

    testWidgets('moves focus to Next after submitting an answer (#3805)', (tester) async {
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();

      final submit = find.text('Submit Answer');
      Focus.of(tester.element(submit)).requestFocus();
      await tester.pump();
      expect(Focus.of(tester.element(submit)).hasFocus, isTrue);

      await tester.tap(submit);
      await tester.pumpAndSettle();

      final next = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Next'),
      );
      expect(
        next.focusNode?.hasFocus,
        isTrue,
        reason: 'the focused Submit button is gone; focus must land on Next',
      );
    });

    testWidgets('shows Done button on last question after correct answer', (tester) async {
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('calls onComplete with correct and total when all questions answered', (tester) async {
      int? capturedCorrect;
      int? capturedTotal;
      Map<String, TopicAccuracy>? capturedAccuracies;
      final questions = [typedQuestion(id: 'q1')];

      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          sessionType: FocusSessionType.quickPractice,
          onComplete: (correct, total, accuracies) {
            capturedCorrect = correct;
            capturedTotal = total;
            capturedAccuracies = accuracies;
          },
        ),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(capturedCorrect, 1);
      expect(capturedTotal, 1);
      expect(capturedAccuracies, isNotNull);
      expect(capturedAccuracies!.keys, contains('top-1'));
      expect(capturedAccuracies!['top-1']!.correct, 1);
      expect(capturedAccuracies!['top-1']!.total, 1);
    });

    testWidgets('calls onSummaryShown once when the last question is finished', (tester) async {
      int? capturedCorrect;
      int? capturedTotal;
      Map<String, TopicAccuracy>? capturedAccuracies;
      var calls = 0;
      final questions = [typedQuestion(id: 'q1')];

      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          sessionType: FocusSessionType.quickPractice,
          onComplete: _noopOnComplete,
          onSummaryShown: (correct, total, accuracies) {
            calls++;
            capturedCorrect = correct;
            capturedTotal = total;
            capturedAccuracies = accuracies;
          },
        ),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(capturedCorrect, 1);
      expect(capturedTotal, 1);
      expect(capturedAccuracies, isNotNull);
      expect(capturedAccuracies!.keys, contains('top-1'));
    });

    testWidgets('shows completion card with score after finishing', (tester) async {
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Practice Complete!'), findsOneWidget);
      expect(find.text('Correct!'), findsNothing);
      expect(find.textContaining('1 / 1'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
    });

    // #1284: the completion card title must not be the per-answer
    // "Correct!" feedback string when the score is mixed.
    testWidgets('mixed-score completion card is titled Practice Complete, not Correct! (#1284)', (tester) async {
      final questions = [
        typedQuestion(id: 'q1', correctAnswer: 'Paris'),
        typedQuestion(id: 'q2', correctAnswer: 'Paris'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      // First question answered correctly.
      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Second question answered wrong (clear the uncontrolled field first).
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'London');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.text('Practice Complete!'), findsOneWidget);
      expect(find.text('Correct!'), findsNothing);
      expect(find.textContaining('1 / 2'), findsOneWidget);
    });

    testWidgets('records all attempts (correct and incorrect) via MasteryRecorder', (tester) async {
      final recorder = _FakeMasteryRecorder();
      final questions = [typedQuestion(id: 'q1', correctAnswer: 'Berlin')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'London');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(recorder.recordAttemptCallCount, 1);
      expect(recorder.lastIsCorrect, false);
    });

    testWidgets('records real elapsed time per attempt, not zero (#854)', (tester) async {
      final recorder = _FakeMasteryRecorder();
      final clock = _MutableClock(DateTime(2026, 1, 1, 12));
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          clock: clock,
          sessionType: FocusSessionType.quickPractice,
          onComplete: _noopOnComplete,
        ),
        questionRepo: _FakeQuestionRepository(questions),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      // First question was shown at t0; the student took 5 seconds.
      clock.advance(const Duration(seconds: 5));
      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(recorder.lastTimeSpentMs, 5000);

      // Second question: timer restarted on advance; 2 seconds elapsed.
      // (Different text than q1: the card retains its TextField value
      // across questions, so re-entering 'Paris' would not fire onChanged.)
      clock.advance(const Duration(seconds: 2));
      await tester.enterText(find.byType(TextField), 'London');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(recorder.recordAttemptCallCount, 2);
      expect(recorder.lastTimeSpentMs, 2000);
    });

    testWidgets('answer time excludes LLM grading latency (#854)', (tester) async {
      final recorder = _FakeMasteryRecorder();
      final clock = _MutableClock(DateTime(2026, 1, 1, 12));
      final grader = _GatedGrader();
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          clock: clock,
          sessionType: FocusSessionType.quickPractice,
          onComplete: _noopOnComplete,
        ),
        questionRepo: _FakeQuestionRepository([typedQuestion(id: 'q1')]),
        masteryRecorder: recorder,
        evaluator: grader,
      ));
      await tester.pumpAndSettle();

      // 5 s of student time, then submit; the verdict stays in flight.
      clock.advance(const Duration(seconds: 5));
      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();

      // 10 s of grading latency must not be counted as answer time.
      clock.advance(const Duration(seconds: 10));
      grader.gate.complete(Result.success(
        const EvaluationResult(isCorrect: true, score: 1, feedback: 'gated'),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(recorder.lastTimeSpentMs, 5000);
    });

    testWidgets('backwards clock clamps recorded time to 1 ms (#854)', (tester) async {
      final recorder = _FakeMasteryRecorder();
      final clock = _MutableClock(DateTime(2026, 1, 1, 12));
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          clock: clock,
          sessionType: FocusSessionType.quickPractice,
          onComplete: _noopOnComplete,
        ),
        questionRepo: _FakeQuestionRepository([typedQuestion(id: 'q1')]),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      // Clock jumps backwards: elapsed is negative, record the 1 ms floor.
      clock.advance(const Duration(seconds: -5));
      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(recorder.lastTimeSpentMs, 1);
    });

    testWidgets('confidence rating resets to 3 for the next question (#990)', (tester) async {
      final recorder = _FakeMasteryRecorder();
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      // Q1: answer, pick confidence 1, advance.
      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(ConfidenceSelector), matching: find.text('1')),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<ConfidenceSelector>(find.byType(ConfidenceSelector)).value, 1);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(recorder.recordedConfidences, [1]);

      // Q2 left untouched: selector must show the default 3 again.
      // The uncontrolled TextField keeps Q1's text, so clear it first or
      // re-entering the same text fires no onChanged.
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ConfidenceSelector>(
          find.byType(ConfidenceSelector, skipOffstage: false),
        ).value,
        3,
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Question order is shuffled by the practice service; confidences
      // must still be [chosen 1 on Q1, default 3 untouched on Q2].
      expect(recorder.recordedQuestionIds, unorderedEquals(['q1', 'q2']));
      expect(recorder.recordedConfidences, [1, 3]);
    });

    testWidgets('avoids setState after dispose when popped while recordAttempt is in flight', (tester) async {
      final gate = Completer<void>();
      final recorder = _FakeMasteryRecorder()..recordAttemptGate = gate;
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      // Tap Next: _nextQuestion blocks on the in-flight recordAttempt (Hive write).
      await tester.tap(find.text('Next'));
      await tester.pump();

      // User pops the screen while the write is still in flight → State disposed.
      await tester.pumpWidget(const SizedBox.shrink());

      // The write completes after the pop; the continuation must not touch state.
      gate.complete();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(recorder.recordAttemptCallCount, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('records a submitted answer when closed before Next (#2159)',
        (tester) async {
      final recorder = _FakeMasteryRecorder();
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      // The confidence selector stays editable after Submit: pick a
      // non-default value and close the practice instead of tapping Next.
      await tester.tap(
        find.descendant(of: find.byType(ConfidenceSelector), matching: find.text('2')),
      );
      await tester.pumpAndSettle();

      // Close/unmount the practice before Next.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      expect(recorder.recordAttemptCallCount, 1);
      expect(recorder.recordedConfidences, [2]);
      expect(recorder.lastIsCorrect, isTrue);
      expect(recorder.recordedQuestionIds, hasLength(1));
    });

    testWidgets('closing after Next does not record the attempt twice (#2159)',
        (tester) async {
      final recorder = _FakeMasteryRecorder();
      final questions = [
        typedQuestion(id: 'q1'),
        typedQuestion(id: 'q2'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(recorder.recordAttemptCallCount, 1);

      // Unmounting after Next must not flush the already-recorded attempt.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      expect(recorder.recordAttemptCallCount, 1);
    });

    testWidgets('filters questions by subjectId when provided', (tester) async {
      final questions = [
        typedQuestion(id: 'q1'),
        Question(
          id: 'q2',
          text: 'What is 2+2?',
          type: QuestionType.typedAnswer,
          subjectId: 'sub-2',
          topicId: 'top-1',
          markscheme: Markscheme(correctAnswer: '4'),
          createdAt: DateTime(2026, 5, 19),
          updatedAt: DateTime(2026, 5, 19),
        ),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          subjectId: 'sub-2',
          sessionType: FocusSessionType.quickPractice,
          onComplete: _noopOnComplete,
        ),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      expect(find.text('What is 2+2?'), findsOneWidget);
      expect(find.text('What is the capital of France?'), findsNothing);
    });

    testWidgets('uses default questionCount of 10', (tester) async {
      final questions = List.generate(15, (i) => typedQuestion(id: 'q$i'));
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, closeTo(1 / 10, 0.01));
    });

    // #2671: topic-scoped practice must return up to questionCount
    // questions from that topic, not the intersection of a truncated
    // subject-wide sample with the topic.
    testWidgets('topic-scoped practice is not truncated before topic filtering (#2671)', (tester) async {
      final questions = <Question>[
        for (var i = 0; i < 8; i++)
          typedQuestion(id: 'other$i', topicId: 'top-other', text: 'Other question $i'),
        typedQuestion(id: 'target1', topicId: 'top-target', text: 'Target question A'),
        typedQuestion(id: 'target2', topicId: 'top-target', text: 'Target question B'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          topicId: 'top-target',
          questionCount: 2,
          sessionType: FocusSessionType.quickPractice,
          onComplete: _noopOnComplete,
        ),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      // Both questions of the set come from the target topic (progress
      // denominator is 2) and the visible question is a target one.
      expect(find.textContaining('Target question'), findsOneWidget);
      expect(find.textContaining('Other question'), findsNothing);
      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, closeTo(1 / 2, 0.01));
    });

    // #2700: a double tap on Close must invoke onComplete exactly once.
    testWidgets('double tap on Close calls onComplete only once (#2700)', (tester) async {
      var completeCalls = 0;
      final questions = [typedQuestion(id: 'q1')];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(
          sessionType: FocusSessionType.quickPractice,
          onComplete: (correct, total, accuracies) => completeCalls++,
        ),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      final closeFinder = find.widgetWithText(FilledButton, 'Close');
      expect(closeFinder, findsOneWidget);
      await tester.tap(closeFinder);
      await tester.pump();
      expect(completeCalls, 1);
      // Button is disabled while completion is in flight.
      expect(tester.widget<FilledButton>(closeFinder).onPressed, isNull);

      await tester.tap(closeFinder);
      await tester.pump();
      expect(completeCalls, 1);
    });

    // #2013: a double tap on Next while the mastery write is in flight
    // must record the attempt once and advance exactly one question.
    testWidgets('double tap on Next records one attempt and advances one question', (tester) async {
      final gate = Completer<void>();
      final recorder = _FakeMasteryRecorder()..recordAttemptGate = gate;
      final questions = [
        typedQuestion(id: 'q1', text: 'First question'),
        typedQuestion(id: 'q2', text: 'Second question'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      final nextFinder = find.widgetWithText(FilledButton, 'Next');
      expect(nextFinder, findsOneWidget);
      await tester.tap(nextFinder);
      await tester.pump();

      // While the record write is pending the button is disabled, so a
      // second tap cannot re-enter.
      expect(tester.widget<FilledButton>(nextFinder).onPressed, isNull);
      await tester.tap(nextFinder, warnIfMissed: false);
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();

      expect(recorder.recordAttemptCallCount, 1);
      expect(recorder.recordedQuestionIds, hasLength(1));
      // Exactly one step: Q2 is shown ('2 / 2'), the completion card is not.
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('Close'), findsNothing);
    });

    // #2640: a failed read must surface as an error with retry, never as
    // the empty state (architect failure-as-empty redirect).
    testWidgets('shows error/retry state, not empty state, when the question read fails (#2640)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FailingQuestionRepository(),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No Questions Available'), findsNothing);
    });

    testWidgets('retry after a failed read reloads the questions (#2640)', (tester) async {
      final service = _MutablePracticeService(Result.failure('boom'));
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        focusPracticeService: service,
      ));
      await tester.pumpAndSettle();
      expect(find.byType(ErrorRetryWidget), findsOneWidget);

      service.result = Result.success([typedQuestion(id: 'q1')]);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byType(PracticeSessionQuestionCard), findsOneWidget);
      expect(find.byType(ErrorRetryWidget), findsNothing);
    });

    testWidgets('does not run the weak-area fallback when the question read fails (#2640)',
        (tester) async {
      final sr = _FakeSpacedRepetitionService(
        questionRepo: _FakeQuestionRepository([typedQuestion(id: 'due1')]),
      );
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.weakAreaAttack),
        spacedRepetitionService: sr,
        focusPracticeService: _MutablePracticeService(Result.failure('weak-area read failed')),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('No Questions Available'), findsNothing);
      expect(find.byType(PracticeSessionQuestionCard), findsNothing);
      expect(sr.dueCallCount, 0);
    });

    testWidgets('renders the error when the weak-area fallback due read fails (#2640)',
        (tester) async {
      final sr = _FakeSpacedRepetitionService(
        questionRepo: _FakeQuestionRepository([typedQuestion(id: 'due1')]),
        failDueRead: true,
      );
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.weakAreaAttack),
        spacedRepetitionService: sr,
      ));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('No Questions Available'), findsNothing);
      expect(find.byType(PracticeSessionQuestionCard), findsNothing);
      expect(sr.dueCallCount, 1);
    });

    testWidgets('runs the weak-area fallback only on a successful empty read (#2640)',
        (tester) async {
      final past = DateTime.now().subtract(const Duration(hours: 2));
      final sr = _FakeSpacedRepetitionService(
        questionRepo: _FakeQuestionRepository([typedQuestion(id: 'due1', nextReview: past)]),
      );
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.weakAreaAttack),
        spacedRepetitionService: sr,
      ));
      await tester.pumpAndSettle();

      expect(find.byType(PracticeSessionQuestionCard), findsOneWidget);
      expect(find.byType(ErrorRetryWidget), findsNothing);
      expect(sr.dueCallCount, 1);
    });

    testWidgets('does not run the weak-area fallback on a successful non-empty read (#2640)',
        (tester) async {
      final sr = _FakeSpacedRepetitionService(
        questionRepo: _FakeQuestionRepository([typedQuestion(id: 'due1')]),
      );
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.weakAreaAttack),
        spacedRepetitionService: sr,
        focusPracticeService: _MutablePracticeService(Result.success([typedQuestion(id: 'main1')])),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(PracticeSessionQuestionCard), findsOneWidget);
      expect(sr.dueCallCount, 0);
    });

    // #2376: the question card was rebuilt without a key, so the canvas
    // widget's State (its strokes) was reused for the next question and Q2
    // would render and submit Q1's drawing.
    testWidgets('a second canvas question starts blank (#2376)', (tester) async {
      // The canvas is ~40% of the screen height; a taller surface keeps the
      // Submit/Next buttons on screen.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 1600);
      addTearDown(tester.view.reset);
      final questions = [
        canvasQuestion(id: 'c1', text: 'Canvas question one'),
        canvasQuestion(id: 'c2', text: 'Canvas question two'),
      ];
      await tester.pumpWidget(_buildTestApp(
        InlinePracticeWidget(onComplete: _noopOnComplete, sessionType: FocusSessionType.quickPractice),
        questionRepo: _FakeQuestionRepository(questions),
      ));
      await tester.pumpAndSettle();

      // Draw one stroke on question 1's canvas.
      final canvasSurface = find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onPanStart != null,
      );
      expect(canvasSurface, findsOneWidget);
      final gesture = await tester.startGesture(tester.getCenter(canvasSurface));
      await gesture.moveBy(const Offset(30, 30));
      await gesture.up();
      await tester.pump();
      expect(find.text('Drawing with 1 stroke'), findsOneWidget);

      // Save the drawing so the answer is set and Submit becomes enabled.
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save Drawing'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await tester.pump();
      });
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // The next question renders a fresh canvas: no strokes carried over.
      // (Question order comes from the due queue, so assert on progress
      // and the blank canvas rather than a specific question text.)
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('Drawing with 1 stroke'), findsNothing);
      expect(find.text('Canvas is empty'), findsOneWidget);
    });
  });
}
