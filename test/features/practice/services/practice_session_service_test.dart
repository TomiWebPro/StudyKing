import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/practice/services/practice_session_service.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import '../../../helpers/fakes.dart';

class _FakeSessionRepository extends SessionRepository {
  final List<Session> sessions = [];
  bool saveCalled = false;
  bool shouldThrowOnSave = false;
  bool shouldThrowOnGetAll = false;

  @override
  @override
  Future<Result<void>> save(String key, Session session) async {
    if (shouldThrowOnSave) return Result.failure('Session save error');
    // Mirror the real repository's put-by-key semantics: one row per id.
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    saveCalled = true;
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    if (shouldThrowOnGetAll) return Result.failure('Session getAll error');
    return Result.success(sessions);
  }
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  final List<_UpdateCall> updateCalls = [];
  bool shouldThrow = false;

  _FakeSpacedRepetitionService()
      : super(
          questionRepo: _FakeQuestionRepo(),
          attemptRepo: _FakeAttemptRepo(),
        );

  @override
  Future<Result<void>> updateNextReviewDate(
      String questionId, double masteryLevel) async {
    if (shouldThrow) return Result.failure('SR service error');
    updateCalls.add(_UpdateCall(questionId, masteryLevel));
    return Result.success(null);
  }
}

class _FakeQuestionRepo extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success([]);

  @override
  Future<Result<Question?>> get(String key) async => Result.success(null);

  @override
  Future<Result<void>> save(String key, Question value) async =>
      Result.success(null);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);
}

class _FakeAttemptRepo extends AttemptRepository {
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
}

class _UpdateCall {
  final String questionId;
  final double masteryLevel;
  _UpdateCall(this.questionId, this.masteryLevel);
}

class _FakeClock implements Clock {
  DateTime _now;
  _FakeClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration duration) {
    _now = _now.add(duration);
  }
}

void main() {
  group('PracticeSessionService', () {
    late _FakeSessionRepository sessionRepo;
    late _FakeSpacedRepetitionService srService;
    late PracticeSessionService service;

    setUp(() {
      sessionRepo = _FakeSessionRepository();
      srService = _FakeSpacedRepetitionService();
      service = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        subjectId: 'subj-1',
      );
    });

    group('timer', () {
      test('startTimer starts periodic timer', () {
        service.startTimer();
        expect(service.elapsedNotifier.value, Duration.zero);
        service.cancelTimer();
      });

      test('cancelTimer cancels active timer', () {
        fakeAsync((async) {
          final clock = _FakeClock(DateTime(2026, 1, 1, 10));
          final svc = PracticeSessionService(
            sessionRepo: sessionRepo,
            srService: srService,
            studentIdService: FakeStudentIdService(),
            clock: clock,
            subjectId: 'subj-1',
          );
          svc.startTimer();
          clock.advance(const Duration(seconds: 2));
          async.elapse(const Duration(seconds: 2));
          expect(svc.elapsedNotifier.value, const Duration(seconds: 2));

          svc.cancelTimer();
          clock.advance(const Duration(seconds: 5));
          async.elapse(const Duration(seconds: 5));

          expect(
            svc.elapsedNotifier.value,
            const Duration(seconds: 2),
            reason: 'a cancelled timer must stop updating elapsed time',
          );
          svc.dispose();
        });
      });
    });

    test('sessionStartTime follows the injected clock', () {
      final start = DateTime(2026, 1, 1, 10);
      final clock = _FakeClock(start);
      final session = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        clock: clock,
        subjectId: 'subj-1',
      );
      addTearDown(session.dispose);

      expect(session.sessionStartTime, start);
      clock.advance(const Duration(minutes: 2));
      session.startTimer();
      expect(session.sessionStartTime, clock.now());
    });

    test('elapsedNotifier updates after timer ticks', () {
      final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
      final svc = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        clock: clock,
        subjectId: 'subj-1',
      );
      fakeAsync((async) {
        svc.startTimer();
        clock.advance(const Duration(milliseconds: 1100));
        async.elapse(const Duration(milliseconds: 1100));
        expect(svc.elapsedNotifier.value.inSeconds, greaterThanOrEqualTo(1));
        svc.cancelTimer();
      });
    });

    group('updateNextReview', () {
      test('records correct answer with mastery 0.8', () async {
        await service.updateNextReview('q1', true);

        expect(srService.updateCalls, hasLength(1));
        expect(srService.updateCalls[0].questionId, 'q1');
        expect(srService.updateCalls[0].masteryLevel, 0.8);
      });

      test('records incorrect answer with mastery 0.2', () async {
        await service.updateNextReview('q1', false);

        expect(srService.updateCalls, hasLength(1));
        expect(srService.updateCalls[0].masteryLevel, 0.2);
      });

      test('handles errors gracefully when SR service fails', () async {
        srService.shouldThrow = true;
        final result = await service.updateNextReview('q1', true);
        expect(result.error, 'SR service error');
        expect(srService.updateCalls, isEmpty);
      });
    });

    group('autoSaveSession', () {
      test('saves session with correct data', () async {
        await service.autoSaveSession(
          questionsAnswered: 10,
          correctAnswers: 7,
        );

        expect(sessionRepo.saveCalled, isTrue);
        expect(sessionRepo.sessions, hasLength(1));
        final saved = sessionRepo.sessions.first;
        expect(saved.subjectId, 'subj-1');
        expect(saved.questionsAnswered, 10);
        expect(saved.correctAnswers, 7);
        expect(saved.type, SessionType.practice);
      });

      test('persists the ended session as completed, not planned', () async {
        await service.autoSaveSession(
          questionsAnswered: 2,
          correctAnswers: 1,
        );

        final saved = sessionRepo.sessions.single;
        expect(saved.completed, isTrue);
        expect(saved.status, SessionStatus.completed);
        expect(saved.endTime, isNotNull);
      });

      test('generates unique session IDs', () async {
        await service.autoSaveSession(
          questionsAnswered: 5,
          correctAnswers: 3,
        );
        await service.autoSaveSession(
          questionsAnswered: 5,
          correctAnswers: 3,
        );

        expect(sessionRepo.sessions, hasLength(2));
        expect(sessionRepo.sessions[0].id, isNot(sessionRepo.sessions[1].id));
      });

      test('propagates failure when session save returns Result.failure',
          () async {
        sessionRepo.shouldThrowOnSave = true;
        final result = await service.autoSaveSession(
          questionsAnswered: 10,
          correctAnswers: 7,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, 'Session save error');
        expect(sessionRepo.saveCalled, isFalse);
      });

      test('aborts without persisting when student identity is unavailable (#2208)',
          () async {
        final idService = FakeStudentIdService()..setShouldFail(true);
        // An existing draft for this study period: the failed save must leave
        // it untouched, not merely leave the box empty.
        final draft = Session(
          id: 'draft-1',
          studentId: '',
          startTime: DateTime(2026, 1, 1, 10),
          status: SessionStatus.inProgress,
          questionsAnswered: 1,
        );
        sessionRepo.sessions.add(draft);
        final serviceWithFailingId = PracticeSessionService(
          sessionRepo: sessionRepo,
          srService: srService,
          studentIdService: idService,
          subjectId: 'subj-1',
        );

        final result = await serviceWithFailingId.autoSaveSession(
          questionsAnswered: 3,
          correctAnswers: 2,
          sessionId: draft.id,
        );

        expect(result.isFailure, isTrue,
            reason: 'the failure must be surfaced, not swallowed');
        expect(sessionRepo.saveCalled, isFalse,
            reason: 'no session may be persisted under an empty owner');
        expect(sessionRepo.sessions, hasLength(1));
        final unchanged = sessionRepo.sessions.single;
        expect(unchanged.id, draft.id);
        expect(unchanged.status, SessionStatus.inProgress);
        expect(unchanged.studentId, isEmpty);
        expect(unchanged.questionsAnswered, 1);

        // Identity restored: retrying with the same key replaces the draft
        // with exactly one completed row owned by the real student (#3482).
        idService.setShouldFail(false);
        final retry = await serviceWithFailingId.autoSaveSession(
          questionsAnswered: 3,
          correctAnswers: 2,
          sessionId: draft.id,
        );

        expect(retry.isSuccess, isTrue);
        expect(sessionRepo.sessions, hasLength(1));
        final saved = sessionRepo.sessions.single;
        expect(saved.id, draft.id);
        expect(saved.status, SessionStatus.completed);
        expect(saved.completed, isTrue);
        expect(saved.studentId, 'test-student');
        expect(saved.questionsAnswered, 3);
      });
    });

    test('startTimer cancels previous timer and resets elapsed', () {
      final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
      final svc = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        clock: clock,
        subjectId: 'subj-1',
      );
      fakeAsync((async) {
        svc.startTimer();
        clock.advance(const Duration(milliseconds: 1100));
        async.elapse(const Duration(milliseconds: 1100));
        expect(svc.elapsedNotifier.value.inSeconds, greaterThanOrEqualTo(1));

        svc.startTimer();
        expect(svc.elapsedNotifier.value, Duration.zero);

        clock.advance(const Duration(milliseconds: 500));
        async.elapse(const Duration(milliseconds: 500));
        expect(svc.elapsedNotifier.value.inSeconds, greaterThanOrEqualTo(0));
        svc.dispose();
      });
    });

    group('dispose', () {
      test('stops the timer from updating elapsed', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = PracticeSessionService(
          sessionRepo: sessionRepo,
          srService: srService,
          studentIdService: FakeStudentIdService(),
          clock: clock,
          subjectId: 'subj-1',
        );
        fakeAsync((async) {
          svc.startTimer();
          clock.advance(const Duration(milliseconds: 1100));
          async.elapse(const Duration(milliseconds: 1100));
          expect(svc.elapsedNotifier.value.inSeconds, greaterThanOrEqualTo(1));

          svc.dispose();
          final valueAfterDispose = svc.elapsedNotifier.value;

          clock.advance(const Duration(milliseconds: 500));
          async.elapse(const Duration(milliseconds: 500));
          expect(svc.elapsedNotifier.value, equals(valueAfterDispose));
        });
      });

      test('can be called without an active timer', () {
        expect(() => service.dispose(), returnsNormally);
      });

      test('dispose is idempotent on cancelTimer', () {
        service.dispose();
        expect(() => service.cancelTimer(), returnsNormally);
      });
    });

    group('pause/resume lifecycle (#2451)', () {
      test('background time is not saved as practice study time', () async {
        // Same scenario in focus, practice and tutor (#2451):
        // 5 active + 30 background + 5 active = 10 study minutes.
        final clock = _FakeClock(DateTime(2026, 1, 1, 10));
        final repo = _FakeSessionRepository();
        final svc = PracticeSessionService(
          sessionRepo: repo,
          srService: srService,
          studentIdService: FakeStudentIdService(),
          clock: clock,
          subjectId: 'subj-1',
        );
        svc.startTimer();

        clock.advance(const Duration(minutes: 5));
        expect(svc.elapsed, const Duration(minutes: 5));

        // App leaves the foreground: the screen pauses the timer.
        svc.pauseTimer();
        clock.advance(const Duration(minutes: 30));
        expect(
          svc.elapsed,
          const Duration(minutes: 5),
          reason: 'suspended app time must never count as practice time',
        );

        // App returns: resume and study five more minutes.
        svc.resumeTimer();
        clock.advance(const Duration(minutes: 5));

        await svc.autoSaveSession(questionsAnswered: 1, correctAnswers: 1);
        expect(
          repo.sessions.single.actualDurationMs,
          const Duration(minutes: 10).inMilliseconds,
        );
        svc.dispose();
      });
    });

    group('custom clock', () {
      test('sessionStartTime reflects custom clock time', () {
        final clock = _FakeClock(DateTime(2024, 6, 15, 10, 0, 0));
        final customService = PracticeSessionService(
          sessionRepo: sessionRepo,
          srService: srService,
          studentIdService: FakeStudentIdService(),
          clock: clock,
          subjectId: 'subj-1',
        );
        customService.startTimer();
        expect(
          customService.sessionStartTime,
          DateTime(2024, 6, 15, 10, 0, 0),
        );
        customService.dispose();
      });

      test('autoSaveSession uses custom clock for duration', () async {
        final clock = _FakeClock(DateTime(2024, 6, 15, 10, 0, 0));
        final repo = _FakeSessionRepository();
        final customService = PracticeSessionService(
          sessionRepo: repo,
          srService: srService,
          studentIdService: FakeStudentIdService(),
          clock: clock,
          subjectId: 'subj-1',
        );
        customService.startTimer();
        clock.advance(const Duration(minutes: 5));

        await customService.autoSaveSession(
          questionsAnswered: 10,
          correctAnswers: 7,
        );

        expect(repo.sessions, hasLength(1));
        expect(repo.sessions.first.correctAnswers, 7);
        customService.dispose();
      });
    });
  });

  group('PracticeSessionService - coverage gaps', () {
    test('updateNextReview handles exception gracefully', () async {
      final sessionRepo = _FakeSessionRepo();
      final srService = _FakeSrService();
      final clock = _CoverageFakeClock(DateTime(2026, 5, 16));
      srService.shouldThrow = true;

      final service = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        clock: clock,
        subjectId: 'sub1',
      );

      final result = await service.updateNextReview('q1', true);

      // The SR failure is reported, not thrown out of the service.
      expect(result.isFailure, isTrue);
      expect(result.error, contains('SR error'));
      service.dispose();
    });

    test('dispose with active timer and no timer is safe', () async {
      final sessionRepo = _FakeSessionRepo();
      final srService = _FakeSrService();
      final clock = _CoverageFakeClock(DateTime(2026, 5, 16));

      final service1 = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        clock: clock,
        subjectId: 'sub1',
      );
      service1.startTimer();
      service1.dispose();

      final service2 = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        clock: clock,
        subjectId: 'sub1',
      );
      service2.dispose();
    });

    test('autoSaveSession handles exception gracefully', () async {
      final sessionRepo = _FakeSessionRepo();
      final srService = _FakeSrService();
      final clock = _CoverageFakeClock(DateTime(2026, 5, 16));

      sessionRepo.shouldThrow = true;

      final service = PracticeSessionService(
        sessionRepo: sessionRepo,
        srService: srService,
        studentIdService: FakeStudentIdService(),
        clock: clock,
        subjectId: 'sub1',
      );

      final result = await service.autoSaveSession(
        questionsAnswered: 5,
        correctAnswers: 3,
      );

      // The save failure is reported instead of throwing, and no partial
      // session is left behind.
      expect(result.isFailure, isTrue);
      expect(sessionRepo.sessions, isEmpty);
      service.dispose();
    });
  });
}

class _FakeSessionRepo extends SessionRepository {
  final List<Session> sessions = [];
  bool shouldThrow = false;

  @override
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

class _FakeSrService extends SpacedRepetitionService {
  bool shouldThrow = false;

  _FakeSrService()
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  @override
  Future<Result<void>> updateNextReviewDate(
      String questionId, double masteryLevel) async {
    if (shouldThrow) return Result.failure('SR error');
    return Result.success(null);
  }
}

class _CoverageFakeClock implements Clock {
  final DateTime fixedNow;

  _CoverageFakeClock(this.fixedNow);

  @override
  DateTime now() => fixedNow;
}
