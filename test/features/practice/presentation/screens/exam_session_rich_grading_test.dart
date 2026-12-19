import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/practice/presentation/screens/exam_session_screen.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/presentation/widgets/audio_recording_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart'
    show sessionRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeClock implements Clock {
  final DateTime fixed;
  _FakeClock(this.fixed);
  @override
  DateTime now() => fixed;
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student-id');
}

class _FakeSessionRepository extends SessionRepository {
  _FakeSessionRepository()
      : super(clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)));

  @override
  Future<Result<void>> save(String key, Session item) async =>
      Result.success(null);

  @override
  Future<Result<Session?>> get(String key) async => Result.success(null);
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

/// Deterministic exam service: stable question order and an in-memory
/// finish (no Hive writes), mirroring exam_session_screen_test.dart.
class _DeterministicExamSessionService extends ExamSessionService {
  _DeterministicExamSessionService({
    required super.sessionRepo,
    required super.studentIdService,
    super.clock,
  });

  /// The question results handed to the last [finishExam].
  List<ExamQuestionResult>? lastQuestionResults;

  @override
  List<Question> selectQuestions({
    required List<Question> pool,
    required ExamConfig config,
  }) {
    final candidates =
        pool.where((q) => q.subjectId == config.subjectId).toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    return candidates.take(config.questionCount).toList();
  }

  @override
  Future<Result<ExamResult>> finishExam({
    required ExamConfig config,
    required List<ExamQuestionResult> questionResults,
    bool autoSubmitted = false,
  }) async {
    lastQuestionResults = questionResults;
    cancelExam();
    final endTime = DateTime.now();
    return Result.success(ExamResult(
      config: config,
      questionResults: questionResults,
      startTime: endTime.subtract(const Duration(minutes: 1)),
      endTime: endTime,
      wasAutoSubmitted: autoSubmitted,
    ));
  }
}

/// Hand-written fake evaluator: returns a test-controlled verdict and
/// records every rich evaluation it is asked to perform.
class _FakeEvaluator extends LlmAnswerEvaluator {
  _FakeEvaluator()
      : super(
          llmClient: UnavailableMultimodalLlmClient(),
          transcriptionService: UnavailableTranscriptionService(),
          messages: ValidationMessagesForEvaluator.english,
        );

  EvaluationResult nextResult = const EvaluationResult(
    isCorrect: false,
    score: 0.0,
    feedback: 'Does not match',
  );
  /// When set, the evaluator fails instead of returning [nextResult].
  Result<EvaluationResult>? nextFailure;
  bool failGraph = false;
  int graphCalls = 0;
  int audioCalls = 0;
  String? lastAudio;

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme,
  ) async {
    graphCalls++;
    if (nextFailure != null) return nextFailure!;
    if (failGraph) return Result.failure('evaluator unavailable');
    return Result.success(nextResult);
  }

  @override
  Future<Result<EvaluationResult>> evaluateAudioRecording(
    String audioData,
    Markscheme? markscheme,
  ) async {
    audioCalls++;
    lastAudio = audioData;
    return nextFailure ?? Result.success(nextResult);
  }
}

/// Hand-written fake recorder capturing the verdict the screen chose to
/// persist in mastery.
class _CapturingMasteryRecorder extends MasteryRecorder {
  _CapturingMasteryRecorder()
      : super(
          attemptRepo: AttemptRepository(),
          masteryGraphService: MasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          questionRepo: QuestionRepository(),
        );

  int callCount = 0;
  bool? lastIsCorrect;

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
  }) async {
    callCount++;
    lastIsCorrect = isCorrect;
    return Result.success(null);
  }
}

Question _richQuestion(
  String id,
  QuestionType type, {
  bool withMarkscheme = true,
}) {
  final now = DateTime(2024, 1, 1);
  return Question(
    id: id,
    text: 'Rich question $id?',
    type: type,
    subjectId: 'sub1',
    topicId: 't1',
    markscheme:
        withMarkscheme ? Markscheme(questionId: id, correctAnswer: 'expected') : null,
    options: [],
    createdAt: now,
    updatedAt: now,
  );
}

Widget _buildApp({
  required Question question,
  required _FakeEvaluator evaluator,
  required _CapturingMasteryRecorder recorder,
  _DeterministicExamSessionService? examService,
}) {
  final service = examService ??
      _DeterministicExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
  return ProviderScope(
    overrides: [
      questionRepositoryProvider
          .overrideWithValue(_FakeQuestionRepository([question])),
      examSessionServiceProvider.overrideWithValue(service),
      sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
      masteryRecorderProvider.overrideWithValue(recorder),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
      llmAnswerEvaluatorProvider.overrideWithValue(evaluator),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: ExamSessionScreen(subjectId: 'sub1', subjectName: 'Mathematics'),
    ),
  );
}

Future<void> _startExam(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Start Exam'));
  await tester.pump();
  await tester.tap(find.text('Start Exam'));
  await tester.pump();
}

Future<void> _submit(WidgetTester tester) async {
  // The drawing widget is tall, so Submit may not be built yet in the
  // lazy ListView: scroll the list up until it is built, then tap it.
  for (var i = 0; i < 5 && find.text('Submit Answer').evaluate().isEmpty; i++) {
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text('Submit Answer'));
  await tester.pump();
  await tester.tap(find.text('Submit Answer'));
  await tester.pumpAndSettle();
}

void main() {
  late Directory tempDir;
  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('exam_rich_widget_test_');
    try {
      Hive.init(tempDir.path);
    } catch (_) {}
    try {
      await Hive.openBox('exam_results');
    } catch (_) {}
  });
  tearDownAll(() async {
    await Hive.deleteFromDisk();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('ExamSessionScreen rich grading (#2420)', () {
    testWidgets('drawing is correct only when the evaluator says so',
        (tester) async {
      final evaluator = _FakeEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: true,
          score: 1.0,
          feedback: 'Matches',
        );
      final recorder = _CapturingMasteryRecorder();
      await tester.pumpWidget(_buildApp(
        question: _richQuestion('q-graph', QuestionType.graphDrawing),
        evaluator: evaluator,
        recorder: recorder,
      ));
      await tester.pumpAndSettle();
      await _startExam(tester);

      tester
          .widget<GraphDrawingWidget>(find.byType(GraphDrawingWidget))
          .onDrawingComplete(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      await tester.pump();
      await _submit(tester);

      expect(evaluator.graphCalls, 1);
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isTrue);
    });

    testWidgets('an incorrect drawing is never graded correct',
        (tester) async {
      final evaluator = _FakeEvaluator(); // defaults to incorrect
      final recorder = _CapturingMasteryRecorder();
      await tester.pumpWidget(_buildApp(
        question: _richQuestion('q-graph', QuestionType.graphDrawing),
        evaluator: evaluator,
        recorder: recorder,
      ));
      await tester.pumpAndSettle();
      await _startExam(tester);

      tester
          .widget<GraphDrawingWidget>(find.byType(GraphDrawingWidget))
          .onDrawingComplete(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      await tester.pump();
      await _submit(tester);

      expect(evaluator.graphCalls, 1);
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isFalse);
      final feedback = tester.widget<PracticeFeedbackWidget>(
        find.byType(PracticeFeedbackWidget),
      );
      expect(feedback.isCorrect, isFalse);
    });

    testWidgets('manual-review verdict records no mastery attempt',
        (tester) async {
      final evaluator = _FakeEvaluator()
        ..nextResult = const EvaluationResult(
          isCorrect: false,
          score: 0.0,
          feedback: 'Needs a teacher',
          needsManualReview: true,
        );
      final recorder = _CapturingMasteryRecorder();
      final examService = _DeterministicExamSessionService(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FakeClock(DateTime(2024, 6, 15, 12, 0)),
      );
      await tester.pumpWidget(_buildApp(
        question: _richQuestion('q-graph', QuestionType.graphDrawing),
        evaluator: evaluator,
        recorder: recorder,
        examService: examService,
      ));
      await tester.pumpAndSettle();
      await _startExam(tester);

      tester
          .widget<GraphDrawingWidget>(find.byType(GraphDrawingWidget))
          .onDrawingComplete(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      await tester.pump();
      await _submit(tester);

      // The evaluator was consulted, but an ungraded (manual review)
      // answer must not be written as a graded incorrect attempt.
      expect(evaluator.graphCalls, 1);
      expect(recorder.callCount, 0);
      final feedback = tester.widget<PracticeFeedbackWidget>(
        find.byType(PracticeFeedbackWidget),
      );
      expect(feedback.isCorrect, isFalse);

      // Moving on finishes the exam: the row is kept for the answered
      // question but flagged so it is never offered as a mistake.
      await tester.ensureVisible(find.text('Next'));
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      final persisted = examService.lastQuestionResults;
      expect(persisted, isNotNull);
      expect(persisted!.single.needsManualReview, isTrue);
      expect(persisted.single.isCorrect, isFalse);
    });

    testWidgets('evaluator failure records no mastery attempt',
        (tester) async {
      final evaluator = _FakeEvaluator()
        ..nextFailure = Result.failure('evaluator unavailable');
      final recorder = _CapturingMasteryRecorder();
      await tester.pumpWidget(_buildApp(
        question: _richQuestion('q-graph', QuestionType.graphDrawing),
        evaluator: evaluator,
        recorder: recorder,
      ));
      await tester.pumpAndSettle();
      await _startExam(tester);

      tester
          .widget<GraphDrawingWidget>(find.byType(GraphDrawingWidget))
          .onDrawingComplete(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      await tester.pump();
      await _submit(tester);

      expect(evaluator.graphCalls, 1);
      expect(recorder.callCount, 0);
      final failureFeedback = tester.widget<PracticeFeedbackWidget>(
        find.byType(PracticeFeedbackWidget),
      );
      expect(failureFeedback.isCorrect, isFalse);
    });

    testWidgets('a rich answer without a markscheme fails closed',
        (tester) async {
      final evaluator = _FakeEvaluator();
      final recorder = _CapturingMasteryRecorder();
      await tester.pumpWidget(_buildApp(
        question: _richQuestion(
          'q-graph',
          QuestionType.graphDrawing,
          withMarkscheme: false,
        ),
        evaluator: evaluator,
        recorder: recorder,
      ));
      await tester.pumpAndSettle();
      await _startExam(tester);

      tester
          .widget<GraphDrawingWidget>(find.byType(GraphDrawingWidget))
          .onDrawingComplete(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));
      await tester.pump();
      await _submit(tester);

      // Nothing to grade against: no evaluator call, never auto-correct and
      // no attempt recorded without an answer key.
      expect(evaluator.graphCalls, 0);
      expect(recorder.callCount, 0);
      expect(recorder.lastIsCorrect, isNull);
    });

    testWidgets('audio is judged by the evaluator, not by its file path',
        (tester) async {
      final evaluator = _FakeEvaluator(); // defaults to incorrect
      final recorder = _CapturingMasteryRecorder();
      await tester.pumpWidget(_buildApp(
        question: _richQuestion('q-audio', QuestionType.audioRecording),
        evaluator: evaluator,
        recorder: recorder,
      ));
      await tester.pumpAndSettle();
      await _startExam(tester);

      // The recording path contains the expected answer text; the old
      // stub compared the path string and graded it correct. The
      // evaluator (transcription-based) must decide instead.
      tester
          .widget<AudioRecordingWidget>(find.byType(AudioRecordingWidget))
          .onAnswerChanged('/tmp/expected.m4a');
      await tester.pump();
      await _submit(tester);

      expect(evaluator.audioCalls, 1);
      expect(evaluator.lastAudio, '/tmp/expected.m4a');
      expect(recorder.callCount, 1);
      expect(recorder.lastIsCorrect, isFalse);
    });
  });
}
