import '../../../../helpers/model_grader.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/practice/presentation/screens/exam_session_screen.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart' show sessionRepositoryProvider, studyCapGuardProvider;
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';
import 'package:studyking/features/practice/data/repositories/session_draft_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/clock.dart';
import '../../../../helpers/slider_semantics.dart';
import '../../../../helpers/fakes.dart';
import '../../../../helpers/navigator_observer_helper.dart';
import '../shared_test_helpers.dart' show FakeSessionDraftRepository;

class _FakeClock implements Clock {
  final DateTime fixed;
  _FakeClock(this.fixed);
  @override
  DateTime now() => fixed;
}

/// The repository is never touched: every cap method is overridden.
class _StubTimerService extends StudyTimerService {
  _StubTimerService() : super(repository: _FakeSessionRepository());
}

class _FakeCapGuard extends StudyCapGuard {
  _FakeCapGuard({Result<StudyCapStartDecision>? start})
      : startResult = start ?? Result.success(StudyCapStartDecision.disabled),
        super(timerService: _StubTimerService());

  final Result<StudyCapStartDecision> startResult;
  int startChecks = 0;

  @override
  Future<Result<StudyCapStartDecision>> checkBeforeStart({
    int additionalMinutes = 0,
  }) async {
    startChecks++;
    return startResult;
  }
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student-id');
}

class _FakeSessionRepository extends SessionRepository {
  _FakeSessionRepository() : super(clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)));

  final List<Session> saved = [];

  @override
  Future<Result<void>> save(String key, Session item) async {
    saved.add(item);
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String key) async {
    return Result.success(null);
  }
}

Question _createQuestion({String id = 'q1', String topicId = 't1', int difficulty = 1}) {
  final now = DateTime(2024, 1, 1);
  return Question(
    id: id,
    text: 'Test question $id?',
    type: QuestionType.singleChoice,
    difficulty: difficulty,
    subjectId: 'sub1',
    topicId: topicId,
    markscheme: Markscheme(questionId: id, correctAnswer: 'Answer $id'),
    options: ['A', 'B', 'C', 'D'],
    createdAt: now,
    updatedAt: now,
  );
}

Question _typedQuestion({String id = 'q1', String topicId = 't1', int difficulty = 1}) {
  final now = DateTime(2024, 1, 1);
  return Question(
    id: id,
    text: 'Text question $id?',
    type: QuestionType.typedAnswer,
    difficulty: difficulty,
    subjectId: 'sub1',
    topicId: topicId,
    markscheme: Markscheme(questionId: id, correctAnswer: 'Answer $id'),
    options: [],
    createdAt: now,
    updatedAt: now,
  );
}

/// Question without an answer key: submitting it records a *skipped*
/// result, which is exactly what the #750 restart branch must ignore.
Question _noKeyQuestion({String id = 'q1'}) {
  final now = DateTime(2024, 1, 1);
  return Question(
    id: id,
    text: 'Text question $id?',
    type: QuestionType.typedAnswer,
    difficulty: 1,
    subjectId: 'sub1',
    topicId: 't1',
    markscheme: null,
    options: [],
    createdAt: now,
    updatedAt: now,
  );
}

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions;

  _FakeQuestionRepository(this._questions);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    return Result.success(
      _questions.where((q) => q.subjectId == subjectId).toList(),
    );
  }
}

class _FailingQuestionRepository extends QuestionRepository {
  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    throw Exception('Network error');
  }
}

/// Returns a [Result.failure] instead of throwing (#2786).
class _ResultFailureQuestionRepository extends QuestionRepository {
  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    return Result.failure('load failed');
  }
}

/// Fails the first read with a [Result.failure], then succeeds, counting
/// calls so a test can prove Retry re-ran the read (#1951).
class _FlakyQuestionRepository extends QuestionRepository {
  _FlakyQuestionRepository(this._questions);

  final List<Question> _questions;
  int calls = 0;

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    calls++;
    if (calls == 1) return Result.failure('load failed');
    return Result.success(
      _questions.where((q) => q.subjectId == subjectId).toList(),
    );
  }
}

Question _canvasQuestion({String id = 'q1'}) {
  final now = DateTime(2024, 1, 1);
  return Question(
    id: id,
    text: 'Canvas question $id?',
    type: QuestionType.canvas,
    difficulty: 1,
    subjectId: 'sub1',
    topicId: 't1',
    markscheme: Markscheme(questionId: id, correctAnswer: 'Answer $id'),
    options: const [],
    createdAt: now,
    updatedAt: now,
  );
}

/// Hand-written fake whose [getBySubject] future only completes when the
/// test explicitly resolves it, so a test can pop the screen while the
/// repository call is still in flight.
class _ControllableQuestionRepository extends QuestionRepository {
  final Completer<Result<List<Question>>> _completer = Completer();

  void completeWith(Result<List<Question>> result) => _completer.complete(result);

  void completeWithError(Object error) => _completer.completeError(error);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) =>
      _completer.future;
}

class _FakeMasteryRecorder extends MasteryRecorder {
  _FakeMasteryRecorder() : super(
    attemptRepo: FakeAttemptRepository(),
    masteryGraphService: MasteryGraphService(
      masteryStateRepo: FakeMasteryStateRepository(),
      questionMasteryRepo: FakeQuestionMasteryStateRepository(),
      topicDependencyRepo: FakeTopicDependencyRepository(),
      questionEvaluationRepo: FakeQuestionEvaluationRepository(),
    ),
    srEngine: SpacedRepetitionEngine(),
    questionRepo: FakeQuestionRepository(),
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
    return Result.success(null);
  }
}

/// Records the confidence values the screen hands to [recordAttempt], so a
/// test can assert the persisted attempt carries the student's selection
/// (#2105).
class _CapturingMasteryRecorder extends MasteryRecorder {
  _CapturingMasteryRecorder() : super(
    attemptRepo: AttemptRepository(),
    masteryGraphService: MasteryGraphService(),
    srEngine: SpacedRepetitionEngine(),
    questionRepo: QuestionRepository(),
  );

  final List<int> recordedConfidences = [];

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
    recordedConfidences.add(confidence);
    return Result.success(null);
  }
}

class _FailingMasteryRecorder extends MasteryRecorder {
  _FailingMasteryRecorder() : super(
    attemptRepo: FakeAttemptRepository(),
    masteryGraphService: MasteryGraphService(
      masteryStateRepo: FakeMasteryStateRepository(),
      questionMasteryRepo: FakeQuestionMasteryStateRepository(),
      topicDependencyRepo: FakeTopicDependencyRepository(),
      questionEvaluationRepo: FakeQuestionEvaluationRepository(),
    ),
    srEngine: SpacedRepetitionEngine(),
    questionRepo: FakeQuestionRepository(),
  );

  bool shouldFail = true;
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

/// Returns the committed-but-partial failure the recorder produces when the
/// mastery write succeeded and a follow-up write failed (#3044): retrying
/// the answer would advance mastery/SM-2 a second time.
class _PartialMasteryRecorder extends MasteryRecorder {
  _PartialMasteryRecorder() : super(
    attemptRepo: AttemptRepository(),
    masteryGraphService: MasteryGraphService(),
    srEngine: SpacedRepetitionEngine(),
    questionRepo: QuestionRepository(),
  );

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
    return Result.failure(
      '${MasteryRecordErrorCode.partialWriteNonRetryable.name}: '
      'attempt write failed after mastery commit',
    );
  }
}

/// Hand-written fake whose [recordAttempt] parks on a completer, so a test
/// can exit the exam while a submit is in flight and then release it.
class _PendingMasteryRecorder extends MasteryRecorder {
  _PendingMasteryRecorder() : super(
    attemptRepo: FakeAttemptRepository(),
    masteryGraphService: MasteryGraphService(
      masteryStateRepo: FakeMasteryStateRepository(),
      questionMasteryRepo: FakeQuestionMasteryStateRepository(),
      topicDependencyRepo: FakeTopicDependencyRepository(),
      questionEvaluationRepo: FakeQuestionEvaluationRepository(),
    ),
    srEngine: SpacedRepetitionEngine(),
    questionRepo: FakeQuestionRepository(),
  );

  final Completer<Result<void>> completer = Completer<Result<void>>();
  int attempts = 0;

  void completeSuccess() => completer.complete(Result.success(null));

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
    return completer.future;
  }
}

/// Captures the idempotency key handed to [recordAttempt], so a test can
/// prove a resumed answer reuses the id of its pre-crash attempt (#3927).
class _AttemptIdMasteryRecorder extends MasteryRecorder {
  _AttemptIdMasteryRecorder() : super(
    attemptRepo: AttemptRepository(),
    masteryGraphService: MasteryGraphService(),
    srEngine: SpacedRepetitionEngine(),
    questionRepo: QuestionRepository(),
  );

  final List<String?> attemptIds = [];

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
    attemptIds.add(attemptId);
    return Result.success(null);
  }
}

class _DeterministicExamSessionService extends ExamSessionService {
  final SessionRepository _repo;
  _DeterministicExamSessionService({
    required super.sessionRepo,
    required super.studentIdService,
    super.clock,
  }) : _repo = sessionRepo;

  @override
  List<Question> selectQuestions({
    required List<Question> pool,
    required ExamConfig config,
  }) {
    var candidates = pool.where((q) => q.subjectId == config.subjectId).toList();
    if (config.topicIds != null && config.topicIds!.isNotEmpty) {
      candidates = candidates.where((q) => config.topicIds!.contains(q.topicId)).toList();
    }
    candidates.sort((a, b) => a.id.compareTo(b.id));
    if (config.easyCount != null ||
        config.mediumCount != null ||
        config.hardCount != null) {
      const easyMaxDifficulty = 2;
      const mediumDifficulty = 3;
      const hardMinDifficulty = 4;
      final easy = candidates.where((q) => q.difficulty <= easyMaxDifficulty).toList();
      final medium = candidates.where((q) => q.difficulty == mediumDifficulty).toList();
      final hard = candidates.where((q) => q.difficulty >= hardMinDifficulty).toList();
      final selected = <Question>[];
      selected.addAll(easy.take(config.easyCount ?? 0));
      selected.addAll(medium.take(config.mediumCount ?? 0));
      selected.addAll(hard.take(config.hardCount ?? 0));
      if (selected.length < config.questionCount) {
        final remaining = candidates.where((q) => !selected.contains(q)).toList();
        selected.addAll(remaining.take(config.questionCount - selected.length));
      }
      return selected.take(config.questionCount).toList();
    }
    return candidates.take(config.questionCount).toList();
  }

  @override
  Future<Result<ExamResult>> finishExam({
    required ExamConfig config,
    required List<ExamQuestionResult> questionResults,
    bool autoSubmitted = false,
  }) async {
    // Avoid Hive I/O in tests: create result in-memory and save session only.
    // The session is built from the service's own (possibly capped) start
    // time and injected clock so a resumed draft's duration stays testable.
    final endTime = now;
    final startTime = examStartTime.isAfter(endTime)
        ? endTime.subtract(const Duration(minutes: 1))
        : examStartTime;
    cancelExam();
    final result = ExamResult(
      config: config,
      questionResults: questionResults,
      startTime: startTime,
      endTime: endTime,
      wasAutoSubmitted: autoSubmitted,
    );
    try {
      final session = Session(
        id: 'exam_${startTime.millisecondsSinceEpoch}',
        studentId: 'test-student-id',
        subjectId: config.subjectId,
        type: SessionType.practice,
        startTime: startTime,
        endTime: endTime,
        actualDurationMs: endTime.difference(startTime).inMilliseconds,
        questionsAnswered: questionResults.length,
        correctAnswers: result.totalCorrect,
        completed: true,
        tags: ['exam', 'auto_submit:${autoSubmitted ? 'true' : 'false'}'],
      );
      await _repo.save(session.id, session);
    } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    return Result.success(result);
  }
}

/// Deterministic service that captures the [ExamQuestionResult] list and
/// the `autoSubmitted` flag passed to `finishExam`, so a test can assert
/// exactly what the screen persists when the timer expires.
class _CapturingExamSessionService extends _DeterministicExamSessionService {
  List<ExamQuestionResult>? capturedResults;
  bool? capturedAutoSubmitted;

  _CapturingExamSessionService({
    required super.sessionRepo,
    required super.studentIdService,
    super.clock,
  });

  @override
  Future<Result<ExamResult>> finishExam({
    required ExamConfig config,
    required List<ExamQuestionResult> questionResults,
    bool autoSubmitted = false,
  }) async {
    capturedResults = List<ExamQuestionResult>.from(questionResults);
    capturedAutoSubmitted = autoSubmitted;
    return super.finishExam(
      config: config,
      questionResults: questionResults,
      autoSubmitted: autoSubmitted,
    );
  }
}

/// Deterministic service whose [finishExam] fails on demand, so a test can
/// verify the screen keeps the exam active and does not duplicate results
/// when a save fails (#1352).
class _FlakyExamSessionService extends _CapturingExamSessionService {
  _FlakyExamSessionService({
    required super.sessionRepo,
    required super.studentIdService,
    super.clock,
  });

  Completer<void>? finishGate;
  bool shouldFail = true;
  int finishCalls = 0;

  @override
  Future<Result<ExamResult>> finishExam({
    required ExamConfig config,
    required List<ExamQuestionResult> questionResults,
    bool autoSubmitted = false,
  }) async {
    finishCalls++;
    if (finishGate != null) await finishGate!.future;
    if (shouldFail) {
      capturedResults = List<ExamQuestionResult>.from(questionResults);
      capturedAutoSubmitted = autoSubmitted;
      return Future.value(Result.failure('save failed'));
    }
    return super.finishExam(
      config: config,
      questionResults: questionResults,
      autoSubmitted: autoSubmitted,
    );
  }
}

/// Deterministic service that captures the [ExamConfig] handed to
/// `startExam`, so tests can assert the config screen's duration and
/// difficulty choices reach the running exam (not a stale load-time
/// snapshot).
class _StartCapturingExamSessionService extends _DeterministicExamSessionService {
  ExamConfig? capturedStartConfig;

  _StartCapturingExamSessionService({
    required super.sessionRepo,
    required super.studentIdService,
    super.clock,
  });

  @override
  void startExam(ExamConfig config, {DateTime? startedAt}) {
    capturedStartConfig = config;
    super.startExam(config, startedAt: startedAt);
  }
}

/// Deterministic service whose [finishExam] is held open until [gate]
/// completes, so a test can inspect the screen (live-region label) in the
/// window between auto-submit starting and the results screen replacing it.
class _GatedExamSessionService extends _CapturingExamSessionService {
  final Completer<void> gate = Completer<void>();
  int finishCalls = 0;

  _GatedExamSessionService({
    required super.sessionRepo,
    required super.studentIdService,
    super.clock,
  });

  @override
  Future<Result<ExamResult>> finishExam({
    required ExamConfig config,
    required List<ExamQuestionResult> questionResults,
    bool autoSubmitted = false,
  }) async {
    finishCalls++;
    await gate.future;
    return super.finishExam(
      config: config,
      questionResults: questionResults,
      autoSubmitted: autoSubmitted,
    );
  }
}

Widget _buildStartCaptureApp({
  required List<Question> questions,
  required _StartCapturingExamSessionService examService,
  StudyCapGuard? capGuard,
}) {
  final fakeQuestionRepo = _FakeQuestionRepository(questions);
  final fakeSessionRepo = _FakeSessionRepository();

  return ProviderScope(
    overrides: [
      llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
      questionRepositoryProvider.overrideWithValue(fakeQuestionRepo),
      examSessionServiceProvider.overrideWithValue(examService),
      sessionRepositoryProvider.overrideWithValue(fakeSessionRepo),
      studyCapGuardProvider.overrideWithValue(capGuard ?? _FakeCapGuard()),
      masteryRecorderProvider.overrideWith((ref) => _FakeMasteryRecorder()),
      studentIdServiceProvider.overrideWith((ref) => _FakeStudentIdService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const ExamSessionScreen(
        subjectId: 'sub1',
        subjectName: 'Mathematics',
      ),
    ),
  );
}

_StartCapturingExamSessionService _captureService() =>
    _StartCapturingExamSessionService(
      sessionRepo: _FakeSessionRepository(),
      studentIdService: _FakeStudentIdService(),
      clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
    );

Widget _buildTestApp({
  required List<Question> questions,
  NavigatorObserver? observer,
  QuestionRepository? questionRepository,
  MasteryRecorder? masteryRecorder,
  SessionDraftRepository? draftRepo,
  _FakeSessionRepository? sessionRepository,
  StudyCapGuard? capGuard,
}) {
  final fakeQuestionRepo = questionRepository ?? _FakeQuestionRepository(questions);
  final fakeSessionRepo = sessionRepository ?? _FakeSessionRepository();
  final fixedClock = _FakeClock(DateTime(2024, 6, 15, 12, 0));

  final examService = _DeterministicExamSessionService(
    sessionRepo: fakeSessionRepo,
    studentIdService: _FakeStudentIdService(),
    clock: fixedClock,
  );

  return ProviderScope(
    overrides: [
      llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
      questionRepositoryProvider.overrideWithValue(fakeQuestionRepo),
      examSessionServiceProvider.overrideWithValue(examService),
      sessionRepositoryProvider.overrideWithValue(fakeSessionRepo),
      studyCapGuardProvider.overrideWithValue(capGuard ?? _FakeCapGuard()),
      masteryRecorderProvider.overrideWith((ref) => masteryRecorder ?? _FakeMasteryRecorder()),
      studentIdServiceProvider.overrideWith((ref) => _FakeStudentIdService()),
      sessionDraftRepositoryProvider
          .overrideWithValue(draftRepo ?? FakeSessionDraftRepository()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: observer == null ? const [] : [observer],
      home: ExamSessionScreen(
        subjectId: 'sub1',
        subjectName: 'Mathematics',
      ),
    ),
  );
}

Future<void> _startExam(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Start Exam'));
  await tester.pump();
  await tester.tap(find.text('Start Exam'));
  await tester.pump();
}

Future<void> _answerQuestion(WidgetTester tester, String answer) async {
  await tester.ensureVisible(find.byType(TextField));
  await tester.pump();
  await tester.enterText(find.byType(TextField), answer);
  await tester.pump();
  final submit = find.text('Submit Answer');
  await tester.ensureVisible(submit);
  await tester.pump();
  await tester.tap(submit);
  await tester.pump();
}

/// Invokes the exam screen's PopScope directly (the approach used by other
/// PopScope widget tests) and lets the confirmation dialog appear.
Future<void> _invokeExamPop(WidgetTester tester) async {
  final popScopes = tester
      .widgetList(find.byWidgetPredicate((w) => w is PopScope))
      .cast<PopScope>()
      .toList();
  expect(popScopes, isNotEmpty);
  final target = popScopes.firstWhere(
    (p) => p.canPop == false,
    orElse: () => popScopes.first,
  );
  target.onPopInvokedWithResult?.call(false, null);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _goNext(WidgetTester tester) async {
  final nextFinder = find.widgetWithText(ElevatedButton, 'Next');
  await tester.ensureVisible(nextFinder);
  await tester.pump();
  await tester.tap(nextFinder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('ExamSessionScreen', () {
    testWidgets('shows loading indicator initially', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _createQuestion(),
      ]));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('renders config screen with questions', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _createQuestion(id: 'q1'),
        _createQuestion(id: 'q2'),
        _createQuestion(id: 'q3'),
      ]));
      await tester.pumpAndSettle();

      expect(find.text('Exam Configuration'), findsOneWidget);
      expect(find.text('30m'), findsOneWidget);
      expect(find.text('15m'), findsOneWidget);
      expect(find.text('Start Exam'), findsOneWidget);
    });

    testWidgets('an exhausted daily cap warns before the exam starts',
        (tester) async {
      final guard = _FakeCapGuard(
        start: Result.success(
          const StudyCapStartDecision(remainingMinutes: 0, capReached: true),
        ),
      );
      await tester.pumpWidget(_buildTestApp(
        questions: [_createQuestion(id: 'q1')],
        capGuard: guard,
      ));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Start Exam'));
      await tester.tap(find.text('Start Exam'));
      await tester.pumpAndSettle();

      expect(find.text('Daily Cap Warning'), findsOneWidget);
      expect(guard.startChecks, 1);
      // The gate must block the start, not only show a dialog: the config
      // screen stays and no exam UI replaces it.
      expect(find.text('Start Exam'), findsOneWidget);
      expect(find.text('Exam Configuration'), findsOneWidget);
    });

    testWidgets('config screen shows subject name', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _createQuestion(),
      ]));
      await tester.pumpAndSettle();

      expect(find.textContaining('Mathematics'), findsOneWidget);
    });

    testWidgets('shows no questions screen when no questions available', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        questions: [],
        observer: observer,
      ));
      await tester.pumpAndSettle();

      expect(find.text('No Questions Available'), findsOneWidget);
      expect(find.text('Upload Materials'), findsWidgets);
    });

    testWidgets('duration selector changes duration', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _createQuestion(),
      ]));
      await tester.pumpAndSettle();

      ChoiceChip chip(String label) =>
          tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));

      // 30 minutes is the load-time default.
      expect(chip('30m').selected, isTrue);

      await tester.ensureVisible(find.text('45m'));
      await tester.pump();
      await tester.tap(find.text('45m'));
      await tester.pumpAndSettle();

      expect(chip('45m').selected, isTrue);
      expect(chip('30m').selected, isFalse);
    });

    testWidgets('question count selector reloads questions', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _createQuestion(id: 'q1'),
        _createQuestion(id: 'q2'),
      ]));
      await tester.pumpAndSettle();

      ChoiceChip chip(String label) =>
          tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));

      // The count feeds the "total selected / question count" summary.
      expect(find.textContaining('/ 10'), findsOneWidget);
      expect(chip('10').selected, isTrue);

      await tester.ensureVisible(find.text('5'));
      await tester.pump();
      await tester.tap(find.text('5'));
      await tester.pumpAndSettle();

      expect(chip('5').selected, isTrue);
      expect(chip('10').selected, isFalse);
      expect(find.textContaining('/ 5'), findsOneWidget);
      expect(find.textContaining('/ 10'), findsNothing);
    });

    testWidgets('changing duration before starting changes the exam timer',
        (tester) async {
      final examService = _captureService();
      await tester.pumpWidget(_buildStartCaptureApp(
        questions: [_createQuestion(id: 'q1'), _createQuestion(id: 'q2')],
        examService: examService,
      ));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('15m'));
      await tester.pump();
      await tester.tap(find.text('15m'));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.pumpAndSettle();

      // The exam runs with the freshly chosen duration, not the 30-minute
      // load-time default.
      expect(examService.capturedStartConfig, isNotNull);
      expect(examService.capturedStartConfig!.durationMinutes, equals(15));
      expect(examService.timeRemainingNotifier.value,
          equals(const Duration(minutes: 15)));
    });

    testWidgets(
        'changing difficulty counts before starting changes the selection',
        (tester) async {
      final examService = _captureService();
      await tester.pumpWidget(_buildStartCaptureApp(
        questions: [
          _createQuestion(id: 'easy-1', difficulty: 1),
          _createQuestion(id: 'easy-2', difficulty: 1),
          _createQuestion(id: 'med-1', difficulty: 3),
          _createQuestion(id: 'hard-1', difficulty: 4),
        ],
        examService: examService,
      ));
      await tester.pumpAndSettle();

      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(3));
      await tester.drag(sliders.at(0), const Offset(200, 0));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.pumpAndSettle();

      // The difficulty choice reaches the exam: the start-time config
      // carries a non-zero easy quota instead of the load-time null.
      expect(examService.capturedStartConfig, isNotNull);
      expect(examService.capturedStartConfig!.easyCount, isNotNull);
      expect(examService.capturedStartConfig!.easyCount, greaterThan(0));
    });

    testWidgets(
        'lowering question count after raising difficulty slider does not crash (#1886)',
        (tester) async {
      final examService = _captureService();
      await tester.pumpWidget(_buildStartCaptureApp(
        questions: [_createQuestion(id: 'q1')],
        examService: examService,
      ));
      await tester.pumpAndSettle();

      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(3));
      // Drag the easy slider far past the end so it saturates at the
      // default question count (10), then lower the count to 5. Before
      // the fix this built Slider(value: 10, max: 5) and asserted.
      await tester.drag(sliders.at(0), const Offset(600, 0));
      await tester.pumpAndSettle();
      final raisedValue =
          tester.widget<Slider>(find.byType(Slider).at(0)).value;
      expect(raisedValue, greaterThan(5));

      await tester.ensureVisible(find.text('5'));
      await tester.pump();
      await tester.tap(find.text('5'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (var i = 0; i < 3; i++) {
        final slider = tester.widget<Slider>(find.byType(Slider).at(i));
        expect(slider.value, lessThanOrEqualTo(slider.max));
        expect(slider.value, lessThanOrEqualTo(5));
      }

      // The clamped count is what reaches the started exam.
      await _startExam(tester);
      await tester.pumpAndSettle();
      expect(examService.capturedStartConfig, isNotNull);
      expect(examService.capturedStartConfig!.easyCount,
          inInclusiveRange(1, 5));
    });

    testWidgets('starts exam when Start Exam is tapped', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion(id: 'q1')]));
      await tester.pumpAndSettle();

      await _startExam(tester);

      expect(find.text('Submit Answer'), findsOneWidget);
    });

    testWidgets('offers to resume an interrupted exam and restores its position',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      final startedAt = DateTime(2024, 6, 15, 11, 50);
      draftRepo.drafts.add(SessionDraft(
        id: 'exam_${startedAt.millisecondsSinceEpoch}',
        studentId: 'test-student-id',
        subjectId: 'sub1',
        kind: SessionDraftKind.exam,
        startedAt: startedAt,
        updatedAt: DateTime(2024, 6, 15, 11, 55),
        currentIndex: 1,
        questionIds: const ['q1', 'q2', 'q3'],
        answers: const [
          SessionDraftAnswer(
            questionId: 'q1',
            isCorrect: true,
            userAnswer: 'Answer q1',
            timeSpentMs: 1000,
          ),
        ],
        examConfig: const {'durationMinutes': 30, 'questionCount': 3},
      ));

      await tester.pumpWidget(_buildTestApp(
        questions: [
          _typedQuestion(id: 'q1'),
          _typedQuestion(id: 'q2'),
          _typedQuestion(id: 'q3'),
        ],
        draftRepo: draftRepo,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Resume session?'), findsOneWidget);
      await tester.tap(find.text('Resume'));
      await tester.pump();
      // Let the dialog finish its exit animation; pumpAndSettle would never
      // settle once the exam countdown timer is running.
      await tester.pump(const Duration(milliseconds: 400));

      // Continuing at the second question, not from zero.
      expect(find.bySemanticsLabel('Exam progress: 2 of 3'), findsOneWidget);
      expect(find.text('Submit Answer'), findsOneWidget);
    });

    testWidgets('a resumed, answered question keeps its verdict (#3902)',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      final startedAt = DateTime(2024, 6, 15, 11, 50);
      draftRepo.drafts.add(SessionDraft(
        id: 'exam_${startedAt.millisecondsSinceEpoch}',
        studentId: 'test-student-id',
        subjectId: 'sub1',
        kind: SessionDraftKind.exam,
        startedAt: startedAt,
        updatedAt: DateTime(2024, 6, 15, 11, 55),
        currentIndex: 0,
        questionIds: const ['q1'],
        answers: const [
          SessionDraftAnswer(
            questionId: 'q1',
            isCorrect: true,
            userAnswer: 'Answer q1',
            timeSpentMs: 1000,
          ),
        ],
        examConfig: const {'durationMinutes': 30, 'questionCount': 1},
      ));

      await tester.pumpWidget(_buildTestApp(
        questions: [_typedQuestion(id: 'q1')],
        draftRepo: draftRepo,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final feedback = tester.widget<PracticeFeedbackWidget>(
          find.byType(PracticeFeedbackWidget));
      expect(feedback.isCorrect, isTrue);
    });

    testWidgets(
        'a resumed pending answer reuses the same attempt id after a crash (#3927)',
        (tester) async {
      // The draft was saved before the crash; the mastery write for q2 landed
      // but the draft save that would mark q2 answered never did.
      final draftRepo = FakeSessionDraftRepository();
      final startedAt = DateTime(2024, 6, 15, 11, 50);
      draftRepo.drafts.add(SessionDraft(
        id: 'exam_${startedAt.millisecondsSinceEpoch}',
        studentId: 'test-student-id',
        subjectId: 'sub1',
        kind: SessionDraftKind.exam,
        startedAt: startedAt,
        updatedAt: DateTime(2024, 6, 15, 11, 55),
        currentIndex: 1,
        questionIds: const ['q1', 'q2', 'q3'],
        answers: const [
          SessionDraftAnswer(
            questionId: 'q1',
            isCorrect: true,
            userAnswer: 'Answer q1',
            timeSpentMs: 1000,
          ),
        ],
        pendingAnswers: const {'q2': 'half-typed answer'},
        examConfig: const {'durationMinutes': 30, 'questionCount': 3},
      ));
      final recorder = _AttemptIdMasteryRecorder();

      Future<void> resumeAndSubmit() async {
        // Dispose the previous launch so the next pumpWidget builds fresh
        // state (same widget types would otherwise reuse the State).
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(_buildTestApp(
          questions: [
            _typedQuestion(id: 'q1'),
            _typedQuestion(id: 'q2'),
            _typedQuestion(id: 'q3'),
          ],
          draftRepo: draftRepo,
          masteryRecorder: recorder,
        ));
        await tester.pumpAndSettle();
        expect(find.text('Resume session?'), findsOneWidget);
        await tester.tap(find.text('Resume'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final submit = find.text('Submit Answer');
        await tester.ensureVisible(submit);
        await tester.pump();
        await tester.tap(submit);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      // First launch dies in the crash window: the draft save after the
      // mastery write fails, so q2 stays pending in the draft.
      draftRepo.failSaves = true;
      await resumeAndSubmit();
      expect(recorder.attemptIds, [
        'exam_${startedAt.millisecondsSinceEpoch}_q2',
      ]);

      // Relaunch resumes the same draft: submitting q2 again must carry the
      // same attempt id, which MasteryRecorder dedupes into one attempt.
      draftRepo.failSaves = false;
      await resumeAndSubmit();
      expect(recorder.attemptIds, hasLength(2));
      expect(recorder.attemptIds.toSet(), hasLength(1));
      expect(
        recorder.attemptIds.first,
        'exam_${startedAt.millisecondsSinceEpoch}_q2',
      );
    });

    testWidgets(
        'an expired exam draft opens its report instead of a live exam (#3707)',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      final sessionRepo = _FakeSessionRepository();
      // Two days before the fake clock (2024-06-15 12:00): far beyond the
      // 30-minute exam duration.
      final startedAt = DateTime(2024, 6, 13, 11, 50);
      draftRepo.drafts.add(SessionDraft(
        id: 'exam_${startedAt.millisecondsSinceEpoch}',
        studentId: 'test-student-id',
        subjectId: 'sub1',
        kind: SessionDraftKind.exam,
        startedAt: startedAt,
        updatedAt: startedAt.add(const Duration(minutes: 5)),
        currentIndex: 1,
        questionIds: const ['q1', 'q2', 'q3'],
        answers: const [
          SessionDraftAnswer(
            questionId: 'q1',
            isCorrect: true,
            userAnswer: 'Answer q1',
            timeSpentMs: 1000,
          ),
        ],
        examConfig: const {'durationMinutes': 30, 'questionCount': 3},
      ));

      await tester.pumpWidget(_buildTestApp(
        questions: [
          _typedQuestion(id: 'q1'),
          _typedQuestion(id: 'q2'),
          _typedQuestion(id: 'q3'),
        ],
        draftRepo: draftRepo,
        sessionRepository: sessionRepo,
      ));
      await tester.pumpAndSettle();

      // The stale draft is not offered as a live resume.
      expect(find.text('Exam draft expired'), findsOneWidget);
      expect(find.text('Resume session?'), findsNothing);

      await tester.tap(find.text('View results'));
      await tester.pumpAndSettle();

      // The report is shown and the live exam never is.
      expect(find.text('Session Results'), findsWidgets);
      expect(find.text('Submit Answer'), findsNothing);
      expect(draftRepo.drafts, isEmpty);
      // The saved session is bounded by the exam duration, not the
      // two days of downtime.
      expect(sessionRepo.saved, hasLength(1));
      expect(
        sessionRepo.saved.single.actualDurationMs,
        const Duration(minutes: 30).inMilliseconds,
      );
    });

    testWidgets('discarding an expired exam draft saves no session',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      final sessionRepo = _FakeSessionRepository();
      final startedAt = DateTime(2024, 6, 13, 11, 50);
      draftRepo.drafts.add(SessionDraft(
        id: 'exam_${startedAt.millisecondsSinceEpoch}',
        studentId: 'test-student-id',
        subjectId: 'sub1',
        kind: SessionDraftKind.exam,
        startedAt: startedAt,
        updatedAt: startedAt.add(const Duration(minutes: 5)),
        currentIndex: 0,
        questionIds: const ['q1', 'q2'],
        answers: const [
          SessionDraftAnswer(
            questionId: 'q1',
            isCorrect: false,
            userAnswer: 'wrong',
            timeSpentMs: 500,
          ),
        ],
        examConfig: const {'durationMinutes': 30, 'questionCount': 2},
      ));

      await tester.pumpWidget(_buildTestApp(
        questions: [
          _typedQuestion(id: 'q1'),
          _typedQuestion(id: 'q2'),
        ],
        draftRepo: draftRepo,
        sessionRepository: sessionRepo,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Exam draft expired'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(draftRepo.drafts, isEmpty);
      expect(sessionRepo.saved, isEmpty);
      expect(find.text('Exam draft expired'), findsNothing);
    });

    testWidgets('shows timer display during exam', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion(id: 'q1')]));
      await tester.pumpAndSettle();

      await _startExam(tester);

      expect(find.byIcon(Icons.timer), findsOneWidget);
    });

    testWidgets('shows question progress during exam', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _typedQuestion(id: 'q1'),
        _typedQuestion(id: 'q2'),
        _typedQuestion(id: 'q3'),
      ]));
      await tester.pumpAndSettle();

      await _startExam(tester);

      expect(find.bySemanticsLabel('Exam progress: 1 of 3'), findsOneWidget);
    });

    testWidgets('answer submission shows feedback', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _typedQuestion(id: 'q1'),
      ]));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await _answerQuestion(tester, 'Answer q1');

      expect(find.textContaining('Correct'), findsWidgets);
    });

    testWidgets('moves focus to Next after submitting an answer (#3805)', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _typedQuestion(id: 'q1'),
      ]));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.ensureVisible(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Answer q1');
      await tester.pump();

      final submit = find.text('Submit Answer');
      await tester.ensureVisible(submit);
      await tester.pump();
      Focus.of(tester.element(submit)).requestFocus();
      await tester.pump();
      expect(Focus.of(tester.element(submit)).hasFocus, isTrue);

      await tester.tap(submit);
      await tester.pumpAndSettle();

      final next = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Next'),
      );
      expect(
        next.focusNode?.hasFocus,
        isTrue,
        reason: 'the focused Submit button is gone; focus must land on Next',
      );
    });

    testWidgets(
        'confidence picked before submit reaches the recorded attempt (#635)',
        (tester) async {
      final recorder = _CapturingMasteryRecorder();
      await tester.pumpWidget(_buildTestApp(
        questions: [_typedQuestion(id: 'q1')],
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.pumpAndSettle();

      // The rating is asked before submitting, not after the attempt was
      // already recorded with the default 3.
      await tester.ensureVisible(find.byType(ConfidenceSelector));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byType(ConfidenceSelector),
        matching: find.text('5'),
      ));
      await tester.pump();

      await tester.ensureVisible(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Answer q1');
      await tester.pump();

      await tester.ensureVisible(find.text('Submit Answer'));
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();

      expect(recorder.recordedConfidences, [5]);
    });

    testWidgets('navigates to next question after submission', (tester) async {
      await tester.pumpWidget(_buildTestApp(questions: [
        _typedQuestion(id: 'q1'),
        _typedQuestion(id: 'q2'),
      ]));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await _answerQuestion(tester, 'Answer q1');
      await _goNext(tester);

      expect(find.bySemanticsLabel('Exam progress: 2 of 2'), findsOneWidget);
    });

    testWidgets('shows results screen after completing all questions', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        questions: [
          _typedQuestion(id: 'q1'),
          _typedQuestion(id: 'q2'),
        ],
        observer: observer,
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await _answerQuestion(tester, 'Answer q1');
      await _goNext(tester);
      await _answerQuestion(tester, 'Answer q2');
      await _goNext(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Session Results'), findsOneWidget);
      expect(find.textContaining('Correct'), findsWidgets);
    });

    group('pop during question load', () {
    testWidgets('guards setState when popped before load completes', (tester) async {
      final repo = _ControllableQuestionRepository();
      await tester.pumpWidget(
        _buildTestApp(questions: [_createQuestion()], questionRepository: repo),
      );
      await tester.pump(); // loading scaffold is showing

      // Unmount the screen while the repository call is still in flight
      // (the user pressed back during the loading scaffold).
      await tester.pumpWidget(const SizedBox());

      repo.completeWith(Result.success([_createQuestion()]));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('guards no-questions dialog when popped before load completes', (tester) async {
      final repo = _ControllableQuestionRepository();
      await tester.pumpWidget(
        _buildTestApp(questions: [], questionRepository: repo),
      );
      await tester.pump();

      await tester.pumpWidget(const SizedBox());

      repo.completeWith(Result.success(const []));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('guards error dialog when popped before load fails', (tester) async {
      final repo = _ControllableQuestionRepository();
      await tester.pumpWidget(
        _buildTestApp(questions: [], questionRepository: repo),
      );
      await tester.pump();

      await tester.pumpWidget(const SizedBox());

      repo.completeWithError(Exception('Network error'));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  group('singleton service lifecycle', () {
    Widget buildAppWithSharedService(
      ExamSessionService service,
      List<Question> questions,
    ) {
      return ProviderScope(
        overrides: [
          llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository(questions),
          ),
          examSessionServiceProvider.overrideWithValue(service),
          sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
          masteryRecorderProvider.overrideWith((ref) => _FakeMasteryRecorder()),
          studentIdServiceProvider.overrideWith((ref) => _FakeStudentIdService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const ExamSessionScreen(subjectId: 'sub1', subjectName: 'Mathematics'),
        ),
      );
    }

    testWidgets('re-entering the screen reuses the live singleton notifiers',
        (tester) async {
      // The provider is a non-autoDispose singleton, so the same service
      // instance must survive across screen visits.
      final examService = _DeterministicExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
      final questions = [_typedQuestion(id: 'q1')];

      // First visit: initState adds a listener to the shared notifier.
      await tester.pumpWidget(buildAppWithSharedService(examService, questions));
      await tester.pumpAndSettle();

      // Leave the screen: dispose must not dispose the shared notifiers.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      // Second visit: initState re-adds a listener to the same notifier.
      // Before the fix this threw "ValueNotifier used after being disposed".
      await tester.pumpWidget(buildAppWithSharedService(examService, questions));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // The shared notifier is still live and readable after re-entry.
      expect(examService.timeRemainingNotifier.value, Duration.zero);
    });
  });

  group('auto-submit', () {
    Widget buildAppWithCapturingService(
      _CapturingExamSessionService service,
      List<Question> questions, {
      MasteryRecorder? masteryRecorder,
    }) {
      return ProviderScope(
        overrides: [
          llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository(questions),
          ),
          examSessionServiceProvider.overrideWithValue(service),
          sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
          masteryRecorderProvider.overrideWith(
            (ref) => masteryRecorder ?? _FakeMasteryRecorder(),
          ),
          studentIdServiceProvider.overrideWith((ref) => _FakeStudentIdService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const ExamSessionScreen(subjectId: 'sub1', subjectName: 'Mathematics'),
        ),
      );
    }

    testWidgets('timer expiry does not re-add the already-submitted current question as skipped',
        (tester) async {
      final examService = _CapturingExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
      await tester.pumpWidget(buildAppWithCapturingService(
        examService,
        [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      // Submit q1: it is appended to _results with its real answer and
      // the screen stays on it (feedback showing, _isSubmitted == true,
      // _currentIndex not yet advanced).
      await _answerQuestion(tester, 'Answer q1');
      expect(find.text('Correct!'), findsOneWidget);

      // The exam timer expires while the student is still viewing the
      // feedback of the just-submitted question.
      examService.timeRemainingNotifier.value = Duration.zero;
      await tester.pump();
      await tester.pumpAndSettle();

      expect(examService.capturedAutoSubmitted, isTrue);
      final results = examService.capturedResults!;

      // The submitted question appears exactly once, with its real answer.
      final q1Results = results.where((r) => r.question.id == 'q1').toList();
      expect(q1Results, hasLength(1));
      expect(q1Results.single.wasSkipped, isFalse);
      expect(q1Results.single.userAnswer, 'Answer q1');

      // Only the unanswered question is counted as skipped.
      final skipped = results.where((r) => r.wasSkipped).toList();
      expect(skipped, hasLength(1));
      expect(skipped.single.question.id, 'q2');

      // No double-count: one answered + one skipped = two results.
      expect(results, hasLength(2));
    });

    testWidgets('timer expiry still skips the current question when it was not yet submitted',
        (tester) async {
      final examService = _CapturingExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
      await tester.pumpWidget(buildAppWithCapturingService(
        examService,
        [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      // No answer submitted: the current question is still pending.
      examService.timeRemainingNotifier.value = Duration.zero;
      await tester.pump();
      await tester.pumpAndSettle();

      expect(examService.capturedAutoSubmitted, isTrue);
      final results = examService.capturedResults!;
      // Both questions are unanswered, so both must be skipped exactly once.
      expect(results, hasLength(2));
      expect(results.where((r) => r.wasSkipped), hasLength(2));
      expect(results.map((r) => r.question.id).toList(), ['q1', 'q2']);
    });

    testWidgets('timer expiry during a pending submit yields exactly one real result (#2778)',
        (tester) async {
      final examService = _CapturingExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
      final recorder = _PendingMasteryRecorder();
      await tester.pumpWidget(buildAppWithCapturingService(
        examService,
        [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
        masteryRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.ensureVisible(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Answer q1');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      expect(recorder.attempts, 1);

      // Timer expires while the mastery write is still in flight.
      examService.timeRemainingNotifier.value = Duration.zero;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Auto-submit must await the pending submit, not finish yet.
      expect(examService.capturedResults, isNull);

      recorder.completeSuccess();
      await tester.pumpAndSettle();

      expect(recorder.attempts, 1);
      expect(examService.capturedAutoSubmitted, isTrue);
      final results = examService.capturedResults!;
      expect(results, hasLength(2));
      final q1Results = results.where((r) => r.question.id == 'q1').toList();
      expect(q1Results, hasLength(1));
      expect(q1Results.single.wasSkipped, isFalse);
      expect(q1Results.single.userAnswer, 'Answer q1');
      final skipped = results.where((r) => r.wasSkipped).toList();
      expect(skipped, hasLength(1));
      expect(skipped.single.question.id, 'q2');
    });

    for (final answerAfterFailure in [false, true]) {
      testWidgets('exit retry records each question once '
          '(answer after failure: $answerAfterFailure) #3567', (tester) async {
        final service = _FlakyExamSessionService(
          sessionRepo: _FakeSessionRepository(),
          studentIdService: _FakeStudentIdService(),
          clock: _FakeClock(DateTime(2024, 6, 15, 12)),
        );
        await tester.pumpWidget(buildAppWithCapturingService(
          service,
          [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
        ));
        await tester.pumpAndSettle();
        await _startExam(tester);

        await _invokeExamPop(tester);
        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();
        expect(service.finishCalls, 1);
        expect(service.capturedResults, hasLength(2));
        if (answerAfterFailure) await _answerQuestion(tester, 'Answer q1');

        service.shouldFail = false;
        final gate = service.finishGate = Completer<void>();
        await _invokeExamPop(tester);
        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();
        await _invokeExamPop(tester);
        expect(find.text('Exit practice session?'), findsNothing);
        gate.complete();
        await tester.pumpAndSettle();

        expect(service.finishCalls, 2);
        expect(service.capturedAutoSubmitted, isFalse);
        final results = service.capturedResults!;
        expect(results.map((r) => r.question.id), ['q1', 'q2']);
        expect(results.first.wasSkipped, !answerAfterFailure);
        expect(results.last.wasSkipped, isTrue);
        expect(find.text('Practice Complete!'), findsOneWidget);
      });
    }

    testWidgets('failed auto-submit keeps the exam active and drops the appended skipped results (#1352)',
        (tester) async {
      final examService = _FlakyExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
      await tester.pumpWidget(buildAppWithCapturingService(
        examService,
        [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
      ));
      await tester.pumpAndSettle();
      await _startExam(tester);

      // Timer expires: the remaining questions are appended as skipped, but
      // the save fails.
      examService.timeRemainingNotifier.value = Duration.zero;
      await tester.pump();
      await tester.pumpAndSettle();

      expect(examService.finishCalls, 1);
      expect(examService.capturedResults, hasLength(2));
      // The exam must stay active: no results screen, question still shown.
      expect(find.text('Practice Complete!'), findsNothing);
      expect(find.text('1/2'), findsOneWidget);

      // Retry the auto-submit after the failure: the skipped entries were
      // rolled back, so each question is persisted exactly once.
      examService.shouldFail = false;
      examService.timeRemainingNotifier.value =
          const Duration(milliseconds: 1);
      await tester.pump();
      examService.timeRemainingNotifier.value = Duration.zero;
      await tester.pump();
      await tester.pumpAndSettle();

      expect(examService.finishCalls, 2);
      final retried = examService.capturedResults!;
      expect(retried, hasLength(2));
      expect(retried.map((r) => r.question.id).toList(), ['q1', 'q2']);
      expect(retried.every((r) => r.wasSkipped), isTrue);
      expect(find.text('Practice Complete!'), findsOneWidget);
    });
  });

  group('timer announcements (#3672)', () {
    Widget buildApp(_GatedExamSessionService service) {
      return ProviderScope(
        overrides: [
          llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository([_typedQuestion(id: 'q1')]),
          ),
          examSessionServiceProvider.overrideWithValue(service),
          sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
          masteryRecorderProvider.overrideWith((ref) => _FakeMasteryRecorder()),
          studentIdServiceProvider.overrideWith((ref) => _FakeStudentIdService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const ExamSessionScreen(
            subjectId: 'sub1',
            subjectName: 'Mathematics',
          ),
        ),
      );
    }

    testWidgets('announces only the 5-minute, 1-minute and expiry thresholds',
        (tester) async {
      final examService = _GatedExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
      await tester.pumpWidget(buildApp(examService));
      await tester.pumpAndSettle();
      await _startExam(tester);

      SemanticsNode region() =>
          tester.getSemantics(find.byKey(const Key('exam_time_live_region')));

      // Above 5 minutes: a live region with nothing to announce and no cue.
      examService.timeRemainingNotifier.value =
          const Duration(minutes: 5, seconds: 1);
      await tester.pump();
      expect(region().flagsCollection.isLiveRegion, isTrue);
      expect(region().label, isEmpty);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);

      // Crossing 5:00 announces once.
      examService.timeRemainingNotifier.value = const Duration(minutes: 5);
      await tester.pump();
      expect(region().label, '5 minutes remaining');

      // Below 5 minutes the non-color cue appears while the label holds.
      examService.timeRemainingNotifier.value =
          const Duration(minutes: 4, seconds: 59);
      await tester.pump();
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      examService.timeRemainingNotifier.value =
          const Duration(minutes: 4, seconds: 58);
      await tester.pump();
      expect(
        region().label,
        '5 minutes remaining',
        reason: 'intermediate ticks never re-announce',
      );

      // Crossing 1:00 announces once.
      examService.timeRemainingNotifier.value =
          const Duration(minutes: 1, seconds: 1);
      await tester.pump();
      expect(region().label, '5 minutes remaining');
      examService.timeRemainingNotifier.value = const Duration(minutes: 1);
      await tester.pump();
      expect(region().label, '1 minute remaining');

      // Expiry is announced because the auto-submit really starts; the
      // results screen cannot replace the exam until finishExam completes.
      examService.timeRemainingNotifier.value = Duration.zero;
      await tester.pump();
      expect(region().label, 'Time is up. Submitting your exam.');
      expect(examService.finishCalls, 1);

      examService.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Practice Complete!'), findsOneWidget);
      // The results replaced the exam without a tap: they say so (#4130).
      final results = tester.getSemantics(find.text('Practice Complete!'));
      expect(results.flagsCollection.isLiveRegion, isTrue);
      expect(results.label, 'Practice Complete!');
    });
  });

  group('double-tap Next (#1728) and empty answer (#1727)', () {
    Widget buildAppWithCapturingService(
      _CapturingExamSessionService service,
      List<Question> questions,
    ) {
      return ProviderScope(
        overrides: [
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository(questions),
          ),
          examSessionServiceProvider.overrideWithValue(service),
          sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
          masteryRecorderProvider.overrideWith((ref) => _FakeMasteryRecorder()),
          studentIdServiceProvider.overrideWith((ref) => _FakeStudentIdService()),
          // Grading needs a model verdict (#3589); the real evaluator has no
          // LLM in tests, so provide the standard deterministic grader.
          llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const ExamSessionScreen(subjectId: 'sub1', subjectName: 'Mathematics'),
        ),
      );
    }

    _CapturingExamSessionService capturingService() =>
        _CapturingExamSessionService(
          sessionRepo: _FakeSessionRepository(),
          studentIdService: _FakeStudentIdService(),
          clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
        );

    testWidgets(
        'double-tapping Next before rebuild advances once and saves one result per question',
        (tester) async {
      final examService = capturingService();
      await tester.pumpWidget(buildAppWithCapturingService(
        examService,
        [
          _typedQuestion(id: 'q1'),
          _typedQuestion(id: 'q2'),
          _typedQuestion(id: 'q3'),
        ],
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await _answerQuestion(tester, 'Answer q1');
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Next'));
      await tester.pump();

      // Two taps dispatched in the same frame, no pump between: the
      // synchronous re-entry guard must ignore the second one.
      final nextButton =
          tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Next'));
      nextButton.onPressed!();
      nextButton.onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.bySemanticsLabel('Exam progress: 2 of 3'), findsOneWidget);

      // Completing the rest single-tap yields exactly one saved result
      // per question (q2 is not dropped from the persisted results).
      await _answerQuestion(tester, 'Answer q2');
      await _goNext(tester);
      await _answerQuestion(tester, 'Answer q3');
      await _goNext(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));

      final results = examService.capturedResults!;
      expect(results.map((r) => r.question.id).toList(), ['q1', 'q2', 'q3']);
      expect(results.where((r) => r.wasSkipped), isEmpty);
    });

    testWidgets('whitespace-only answer cannot be submitted in exam',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        questions: [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.ensureVisible(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();

      final submit = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit Answer'),
      );
      expect(submit.onPressed, isNull);
    });
  });

  group('exit during pending submit (#868)', () {
    Widget buildAppWithRecorder(
      _CapturingExamSessionService service,
      List<Question> questions,
      MasteryRecorder recorder,
    ) {
      return ProviderScope(
        overrides: [
          llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository(questions),
          ),
          examSessionServiceProvider.overrideWithValue(service),
          sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
          masteryRecorderProvider.overrideWith((ref) => recorder),
          studentIdServiceProvider.overrideWith((ref) => _FakeStudentIdService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const ExamSessionScreen(subjectId: 'sub1', subjectName: 'Mathematics'),
        ),
      );
    }

    _CapturingExamSessionService capturingService() =>
        _CapturingExamSessionService(
          sessionRepo: _FakeSessionRepository(),
          studentIdService: _FakeStudentIdService(),
          clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
        );

    testWidgets('exiting during an in-flight submit records the answer, not skipped',
        (tester) async {
      final examService = capturingService();
      final recorder = _PendingMasteryRecorder();
      await tester.pumpWidget(buildAppWithRecorder(
        examService,
        [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
        recorder,
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.ensureVisible(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Answer q1');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      // The mastery write is parked in flight.
      expect(recorder.attempts, 1);

      await _invokeExamPop(tester);
      expect(find.text('Exit practice session?'), findsOneWidget);
      await tester.tap(find.text('Exit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Exit is waiting on the in-flight submit: nothing finished yet.
      expect(examService.capturedResults, isNull);

      recorder.completeSuccess();
      await tester.pumpAndSettle();

      // The same submit was awaited (no second attempt) and the answered
      // question was recorded with its real answer, not as skipped.
      expect(recorder.attempts, 1);
      final results = examService.capturedResults!;
      expect(results, hasLength(2));
      final q1Results = results.where((r) => r.question.id == 'q1').toList();
      expect(q1Results, hasLength(1));
      expect(q1Results.single.wasSkipped, isFalse);
      expect(q1Results.single.userAnswer, 'Answer q1');
      final skipped = results.where((r) => r.wasSkipped).toList();
      expect(skipped, hasLength(1));
      expect(skipped.single.question.id, 'q2');
    });

    testWidgets('exiting after a failed submit keeps the exam open, not skipped',
        (tester) async {
      final examService = capturingService();
      final recorder = _FailingMasteryRecorder();
      await tester.pumpWidget(buildAppWithRecorder(
        examService,
        [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
        recorder,
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await tester.ensureVisible(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Answer q1');
      await tester.pump();
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      expect(recorder.attempts, 1);
      expect(find.text('Correct!'), findsNothing);

      await _invokeExamPop(tester);
      expect(find.text('Exit practice session?'), findsOneWidget);
      await tester.tap(find.text('Exit'));
      await tester.pumpAndSettle();

      // The exit-path submit also failed: the exam was not finished and
      // the answered question was not persisted as skipped. The student
      // stays on the question and can retry Submit.
      expect(recorder.attempts, greaterThanOrEqualTo(2));
      expect(examService.capturedResults, isNull);
      expect(find.text('Session Results'), findsNothing);
      expect(find.text('Text question q1?'), findsOneWidget);
      expect(find.text('Submit Answer'), findsOneWidget);

      recorder.shouldFail = false;
      await tester.tap(find.text('Submit Answer'));
      await tester.pumpAndSettle();
      expect(find.text('Correct!'), findsOneWidget);
    });
  });

  group('partial mastery commit (#3044)', () {
    testWidgets(
        'a committed-but-partial mastery write keeps the answer and draft',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      final recorder = _PartialMasteryRecorder();
      await tester.pumpWidget(_buildTestApp(
        questions: [_typedQuestion(id: 'q1'), _typedQuestion(id: 'q2')],
        masteryRecorder: recorder,
        draftRepo: draftRepo,
      ));
      await tester.pumpAndSettle();

      await _startExam(tester);
      await _answerQuestion(tester, 'Answer q1');
      await tester.pumpAndSettle();

      // The post-submit rebuild reads the last result: the committed answer
      // must still be there or it throws StateError (Bad state: No element).
      expect(tester.takeException(), isNull);
      expect(recorder.attempts, 1);

      // The draft is built from _results: it must still carry q1 so a
      // resume cannot serve the question again and double-advance SM-2.
      expect(draftRepo.drafts, hasLength(1));
      expect(
        draftRepo.drafts.single.answers.map((a) => a.questionId),
        contains('q1'),
      );

      // Warned, not retried: feedback is shown and Submit is gone.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Submit Answer'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Next'), findsOneWidget);
    });
  });

  group('additional coverage', () {
      group('config screen', () {
        testWidgets('shows no questions upload screen when empty', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: []));
          await tester.pumpAndSettle();

          expect(find.textContaining('Practice'), findsWidgets);
          expect(find.textContaining('practice questions'), findsWidgets);
          expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
          expect(find.text('Upload Materials'), findsWidgets);
        });

        testWidgets('shows all duration options', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();

          expect(find.text('15m'), findsOneWidget);
          expect(find.text('30m'), findsOneWidget);
          expect(find.text('45m'), findsOneWidget);
          expect(find.text('60m'), findsOneWidget);
        });

        testWidgets('shows all question count options', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text('5'));
          await tester.pump();
          await tester.ensureVisible(find.text('10'));
          await tester.pump();
          await tester.ensureVisible(find.text('15'));
          await tester.pump();
          await tester.ensureVisible(find.text('20'));
          await tester.pump();
          await tester.ensureVisible(find.text('30'));
          await tester.pump();

          expect(find.text('5'), findsOneWidget);
          expect(find.text('10'), findsOneWidget);
          expect(find.text('15'), findsOneWidget);
          expect(find.text('20'), findsOneWidget);
          expect(find.text('30'), findsOneWidget);
        });
      });

      group('difficulty distribution', () {
        testWidgets('shows difficulty section and random info', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [
            _typedQuestion(id: 'q1'),
            _typedQuestion(id: 'q2'),
          ]));
          await tester.pumpAndSettle();

          expect(find.text('Difficulty Distribution'), findsOneWidget);
          expect(find.text('Easy'), findsOneWidget);
          expect(find.text('Medium'), findsOneWidget);
          expect(find.text('Hard'), findsOneWidget);
        });

        testWidgets('difficulty sliders expose accessible names (#3423)',
            (tester) async {
          final handle = tester.ensureSemantics();
              await tester.pumpWidget(_buildTestApp(questions: [
            _typedQuestion(id: 'q1'),
            _typedQuestion(id: 'q2'),
          ]));
          await tester.pumpAndSettle();

          final sliders = find.byType(Slider);
          expect(sliders, findsNWidgets(3));
          const labels = ['Easy', 'Medium', 'Hard'];
          for (var i = 0; i < labels.length; i++) {
            final slider = sliders.at(i);
            await tester.ensureVisible(slider);
            await tester.pump();
            final semantics = sliderSemantics(tester, slider);
            expect(semantics.label, contains(labels[i]));
            expect(semantics.getSemanticsData().hasAction(SemanticsAction.increase), isTrue);
          }
          handle.dispose();
        });
      });

      group('exam lifecycle', () {
        testWidgets('starts exam and shows submit button', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();

          await _startExam(tester);

          expect(find.text('Submit Answer'), findsOneWidget);
        });

        testWidgets('correct answer shows Correct! feedback', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();

          await _startExam(tester);
          await _answerQuestion(tester, 'Answer q1');

          expect(find.text('Correct!'), findsOneWidget);
        });

        testWidgets('incorrect answer shows Incorrect feedback', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();

          await _startExam(tester);
          await _answerQuestion(tester, 'Wrong answer');

          expect(find.text('Incorrect'), findsOneWidget);
        });

        testWidgets('navigates to next question via Next', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [
            _typedQuestion(id: 'q1'),
            _typedQuestion(id: 'q2'),
          ]));
          await tester.pumpAndSettle();

          await _startExam(tester);
          await _answerQuestion(tester, 'Answer q1');
          await _goNext(tester);
          await tester.pumpAndSettle();

          expect(find.text('Text question q2?'), findsOneWidget);
        });

        testWidgets('completes all questions and shows results', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [
            _typedQuestion(id: 'q1'),
            _typedQuestion(id: 'q2'),
          ]));
          await tester.pumpAndSettle();

          await _startExam(tester);
          await _answerQuestion(tester, 'Answer q1');
          await _goNext(tester);
          await _answerQuestion(tester, 'Answer q2');
          await _goNext(tester);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.text('Session Results'), findsOneWidget);
          expect(find.text('Practice Complete!'), findsOneWidget);
        });

        testWidgets('shows progress indicator 1/2 during exam', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [
            _typedQuestion(id: 'q1'),
            _typedQuestion(id: 'q2'),
          ]));
          await tester.pumpAndSettle();

          await _startExam(tester);

          expect(find.bySemanticsLabel('Exam progress: 1 of 2'), findsOneWidget);
          expect(find.byIcon(Icons.timer), findsOneWidget);
        });
      });

      group('results screen', () {
        Future<void> completeOneQuestion(WidgetTester tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await _answerQuestion(tester, 'Answer q1');
          await _goNext(tester);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 500));
        }

        testWidgets('shows done and practice again buttons', (tester) async {
          await completeOneQuestion(tester);
          await tester.pumpAndSettle();
          expect(find.text('Done'), findsOneWidget);
          expect(find.text('Practice Again'), findsOneWidget);
        });

        testWidgets(
            'Practice Again restarts a perfect exam with a full timer and no stale results (#750)',
            (tester) async {
          await completeOneQuestion(tester);
          await tester.pumpAndSettle();

          await tester.tap(find.text('Practice Again'));
          await tester.pump();

          // Restarted in place: question screen, full timer, no sheet.
          expect(find.bySemanticsLabel('Exam progress: 1 of 1'), findsOneWidget);
          expect(find.text('30m 0s'), findsOneWidget);
          expect(find.text('Redo Incorrect Questions'), findsNothing);

          // Finish the restarted exam: the first run's result must not be
          // persisted a second time.
          await _answerQuestion(tester, 'Answer q1');
          await _goNext(tester);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('Text question q1?'), findsOneWidget);
        });

        testWidgets(
            'Practice Again opens the review sheet and Redo restarts when there are mistakes (#750)',
            (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await _answerQuestion(tester, 'definitely wrong');
          await _goNext(tester);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 500));

          await tester.tap(find.text('Practice Again'));
          await tester.pumpAndSettle();
          expect(find.text('Redo Incorrect Questions'), findsOneWidget);
          expect(find.text('Dismiss'), findsOneWidget);

          final redo = find.text('Redo Incorrect Questions');
          await tester.ensureVisible(redo);
          await tester.pump();
          await tester.tap(redo);
          await tester.pumpAndSettle();

          expect(find.text('Redo Incorrect Questions'), findsNothing);
          expect(find.bySemanticsLabel('Exam progress: 1 of 1'), findsOneWidget);
          expect(find.text('30m 0s'), findsOneWidget);
        });

        testWidgets(
            'Practice Again restarts directly when every answer was skipped (#750)',
            (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_noKeyQuestion()]));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await _answerQuestion(tester, 'anything');
          await _goNext(tester);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 500));

          await tester.tap(find.text('Practice Again'));
          await tester.pump();

          // Skipped answers are not mistakes: no sheet, direct restart.
          expect(find.text('Redo Incorrect Questions'), findsNothing);
          expect(find.bySemanticsLabel('Exam progress: 1 of 1'), findsOneWidget);
          expect(find.text('30m 0s'), findsOneWidget);
        });
      });

      group('confidence selector', () {
        testWidgets('appears before submission so the recorded value is the choice',
            (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [_typedQuestion()]));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await tester.pumpAndSettle();

          // Asked before the attempt is recorded so the rating can feed
          // the mastery grade (#635).
          expect(find.text('How confident are you?'), findsOneWidget);

          await _answerQuestion(tester, 'Answer q1');

          // The attempt is persisted with the confidence at submit time, so
          // the selector is not offered afterwards where changes could not
          // reach the recorded attempt.
          expect(find.text('How confident are you?'), findsNothing);
        });

        testWidgets('recorder receives the confidence picked before submitting (#2105)',
            (tester) async {
          final recorder = _CapturingMasteryRecorder();
          await tester.pumpWidget(_buildTestApp(
            questions: [_typedQuestion()],
            masteryRecorder: recorder,
          ));
          await tester.pumpAndSettle();
          await _startExam(tester);

          final selector = find.byType(ConfidenceSelector);
          await tester.ensureVisible(selector);
          await tester.pump();
          await tester.tap(find.descendant(of: selector, matching: find.text('5')));
          await tester.pump();

          await _answerQuestion(tester, 'Answer q1');

          expect(recorder.recordedConfidences, [5]);
        });
      });

      group('error handling', () {
        testWidgets('load error logs the failure and shows an error dialog',
            (tester) async {
          final logs = <String>[];
          final original = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          try {
            await tester.pumpWidget(ProviderScope(
              overrides: [
                llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
                questionRepositoryProvider.overrideWithValue(_FailingQuestionRepository()),
                sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
              ],
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                home: ExamSessionScreen(subjectId: 'sub1', subjectName: 'Mathematics'),
              ),
            ));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));

            // An exception must surface as a generic error dialog, not the
            // misleading "no questions" empty-state dialog.
            expect(find.text('Unknown error'), findsOneWidget);
            expect(find.text('An error occurred. Please try again.'), findsOneWidget);
            expect(find.text('No Questions Available'), findsNothing);
            expect(
              logs.where((l) =>
                  l.contains('[W]') && l.contains('Failed to load exam questions')),
              isNotEmpty,
            );
          } finally {
            debugPrint = original;
          }
        });

        testWidgets('Result.failure load shows error dialog, not no-questions dialog (#2786)',
            (tester) async {
          await tester.pumpWidget(_buildTestApp(
            questions: [_typedQuestion(id: 'q1')],
            questionRepository: _ResultFailureQuestionRepository(),
          ));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();

          expect(find.text('Unknown error'), findsOneWidget);
          expect(find.text('An error occurred. Please try again.'), findsOneWidget);
          expect(find.text('No Questions Available'), findsNothing);
        });

        // #1951: a failed read must offer retry, and retrying must re-run
        // the read instead of leaving the upload hint behind.
        testWidgets('failed read offers retry that reloads the questions (#1951)',
            (tester) async {
          final questions = [_typedQuestion(id: 'q1')];
          final repo = _FlakyQuestionRepository(questions);
          await tester.pumpWidget(_buildTestApp(
            questions: questions,
            questionRepository: repo,
          ));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();

          expect(find.text('Unknown error'), findsOneWidget);

          // Dismiss the dialog: the config behind it must offer retry,
          // not the "no questions" upload hint.
          await tester.tap(find.widgetWithText(TextButton, 'OK'));
          await tester.pumpAndSettle();
          expect(find.text('Retry'), findsOneWidget);
          expect(find.text('Upload Materials'), findsNothing);

          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();

          expect(repo.calls, 2);
          expect(find.text('Retry'), findsNothing);
          expect(find.text('Exam Configuration'), findsOneWidget);
        });
      });

      group('null markscheme', () {
        testWidgets('answer with null markscheme does not show Incorrect', (tester) async {
          final now = DateTime(2024, 1, 1);
          final q = Question(
            id: 'q-no', text: 'No markscheme?', type: QuestionType.typedAnswer,
            subjectId: 'sub1', topicId: 't1', markscheme: null, options: [],
            createdAt: now, updatedAt: now,
          );

          await tester.pumpWidget(_buildTestApp(questions: [q]));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await _answerQuestion(tester, 'any answer');

          expect(find.text('Incorrect'), findsNothing);
        });

        testWidgets('answer with null markscheme records no mastery attempt (#2787)',
            (tester) async {
          final now = DateTime(2024, 1, 1);
          final keyless = Question(
            id: 'q-no', text: 'No markscheme?', type: QuestionType.typedAnswer,
            subjectId: 'sub1', topicId: 't1', markscheme: null, options: [],
            createdAt: now, updatedAt: now,
          );
          final recorder = _FailingMasteryRecorder();
          await tester.pumpWidget(_buildTestApp(
            questions: [keyless, _typedQuestion(id: 'q2')],
            masteryRecorder: recorder,
          ));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await _answerQuestion(tester, 'any answer');
          await tester.pumpAndSettle();

          // Feedback shows, no mastery/SM-2 attempt was recorded, and the
          // student can move on to the next question.
          expect(find.text('Incorrect'), findsNothing);
          expect(recorder.attempts, 0);
          await _goNext(tester);
          expect(find.text('Text question q2?'), findsOneWidget);
          expect(recorder.attempts, 0);
        });
      });

      group('canvas state reset (#2785)', () {
        testWidgets('advancing to next canvas question clears strokes and preview state',
            (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [
            _canvasQuestion(id: 'q1'),
            _canvasQuestion(id: 'q2'),
          ]));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await tester.pumpAndSettle();

          expect(find.text('Canvas is empty'), findsWidgets);
          final firstCanvasState =
              tester.state(find.byType(CanvasDrawingWidget));

          // Draw a stroke on the first canvas question.
          final canvasCenter =
              tester.getCenter(find.byType(CanvasDrawingWidget));
          final gesture = await tester.startGesture(canvasCenter);
          await gesture.moveBy(const Offset(40, 0));
          await gesture.moveBy(const Offset(40, 10));
          await gesture.up();
          await tester.pump();

          expect(find.text('Drawing with 1 stroke'), findsOneWidget);

          // Answer via the recognized-text callback (the card-test path),
          // submit, and advance.
          final canvasWidget =
              tester.widget<CanvasDrawingWidget>(find.byType(CanvasDrawingWidget));
          canvasWidget.onTextRecognized?.call('firstanswer12');
          await tester.pump();
          // The tall canvas pushes Submit below the fold in the ListView,
          // so scroll it into view first.
          await tester.scrollUntilVisible(
            find.text('Submit Answer'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          await tester.tap(find.text('Submit Answer'));
          await tester.pumpAndSettle();

          await _goNext(tester);
          await tester.pumpAndSettle();
          // Return to the top of the new question (no gesture, so no new
          // stroke is drawn on the second canvas).
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();

          expect(find.text('Canvas question q2?'), findsAtLeastNWidgets(1));
          expect(find.text('Canvas is empty'), findsWidgets);
          expect(find.text('Drawing with 1 stroke'), findsNothing);
          expect(find.textContaining('Recognized from image:'), findsNothing);
          expect(
            find.text('Could not read the image. Please try again or type your answer.'),
            findsNothing,
          );
          final secondCanvasState =
              tester.state(find.byType(CanvasDrawingWidget));
          expect(identical(firstCanvasState, secondCanvasState), isFalse);
        });
      });

      group('results stats', () {
        testWidgets('shows stat rows after multi-question exam', (tester) async {
          await tester.pumpWidget(_buildTestApp(questions: [
            _typedQuestion(id: 'q1'),
            _typedQuestion(id: 'q2'),
          ]));
          await tester.pumpAndSettle();

          await _startExam(tester);
          await _answerQuestion(tester, 'Answer q1');
          await _goNext(tester);
          await _answerQuestion(tester, 'Wrong');
          await _goNext(tester);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.text('Total Questions'), findsOneWidget);
          expect(find.text('Correct Answers'), findsOneWidget);
          expect(find.text('Incorrect'), findsOneWidget);
          expect(find.text('Skipped'), findsOneWidget);
          expect(find.text('Accuracy'), findsOneWidget);
          for (final (id, label) in [('q1', 'Correct!'), ('q2', 'Incorrect')]) {
            final question = find.text('Text question $id?');
            await tester.ensureVisible(question);
            await tester.pumpAndSettle();
            final row = find.ancestor(of: question, matching: find.byType(Row)).first;
            expect(find.descendant(of: row, matching: find.bySemanticsLabel(label)),
                findsOneWidget);
          }
        });
      });

      group('feedback explanation', () {
        testWidgets('shows explanation text in feedback', (tester) async {
          final now = DateTime(2024, 1, 1);
          final q = Question(
            id: 'q-exp', text: 'With explanation?', type: QuestionType.typedAnswer,
            subjectId: 'sub1', topicId: 't1',
            explanation: 'Because of reason',
            markscheme: Markscheme(questionId: 'q-exp', correctAnswer: 'Yes', explanation: 'Because of reason'),
            options: [], createdAt: now, updatedAt: now,
          );

          await tester.pumpWidget(_buildTestApp(questions: [q]));
          await tester.pumpAndSettle();
          await _startExam(tester);
          await _answerQuestion(tester, 'Yes');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          await tester.ensureVisible(find.text('Because of reason'));
          await tester.pump();
          expect(find.text('Because of reason'), findsOneWidget);
        });
      });

      group('mastery failure path (#453)', () {
        testWidgets('failed mastery write is not recorded and submit can be retried',
            (tester) async {
          final logs = <String>[];
          final original = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          try {
            final recorder = _FailingMasteryRecorder();
            await tester.pumpWidget(_buildTestApp(
              questions: [_typedQuestion(id: 'q1')],
              masteryRecorder: recorder,
            ));
            await tester.pumpAndSettle();
            await _startExam(tester);
            await tester.pumpAndSettle();

            await tester.ensureVisible(find.byType(TextField));
            await tester.pump();
            await tester.enterText(find.byType(TextField), 'Answer q1');
            await tester.pump();
            await tester.tap(find.text('Submit Answer'));
            await tester.pumpAndSettle();

            // The failure is logged and surfaced, but the result is not
            // recorded: no feedback is shown and Submit stays enabled.
            expect(
              logs.where((l) =>
                  l.contains('[W]') &&
                  l.contains('Failed to record mastery attempt')),
              isNotEmpty,
            );
            expect(find.byType(SnackBar), findsOneWidget);
            expect(find.text('Correct!'), findsNothing);
            expect(find.text('Incorrect'), findsNothing);
            expect(recorder.attempts, 1);

            // Retry with a healthy recorder: the single result is
            // recorded and feedback is shown.
            recorder.shouldFail = false;
            await tester.tap(find.text('Submit Answer'));
            await tester.pumpAndSettle();

            expect(recorder.attempts, 2);
            expect(find.text('Correct!'), findsWidgets);
          } finally {
            debugPrint = original;
          }
        });
      });
    });
  });
}
