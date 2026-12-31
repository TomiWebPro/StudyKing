import 'dart:async';
import 'package:studyking/core/utils/study_utils.dart';
import 'dart:convert';
import 'dart:io';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import '../../../helpers/fakes.dart';
import 'package:studyking/core/utils/clock.dart';

Question _q({
  required String id,
  required String text,
  QuestionType type = QuestionType.singleChoice,
  String markschemeText = 'A',
  String topicId = 'topic-a',
  String? topic,
  List<String> options = const [],
  String? explanation,
  int difficulty = 1,
}) {
  final now = DateTime.utc(2024, 1, 1);
  return Question(
    id: id,
    text: text,
    type: type,
    difficulty: difficulty,
    subjectId: 'subject-a',
    topicId: topicId,
    topic: topic,
    markscheme: Markscheme(
      questionId: id,
      correctAnswer: markschemeText,
      explanation: explanation,
    ),
    options: options,
    createdAt: now,
    updatedAt: now,
    explanation: explanation,
  );
}

class _FakeLlmAnswerEvaluator extends LlmAnswerEvaluator {
  EvaluationResult? nextResult;
  bool shouldFail = false;
  int graphCallCount = 0;
  int textCallCount = 0;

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

/// A result whose serialization fails, standing in for a failed report write.
class _UnwritableResult extends ExamQuestionResult {
  _UnwritableResult()
      : super(
          question: Question(
            id: 'q',
            text: 'q',
            type: QuestionType.typedAnswer,
            subjectId: 'sub1',
            topicId: 't',
            createdAt: DateTime(2024),
            updatedAt: DateTime(2024),
          ),
          userAnswer: 'a',
          isCorrect: true,
          timeSpentMs: 1,
        );

  @override
  Map<String, dynamic> toJson() => throw StateError('write failed');
}

void main() {
  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('exam_service_test_').path;
    Hive.init(hivePath);
    Hive.registerAdapter(SessionAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    if (hivePath.isNotEmpty) {
      Directory(hivePath).deleteSync(recursive: true);
    }
  });

  group('ExamResult', () {
    group('accuracy', () {
      test('returns 1.0 when all correct', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: true, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: true, timeSpentMs: 100),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.accuracy, 1.0);
      });

      test('returns 0.0 when all incorrect', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: false, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: false, timeSpentMs: 100),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.accuracy, 0.0);
      });

      test('returns 0.5 when half correct', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: true, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: false, timeSpentMs: 100),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.accuracy, 0.5);
      });

      test('excludes skipped from denominator', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 3, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: true, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: false, timeSpentMs: 0, wasSkipped: true),
            ExamQuestionResult(question: _q(id: 'q3', text: 'Q'), isCorrect: false, timeSpentMs: 100),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.accuracy, 0.5);
      });

      test('returns 0.0 when no non-skipped questions', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: false, timeSpentMs: 0, wasSkipped: true),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.accuracy, 0.0);
      });

      test('returns 0.0 when questionResults is empty', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 0, subjectId: 's'),
          questionResults: [],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.accuracy, 0.0);
      });
    });

    group('topicBreakdown', () {
      test('groups results by topic', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 4, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q', topicId: 't1'), isCorrect: true, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q', topicId: 't1'), isCorrect: false, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q3', text: 'Q', topicId: 't2'), isCorrect: true, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q4', text: 'Q', topicId: 't2'), isCorrect: true, timeSpentMs: 100),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.topicBreakdown['t1'], 0.5);
        expect(result.topicBreakdown['t2'], 1.0);
      });

      test('excludes skipped from topic breakdown', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q', topicId: 't1'), isCorrect: true, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q', topicId: 't1'), isCorrect: false, timeSpentMs: 0, wasSkipped: true),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.topicBreakdown['t1'], 1.0);
      });

      test('returns empty map for empty results', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 0, subjectId: 's'),
          questionResults: [],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.topicBreakdown, isEmpty);
      });

      test('uses the human-readable topic name when available', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(
              question: _q(id: 'q1', text: 'Q', topicId: 't1', topic: 'Algebra'),
              isCorrect: true,
              timeSpentMs: 100,
            ),
            ExamQuestionResult(
              question: _q(id: 'q2', text: 'Q', topicId: 't2', topic: 'Geometry'),
              isCorrect: false,
              timeSpentMs: 100,
            ),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.topicBreakdown.keys, containsAll(['Algebra', 'Geometry']));
        expect(result.topicBreakdown.containsKey('t1'), isFalse);
        expect(result.topicBreakdown['Algebra'], 1.0);
        expect(result.topicBreakdown['Geometry'], 0.0);
      });

      test('falls back to the topic id when the name is missing or blank', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(
              question: _q(id: 'q1', text: 'Q', topicId: 't1'),
              isCorrect: true,
              timeSpentMs: 100,
            ),
            ExamQuestionResult(
              question: _q(id: 'q2', text: 'Q', topicId: 't2', topic: '   '),
              isCorrect: false,
              timeSpentMs: 100,
            ),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.topicBreakdown.keys, containsAll(['t1', 't2']));
      });
    });

    group('averageTimePerQuestionMs', () {
      test('calculates average correctly', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 3, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: true, timeSpentMs: 10000),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: true, timeSpentMs: 20000),
            ExamQuestionResult(question: _q(id: 'q3', text: 'Q'), isCorrect: true, timeSpentMs: 30000),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.averageTimePerQuestionMs, 20000);
      });

      test('returns 0.0 for empty results', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 0, subjectId: 's'),
          questionResults: [],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.averageTimePerQuestionMs, 0.0);
      });

      test('skipped questions do not lower the average', () {
        // 8 of 10 auto-submitted as skipped with 0 ms: the average must
        // still be the mean of the answered questions (15 s), not 3 s.
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 10, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: true, timeSpentMs: 10000),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: true, timeSpentMs: 20000),
            for (var i = 3; i <= 10; i++)
              ExamQuestionResult(
                question: _q(id: 'q$i', text: 'Q'),
                isCorrect: false,
                timeSpentMs: 0,
                wasSkipped: true,
              ),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.averageTimePerQuestionMs, 15000.0);
      });

      test('returns 0.0 when every question was skipped', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: false, timeSpentMs: 0, wasSkipped: true),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: false, timeSpentMs: 0, wasSkipped: true),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.averageTimePerQuestionMs, 0.0);
      });
    });

    group('counts', () {
      test('totalCorrect, totalIncorrect, totalSkipped', () {
        final result = ExamResult(
          config: const ExamConfig(durationMinutes: 30, questionCount: 3, subjectId: 's'),
          questionResults: [
            ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: true, timeSpentMs: 100),
            ExamQuestionResult(question: _q(id: 'q2', text: 'Q'), isCorrect: false, timeSpentMs: 0, wasSkipped: true),
            ExamQuestionResult(question: _q(id: 'q3', text: 'Q'), isCorrect: false, timeSpentMs: 100),
          ],
          startTime: DateTime.now(),
          endTime: DateTime.now(),
        );
        expect(result.totalCorrect, 1);
        expect(result.totalIncorrect, 1);
        expect(result.totalSkipped, 1);
      });
    });
  });

  group('ExamConfig', () {
    test('creates with required fields', () {
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 10,
        subjectId: 's1',
      );
      expect(config.durationMinutes, 30);
      expect(config.questionCount, 10);
      expect(config.subjectId, 's1');
      expect(config.topicIds, isNull);
      expect(config.easyCount, isNull);
    });

    test('creates with all optional fields', () {
      const config = ExamConfig(
        durationMinutes: 45,
        questionCount: 20,
        subjectId: 's1',
        easyCount: 5,
        mediumCount: 10,
        hardCount: 5,
        topicIds: ['t1', 't2'],
      );
      expect(config.easyCount, 5);
      expect(config.mediumCount, 10);
      expect(config.hardCount, 5);
      expect(config.topicIds, ['t1', 't2']);
    });
  });

  group('ExamSessionService.selectQuestions difficulty distribution', () {
    late ExamSessionService service;

    setUp(() {
      service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
      );
    });

    tearDown(() {
      service.dispose();
    });

    test('selects one question per band on the canonical 1–3 scale', () {
      final pool = [
        _q(id: 'easy', text: 'easy', difficulty: 1),
        _q(id: 'medium', text: 'medium', difficulty: 2),
        _q(id: 'hard', text: 'hard', difficulty: 3),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 3,
        subjectId: 'subject-a',
        easyCount: 1,
        mediumCount: 1,
        hardCount: 1,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      final difficulties = selected.map((q) => q.difficulty).toList()
        ..sort();
      expect(difficulties, [1, 2, 3]);
    });

    test('hard band is satisfiable (regression: hard used difficulty >= 4)',
        () {
      final pool = [
        _q(id: 'hard-a', text: 'hard a', difficulty: 3),
        _q(id: 'hard-b', text: 'hard b', difficulty: 3),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'subject-a',
        hardCount: 1,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      expect(selected, hasLength(1));
      expect(selected.single.difficulty, 3);
    });

    test('easy band does not leak medium questions', () {
      final pool = [
        _q(id: 'easy', text: 'easy', difficulty: 1),
        _q(id: 'medium', text: 'medium', difficulty: 2),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'subject-a',
        easyCount: 1,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      expect(selected, hasLength(1));
      expect(selected.single.difficulty, 1);
    });

    test('medium band does not return hard questions', () {
      final pool = [
        _q(id: 'medium', text: 'medium', difficulty: 2),
        _q(id: 'hard', text: 'hard', difficulty: 3),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'subject-a',
        mediumCount: 1,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      expect(selected, hasLength(1));
      expect(selected.single.difficulty, 2);
    });

    test('backfills from leftovers when a band has too few questions', () {
      final pool = [
        _q(id: 'easy-a', text: 'easy a', difficulty: 1),
        _q(id: 'easy-b', text: 'easy b', difficulty: 1),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 3,
        subjectId: 'subject-a',
        easyCount: 1,
        mediumCount: 1,
        hardCount: 1,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      // Only two easy questions exist; medium/hard bands are empty, so
      // the shortfall is backfilled from the remaining easy candidates.
      expect(selected, hasLength(2));
      expect(selected.every((q) => q.difficulty == 1), isTrue);
    });

    test('overflow quotas are scaled so no requested difficulty is dropped',
        () {
      final pool = [
        for (var i = 0; i < 5; i++)
          _q(id: 'easy-$i', text: 'easy $i', difficulty: 1),
        for (var i = 0; i < 5; i++)
          _q(id: 'medium-$i', text: 'medium $i', difficulty: 2),
        for (var i = 0; i < 5; i++)
          _q(id: 'hard-$i', text: 'hard $i', difficulty: 3),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 10,
        subjectId: 'subject-a',
        easyCount: 5,
        mediumCount: 5,
        hardCount: 5,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      expect(selected, hasLength(10));
      expect(selected.where((q) => q.difficulty == 1), isNotEmpty,
          reason: 'easy bucket must survive overflow scaling');
      expect(selected.where((q) => q.difficulty == 2), isNotEmpty,
          reason: 'medium bucket must survive overflow scaling');
      expect(selected.where((q) => q.difficulty == 3), isNotEmpty,
          reason: 'hard bucket must not be dropped by overflow truncation');
    });

    test('small requested buckets are not zeroed by proportional scaling',
        () {
      final pool = [
        for (var i = 0; i < 8; i++)
          _q(id: 'easy-$i', text: 'easy $i', difficulty: 1),
        _q(id: 'medium-a', text: 'medium a', difficulty: 2),
        _q(id: 'hard-a', text: 'hard a', difficulty: 3),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 5,
        subjectId: 'subject-a',
        easyCount: 8,
        mediumCount: 1,
        hardCount: 1,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      expect(selected, hasLength(5));
      expect(selected.where((q) => q.difficulty == 2), hasLength(1),
          reason: 'a single requested medium question must still be selected');
      expect(selected.where((q) => q.difficulty == 3), hasLength(1),
          reason: 'a single requested hard question must still be selected');
    });

    test('quotas that already fit the budget are honored exactly', () {
      final pool = [
        for (var i = 0; i < 2; i++)
          _q(id: 'easy-$i', text: 'easy $i', difficulty: 1),
        for (var i = 0; i < 3; i++)
          _q(id: 'medium-$i', text: 'medium $i', difficulty: 2),
        for (var i = 0; i < 2; i++)
          _q(id: 'hard-$i', text: 'hard $i', difficulty: 3),
      ];
      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 7,
        subjectId: 'subject-a',
        easyCount: 2,
        mediumCount: 3,
        hardCount: 2,
      );

      final selected = service.selectQuestions(pool: pool, config: config);
      expect(selected, hasLength(7));
      expect(selected.where((q) => q.difficulty == 1), hasLength(2));
      expect(selected.where((q) => q.difficulty == 2), hasLength(3));
      expect(selected.where((q) => q.difficulty == 3), hasLength(2));
    });
  });

  group('ExamQuestionResult', () {
    test('creates with required fields', () {
      final q = _q(id: 'q1', text: 'Test');
      final result = ExamQuestionResult(
        question: q,
        isCorrect: true,
        timeSpentMs: 5000,
      );
      expect(result.question, q);
      expect(result.isCorrect, isTrue);
      expect(result.timeSpentMs, 5000);
      expect(result.userAnswer, isNull);
      expect(result.wasSkipped, isFalse);
    });

    test('creates with all fields', () {
      final q = _q(id: 'q1', text: 'Test');
      final result = ExamQuestionResult(
        question: q,
        userAnswer: 'A',
        isCorrect: true,
        timeSpentMs: 5000,
        wasSkipped: false,
      );
      expect(result.userAnswer, 'A');
      expect(result.wasSkipped, isFalse);
    });

    test('creates with skipped flag', () {
      final q = _q(id: 'q1', text: 'Test');
      final result = ExamQuestionResult(
        question: q,
        isCorrect: false,
        timeSpentMs: 0,
        wasSkipped: true,
      );
      expect(result.wasSkipped, isTrue);
    });
  });

  group('ExamSessionService error-state', () {
    test('finishExam returns failure when session save fails', () async {
      final failingRepo = _FailingSessionRepository();
      final studentIdService = FakeStudentIdService();
      final service = ExamSessionService(
        sessionRepo: failingRepo,
        studentIdService: studentIdService,
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );

      final config = ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'sub1',
      );
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100,
          ),
        ],
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'Save failed');
      service.dispose();
    });

    test('failed save keeps the exam active with its timer running (#1352)',
        () async {
      final service = ExamSessionService(
        sessionRepo: _FailingSessionRepository(),
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
              question: _q(id: 'q1', text: 'Q'),
              isCorrect: true,
              timeSpentMs: 100),
        ],
      );

      expect(result.isFailure, isTrue);
      expect(service.isActive, isTrue);
      expect(service.examActiveNotifier.value, isTrue);
      expect(service.isTimeUp(), isFalse,
          reason: 'the countdown must still be running');
      service.dispose();
    });

    test('finishExam returns failure and persists nothing when student id read fails', () async {
      final repo = _FakeSessionRepo();
      final service = ExamSessionService(
        sessionRepo: repo,
        studentIdService: _FailingStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );

      const config = ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'sub1',
      );
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100,
          ),
        ],
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'student id unavailable');
      // The failed read must not persist a Session under an empty student id.
      expect(repo.sessions, isEmpty);
      // The save never happened, so the exam stays active like any failed
      // finish (#1352) and can be retried.
      expect(service.isActive, isTrue);
      service.dispose();
    });

    test('successful finish deactivates the exam', () async {
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');
      service.startExam(config);

      final result = await service.finishExam(config: config, questionResults: []);

      expect(result.isSuccess, isTrue);
      expect(service.isActive, isFalse);
      expect(service.examActiveNotifier.value, isFalse);
      service.dispose();
    });

    test('concurrent finishExam calls share one save (#1352)', () async {
      final repo = _BlockingSessionRepository();
      final service = ExamSessionService(
        sessionRepo: repo,
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');
      service.startExam(config);
      final questionResults = [
        ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100),
      ];

      final first = service.finishExam(
        config: config,
        questionResults: questionResults,
      );
      final second = service.finishExam(
        config: config,
        questionResults: questionResults,
      );
      repo.release();
      final finished = await Future.wait([first, second]);

      expect(finished.every((r) => r.isSuccess), isTrue);
      expect(repo.saveCalls, 1,
          reason: 'duplicate finish calls must share the in-flight save');
      service.dispose();
    });

    test('finishExam returns success when save succeeds', () async {
      final repo = _FakeSessionRepo();
      final studentIdService = FakeStudentIdService();
      final service = ExamSessionService(
        sessionRepo: repo,
        studentIdService: studentIdService,
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );

      final config = ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'sub1',
      );
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100,
          ),
        ],
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isA<ExamResult>());
      expect(result.data!.totalCorrect, 1);
      service.dispose();
    });

    test('finishExam excludes skipped questions from questionsAnswered', () async {
      final repo = _FakeSessionRepo();
      final service = ExamSessionService(
        sessionRepo: repo,
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );

      final config = ExamConfig(
        durationMinutes: 30,
        questionCount: 2,
        subjectId: 'sub1',
      );
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100,
          ),
          ExamQuestionResult(
            question: _q(id: 'q2', text: 'Q'),
            isCorrect: false,
            timeSpentMs: 0,
            wasSkipped: true,
          ),
        ],
      );
      expect(result.isSuccess, isTrue);
      expect(
        repo.sessions.single.questionsAnswered,
        1,
        reason: 'a skipped question was never answered and must not '
            'inflate the average-score denominator',
      );
      service.dispose();
    });

    test('isTimeUp returns true for fresh exam (initial Duration.zero)', () {
      final failingRepo = _FailingSessionRepository();
      final studentIdService = FakeStudentIdService();
      final service = ExamSessionService(
        sessionRepo: failingRepo,
        studentIdService: studentIdService,
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );
      expect(service.isTimeUp(), isTrue);
      service.dispose();
    });

    test('cancelExam clears state', () async {
      final repo = _FailingSessionRepository();
      final studentIdService = FakeStudentIdService();
      final service = ExamSessionService(
        sessionRepo: repo,
        studentIdService: studentIdService,
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );

      final config = ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'sub1',
      );
      service.startExam(config);
      expect(service.isActive, isTrue);

      service.cancelExam();
      expect(service.isActive, isFalse);
      service.dispose();
    });
  });


  group('ExamSessionService - coverage gaps', () {
  late ExamSessionService service;
  late _FakeSessionRepo sessionRepo;

  setUp(() {
    sessionRepo = _FakeSessionRepo();
    service = ExamSessionService(
      sessionRepo: sessionRepo,
      studentIdService: FakeStudentIdService(),
    );
  });

  tearDown(() {
    service.dispose();
  });

  group('isTimeUp', () {
    test('returns true when remaining is zero', () {
      final config = const ExamConfig(
        durationMinutes: 30,
        questionCount: 5,
        subjectId: 'sub1',
      );
      service.startExam(config);
      service.cancelExam();
      expect(service.isTimeUp(), isTrue);
    });

    test('returns false when time remains', () {
      final config = const ExamConfig(
        durationMinutes: 30,
        questionCount: 5,
        subjectId: 'sub1',
      );
      service.startExam(config);
      expect(service.isTimeUp(), isFalse);
      service.cancelExam();
    });
  });

  group('ExamSessionService lifecycle', () {
    test('finishExam with autoSubmitted sets correct tags', () async {
      final config = const ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'sub1',
      );
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
              question: _createQ(id: 'q1'),
              isCorrect: true,
              timeSpentMs: 1000),
        ],
        autoSubmitted: true,
      );

      expect(result.isSuccess, isTrue);
      expect(sessionRepo.sessions.first.tags.contains('auto_submit:true'),
          isTrue);
    });

    test('finishExam without autoSubmitted sets correct tags', () async {
      final config = const ExamConfig(
        durationMinutes: 30,
        questionCount: 1,
        subjectId: 'sub1',
      );
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
              question: _createQ(id: 'q1'),
              isCorrect: true,
              timeSpentMs: 1000),
        ],
      );

      expect(result.isSuccess, isTrue);
      expect(sessionRepo.sessions.first.tags.contains('auto_submit:false'),
          isTrue);
    });

    test('dispose cancels timer and disposes notifiers', () {
      fakeAsync((async) {
        final localService = ExamSessionService(
          sessionRepo: sessionRepo,
          studentIdService: FakeStudentIdService(),
        );
        const config = ExamConfig(
          durationMinutes: 30,
          questionCount: 5,
          subjectId: 'sub1',
        );
        localService.startExam(config);
        async.flushMicrotasks();

        localService.dispose();
        // Elapsing past the timer period would throw if dispose left the
        // periodic timer running against the disposed notifiers.
        async.elapse(const Duration(seconds: 5));

        // Disposed notifiers reject new listeners (ChangeNotifier contract;
        // Flutter 3.50 throws StateError from the disposed-state assert).
        expect(
          () => localService.timeRemainingNotifier.addListener(() {}),
          throwsStateError,
        );
        expect(
          () => localService.examActiveNotifier.addListener(() {}),
          throwsStateError,
        );
      });
    });

    test('ExamSessionService.dispose is safe to call once', () {
      final localService = ExamSessionService(
        sessionRepo: sessionRepo,
        studentIdService: FakeStudentIdService(),
      );
      localService.dispose();
    });
  });
  });

  group('ExamSessionService - rich answer evaluation', () {
    test('evaluateRichAnswer flags manual review when no evaluator configured', () async {
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
      );

      final result = await service.evaluateRichAnswer(
        QuestionType.graphDrawing,
        'data',
        Markscheme(questionId: 'q1', correctAnswer: 'y=x'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('evaluateRichAnswer delegates to evaluator when available', () async {
      final evaluator = _FakeLlmAnswerEvaluator();
      evaluator.nextResult = const EvaluationResult(
        isCorrect: true,
        score: 0.9,
        feedback: 'Correct',
      );
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        evaluator: evaluator,
      );

      final result = await service.evaluateRichAnswer(
        QuestionType.fileUpload,
        'file',
        Markscheme(questionId: 'q1', correctAnswer: 'answer'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.isCorrect, isTrue);
      expect(result.data!.needsManualReview, isFalse);
    });

    test('evaluateRichAnswer flags manual review when evaluator fails', () async {
      final evaluator = _FakeLlmAnswerEvaluator();
      evaluator.shouldFail = true;
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        evaluator: evaluator,
      );

      final result = await service.evaluateRichAnswer(
        QuestionType.audioRecording,
        'audio',
        Markscheme(questionId: 'q1', correctAnswer: 'spoken'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.needsManualReview, isTrue);
      expect(result.data!.isCorrect, isFalse);
    });

    test('evaluateRichAnswer returns failure for non-rich type', () async {
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
      );

      final result = await service.evaluateRichAnswer(
        QuestionType.typedAnswer,
        'answer',
        Markscheme(questionId: 'q1', correctAnswer: 'answer'),
      );

      expect(result.isFailure, isTrue);
    });

    test('evaluateRichAnswer routes graph text answers to the text evaluator (#3738)', () async {
      final evaluator = _FakeLlmAnswerEvaluator();
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        evaluator: evaluator,
      );

      final result = await service.evaluateRichAnswer(
        QuestionType.graphDrawing,
        'a line rising to the right',
        Markscheme(questionId: 'q1', correctAnswer: 'y=x'),
        questionText: 'Sketch y = x',
      );

      expect(result.isSuccess, isTrue);
      expect(evaluator.textCallCount, 1);
      expect(evaluator.graphCallCount, 0);
    });

    test('evaluateRichAnswer keeps graph image answers on the graph evaluator (#3738)', () async {
      final evaluator = _FakeLlmAnswerEvaluator();
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        evaluator: evaluator,
      );

      final result = await service.evaluateRichAnswer(
        QuestionType.graphDrawing,
        base64Encode([137, 80, 78, 71, 13, 10, 26, 10]),
        Markscheme(questionId: 'q1', correctAnswer: 'y=x'),
      );

      expect(result.isSuccess, isTrue);
      expect(evaluator.graphCallCount, 1);
      expect(evaluator.textCallCount, 0);
    });
  });

  group('ExamSessionService.getSavedExamResults', () {
    late FakeStudentIdService studentIdService;

    setUp(() {
      studentIdService = FakeStudentIdService();
    });

    Future<Box<dynamic>> freshExamResultsBox() async {
      final box = await Hive.openBox<dynamic>('exam_results');
      await box.clear();
      return box;
    }

    test('returns success with list (empty when no data)', () async {
      await freshExamResultsBox();
      final result = await ExamSessionService.getSavedExamResults(
        studentIdService: studentIdService,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isA<List<Map<String, dynamic>>>());
      expect(result.data, isEmpty);
    });

    test('returns failure when Hive box contains corrupted data', () async {
      final box = await freshExamResultsBox();
      await box.put('corrupt', 'not_a_map');
      final result = await ExamSessionService.getSavedExamResults(
        studentIdService: studentIdService,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, isNotNull);
      expect(result.data, isNull);
      await box.clear();
    });

    test('failure Result is distinguishable from empty success (not [] )', () async {
      final box = await freshExamResultsBox();
      await box.put('bad', 12345);
      final failureResult = await ExamSessionService.getSavedExamResults(
        studentIdService: studentIdService,
      );
      expect(failureResult.isFailure, isTrue);
      final successEmpty = Result.success(<Map<String, dynamic>>[]);
      expect(successEmpty.isSuccess, isTrue);
      expect(failureResult.isSuccess, isFalse);
      expect(successEmpty.isFailure, isFalse);
      await box.clear();
    });

    test('returns failure when the student id is unavailable', () async {
      final result = await ExamSessionService.getSavedExamResults(
        studentIdService: _UnavailableStudentIdService(),
      );
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('returns failure when the student id is empty', () async {
      // An empty id must never degrade into "no filter" and show every
      // profile's exams (#1498).
      await studentIdService.setStudentId('');
      final result = await ExamSessionService.getSavedExamResults(
        studentIdService: studentIdService,
      );
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('saved exam results are readable after reopening the Hive box', () async {
      // Earlier tests may have opened the box through HiveInitializer (with
      // the app cipher); start from a clean plaintext box so the round-trip
      // exercises exactly the restart deserialisation.
      if (Hive.isBoxOpen('exam_results')) {
        await Hive.box('exam_results').close();
      }
      await Hive.deleteBoxFromDisk('exam_results');
      var box = await Hive.openBox<dynamic>('exam_results');
      await box.put('exam_old', {
        'id': 'exam_old',
        'studentId': 'test-student',
        'result': {'startTime': '2026-06-01T10:00:00.000', 'accuracy': 50.0},
      });
      await box.put('exam_new', {
        'id': 'exam_new',
        'studentId': 'test-student',
        'result': {'startTime': '2026-07-01T10:00:00.000', 'accuracy': 80.0},
      });
      await box.put('exam_other_student', {
        'id': 'exam_other_student',
        'studentId': 'another-student',
        'result': {'startTime': '2026-08-01T10:00:00.000', 'accuracy': 90.0},
      });
      // Close and reopen so Hive deserialises the values from disk as
      // Map<dynamic, dynamic> - the shape that used to throw on cast and
      // made the history look empty after a restart.
      await box.close();
      box = await Hive.openBox<dynamic>('exam_results');

      final result = await ExamSessionService.getSavedExamResults(
        studentIdService: studentIdService,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(2));
      final saved = result.data!.first;
      expect(saved['result'], isA<Map<String, dynamic>>());
      expect(saved['result']['startTime'], '2026-07-01T10:00:00.000');
      expect(
        result.data!.map((e) => e['id']).toList(),
        ['exam_new', 'exam_old'],
        reason: 'newest exam first, another student excluded',
      );
      await box.clear();
    });

    test('lists only the current student exams (#2111)', () async {
      final box = await freshExamResultsBox();
      await box.put('exam_a', {
        'id': 'exam_a',
        'studentId': 'student-a',
        'result': <String, dynamic>{},
      });
      await box.put('exam_b', {
        'id': 'exam_b',
        'studentId': 'student-b',
        'result': <String, dynamic>{},
      });

      await studentIdService.setStudentId('student-a');
      final asA = await ExamSessionService.getSavedExamResults(
        studentIdService: studentIdService,
      );
      expect(asA.isSuccess, isTrue);
      expect(asA.data!.map((e) => e['id']).toList(), ['exam_a']);

      await studentIdService.setStudentId('student-b');
      final asB = await ExamSessionService.getSavedExamResults(
        studentIdService: studentIdService,
      );
      expect(asB.isSuccess, isTrue);
      expect(asB.data!.map((e) => e['id']).toList(), ['exam_b']);
      await box.clear();
    });

    group('legacy entries without a stored studentId', () {
      test('stay readable when their exam session has the current id',
          () async {
        final examBox = await freshExamResultsBox();
        await examBox.put('exam_legacy', {
          'id': 'exam_legacy',
          'result': {'startTime': '2026-07-01T10:00:00.000'},
        });
        final sessionsBox =
            await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        await sessionsBox.put(
          'exam_legacy',
          Session(
            id: 'exam_legacy',
            studentId: 'test-student',
            startTime: DateTime(2026, 7, 1, 10),
          ),
        );

        final result = await ExamSessionService.getSavedExamResults(
          studentIdService: studentIdService,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((e) => e['id']).toList(), ['exam_legacy']);
        await examBox.clear();
        await sessionsBox.clear();
      });

      test('are hidden when their exam session belongs to another student',
          () async {
        final examBox = await freshExamResultsBox();
        await examBox.put('exam_legacy', {
          'id': 'exam_legacy',
          'result': {'startTime': '2026-07-01T10:00:00.000'},
        });
        final sessionsBox =
            await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        await sessionsBox.put(
          'exam_legacy',
          Session(
            id: 'exam_legacy',
            studentId: 'another-student',
            startTime: DateTime(2026, 7, 1, 10),
          ),
        );

        final result = await ExamSessionService.getSavedExamResults(
          studentIdService: studentIdService,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
        await examBox.clear();
        await sessionsBox.clear();
      });

      test('are hidden when no session can attribute them', () async {
        final examBox = await freshExamResultsBox();
        await examBox.put('exam_orphan', {
          'id': 'exam_orphan',
          'result': {'startTime': '2026-07-01T10:00:00.000'},
        });

        final result = await ExamSessionService.getSavedExamResults(
          studentIdService: studentIdService,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
        await examBox.clear();
      });
    });

    test('finishExam persists the student id with the saved exam result',
        () async {
      final box = await freshExamResultsBox();
      await studentIdService.setStudentId('student-a');
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: studentIdService,
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );
      service.startExam(
        const ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1'),
      );

      final result = await service.finishExam(
        config: const ExamConfig(
          durationMinutes: 30,
          questionCount: 1,
          subjectId: 'sub1',
        ),
        questionResults: [
          ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100,
          ),
        ],
      );

      expect(result.isSuccess, isTrue);
      expect(box.values, hasLength(1));
      final saved = Map<String, dynamic>.from(box.values.single as Map);
      expect(saved['studentId'], 'student-a');
      await box.clear();
      service.dispose();
    });

    test('finishExam propagates the original session failure', () async {
      final failingRepo = _FailingSessionRepository();
      final service = ExamSessionService(
        sessionRepo: failingRepo,
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
      );
      service.startExam(const ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1'));
      final result = await service.finishExam(
        config: const ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1'),
        questionResults: [
          ExamQuestionResult(question: _q(id: 'q1', text: 'Q'), isCorrect: true, timeSpentMs: 100),
        ],
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'Save failed');
      service.dispose();
    });
  });

  group('ExamSessionService plan adherence', () {
    test('records exactly one adherence row after a successful finish',
        () async {
      final orchestrator = _RecordingPlanOrchestrator();
      final clock = _MutableClock(DateTime(2024, 6, 15, 12, 0));
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        clock: clock,
        planOrchestrator: orchestrator,
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 2, subjectId: 'sub1');
      service.startExam(config);
      clock.advance(const Duration(minutes: 7));

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100,
          ),
          // Skipped questions are not answered work: never counted.
          ExamQuestionResult(
            question: _q(id: 'q2', text: 'Q'),
            isCorrect: false,
            timeSpentMs: 0,
            wasSkipped: true,
          ),
        ],
      );

      expect(result.isSuccess, isTrue);
      expect(orchestrator.calls, hasLength(1));
      expect(orchestrator.calls.single.studentId, 'test-student');
      expect(orchestrator.calls.single.actualQuestions, 1);
      expect(orchestrator.calls.single.actualMinutes, 7);
      service.dispose();
    });

    test('clamps elapsed minutes to 1..480', () async {
      final orchestrator = _RecordingPlanOrchestrator();
      final clock = _MutableClock(DateTime(2024, 6, 15, 12, 0));
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        clock: clock,
        planOrchestrator: orchestrator,
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');

      // Under a minute -> 1, never 0.
      service.startExam(config);
      clock.advance(const Duration(seconds: 20));
      await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
              question: _q(id: 'q1', text: 'Q'),
              isCorrect: true,
              timeSpentMs: 100),
        ],
      );
      expect(orchestrator.calls.single.actualMinutes, 1);

      // Ten hours -> 480.
      service.startExam(config);
      clock.advance(const Duration(hours: 10));
      await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
              question: _q(id: 'q2', text: 'Q'),
              isCorrect: true,
              timeSpentMs: 100),
        ],
      );
      expect(orchestrator.calls[1].actualMinutes, 480);
      service.dispose();
    });

    test('does not record adherence when the session save fails', () async {
      final orchestrator = _RecordingPlanOrchestrator();
      final service = ExamSessionService(
        sessionRepo: _FailingSessionRepository(),
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
        planOrchestrator: orchestrator,
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
              question: _q(id: 'q1', text: 'Q'),
              isCorrect: true,
              timeSpentMs: 100),
        ],
      );

      expect(result.isFailure, isTrue);
      expect(orchestrator.calls, isEmpty);
      service.dispose();
    });

    test('a retried finish does not write a second adherence row', () async {
      final orchestrator = _RecordingPlanOrchestrator();
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
        planOrchestrator: orchestrator,
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');
      service.startExam(config);
      final results = [
        ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100),
      ];

      await service.finishExam(config: config, questionResults: results);
      await service.finishExam(config: config, questionResults: results);

      expect(orchestrator.calls, hasLength(1),
          reason: 'the same exam must never be counted twice');
      service.dispose();
    });

    test('the next exam records again (guard resets in startExam)', () async {
      final orchestrator = _RecordingPlanOrchestrator();
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
        planOrchestrator: orchestrator,
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');
      final results = [
        ExamQuestionResult(
            question: _q(id: 'q1', text: 'Q'),
            isCorrect: true,
            timeSpentMs: 100),
      ];

      service.startExam(config);
      await service.finishExam(config: config, questionResults: results);
      service.startExam(config);
      await service.finishExam(config: config, questionResults: results);

      expect(orchestrator.calls, hasLength(2));
      service.dispose();
    });

    test('an adherence failure does not fail the exam finish', () async {
      final orchestrator = _RecordingPlanOrchestrator(fail: true);
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)),
        planOrchestrator: orchestrator,
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');
      service.startExam(config);

      final result = await service.finishExam(
        config: config,
        questionResults: [
          ExamQuestionResult(
              question: _q(id: 'q1', text: 'Q'),
              isCorrect: true,
              timeSpentMs: 100),
        ],
      );

      expect(result.isSuccess, isTrue);
      expect(orchestrator.calls, hasLength(1));
      service.dispose();
    });
  });

  group('resumed exam start cap (#3707)', () {
    test('a draft older than the exam duration is capped to that duration',
        () async {
      final repo = _FakeSessionRepo();
      final now = DateTime(2024, 6, 15, 12, 0);
      final service = ExamSessionService(
        sessionRepo: repo,
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(now),
      );
      const config =
          ExamConfig(durationMinutes: 30, questionCount: 1, subjectId: 'sub1');

      service.startExam(
        config,
        startedAt: now.subtract(const Duration(days: 2)),
      );

      expect(
        service.examStartTime,
        now.subtract(const Duration(minutes: 30)),
        reason: 'days of downtime must not be credited to the countdown',
      );

      final result =
          await service.finishExam(config: config, questionResults: []);

      expect(result.isSuccess, isTrue);
      expect(repo.sessions, hasLength(1));
      expect(
        repo.sessions.single.actualDurationMs,
        const Duration(minutes: 30).inMilliseconds,
        reason: 'the saved session is bounded by the exam duration',
      );
      service.dispose();
    });

    test('a draft still inside the duration keeps its original start', () {
      final now = DateTime(2024, 6, 15, 12, 0);
      final service = ExamSessionService(
        sessionRepo: _FakeSessionRepo(),
        studentIdService: FakeStudentIdService(),
        clock: _FixedClock(now),
      );
      final startedAt = now.subtract(const Duration(minutes: 10));

      service.startExam(
        const ExamConfig(
            durationMinutes: 30, questionCount: 1, subjectId: 'sub1'),
        startedAt: startedAt,
      );

      expect(service.examStartTime, startedAt);
      service.dispose();
    });
  });

  test('a failed report write leaves no finished session row (#4153)',
      () async {
    final repo = _FakeSessionRepo();
    final service = ExamSessionService(
      sessionRepo: repo,
      studentIdService: FakeStudentIdService(),
    );
    addTearDown(service.dispose);
    const config =
        ExamConfig(durationMinutes: 5, questionCount: 1, subjectId: 'sub1');
    service.startExam(config);

    final result = await service.finishExam(
      config: config,
      questionResults: [_UnwritableResult()],
    );

    expect(result.isFailure, isTrue);
    expect((await repo.getAll()).data, isEmpty);
    service.cancelExam();
  });
}

class _UnavailableStudentIdService extends FakeStudentIdService {
  @override
  Result<String> getStudentId() => Result.failure('no student id');
}

class _MutableClock implements Clock {
  DateTime current;
  _MutableClock(this.current);
  void advance(Duration duration) => current = current.add(duration);
  @override
  DateTime now() => current;
}

class _RecordedActivity {
  final String studentId;
  final int actualMinutes;
  final int actualQuestions;
  const _RecordedActivity({
    required this.studentId,
    required this.actualMinutes,
    required this.actualQuestions,
  });
}

class _RecordingPlanOrchestrator extends PlanAdherenceOrchestrator {
  _RecordingPlanOrchestrator({this.fail = false})
      : super(
          adherenceRepository: null,
          planRepository: null,
          planService: null,
          masteryService: null,
          l10n: null,
        );

  final bool fail;
  final List<_RecordedActivity> calls = [];

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
    Set<AdherenceDimension>? reportedDimensions,
  }) async {
    calls.add(_RecordedActivity(
      studentId: studentId,
      actualMinutes: actualMinutes,
      actualQuestions: actualQuestions,
    ));
    return fail ? Result.failure('adherence failed') : Result.success(null);
  }
}

class _FailingSessionRepository extends SessionRepository {
  _FailingSessionRepository() : super(clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)));

  @override
  Future<Result<void>> save(String key, Session item) async {
    return Result.failure('Save failed');
  }

  @override
  Future<Result<Session?>> get(String key) async {
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.success([]);
  }
}

class _BlockingSessionRepository extends SessionRepository {
  _BlockingSessionRepository()
      : super(clock: _FixedClock(DateTime(2024, 6, 15, 12, 0)));

  final Completer<void> _gate = Completer<void>();
  int saveCalls = 0;

  void release() => _gate.complete();

  @override
  Future<Result<void>> save(String key, Session item) async {
    saveCalls++;
    await _gate.future;
    return Result.success(null);
  }
}

class _FixedClock implements Clock {
  final DateTime fixed;
  _FixedClock(this.fixed);
  @override
  DateTime now() => fixed;
}

class _FailingStudentIdService extends FakeStudentIdService {
  @override
  Result<String> getStudentId() => Result.failure('student id unavailable');
}

class _FakeSessionRepo extends SessionRepository {
  final List<Session> sessions = [];
  bool shouldThrow = false;

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (shouldThrow) return Result.failure('Save error');
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String id) async {
    final idx = sessions.indexWhere((s) => s.id == id);
    if (idx == -1) return Result.success(null);
    return Result.success(sessions[idx]);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.success(sessions);
  }
}

Question _createQ({
  String id = 'q1',
  String subjectId = 'sub1',
  String topicId = 't1',
  int difficulty = 1,
  String? srDataJson,
}) {
  return Question(
    id: id,
    text: 'Sample question?',
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: topicId,
    difficulty: difficulty,
    createdAt: DateTime(2026, 5, 12),
    updatedAt: DateTime(2026, 5, 12),
    srDataJson: srDataJson,
  );
}
