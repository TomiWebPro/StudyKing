import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';

class _FakeMasteryGraphService extends MasteryGraphService {
  int recordAttemptCallCount = 0;
  int recordQuestionAttemptCallCount = 0;
  String? lastStudentId;
  String? lastTopicId;
  String? lastQuestionId;
  bool? lastIsCorrect;
  DateTime? lastSm2NextReview;
  DateTime? lastNow;

  _FakeMasteryGraphService() : super();

  @override
  Future<Result<void>> recordQuestionAttempt({
    required String studentId,
    required String questionId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    DateTime? sm2NextReview,
    DateTime? now,
  }) async {
    recordQuestionAttemptCallCount++;
    lastStudentId = studentId;
    lastQuestionId = questionId;
    lastIsCorrect = isCorrect;
    lastSm2NextReview = sm2NextReview;
    lastNow = now;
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
    DateTime? sm2NextReview,
    DateTime? now,
  }) async {
    recordAttemptCallCount++;
    lastStudentId = studentId;
    lastTopicId = topicId;
    lastQuestionId = questionId;
    lastIsCorrect = isCorrect;
    lastSm2NextReview = sm2NextReview;
    lastNow = now;
    return Result.success(null);
  }
}

class _FakeSpacedRepetitionEngine extends SpacedRepetitionEngine {
  int scheduleReviewCallCount = 0;
  String? lastQuestionId;
  Duration? lastMinInterval;
  Duration? lastMaxInterval;
  double? lastMinEaseFactor;

  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
    Duration? minInterval,
    Duration? maxInterval,
    double? minEaseFactor,
  }) {
    scheduleReviewCallCount++;
    lastQuestionId = questionId;
    lastMinInterval = minInterval;
    lastMaxInterval = maxInterval;
    lastMinEaseFactor = minEaseFactor;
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
  /// Mirrors the real repository: attempts are stored by id with `put`
  /// semantics, so a duplicate id overwrites the earlier attempt.
  final Map<String, StudentAttempt> storage = {};

  /// When non-null, [getByQuestion] returns this failure.
  String? readFailure;

  List<StudentAttempt> get attempts => storage.values.toList();

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    final failure = readFailure;
    if (failure != null) return Result.failure(failure);
    return Result.success(
      storage.values.where((a) => a.questionId == questionId).toList(),
    );
  }

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    storage[attempt.id] = attempt;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    storage.remove(key);
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeQuestionRepository extends QuestionRepository {
  final Map<String, Question> _questions = {};

  /// When non-null, [get] returns this failure instead of a value.
  String? getFailure;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Question?>> get(String id) async {
    final failure = getFailure;
    if (failure != null) return Result.failure(failure);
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
    late _FakeQuestionRepository fakeQuestionRepo;
    late MasteryRecorder recorder;

    setUp(() {
      fakeMasteryGraph = _FakeMasteryGraphService();
      fakeEngine = _FakeSpacedRepetitionEngine();
      fakeAttemptRepo = _FakeAttemptRepository();
      fakeQuestionRepo = _FakeQuestionRepository();

      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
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

    test('recordAttempt reports Question_not_found only for a successful null read',
        () async {
      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'missing',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'test answer',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Question_not_found: missing'));
    });

    test('recordAttempt propagates a question read failure unchanged',
        () async {
      fakeQuestionRepo.getFailure = 'HiveError: box is closed';

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'test answer',
      );

      expect(result.isFailure, isTrue);
      // The storage error must survive instead of being reported as a
      // permanently missing question.
      expect(result.error, contains('HiveError: box is closed'));
      expect(result.error, isNot(contains('Question_not_found')));
      expect(fakeAttemptRepo.attempts, isEmpty);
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
      expect(fakeMasteryGraph.recordAttemptCallCount, 1);
      expect(fakeMasteryGraph.lastQuestionId, 'q1');
      expect(fakeMasteryGraph.lastIsCorrect, isTrue);
      expect(fakeMasteryGraph.lastSm2NextReview, isNotNull);
      expect(fakeEngine.mapConfidenceToGrade(isCorrect: true, confidence: 4), 4);

      final savedAttempt = fakeAttemptRepo.attempts;
      expect(savedAttempt, hasLength(1));
      expect(savedAttempt.first.isCorrect, isTrue);
      expect(savedAttempt.first.confidence, 4);

      final updatedQuestion = await fakeQuestionRepo.get('q1');
      expect(updatedQuestion.data?.nextReview, isNotNull);
    });

    test('recordAttempt passes the injected SR interval bounds to the engine',
        () async {
      // Bounds come from the typed settings state via callbacks, not a Hive read.
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionRepo: fakeQuestionRepo,
        minIntervalDays: () => 2,
        maxIntervalDays: () => 90,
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
      expect(fakeEngine.scheduleReviewCallCount, 1);
      expect(fakeEngine.lastMinInterval, const Duration(days: 2));
      expect(fakeEngine.lastMaxInterval, const Duration(days: 90));
    });

    test(
        'empty topicId skips topic mastery but records question mastery, '
        'attempt and SM-2', () async {
      // #3782: MasteryState is keyed `${studentId}_${topicId}`, so writing
      // mastery for an unattributed question would merge it into one shared
      // row. The attempt and SM-2 payload are per question and must survive.
      final question = Question(
        id: 'q-empty-topic',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: '',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q-empty-topic', question);

      final result = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q-empty-topic',
        subjectId: 'sub1',
        topicId: '',
        isCorrect: true,
        timeSpentMs: 5000,
        confidence: 4,
        userAnswer: 'correct answer',
      );

      expect(result.isSuccess, isTrue);
      // The shared topic row is never written; the per-question mastery
      // write (keyed by questionId) still records this attempt.
      expect(fakeMasteryGraph.recordAttemptCallCount, 0);
      expect(fakeMasteryGraph.recordQuestionAttemptCallCount, 1);
      expect(fakeMasteryGraph.lastIsCorrect, isTrue);
      expect(fakeMasteryGraph.lastSm2NextReview, isNotNull);
      expect(fakeAttemptRepo.attempts, hasLength(1));
      final updated = await fakeQuestionRepo.get('q-empty-topic');
      expect(updated.data!.nextReview, isNotNull);
      expect(fakeEngine.scheduleReviewCallCount, 1);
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

    test(
        'two attempts for the same question in the same millisecond are both persisted',
        () async {
      final question = Question(
        id: 'q-collide',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      await fakeQuestionRepo.save('q-collide', question);
      final timestamp = DateTime(2026, 1, 1, 12, 0, 0, 500);

      final first = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q-collide',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: true,
        timeSpentMs: 1000,
        confidence: 4,
        userAnswer: 'first',
        timestamp: timestamp,
      );
      final second = await recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q-collide',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: false,
        timeSpentMs: 2000,
        confidence: 2,
        userAnswer: 'second',
        timestamp: timestamp,
      );

      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      expect(
        fakeAttemptRepo.attempts,
        hasLength(2),
        reason: 'same-millisecond attempts must not overwrite each other',
      );
      expect(
        fakeAttemptRepo.attempts.map((a) => a.id).toSet(),
        hasLength(2),
        reason: 'each attempt must have its own identity',
      );
    });
  });

  group('MasteryRecorder - deterministic attempt id (#3927)', () {
    late _FakeMasteryGraphService fakeMasteryGraph;
    late _FakeSpacedRepetitionEngine fakeEngine;
    late _FakeAttemptRepository fakeAttemptRepo;
    late _FakeQuestionRepository fakeQuestionRepo;
    late MasteryRecorder recorder;

    const attemptId = 'exam_1000_q1';

    setUp(() async {
      fakeMasteryGraph = _FakeMasteryGraphService();
      fakeEngine = _FakeSpacedRepetitionEngine();
      fakeAttemptRepo = _FakeAttemptRepository();
      fakeQuestionRepo = _FakeQuestionRepository();
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionRepo: fakeQuestionRepo,
      );
      await fakeQuestionRepo.save(
        'q1',
        Question(
          id: 'q1',
          text: 'Test?',
          type: QuestionType.singleChoice,
          subjectId: 'sub1',
          topicId: 't1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
    });

    Future<Result<void>> record({String? id = attemptId}) =>
        recorder.recordAttempt(
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          topicId: 't1',
          isCorrect: true,
          timeSpentMs: 5000,
          confidence: 4,
          userAnswer: 'answer',
          attemptId: id,
        );

    test('replaying the same attempt id records exactly one attempt',
        () async {
      final first = await record();
      expect(first.isSuccess, isTrue);
      expect(fakeAttemptRepo.attempts, hasLength(1));
      expect(fakeAttemptRepo.attempts.single.id, attemptId);
      expect(fakeEngine.scheduleReviewCallCount, 1);
      expect(fakeMasteryGraph.recordAttemptCallCount, 1);

      // The student resubmits the same answer after a resume: the attempt
      // already landed, so neither SM-2 nor mastery may advance again.
      final replay = await record();
      expect(replay.isSuccess, isTrue);
      expect(fakeAttemptRepo.attempts, hasLength(1));
      expect(fakeEngine.scheduleReviewCallCount, 1);
      expect(fakeMasteryGraph.recordAttemptCallCount, 1);
    });

    test('a failed dedupe read is propagated and records nothing', () async {
      fakeAttemptRepo.readFailure = 'HiveError: box is closed';

      final result = await record();

      expect(result.isFailure, isTrue);
      expect(result.error, contains('box is closed'));
      expect(fakeAttemptRepo.attempts, isEmpty);
      expect(fakeEngine.scheduleReviewCallCount, 0);
      expect(fakeMasteryGraph.recordAttemptCallCount, 0);
    });
  });

  group('MasteryRecorder - coverage gaps', () {
    late _FakeMasteryGraphSvc fakeMasteryGraph;
    late _FakeSrEngine fakeEngine;
    late _FakeAttemptRepo2 fakeAttemptRepo;
    late _FakeQuestionRepo2 fakeQuestionRepo;
    late MasteryRecorder recorder;

    setUp(() {
      fakeMasteryGraph = _FakeMasteryGraphSvc();
      fakeEngine = _FakeSrEngine();
      fakeAttemptRepo = _FakeAttemptRepo2();
      fakeQuestionRepo = _FakeQuestionRepo2();
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionRepo: fakeQuestionRepo,
      );
    });

    test('recordAttempt leaves nothing persisted when mastery graph returns failure',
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

      // The mastery write is the commit point and runs before the attempt /
      // SM-2 writes, so its failure leaves nothing to restore and the answer
      // is safe to retry.
      expect(result.isFailure, isTrue);
      expect(result.masteryOutcome, MasteryRecordOutcome.retryableFailure);
      expect(fakeAttemptRepo.attempts, isEmpty);
      final saved = await fakeQuestionRepo.get('q1');
      expect(saved.data?.nextReview, isNull);
    });

    test('recordAttempt passes SM-2 next review to the mastery graph',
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
      final now = DateTime(2026, 1, 1, 12, 0);

      final result = await recorder.recordAttempt(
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
      expect(fakeMasteryGraph.lastSm2NextReview,
          now.add(const Duration(days: 1)));
      expect(fakeMasteryGraph.lastNow, now);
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

    test('recordAttempt performs one mastery graph write per answer',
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
      expect(fakeMasteryGraph.lastSm2NextReview, isNotNull);
      expect(fakeMasteryGraph.lastIsCorrect, isTrue);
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
    late _FakeQuestionRepo2 fakeQuestionRepo;
    late _FakeLlmAnswerEvaluator fakeEvaluator;
    late _FakeQMasteryRepo fakeQMasteryRepo;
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
      fakeQMasteryRepo = _FakeQMasteryRepo();
      fakeMasteryGraph =
          _FakeMasteryGraphSvc(questionMasteryRepo: fakeQMasteryRepo);
      fakeEngine = _FakeSrEngine();
      fakeAttemptRepo = _FakeAttemptRepo2();
      fakeQuestionRepo = _FakeQuestionRepo2();
      fakeEvaluator = _FakeLlmAnswerEvaluator();
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionRepo: fakeQuestionRepo,
        evaluator: fakeEvaluator,
      );
    });

    test('recordRichAttempt flags manual review without persisting when no evaluator configured (#863)', () async {
      final noEvalRecorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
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

      // The UI still receives the manual-review outcome and its feedback...
      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
      expect(result.data!.feedback, isNotNull);
      // ...but nothing was graded: no attempt row, no SM-2 schedule, no
      // topic/question mastery mutation, and the question row is untouched.
      expect(fakeAttemptRepo.attempts, isEmpty);
      expect(fakeMasteryGraph.lastIsCorrect, isNull);
      expect(fakeEngine.scheduleReviewCallCount, 0);
      expect(fakeMasteryGraph.lastSm2NextReview, isNull);
      final saved = await fakeQuestionRepo.get('q-rich');
      expect(saved.data?.nextReview, isNull);
      expect(saved.data?.srDataJson, isNull);
    });

    test('recordRichAttempt uses evaluator result when available', () async {
      await fakeQuestionRepo.save('q-rich', buildRichQuestion(QuestionType.graphDrawing));
      fakeEvaluator.nextResult = const EvaluationResult(
        isCorrect: true,
        score: 0.9,
        feedback: 'Looks good',
      );
      final imageAnswer = base64Encode([137, 80, 78, 71, 13, 10, 26, 10]);

      final result = await recorder.recordRichAttempt(
        studentId: 's1',
        question: buildRichQuestion(QuestionType.graphDrawing),
        userAnswer: imageAnswer,
        timeSpentMs: 1000,
        confidence: 4,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
      expect(fakeAttemptRepo.attempts.first.isCorrect, isTrue);
      expect(fakeMasteryGraph.lastIsCorrect, isTrue);
      expect(fakeEvaluator.graphCallCount, 1);
      expect(fakeEvaluator.textCallCount, 0);
    });

    test('recordRichAttempt routes graph text answers to the text evaluator (#3738)', () async {
      final question = buildRichQuestion(QuestionType.graphDrawing);
      await fakeQuestionRepo.save('q-rich', question);
      fakeEvaluator.nextResult = const EvaluationResult(
        isCorrect: true,
        score: 0.8,
        feedback: 'Description matches',
      );

      final result = await recorder.recordRichAttempt(
        studentId: 's1',
        question: question,
        userAnswer: 'a line rising from left to right',
        timeSpentMs: 1000,
        confidence: 4,
      );

      expect(result.isSuccess, isTrue);
      expect(fakeEvaluator.textCallCount, 1);
      expect(fakeEvaluator.lastTextAnswer, 'a line rising from left to right');
      expect(fakeEvaluator.graphCallCount, 0);
    });

    test('recordRichAttempt flags manual review without persisting when evaluator has low confidence (#863)', () async {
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

      // Low-confidence verdict is surfaced (not silently advanced) ...
      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.feedback, 'Uncertain');
      // ... and must not mutate SM-2/mastery as a graded correct attempt.
      expect(fakeAttemptRepo.attempts, isEmpty);
      expect(fakeMasteryGraph.lastIsCorrect, isNull);
      expect(fakeEngine.scheduleReviewCallCount, 0);
      expect(fakeMasteryGraph.lastSm2NextReview, isNull);
      final saved = await fakeQuestionRepo.get('q-rich');
      expect(saved.data?.nextReview, isNull);
      expect(saved.data?.srDataJson, isNull);
    });

    test('recordRichAttempt falls back to manual review without persisting on evaluator failure (#863)', () async {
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
      expect(result.data!.feedback, isNotNull);
      // Evaluator-unavailable outcome must not be persisted as a graded
      // incorrect attempt either.
      expect(fakeAttemptRepo.attempts, isEmpty);
      expect(fakeMasteryGraph.lastIsCorrect, isNull);
      expect(fakeEngine.scheduleReviewCallCount, 0);
      expect(fakeMasteryGraph.lastSm2NextReview, isNull);
      final saved = await fakeQuestionRepo.get('q-rich');
      expect(saved.data?.nextReview, isNull);
      expect(saved.data?.srDataJson, isNull);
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
      fakeQuestionRepo = _FakeQuestionRepo2();
      fakeEvaluator = _FakeLlmAnswerEvaluator();
      recorder = MasteryRecorder(
        masteryGraphService: fakeMasteryGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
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
      // The mastery write committed first, so the failure is partial and
      // must not be offered as retryable.
      expect(result.masteryOutcome, MasteryRecordOutcome.partialNonRetryable);
      expect(fakeAttemptRepo.attempts, isEmpty);
      expect(fakeMasteryGraph.lastIsCorrect, isTrue);
      final saved = await fakeQuestionRepo.get('q1');
      expect(saved.data?.nextReview, isNull);
    });

    test(
        'recordAttempt reports a non-retryable partial write when question save fails after the mastery commit',
        () async {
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
      // The mastery write committed before the SM-2 save, so this must not be
      // advertised as a clean retryable failure.
      expect(result.masteryOutcome, MasteryRecordOutcome.partialNonRetryable);
      expect(
        MasteryRecordErrorCode.tryParse(result.error),
        MasteryRecordErrorCode.partialWriteNonRetryable,
      );
      expect(fakeMasteryGraph.recordAttemptCallCount, 1);
      expect(fakeAttemptRepo.attempts, hasLength(1));
      final saved = await fakeQuestionRepo.get('q1');
      expect(saved.data?.nextReview, isNull);
    });

    test(
        'recordAttempt returns failure when question mastery update fails and leaves no partial state',
        () async {
      await fakeQuestionRepo.save('q1', buildQuestion());
      final sharedQmsRepo = _SharedQuestionMasteryRepo()
        ..shouldFailUpdate = true;
      final sharedTopicRepo = _SharedTopicMasteryRepo();
      final realGraph = MasteryGraphService(
        masteryStateRepo: sharedTopicRepo,
        questionMasteryRepo: sharedQmsRepo,
      );
      final realRecorder = MasteryRecorder(
        masteryGraphService: realGraph,
        srEngine: fakeEngine,
        attemptRepo: fakeAttemptRepo,
        questionRepo: fakeQuestionRepo,
      );

      final result = await realRecorder.recordAttempt(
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
      // Compensated: attempt deleted, question restored, topic restored.
      expect(fakeAttemptRepo.attempts, isEmpty);
      final saved = await fakeQuestionRepo.get('q1');
      expect(saved.data?.nextReview, isNull);
      final qms = sharedQmsRepo.store['s1_q1'];
      expect(qms?.correctCount ?? 0, 0);
      final topic = sharedTopicRepo.store['s1_t1'];
      expect(topic?.totalAttempts ?? 0, 0);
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
        userAnswer: base64Encode([137, 80, 78, 71, 13, 10, 26, 10]),
        timeSpentMs: 1000,
        confidence: 4,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Attempt write failed'));
      expect(fakeAttemptRepo.attempts, isEmpty);
    });
  });

  group('MasteryRecorder - single write and retry safety (#996,#997)', () {
    late _SharedQuestionMasteryRepo sharedQmsRepo;
    late _SharedTopicMasteryRepo sharedTopicRepo;
    late _FakeAttemptRepo2 attemptRepo;
    late _FakeQuestionRepo2 questionRepo;
    late MasteryRecorder recorder;
    final now = DateTime(2026, 1, 1, 12, 0);

    Question buildQuestion() => Question(
          id: 'q1',
          text: 'Test?',
          type: QuestionType.singleChoice,
          subjectId: 'sub1',
          topicId: 't1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

    Future<Result<void>> record({
      bool isCorrect = true,
      int confidence = 4,
    }) {
      return recorder.recordAttempt(
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'sub1',
        topicId: 't1',
        isCorrect: isCorrect,
        timeSpentMs: 5000,
        confidence: confidence,
        userAnswer: 'answer',
        timestamp: now,
      );
    }

    setUp(() {
      sharedQmsRepo = _SharedQuestionMasteryRepo();
      sharedTopicRepo = _SharedTopicMasteryRepo();
      attemptRepo = _FakeAttemptRepo2();
      questionRepo = _FakeQuestionRepo2();
      recorder = MasteryRecorder(
        masteryGraphService: MasteryGraphService(
          masteryStateRepo: sharedTopicRepo,
          questionMasteryRepo: sharedQmsRepo,
        ),
        srEngine: SpacedRepetitionEngine(),
        attemptRepo: attemptRepo,
        questionRepo: questionRepo,
      );
    });

    test('one correct answer increments mastery exactly once', () async {
      await questionRepo.save('q1', buildQuestion());

      final result = await record();

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(attemptRepo.attempts, hasLength(1));
      final qms = sharedQmsRepo.store['s1_q1']!;
      expect(qms.correctCount, 1);
      expect(qms.incorrectCount, 0);
      expect(qms.currentStreak, 1);
      expect(qms.bestStreak, 1);
      expect(qms.confidenceHistory, [4]);
      expect(qms.totalTimeMs, 5000);
      expect(qms.nextReview, now.add(const Duration(days: 1)));
      final topic = sharedTopicRepo.store['s1_t1']!;
      expect(topic.totalAttempts, 1);
      expect(topic.correctAttempts, 1);
    });

    test('one incorrect answer increments mastery exactly once', () async {
      await questionRepo.save('q1', buildQuestion());

      final result = await record(isCorrect: false, confidence: 2);

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(attemptRepo.attempts, hasLength(1));
      final qms = sharedQmsRepo.store['s1_q1']!;
      expect(qms.correctCount, 0);
      expect(qms.incorrectCount, 1);
      expect(qms.currentStreak, 0);
      expect(qms.confidenceHistory, [2]);
      expect(qms.totalTimeMs, 5000);
    });

    test('question save failure after the mastery commit is non-retryable',
        () async {
      await questionRepo.save('q1', buildQuestion());
      questionRepo.shouldFailSave = true;

      final first = await record();

      expect(first.isFailure, isTrue);
      // The mastery write committed before the SM-2 save, so the caller must
      // not retry: that would advance mastery and SM-2 a second time.
      expect(first.masteryOutcome, MasteryRecordOutcome.partialNonRetryable);
      expect(attemptRepo.attempts, hasLength(1));
      expect(sharedQmsRepo.store['s1_q1']!.correctCount, 1);
      final afterFailure = await questionRepo.get('q1');
      expect(afterFailure.data?.nextReview, isNull);
    });

    test('mastery update failure leaves no partial state and retry is safe',
        () async {
      await questionRepo.save('q1', buildQuestion());
      sharedQmsRepo.shouldFailUpdate = true;

      final first = await record();

      expect(first.isFailure, isTrue);
      expect(first.error, contains('QM update failed'));
      expect(attemptRepo.attempts, isEmpty);
      expect(sharedQmsRepo.store['s1_q1']?.correctCount ?? 0, 0);
      expect(sharedTopicRepo.store['s1_t1']?.totalAttempts ?? 0, 0);
      final afterFailure = await questionRepo.get('q1');
      expect(afterFailure.data?.nextReview, isNull);

      sharedQmsRepo.shouldFailUpdate = false;
      final retry = await record();

      expect(retry.isSuccess, isTrue, reason: retry.error);
      expect(attemptRepo.attempts, hasLength(1));
      final qms = sharedQmsRepo.store['s1_q1']!;
      expect(qms.correctCount, 1);
      expect(qms.currentStreak, 1);
      expect(qms.confidenceHistory, [4]);
      expect(qms.nextReview, now.add(const Duration(days: 1)));
      expect(sharedTopicRepo.store['s1_t1']!.totalAttempts, 1);
    });
  });

  group('MasteryRecorder - commit ordering and truthful outcomes (#2443)',
      () {
    late _FakeMasteryGraphSvc masteryGraph;
    late _FakeAttemptRepo2 attemptRepo;
    late _FakeQuestionRepo2 questionRepo;
    late MasteryRecorder recorder;
    final now = DateTime(2026, 1, 1, 12, 0);

    Question buildQuestion() => Question(
          id: 'q1',
          text: 'Test?',
          type: QuestionType.singleChoice,
          subjectId: 'sub1',
          topicId: 't1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

    Future<Result<void>> record() => recorder.recordAttempt(
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          topicId: 't1',
          isCorrect: true,
          timeSpentMs: 5000,
          confidence: 4,
          userAnswer: 'answer',
          timestamp: now,
        );

    setUp(() {
      masteryGraph = _FakeMasteryGraphSvc();
      attemptRepo = _FakeAttemptRepo2();
      questionRepo = _FakeQuestionRepo2();
      recorder = MasteryRecorder(
        masteryGraphService: masteryGraph,
        srEngine: SpacedRepetitionEngine(),
        attemptRepo: attemptRepo,
        questionRepo: questionRepo,
      );
    });

    test(
        'a throwing mastery write leaves SM-2 unchanged and a retry advances it exactly once',
        () async {
      await questionRepo.save('q1', buildQuestion());
      masteryGraph.shouldThrow = true;

      final first = await record();

      expect(first.isFailure, isTrue);
      expect(first.masteryOutcome, MasteryRecordOutcome.retryableFailure);
      expect(attemptRepo.attempts, isEmpty);
      final afterThrow = await questionRepo.get('q1');
      expect(afterThrow.data?.nextReview, isNull);
      expect(afterThrow.data?.srDataJson, isNull);

      masteryGraph.shouldThrow = false;
      final retry = await record();

      expect(retry.isSuccess, isTrue, reason: retry.error);
      expect(attemptRepo.attempts, hasLength(1));
      final saved = await questionRepo.get('q1');
      // Exactly one SM-2 step: the first correct interval is one day. A
      // second advance would already be the 6-day repetition.
      expect(saved.data?.nextReview, now.add(const Duration(days: 1)));
      final srData = QuestionSRData.fromJson(
        jsonDecode(saved.data!.srDataJson!) as Map<String, dynamic>,
      );
      expect(srData.reviewLog, hasLength(1));
    });

    test('a failed mastery write is reported as retryable, not partial',
        () async {
      await questionRepo.save('q1', buildQuestion());
      masteryGraph.shouldFail = true;

      final result = await record();

      expect(result.isFailure, isTrue);
      expect(result.masteryOutcome, MasteryRecordOutcome.retryableFailure);
      expect(MasteryRecordErrorCode.tryParse(result.error), isNull);
      expect(attemptRepo.attempts, isEmpty);
      expect((await questionRepo.get('q1')).data?.nextReview, isNull);
    });

    test(
        'an attempt write failure after the mastery commit is partial and never success',
        () async {
      await questionRepo.save('q1', buildQuestion());
      attemptRepo.shouldFailCreate = true;

      final result = await record();

      expect(result.isSuccess, isFalse);
      expect(result.masteryOutcome, MasteryRecordOutcome.partialNonRetryable);
      expect(
        MasteryRecordErrorCode.tryParse(result.error),
        MasteryRecordErrorCode.partialWriteNonRetryable,
      );
      expect(masteryGraph.recordAttemptCallCount, 1);
      expect(attemptRepo.attempts, isEmpty);
      expect((await questionRepo.get('q1')).data?.nextReview, isNull);
    });
  });

  group('MasteryRecorder - variant family concept mastery (#2100)', () {
    late _SharedQuestionMasteryRepo qmsRepo;
    late _SharedTopicMasteryRepo topicRepo;
    late _FakeQuestionRepo2 questionRepo;
    late _FakeAttemptRepo2 attemptRepo;
    late MasteryRecorder recorder;

    Question familyQuestion(String id, DateTime createdAt) => Question(
          id: id,
          text: 'Variant $id?',
          type: QuestionType.singleChoice,
          subjectId: 'sub1',
          topicId: 't1',
          variantGroupId: 'g1',
          createdAt: createdAt,
          updatedAt: createdAt,
        );

    setUp(() {
      qmsRepo = _SharedQuestionMasteryRepo();
      topicRepo = _SharedTopicMasteryRepo();
      questionRepo = _FakeQuestionRepo2();
      attemptRepo = _FakeAttemptRepo2();
      recorder = MasteryRecorder(
        masteryGraphService: MasteryGraphService(
          masteryStateRepo: topicRepo,
          questionMasteryRepo: qmsRepo,
        ),
        srEngine: SpacedRepetitionEngine(),
        attemptRepo: attemptRepo,
        questionRepo: questionRepo,
      );
    });

    Future<void> seedFamily() async {
      await questionRepo.save(
          'base', familyQuestion('base', DateTime(2026, 1, 1)));
      await questionRepo.save('v1', familyQuestion('v1', DateTime(2026, 1, 2)));
      await questionRepo.save('v2', familyQuestion('v2', DateTime(2026, 1, 3)));
    }

    Future<Result<void>> answer(
      String questionId, {
      bool isCorrect = true,
    }) =>
        recorder.recordAttempt(
          studentId: 's1',
          questionId: questionId,
          subjectId: 'sub1',
          topicId: 't1',
          isCorrect: isCorrect,
          timeSpentMs: 5000,
          confidence: 4,
          userAnswer: 'answer',
          timestamp: DateTime(2026, 1, 10),
        );

    test('mastering all variants marks the concept mastered on the base question',
        () async {
      await seedFamily();
      // The base was only ever answered wrong; the variants were passed.
      qmsRepo.store['s1_base'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'base',
        incorrectCount: 2,
        lastAttempt: DateTime(2026, 1, 5),
      );
      qmsRepo.store['s1_v1'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v1',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.8,
      );
      qmsRepo.store['s1_v2'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v2',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.8,
      );

      final result = await answer('v2');

      expect(result.isSuccess, isTrue, reason: result.error);
      final base = qmsRepo.store['s1_base']!;
      expect(base.masteryLevel, greaterThan(0.0));
      expect(base.reviewUrgency, 0.0);
    });

    test('a partially attempted family stays unmastered', () async {
      await seedFamily();
      qmsRepo.store['s1_v1'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v1',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.8,
      );

      final result = await answer('v1');

      expect(result.isSuccess, isTrue, reason: result.error);
      // Only one distinct variant demonstrated: the base is never marked.
      expect(qmsRepo.store['s1_base'], isNull);
    });

    test(
        'variant misses lower the base boost instead of keeping a historical maximum (#3315)',
        () async {
      await seedFamily();
      // The base earned a modest mastery from its own attempts: one correct,
      // two incorrect. That direct history is legitimate and must survive.
      qmsRepo.store['s1_base'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'base',
        correctCount: 1,
        incorrectCount: 2,
        lastAttempt: DateTime(2026, 1, 5),
      );
      qmsRepo.store['s1_v1'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v1',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.8,
      );
      qmsRepo.store['s1_v2'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v2',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.8,
      );

      await answer('v2');
      final promoted = qmsRepo.store['s1_base']!;
      expect(promoted.reviewUrgency, 0.0);
      final direct =
          promoted.directMasteryLevel(now: DateTime(2026, 1, 10));
      expect(promoted.masteryLevel, greaterThan(direct));

      // Later misses collapse the family's current mastery evidence.
      qmsRepo.store['s1_v1'] = qmsRepo.store['s1_v1']!
          .copyWith(masteryLevel: 0.05, incorrectCount: 6);
      qmsRepo.store['s1_v2'] = qmsRepo.store['s1_v2']!
          .copyWith(masteryLevel: 0.05, incorrectCount: 6);

      await answer('v1', isCorrect: false);

      final recovered = qmsRepo.store['s1_base']!;
      // The boost tracks current family evidence instead of the maximum ever
      // seen, and never dips below the base's own direct history.
      expect(recovered.masteryLevel, closeTo(direct, 1e-9));
      expect(recovered.masteryLevel, lessThan(promoted.masteryLevel));
      // Review priority is no longer suppressed by a stale promotion.
      expect(recovered.reviewUrgency, greaterThan(0.0));
    });

    test(
        'a family that loses concept status drops the boost and restores review priority',
        () async {
      await seedFamily();
      // The base itself has never passed, so the family threshold rests on
      // the two variants.
      qmsRepo.store['s1_base'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'base',
        incorrectCount: 2,
        lastAttempt: DateTime(2026, 1, 5),
      );
      qmsRepo.store['s1_v1'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v1',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.8,
      );
      qmsRepo.store['s1_v2'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v2',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.8,
      );

      await answer('v2');
      expect(qmsRepo.store['s1_base']!.reviewUrgency, 0.0);

      // The second demonstrated variant's record disappears, so the family no
      // longer meets the concept threshold.
      qmsRepo.store.remove('s1_v2');

      await answer('v1');

      final base = qmsRepo.store['s1_base']!;
      expect(
        base.masteryLevel,
        closeTo(base.directMasteryLevel(now: DateTime(2026, 1, 10)), 1e-9),
      );
      expect(base.reviewUrgency, greaterThan(0.0));
    });

    test('promotion never lowers a base that already exceeds the family',
        () async {
      await seedFamily();
      qmsRepo.store['s1_base'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'base',
        correctCount: 5,
        currentStreak: 5,
        lastAttempt: DateTime(2026, 1, 9),
      );
      qmsRepo.store['s1_v1'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v1',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.1,
      );
      qmsRepo.store['s1_v2'] = QuestionMasteryState(
        studentId: 's1',
        questionId: 'v2',
        correctCount: 1,
        lastAttempt: DateTime(2026, 1, 5),
        masteryLevel: 0.1,
      );

      await answer('v2');

      final base = qmsRepo.store['s1_base']!;
      expect(
        base.masteryLevel,
        greaterThanOrEqualTo(
          base.directMasteryLevel(now: DateTime(2026, 1, 10)),
        ),
      );
    });
  });
}

class _FakeLlmAnswerEvaluator extends LlmAnswerEvaluator {
  EvaluationResult? nextResult;
  bool shouldFail = false;
  int graphCallCount = 0;
  int textCallCount = 0;
  String? lastTextAnswer;

  _FakeLlmAnswerEvaluator()
      : super(
          llmClient: UnavailableMultimodalLlmClient(),
          transcriptionService: UnavailableTranscriptionService(),
          messages: ValidationMessagesForEvaluator.english,
        );

  @override
  Future<Result<EvaluationResult>> evaluateTextAnswer({
    required String question,
    required String answer,
    required Markscheme markscheme,
    List<String> options = const [],
    String kind = 'written answer',
  }) async {
    textCallCount++;
    lastTextAnswer = answer;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }

  @override
  Future<Result<EvaluationResult>> evaluateGraphDrawing(
    String drawingBase64,
    Markscheme? markscheme, {
    String? questionText,
  }) async {
    graphCallCount++;
    if (shouldFail) return Result.failure('eval failed');
    return Result.success(nextResult ??
        const EvaluationResult(isCorrect: true, score: 1.0, feedback: 'ok'));
  }

  @override
  Future<Result<EvaluationResult>> evaluateFileUpload(
    String fileData,
    Markscheme? markscheme, {
    String? mediaType,
    String? questionText,
  }) async {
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
  bool shouldThrow = false;
  int recordAttemptCallCount = 0;
  int recordQuestionAttemptCallCount = 0;
  bool? lastIsCorrect;
  String? lastQuestionId;
  DateTime? lastSm2NextReview;
  DateTime? lastNow;

  _FakeMasteryGraphSvc({super.questionMasteryRepo});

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
    DateTime? sm2NextReview,
    DateTime? now,
  }) async {
    recordAttemptCallCount++;
    lastIsCorrect = isCorrect;
    lastQuestionId = questionId;
    lastSm2NextReview = sm2NextReview;
    lastNow = now;
    if (shouldThrow) throw StateError('mastery write exploded');
    if (shouldFail) return Result.failure('Mastery graph failure');
    return Result.success(null);
  }
}

/// Capturing question-mastery repo fake: records the last state passed to
/// [updateQuestionMasteryState] so manual-review tests can assert that no
/// question-mastery mutation was persisted (#863).
class _FakeQMasteryRepo extends QuestionMasteryStateRepository {
  QuestionMasteryState? lastUpdatedState;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> updateQuestionMasteryState(
    QuestionMasteryState state,
  ) async {
    lastUpdatedState = state;
    return Result.success(null);
  }
}

class _FakeSrEngine extends SpacedRepetitionEngine {
  int scheduleReviewCallCount = 0;

  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
    Duration? minInterval,
    Duration? maxInterval,
    double? minEaseFactor,
  }) {
    scheduleReviewCallCount++;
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
  Future<Result<void>> delete(String key) async {
    attempts.removeWhere((a) => a.id == key);
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    if (shouldFailCreate) return Result.failure('Attempt write failed');
    attempts.add(attempt);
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
  Future<Result<List<Question>>> getByVariantGroupId(String groupId) async {
    return Result.success(
      _questions.values.where((q) => q.variantGroupId == groupId).toList(),
    );
  }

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

/// Stateful in-memory QMS repo shared between the real
/// [MasteryGraphService] and assertions, mirroring the Hive repo's
/// create-on-first-get behaviour.
class _SharedQuestionMasteryRepo extends QuestionMasteryStateRepository {
  final Map<String, QuestionMasteryState> store = {};
  bool shouldFailUpdate = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(
    String studentId,
    String questionId,
  ) async {
    final key = '${studentId}_$questionId';
    final existing = store[key];
    if (existing != null) return Result.success(existing);
    final created = QuestionMasteryState.initial(
      studentId: studentId,
      questionId: questionId,
      now: DateTime.now(),
    );
    store[key] = created;
    return Result.success(created);
  }

  @override
  Future<Result<void>> updateQuestionMasteryState(
    QuestionMasteryState state,
  ) async {
    if (shouldFailUpdate) return Result.failure('QM update failed');
    store['${state.studentId}_${state.questionId}'] = state;
    return Result.success(null);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAllForStudent(
    String studentId,
  ) async {
    return Result.success(
      store.values.where((s) => s.studentId == studentId).toList(),
    );
  }
}

/// Stateful in-memory topic mastery repo shared with the real
/// [MasteryGraphService].
class _SharedTopicMasteryRepo extends MasteryStateRepository {
  final Map<String, MasteryState> store = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<MasteryState>> getMasteryState(
    String studentId,
    String topicId, {
    String? subjectId,
  }) async {
    final key = '${studentId}_$topicId';
    final existing = store[key];
    if (existing != null) return Result.success(existing);
    final created = MasteryState.initial(
      studentId: studentId,
      topicId: topicId,
      subjectId: subjectId ?? '',
    );
    store[key] = created;
    return Result.success(created);
  }

  @override
  Future<Result<void>> updateMasteryState(MasteryState state) async {
    store['${state.studentId}_${state.topicId}'] = state;
    return Result.success(null);
  }
}
