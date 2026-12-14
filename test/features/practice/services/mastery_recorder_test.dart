import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

class _FakeMasteryGraphService extends MasteryGraphService {
  int recordAttemptCallCount = 0;
  int recordTopicAttemptCallCount = 0;
  String? lastStudentId;
  String? lastTopicId;
  String? lastQuestionId;
  bool? lastIsCorrect;

  _FakeMasteryGraphService() : super();

  @override
  Future<Result<void>> recordTopicAttempt({
    required String studentId,
    required String topicId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
  }) async {
    recordTopicAttemptCallCount++;
    lastStudentId = studentId;
    lastTopicId = topicId;
    lastIsCorrect = isCorrect;
    return Result.success(null);
  }

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String topicId,
    required String questionId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subjectId,
    String? subtopicId,
  }) async {
    recordAttemptCallCount++;
    lastStudentId = studentId;
    lastTopicId = topicId;
    lastQuestionId = questionId;
    lastIsCorrect = isCorrect;
    return Result.success(null);
  }
}

class _FakeSpacedRepetitionEngine extends SpacedRepetitionEngine {
  int scheduleReviewCallCount = 0;
  String? lastQuestionId;

  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
  }) {
    scheduleReviewCallCount++;
    lastQuestionId = questionId;
    return SM2Result(
      nextReview: DateTime.now().add(const Duration(days: 1)),
      updatedData: QuestionSRData(
        repetitions: 1,
        easeFactor: 2.5,
        previousInterval: const Duration(days: 1),
        lastReview: now,
        reviewLog: [
          ReviewLogEntry(
            questionId: questionId,
            timestamp: now ?? DateTime.now(),
            grade: grade,
            easeFactor: 2.5,
            interval: const Duration(days: 1),
            nextReview: DateTime.now().add(const Duration(days: 1)),
          ),
        ],
      ),
    );
  }

  @override
  int mapConfidenceToGrade({
    required bool isCorrect,
    required int confidence,
  }) {
    return isCorrect ? 4 : 1;
  }
}

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> attempts = [];

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    attempts.add(attempt);
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeQuestionMasteryStateRepo extends QuestionMasteryStateRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(
    String studentId,
    String questionId,
  ) async {
    return Result.success(QuestionMasteryState(
      studentId: studentId,
      questionId: questionId,
      lastAttempt: DateTime.now(),
    ));
  }

  @override
  Future<Result<void>> updateQuestionMasteryState(
    QuestionMasteryState state,
  ) async {
    return Result.success(null);
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  final Map<String, Question> _questions = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Question?>> get(String id) async {
    return Result.success(_questions[id]);
  }

  @override
  Future<Result<void>> save(String key, Question item) async {
    _questions[key] = item;
    return Result.success(null);
  }
}

void main() {
  group('MasteryRecorder', () {
    late _FakeMasteryGraphService fakeMasteryGraph;
    late _FakeSpacedRepetitionEngine fakeEngine;
    late _FakeAttemptRepository fakeAttemptRepo;
    late _FakeQuestionMasteryStateRepo fakeQuestionMasteryRepo;
    late _FakeQuestionRepository fakeQuestionRepo;
    late MasteryRecorder recorder;

    setUp(() {
      fakeMasteryGraph = _FakeMasteryGraphService();
      fakeEngine = _FakeSpacedRepetitionEngine();
      fakeAttemptRepo = _FakeAttemptRepository();
      fakeQuestionMasteryRepo = _FakeQuestionMasteryStateRepo();
      fakeQuestionRepo = _FakeQuestionRepository();

      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionMasteryRepo: fakeQuestionMasteryRepo,
        questionRepo: fakeQuestionRepo,
      );
    });

    test('recordAttempt returns failure when question not found', () async {
      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'nonexistent',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'test answer',
      );

      expect(result.isFailure, isTrue);
    });

    test('recordAttempt coordinates all three systems', () async {
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q1', question);

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct answer',
      );

      expect(result.isSuccess, isTrue);
      expect(fakeMasteryGraph.recordTopicAttemptCallCount, 1);
      expect(fakeMasteryGraph.recordAttemptCallCount, 0);
      expect(fakeMasteryGraph.lastQuestionId, isNull);
      expect(fakeMasteryGraph.lastTopicId, 't1');
      expect(fakeMasteryGraph.lastIsCorrect, isTrue);
      expect(fakeEngine.mapConfidenceToGrade(isCorrect: true, confidence: 4), 4);

      final savedAttempt = fakeAttemptRepo.attempts;
      expect(savedAttempt, hasLength(1));
      expect(savedAttempt.first.isCorrect, isTrue);
      expect(savedAttempt.first.confidence, 4);

      final updatedQuestion = await fakeQuestionRepo.get('q1');
      expect(updatedQuestion.data?.nextReview, isNotNull);
    });

    test('recordAttempt saves incorrect attempt correctly', () async {
      final question = Question(
        id: 'q2',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q2', question);

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q2',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: false,
        timeSpentMs: 3000,
        confidence: 2,
        userAnswer: 'wrong answer',
      );

      expect(result.isSuccess, isTrue);
      expect(fakeMasteryGraph.lastIsCorrect, isFalse);

      final savedAttempt = fakeAttemptRepo.attempts.first;
      expect(savedAttempt.isCorrect, isFalse);
      expect(savedAttempt.confidence, 2);
      expect(savedAttempt.userAnswer, 'wrong answer');
    });

    test('recordAttempt persists reviewLog so intervals survive a restart',
        () async {
      final realEngine = SpacedRepetitionEngine();
      final engineRecorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: realEngine,
        attemptRepo: fakeAttemptRepo,
        questionMasteryRepo: fakeQuestionMasteryRepo,
        questionRepo: fakeQuestionRepo,
      );
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q1', question);
      final now = DateTime(2026, 1, 1, 12, 0);

      final result = await engineRecorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
        timestamp: now,
      );
      expect(result.isSuccess, isTrue);

      final updated = await fakeQuestionRepo.get('q1');
      // The review log now travels with the persisted SR payload.
      expect(updated.data!.srDataJson, contains('"log"'));

      // Simulate an app restart: reload the persisted payload and confirm the
      // engine reads the real next-review date instead of the +1d fallback.
      final reloaded = QuestionSRData.fromJson(
        jsonDecode(updated.data!.srDataJson!) as Map<String, dynamic>,
      );
      expect(reloaded.reviewLog, isNotEmpty);
      expect(
        realEngine.variantGroupNextReview([reloaded]),
        now.add(const Duration(days: 1)),
      );
    });
  });

  group('MasteryRecorder - coverage gaps', () {
    late _FakeMasteryGraphSvc fakeMasteryGraph;
    late _FakeSrEngine fakeEngine;
    late _FakeAttemptRepo2 fakeAttemptRepo;
    late _FakeQMasteryStateRepo fakeQMasteryRepo;
    late _FakeQuestionRepo2 fakeQuestionRepo;
    late MasteryRecorder recorder;

    setUp(() {
      fakeMasteryGraph = _FakeMasteryGraphSvc();
      fakeEngine = _FakeSrEngine();
      fakeAttemptRepo = _FakeAttemptRepo2();
      fakeQMasteryRepo = _FakeQMasteryStateRepo();
      fakeQuestionRepo = _FakeQuestionRepo2();
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionMasteryRepo: fakeQMasteryRepo,
        questionRepo: fakeQuestionRepo,
      );
    });

    test('recordAttempt continues when mastery graph returns failure',
        () async {
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q1', question);
      fakeMasteryGraph.shouldFail = true;

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
      );

      expect(result.isSuccess, isTrue);
      expect(fakeAttemptRepo.attempts, hasLength(1));
    });

    test('recordAttempt works when questionMasteryState returns failure',
        () async {
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q1', question);
      fakeQMasteryRepo.shouldFail = true;

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
      );

      expect(result.isSuccess, isTrue);
    });

    test('recordAttempt with custom timestamp and confidence values', () async {
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
        srDataJson: '{"r":1,"ef":2.5,"pi":86400000,"lr":1700000000000}',
      );
      await fakeQuestionRepo.save('q1', question);

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: false,
        timeSpentMs: 3000,
        confidence: 1,
        userAnswer: 'wrong',
        timestamp: DateTime(2025, 1, 1),
      );

      expect(result.isSuccess, isTrue);
      expect(fakeAttemptRepo.attempts.first.isCorrect, isFalse);
      expect(fakeAttemptRepo.attempts.first.confidence, 1);
    });

    test('recordAttempt updates question mastery state when data exists',
        () async {
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q1', question);

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
      );

      expect(result.isSuccess, isTrue);
      expect(fakeQMasteryRepo.lastUpdatedState, isNotNull);
      expect(fakeQMasteryRepo.lastUpdatedState!.questionId, 'q1');
    });

    test('recordAttempt serializes srData correctly', () async {
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q1', question);

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
      );

      expect(result.isSuccess, isTrue);
      final updated = await fakeQuestionRepo.get('q1');
      expect(updated.data!.srDataJson, isNotNull);
      expect(updated.data!.srDataJson, contains('"r"'));
      expect(updated.data!.srDataJson, contains('"ef"'));
      // reviewLog must be persisted, not dropped on save.
      expect(updated.data!.srDataJson, contains('"log"'));
    });

    test('recordAttempt uses provided timestamp', () async {
      final question = Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q1', question);
      final customTime = DateTime(2025, 6, 15);

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
        timestamp: customTime,
      );

      expect(result.isSuccess, isTrue);
      expect(fakeAttemptRepo.attempts.first.timestamp, customTime);
    });
  });

  group('MasteryRecorder - rich question types via LlmAnswerEvaluator', () {
    late _FakeMasteryGraphSvc fakeMasteryGraph;
    late _FakeSrEngine fakeEngine;
    late _FakeAttemptRepo2 fakeAttemptRepo;
    late _FakeQMasteryStateRepo fakeQMasteryRepo;
    late _FakeQuestionRepo2 fakeQuestionRepo;
    late _FakeLlmAnswerEvaluator fakeEvaluator;
    late MasteryRecorder recorder;

    Question buildRichQuestion(QuestionType type) => Question(
          id: 'q-rich',
          text: 'Rich question',
          type: type,
          subjectId: 'sub1',
          topicId: 't1',
          markscheme: Markscheme(
            questionId: 'q-rich',
            correctAnswer: 'expected',
          ),
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

    setUp(() {
      fakeMasteryGraph = _FakeMasteryGraphSvc();
      fakeEngine = _FakeSrEngine();
      fakeAttemptRepo = _FakeAttemptRepo2();
      fakeQMasteryRepo = _FakeQMasteryStateRepo();
      fakeQuestionRepo = _FakeQuestionRepo2();
      fakeEvaluator = _FakeLlmAnswerEvaluator();
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionMasteryRepo: fakeQMasteryRepo,
        questionRepo: fakeQuestionRepo,
        evaluator: fakeEvaluator,
      );
    });

    test('recordRichAttempt records manual review when no evaluator configured', () async {
      final noEvalRecorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionMasteryRepo: fakeQMasteryRepo,
        questionRepo: fakeQuestionRepo,
      );
      await fakeQuestionRepo.save('q-rich', buildRichQuestion(QuestionType.graphDrawing));

      final result = await noEvalRecorder.recordRichAttempt(
        studentId: 's1',
        question: buildRichQuestion(QuestionType.graphDrawing),
        userAnswer: 'data',
        timeSpentMs: 1000,
        confidence: 3,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(fakeAttemptRepo.attempts, hasLength(1));
      expect(fakeAttemptRepo.attempts.first.isCorrect, isFalse);
      expect(fakeMasteryGraph.lastIsCorrect, isFalse);
    });

    test('recordRichAttempt uses evaluator result when available', () async {
      await fakeQuestionRepo.save('q-rich', buildRichQuestion(QuestionType.graphDrawing));
      fakeEvaluator.nextResult = const EvaluationResult(
        isCorrect: true,
        score: 0.9,
        feedback: 'Looks good',
      );

      final result = await recorder.recordRichAttempt(
        studentId: 's1',
        question: buildRichQuestion(QuestionType.graphDrawing),
        userAnswer: 'data',
        timeSpentMs: 1000,
        confidence: 4,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(fakeAttemptRepo.attempts.first.isCorrect, isTrue);
      expect(fakeMasteryGraph.lastIsCorrect, isTrue);
      expect(fakeEvaluator.graphCallCount, 1);
    });

    test('recordRichAttempt flags manual review when evaluator has low confidence', () async {
      await fakeQuestionRepo.save('q-rich', buildRichQuestion(QuestionType.fileUpload));
      fakeEvaluator.nextResult = const EvaluationResult(
        isCorrect: true,
        score: 0.5,
        feedback: 'Uncertain',
        needsManualReview: true,
      );

      final result = await recorder.recordRichAttempt(
        studentId: 's1',
        question: buildRichQuestion(QuestionType.fileUpload),
        userAnswer: 'file',
        timeSpentMs: 1000,
        confidence: 3,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isTrue);
    });

    test('recordRichAttempt falls back to manual review on evaluator failure', () async {
      await fakeQuestionRepo.save('q-rich', buildRichQuestion(QuestionType.audioRecording));
      fakeEvaluator.shouldFail = true;

      final result = await recorder.recordRichAttempt(
        studentId: 's1',
        question: buildRichQuestion(QuestionType.audioRecording),
        userAnswer: 'audio',
        timeSpentMs: 1000,
        confidence: 3,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('recordRichAttempt rejects non-rich question types', () async {
      final result = await recorder.recordRichAttempt(
        studentId: 's1',
        question: buildRichQuestion(QuestionType.typedAnswer),
        userAnswer: 'text',
        timeSpentMs: 1000,
        confidence: 3,
      );

      expect(result.isFailure, isTrue);
    });
  });

  group('MasteryRecorder - persistence failures propagate', () {
    late _FakeMasteryGraphSvc fakeMasteryGraph;
    late _FakeSrEngine fakeEngine;
    late _FakeAttemptRepo2 fakeAttemptRepo;
    late _FakeQMasteryStateRepo fakeQMasteryRepo;
    late _FakeQuestionRepo2 fakeQuestionRepo;
    late _FakeLlmAnswerEvaluator fakeEvaluator;
    late MasteryRecorder recorder;

    Question buildQuestion() => Question(
          id: 'q1',
          text: 'Test?',
          type: QuestionType.singleChoice,
          subjectId: 'sub1',
          topicId: 't1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

    Question buildRichQuestion(QuestionType type) => Question(
          id: 'q-rich',
          text: 'Rich question',
          type: type,
          subjectId: 'sub1',
          topicId: 't1',
          markscheme: Markscheme(
            questionId: 'q-rich',
            correctAnswer: 'expected',
          ),
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

    setUp(() {
      fakeMasteryGraph = _FakeMasteryGraphSvc();
      fakeEngine = _FakeSrEngine();
      fakeAttemptRepo = _FakeAttemptRepo2();
      fakeQMasteryRepo = _FakeQMasteryStateRepo();
      fakeQuestionRepo = _FakeQuestionRepo2();
      fakeEvaluator = _FakeLlmAnswerEvaluator();
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionMasteryRepo: fakeQMasteryRepo,
        questionRepo: fakeQuestionRepo,
        evaluator: fakeEvaluator,
      );
    });

    test('recordAttempt returns failure when attempt creation fails',
        () async {
      await fakeQuestionRepo.save('q1', buildQuestion());
      fakeAttemptRepo.shouldFailCreate = true;

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Attempt write failed'));
      expect(fakeAttemptRepo.attempts, isEmpty);
      expect(fakeMasteryGraph.lastIsCorrect, isNull);
      expect(fakeQMasteryRepo.lastUpdatedState, isNull);
      final saved = await fakeQuestionRepo.get('q1');
      expect(saved.data?.nextReview, isNull);
    });

    test('recordAttempt returns failure when question save fails', () async {
      await fakeQuestionRepo.save('q1', buildQuestion());
      fakeQuestionRepo.shouldFailSave = true;

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Question save failed'));
      expect(fakeAttemptRepo.attempts, hasLength(1));
      expect(fakeQMasteryRepo.lastUpdatedState, isNull);
    });

    test('recordAttempt returns failure when question mastery update fails',
        () async {
      await fakeQuestionRepo.save('q1', buildQuestion());
      fakeQMasteryRepo.shouldFailUpdate = true;

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('QM update failed'));
      expect(fakeAttemptRepo.attempts, hasLength(1));
      final saved = await fakeQuestionRepo.get('q1');
      expect(saved.data?.nextReview, isNotNull);
    });

    test('recordRichAttempt propagates failure when attempt creation fails',
        () async {
      await fakeQuestionRepo.save('q-rich', buildRichQuestion(QuestionType.graphDrawing));
      fakeAttemptRepo.shouldFailCreate = true;
      fakeEvaluator.nextResult = const EvaluationResult(
        isCorrect: true,
        score: 0.9,
        feedback: 'Looks good',
      );

      final result = await recorder.recordRichAttempt(
        studentId: 's1',
        question: buildRichQuestion(QuestionType.graphDrawing),
        userAnswer: 'data',
        timeSpentMs: 1000,
        confidence: 4,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Attempt write failed'));
      expect(fakeAttemptRepo.attempts, isEmpty);
    });
  });

  group('MasteryRecorder - single-write regression (issue #182)', () {
    late _InMemoryMasteryStateRepo masteryStateRepo;
    late _InMemoryQuestionMasteryRepo questionMasteryRepo;
    late MasteryGraphService realMasteryService;
    late _FakeAttemptRepo2 attemptRepo;
    late _FakeQuestionRepo2 questionRepo;
    late MasteryRecorder recorder;

    Question buildQuestion() => Question(
          id: 'q1',
          text: 'Test?',
          type: QuestionType.singleChoice,
          subjectId: 'sub1',
          topicId: 't1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

    setUp(() {
      masteryStateRepo = _InMemoryMasteryStateRepo();
      questionMasteryRepo = _InMemoryQuestionMasteryRepo();
      // Real service (not a no-op fake) so a double-write would be visible
      // in the stored counters.
      realMasteryService = MasteryGraphService(
        masteryStateRepo: masteryStateRepo,
        questionMasteryRepo: questionMasteryRepo,
      );
      attemptRepo = _FakeAttemptRepo2();
      questionRepo = _FakeQuestionRepo2();
      recorder = MasteryRecorder(
        masteryGraphService: realMasteryService,
        srEngine: _FakeSrEngine(),
        attemptRepo: attemptRepo,
        questionMasteryRepo: questionMasteryRepo,
        questionRepo: questionRepo,
      );
    });

    test('one correct attempt increments question counters exactly once',
        () async {
      await questionRepo.save('q1', buildQuestion());

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
        timestamp: DateTime(2026, 1, 1, 12, 0),
      );

      expect(result.isSuccess, isTrue);
      final state = questionMasteryRepo.states['s1_q1']!;
      expect(state.correctCount, 1);
      expect(state.incorrectCount, 0);
      expect(state.currentStreak, 1);
      expect(state.confidenceHistory, hasLength(1));
      expect(state.confidenceHistory.single, 4);
      expect(state.totalTimeMs, 5000);
    });

    test('one incorrect attempt increments incorrectCount exactly once',
        () async {
      await questionRepo.save('q1', buildQuestion());

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: false,
        timeSpentMs: 3000,
        confidence: 2,
        userAnswer: 'wrong',
        timestamp: DateTime(2026, 1, 1, 12, 0),
      );

      expect(result.isSuccess, isTrue);
      final state = questionMasteryRepo.states['s1_q1']!;
      expect(state.correctCount, 0);
      expect(state.incorrectCount, 1);
      expect(state.currentStreak, 0);
      expect(state.confidenceHistory, hasLength(1));
      expect(state.totalTimeMs, 3000);
    });

    test('topic mastery still updates after the call', () async {
      await questionRepo.save('q1', buildQuestion());

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct',
        timestamp: DateTime(2026, 1, 1, 12, 0),
      );

      expect(result.isSuccess, isTrue);
      final topic = masteryStateRepo.states['s1_t1']!;
      expect(topic.totalAttempts, 1);
      expect(topic.correctAttempts, 1);
    });
  });
}

class _InMemoryMasteryStateRepo extends MasteryStateRepository {
  final Map<String, MasteryState> states = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<MasteryState>> getMasteryState(
    String studentId,
    String topicId, {
    String? subjectId,
  }) async {
    final key = '${studentId}_$topicId';
    final existing = states[key];
    if (existing != null) return Result.success(existing);
    final fresh = MasteryState.initial(
      studentId: studentId,
      topicId: topicId,
      subjectId: subjectId ?? '',
    );
    states[key] = fresh;
    return Result.success(fresh);
  }

  @override
  Future<Result<void>> updateMasteryState(MasteryState state) async {
    states['${state.studentId}_${state.topicId}'] = state;
    return Result.success(null);
  }
}

class _InMemoryQuestionMasteryRepo extends QuestionMasteryStateRepository {
  final Map<String, QuestionMasteryState> states = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(
    String studentId,
    String questionId,
  ) async {
    final key = '${studentId}_$questionId';
    final existing = states[key];
    if (existing != null) return Result.success(existing);
    final fresh = QuestionMasteryState(
      studentId: studentId,
      questionId: questionId,
      lastAttempt: DateTime.now(),
    );
    states[key] = fresh;
    return Result.success(fresh);
  }

  @override
  Future<Result<void>> updateQuestionMasteryState(
    QuestionMasteryState state,
  ) async {
    states['${state.studentId}_${state.questionId}'] = state;
    return Result.success(null);
  }
}

class _FakeLlmAnswerEvaluator extends LlmAnswerEvaluator {
  EvaluationResult? nextResult;
  bool shouldFail = false;
  int graphCallCount = 0;

  _FakeLlmAnswerEvaluator()
      : super(
          llmClient: UnavailableMultimodalLlmClient(),
          transcriptionService: UnavailableTranscriptionService(),
          messages: ValidationMessagesForEvaluator.english,
        );

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme,
  ) async {
    graphCallCount++;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }

  @override
  Future<Result<EvaluationResult>> evaluateFileUpload(
    String fileData,
    Markscheme? markscheme,
  ) async {
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }

  @override
  Future<Result<EvaluationResult>> evaluateAudioRecording(
    String audioData,
    Markscheme? markscheme,
  ) async {
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }
}

class _FakeMasteryGraphSvc extends MasteryGraphService {
  bool shouldFail = false;
  bool? lastIsCorrect;
  int recordAttemptCallCount = 0;
  int recordTopicAttemptCallCount = 0;

  _FakeMasteryGraphSvc() : super();

  @override
  Future<Result<void>> recordTopicAttempt({
    required String studentId,
    required String topicId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
  }) async {
    recordTopicAttemptCallCount++;
    lastIsCorrect = isCorrect;
    if (shouldFail) return Result.failure('Mastery graph failure');
    return Result.success(null);
  }

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String topicId,
    required String questionId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subjectId,
    String? subtopicId,
  }) async {
    recordAttemptCallCount++;
    lastIsCorrect = isCorrect;
    if (shouldFail) return Result.failure('Mastery graph failure');
    return Result.success(null);
  }
}

class _FakeSrEngine extends SpacedRepetitionEngine {
  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
  }) {
    final reviewTime = now ?? DateTime.now();
    return SM2Result(
      nextReview: reviewTime.add(const Duration(days: 1)),
      updatedData: QuestionSRData(
        repetitions: 1,
        easeFactor: 2.5,
        previousInterval: const Duration(days: 1),
        lastReview: reviewTime,
        reviewLog: [
          ReviewLogEntry(
            questionId: questionId,
            timestamp: reviewTime,
            grade: grade,
            easeFactor: 2.5,
            interval: const Duration(days: 1),
            nextReview: reviewTime.add(const Duration(days: 1)),
          ),
        ],
      ),
    );
  }

  @override
  int mapConfidenceToGrade({
    required bool isCorrect,
    required int confidence,
  }) {
    return isCorrect ? 4 : 1;
  }
}

class _FakeAttemptRepo2 extends AttemptRepository {
  final List<StudentAttempt> attempts = [];
  bool shouldFailCreate = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getAll() async => Result.success([]);

  @override
  Future<Result<StudentAttempt?>> get(String key) async => Result.success(null);

  @override
  Future<Result<void>> save(String key, StudentAttempt item) async =>
      Result.success(null);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    if (shouldFailCreate) return Result.failure('Attempt write failed');
    attempts.add(attempt);
    return Result.success(null);
  }
}

class _FakeQMasteryStateRepo extends QuestionMasteryStateRepository {
  bool shouldFail = false;
  bool shouldFailUpdate = false;
  QuestionMasteryState? lastUpdatedState;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(
    String studentId,
    String questionId,
  ) async {
    if (shouldFail) return Result.failure('QM state failure');
    return Result.success(QuestionMasteryState(
      studentId: studentId,
      questionId: questionId,
      lastAttempt: DateTime.now(),
    ));
  }

  @override
  Future<Result<void>> updateQuestionMasteryState(
    QuestionMasteryState state,
  ) async {
    if (shouldFailUpdate) return Result.failure('QM update failed');
    lastUpdatedState = state;
    return Result.success(null);
  }
}

class _FakeQuestionRepo2 extends QuestionRepository {
  final Map<String, Question> _questions = {};
  bool shouldFailSave = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success([]);

  @override
  Future<Result<Question?>> get(String id) async {
    return Result.success(_questions[id]);
  }

  @override
  Future<Result<void>> save(String key, Question item) async {
    if (shouldFailSave) return Result.failure('Question save failed');
    _questions[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);
}
