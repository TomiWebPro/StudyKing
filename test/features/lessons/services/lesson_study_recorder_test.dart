import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/services/lesson_study_recorder.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/utils/study_utils.dart';

class _FixedClock implements Clock {
  final DateTime value;
  _FixedClock(this.value);

  @override
  DateTime now() => value;
}

class _FakeSessionRepository extends SessionRepository {
  final List<Session> saved = [];
  bool failSave = false;

  @override
  Future<Result<void>> save(String key, Session item) async {
    if (failSave) return Result.failure('hive write failed');
    saved.add(item);
    return Result.success(null);
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  final List<Map<String, dynamic>> attempts = [];
  bool fail = false;

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String topicId,
    required String questionId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
    DateTime? sm2NextReview,
    DateTime? now,
  }) async {
    if (fail) return Result.failure('mastery write failed');
    attempts.add({
      'studentId': studentId,
      'topicId': topicId,
      'subjectId': subjectId,
      'questionId': questionId,
      'isCorrect': isCorrect,
      'confidence': confidence,
      'timeSpentMs': timeSpentMs,
    });
    return Result.success(null);
  }
}

class _FakePlanOrchestrator extends PlanAdherenceOrchestrator {
  final List<Map<String, dynamic>> activities = [];
  bool fail = false;

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async {
    if (fail) return Result.failure('adherence write failed');
    activities.add({
      'studentId': studentId,
      'actualMinutes': actualMinutes,
      'actualQuestions': actualQuestions,
    });
    return Result.success(null);
  }
}

Lesson _lesson({String id = 'l1'}) => Lesson(
      id: id,
      subjectId: 's1',
      title: 'Algebra',
      topicId: 't1',
      blocks: [
        LessonBlock(
          id: 'b1',
          subjectId: 's1',
          lessonId: id,
          type: LessonBlockType.quiz,
          content: 'What is 2+2?',
        ),
      ],
      generatedBy: GeneratedBy.manual,
      createdAt: DateTime(2026, 1, 1),
    );

void main() {
  final now = DateTime(2026, 6, 1, 10, 30);

  late _FakeSessionRepository sessionRepo;
  late _FakeMasteryGraphService masteryService;
  late _FakePlanOrchestrator planOrchestrator;
  late LessonStudyRecorder recorder;

  setUp(() {
    sessionRepo = _FakeSessionRepository();
    masteryService = _FakeMasteryGraphService();
    planOrchestrator = _FakePlanOrchestrator();
    recorder = LessonStudyRecorder(
      sessionRepository: sessionRepo,
      masteryService: masteryService,
      planOrchestrator: planOrchestrator,
      clock: _FixedClock(now),
    );
  });

  group('LessonStudyRecorder', () {
    test('records one completed lesson session with minutes and answer counts',
        () async {
      final result = await recorder.recordStudy(
        studentId: 'st1',
        lesson: _lesson(),
        subjectId: 's1',
        elapsed: const Duration(minutes: 12, seconds: 30),
        outcomes: const [
          LessonStudyOutcome(blockId: 'b1', isCorrect: true),
          LessonStudyOutcome(blockId: 'b2', isCorrect: false),
        ],
      );

      expect(result.isSuccess, isTrue);
      expect(sessionRepo.saved, hasLength(1));
      final session = sessionRepo.saved.single;
      expect(session.studentId, 'st1');
      expect(session.type, SessionType.tutoring);
      expect(session.completed, isTrue);
      expect(session.status, SessionStatus.completed);
      expect(session.lessonIds, ['l1']);
      expect(session.sourceId, 'l1');
      expect(session.topicId, 't1');
      expect(session.subjectId, 's1');
      expect(session.actualDurationMs, 750000);
      expect(session.questionsAnswered, 2);
      expect(session.correctAnswers, 1);
      expect(session.endTime, now);
      expect(session.startTime, now.subtract(const Duration(minutes: 12, seconds: 30)));
    });

    test('feeds graded answers to mastery with lesson-scoped question ids and '
        'skips ungraded ones', () async {
      final result = await recorder.recordStudy(
        studentId: 'st1',
        lesson: _lesson(),
        subjectId: null,
        elapsed: const Duration(minutes: 2),
        outcomes: const [
          LessonStudyOutcome(blockId: 'b1', isCorrect: true),
          LessonStudyOutcome(blockId: 'b2', isCorrect: null),
          LessonStudyOutcome(blockId: 'b3', isCorrect: false),
        ],
      );

      expect(result.isSuccess, isTrue);
      expect(masteryService.attempts, hasLength(2));
      expect(masteryService.attempts[0]['questionId'], 'lesson_l1_b1');
      expect(masteryService.attempts[0]['isCorrect'], isTrue);
      expect(masteryService.attempts[1]['questionId'], 'lesson_l1_b3');
      expect(masteryService.attempts[1]['isCorrect'], isFalse);
      // Ungraded answers still count as answered questions for the session.
      expect(sessionRepo.saved.single.questionsAnswered, 3);
      expect(sessionRepo.saved.single.correctAnswers, 1);
      // Subject falls back to the lesson's own subject when none is passed.
      expect(masteryService.attempts[0]['subjectId'], 's1');
      // Elapsed time is split across the answered blocks.
      expect(masteryService.attempts[0]['timeSpentMs'], 40000);
    });

    test('records plan activity for the studied minutes', () async {
      final result = await recorder.recordStudy(
        studentId: 'st1',
        lesson: _lesson(),
        subjectId: 's1',
        elapsed: const Duration(minutes: 7),
        outcomes: const [],
      );

      expect(result.isSuccess, isTrue);
      expect(planOrchestrator.activities, hasLength(1));
      expect(planOrchestrator.activities.single['studentId'], 'st1');
      expect(planOrchestrator.activities.single['actualMinutes'], 7);
      expect(planOrchestrator.activities.single['actualQuestions'], 0);
    });

    test('returns the session save failure and records no mastery', () async {
      sessionRepo.failSave = true;

      final result = await recorder.recordStudy(
        studentId: 'st1',
        lesson: _lesson(),
        subjectId: 's1',
        elapsed: const Duration(minutes: 5),
        outcomes: const [LessonStudyOutcome(blockId: 'b1', isCorrect: true)],
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'hive write failed');
      expect(masteryService.attempts, isEmpty);
      expect(planOrchestrator.activities, isEmpty);
    });

    test('keeps the session when mastery or plan activity fails', () async {
      masteryService.fail = true;
      planOrchestrator.fail = true;

      final result = await recorder.recordStudy(
        studentId: 'st1',
        lesson: _lesson(),
        subjectId: 's1',
        elapsed: const Duration(minutes: 5),
        outcomes: const [LessonStudyOutcome(blockId: 'b1', isCorrect: true)],
      );

      expect(result.isSuccess, isTrue);
      expect(sessionRepo.saved, hasLength(1));
    });

    test('rejects an empty student id instead of writing an orphan session',
        () async {
      final result = await recorder.recordStudy(
        studentId: '  ',
        lesson: _lesson(),
        subjectId: 's1',
        elapsed: const Duration(minutes: 5),
        outcomes: const [],
      );

      expect(result.isFailure, isTrue);
      expect(sessionRepo.saved, isEmpty);
    });

    test('does nothing when no time elapsed and nothing was answered', () async {
      final result = await recorder.recordStudy(
        studentId: 'st1',
        lesson: _lesson(),
        subjectId: 's1',
        elapsed: Duration.zero,
        outcomes: const [],
      );

      expect(result.isSuccess, isTrue);
      expect(sessionRepo.saved, isEmpty);
      expect(masteryService.attempts, isEmpty);
      expect(planOrchestrator.activities, isEmpty);
    });
  });
}
