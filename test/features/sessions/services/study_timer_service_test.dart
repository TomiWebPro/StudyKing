import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_time.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';

class FakeSessionRepository extends SessionRepository {
  final Map<String, Session> _store = {};

  @override
  @override
  Future<Result<void>> save(String key, Session session) async {
    _store[session.id] = session;
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String id) async {
    return Result.success(_store[id]);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    final list = _store.values.toList()
      ..sort((a, b) => b.startTime.compareTo(a.startTime));
    return Result.success(list);
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.success(
        _store.values.where((s) => s.studentId == studentId).toList());
  }

  @override
  Future<Result<List<Session>>> getActive(String studentId) async {
    return Result.success(_store.values
        .where((s) => s.studentId == studentId && s.isActive)
        .toList());
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    final list = _store.values.where((s) =>
        s.startTime.isAfter(start.subtract(const Duration(seconds: 1))) &&
        s.startTime.isBefore(end)).toList();
    return Result.success(list);
  }

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    final todayResult = await getByDate(studentId, DateTime.now());
    final today = todayResult.data!;
    return Result.success(today.fold<int>(0, (sum, s) => sum + s.actualDurationMs));
  }

  @override
  Future<Result<int>> getWeeklyDurationMs({required String studentId, required SessionType? type}) async {
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    final week = _store.values
        .where((s) => s.startTime.isAfter(weekAgo))
        .toList();
    return Result.success(
      week.fold<int>(0, (sum, s) => sum + s.actualDurationMs),
    );
  }

  @override
  Future<Result<int>> getTodaySessionCount(String studentId) async {
    final todayResult = await getByDate(studentId, DateTime.now());
    final today = todayResult.data!;
    return Result.success(today.length);
  }

  @override
  Future<Result<int>> getTodayCompletedSessionCount(String studentId) async {
    final todayResult = await getByDate(studentId, DateTime.now());
    final today = todayResult.data!;
    return Result.success(today.where((s) => s.completed).length);
  }

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required String studentId, required SessionType? type}) async {
    final now = DateTime.now();
    final sessionsResult = await getByDate(studentId, now);
    final sessions = sessionsResult.data!;
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    final completed = sessions.where((s) => s.completed).length;
    return Result.success({
      'totalMs': totalMs,
      'totalSessions': sessions.length,
      'completedSessions': completed,
    });
  }
}

/// Mirrors the production [SessionRepository.getTodayStats]: the total folds
/// [creditedStudyDurationMs], so a running session's wall-clock elapsed time
/// (pauses included) is already inside `totalMs`.
class _CanonicalTodayStatsRepository extends FakeSessionRepository {
  _CanonicalTodayStatsRepository(this._clock);

  final Clock _clock;

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats(
      {required String studentId, required SessionType? type}) async {
    final now = _clock.now();
    final sessionsResult = await getByDate(studentId, now);
    final sessions = sessionsResult.data!;
    final totalMs = sessions.fold<int>(
        0, (sum, s) => sum + creditedStudyDurationMs(s, now));
    return Result.success({
      'totalMs': totalMs,
      'totalSessions': sessions.length,
      'completedSessions': sessions.where((s) => s.completed).length,
    });
  }
}

class TestableStudyTimerService extends StudyTimerService {
  int _dailyCapMinutes = 0;

  TestableStudyTimerService({required super.repository, super.studentIdService, super.fixedStudentId, super.clock});

  void setDailyCapMinutes(int value) => _dailyCapMinutes = value;

  @override
  Future<Result<int>> getDailyCapMinutes() async => Result.success(_dailyCapMinutes);
}

/// Counts activity refreshes so completion tests can assert the
/// lastActivityAt heartbeat without touching Hive.
class _CountingStudentIdService extends StudentIdService {
  int updateLastActivityCalls = 0;

  @override
  Future<void> updateLastActivity() async {
    updateLastActivityCalls++;
  }
}

/// A point in time [ago] before now, clamped to the current calendar
/// day. Fixtures that model "already studied today" must keep their
/// startTime within today, otherwise [FakeSessionRepository.getByDate]
/// drops them from today's stats when the suite runs shortly after
/// midnight (e.g. `now - 100 minutes` at 00:30 lands on yesterday).
DateTime _todayAgo(Duration ago) {
  final now = DateTime.now();
  final todayStart = DateTime(now.year, now.month, now.day);
  final candidate = now.subtract(ago);
  return candidate.isBefore(todayStart)
      ? todayStart.add(const Duration(seconds: 1))
      : candidate;
}

void main() {
  group('StudyTimerService', () {
    late FakeSessionRepository repository;
    late TestableStudyTimerService service;

    setUp(() async {
      repository = FakeSessionRepository();
      service = TestableStudyTimerService(
        repository: repository,
        fixedStudentId: 'student-1',
      );
    });

    tearDown(() async {
      await service.dispose();
    });

    group('initial state', () {
      test('has no active session', () {
        expect(service.hasActiveSession, isFalse);
        expect(service.currentSession, isNull);
        expect(service.elapsedMs, 0);
        expect(service.isPaused, isFalse);
      });

      test('repository getter returns injected repository', () {
        expect(service.repository, repository);
      });

      test('elapsedSeconds is 0 initially', () {
        expect(service.elapsedSeconds, 0);
      });
    });

    group('addOnChange', () {
      test('tells at once when the clock starts, rests, goes on and ends', () async {
        final seen = <String>[];
        void look() => seen.add(
          !service.hasActiveSession
              ? 'none'
              : service.isPaused
              ? 'rests'
              : 'runs',
        );
        service.addOnChange(look);
        await service.startSession(
          plannedDurationMinutes: 25,
          type: SessionType.focus,
          studentId: 'student-1',
        );
        expect(seen.last, 'runs');
        service.pauseSession();
        expect(seen.last, 'rests');
        service.resumeSession();
        expect(seen.last, 'runs');
        await service.cancelSession();
        expect(seen.last, 'none');

        service.removeOnChange(look);
        final told = seen.length;
        await service.startSession(
          plannedDurationMinutes: 25,
          type: SessionType.focus,
          studentId: 'student-1',
        );
        expect(seen, hasLength(told));
      });
    });

    group('startSession', () {
      test('creates and saves a new session of type focus', () async {
      final session = (await service.startSession(
        plannedDurationMinutes: 25,
        type: SessionType.focus,
        studentId: 'student-1',
        subjectId: 'subject-1',
        topicId: 'topic-1',
      )).data!;
        expect(session.type, SessionType.focus);
        expect(session.studentId, 'student-1');
        expect(session.subjectId, 'subject-1');
        expect(session.topicId, 'topic-1');
        expect(session.plannedDurationMinutes, 25);
        expect(session.startTime, isNotNull);
        expect(session.isActive, isTrue);
        expect(service.currentSession!.id, session.id);
        // Started marker for the stale-session sweep (#1029): the
        // persisted record must be inProgress, not the planned default.
        expect(session.status, SessionStatus.inProgress);
        final stored = (await repository.get(session.id)).data!;
        expect(stored.status, SessionStatus.inProgress);
      });

      test('creates and saves a new session of type practice', () async {
      final session = (await service.startSession(
        plannedDurationMinutes: 30,
        type: SessionType.practice,
        studentId: 'student-1',
      )).data!;
        expect(session.type, SessionType.practice);
        expect(service.currentSession!.type, SessionType.practice);
        expect(service.currentSession!.id, session.id);
      });

      test('creates and saves a new session of type tutoring', () async {
        final session = (await service.startSession(
          plannedDurationMinutes: 45,
          type: SessionType.tutoring,
          studentId: 'student-1',
        )).data!;
        expect(session.type, SessionType.tutoring);
        expect(service.currentSession!.type, SessionType.tutoring);
      });

      test('creates and saves a new session of type manual', () async {
        final session = (await service.startSession(
          plannedDurationMinutes: 10,
          type: SessionType.manual,
          studentId: 'student-1',
        )).data!;
        expect(session.type, SessionType.manual);
        expect(service.currentSession!.type, SessionType.manual);
      });

      test('cancels previous session when starting new one', () async {
        final first = (await service.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        final second = (await service.startSession(
          plannedDurationMinutes: 30,
        )).data!;
        expect(service.currentSession!.id, second.id);
        final storedFirstResult = await repository.get(first.id);
        expect(storedFirstResult.data!.completed, isFalse);
      });

      test('sets elapsedMs to 0 on start', () async {
        // elapsedMs is ActiveElapsed.elapsed (clock.now() - segmentStart):
        // on the real SystemClock a 1 ms scheduling delay between start and
        // this assert fails the exact zero (master CI flake, #3941). A pinned
        // clock keeps the assertion exact and deterministic.
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        expect(svc.elapsedMs, 0);
      });

      test('uses empty string for studentId when not provided', () async {
        final session = (await service.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        expect(session.studentId, '');
      });

      test('#855 started session is returned by getByStudent for its student', () async {
        final session = (await service.startSession(
          plannedDurationMinutes: 25,
          studentId: 'student-1',
        )).data!;
        expect(session.studentId, 'student-1');

        final byStudent = (await repository.getByStudent('student-1')).data!;
        expect(byStudent.map((s) => s.id), contains(session.id));

        // Stored under '' it would be invisible to per-student stats.
        final byEmpty = (await repository.getByStudent('')).data!;
        expect(byEmpty, isEmpty);
      });
    });

    group('pause and resume', () {
      test('pauseSession sets isPaused to true', () async {
        await service.startSession(plannedDurationMinutes: 25);
        service.pauseSession();
        expect(service.isPaused, isTrue);
      });

      test('pauseSession does nothing when no active session', () {
        service.pauseSession();
        expect(service.isPaused, isFalse);
      });

      test('resumeSession sets isPaused to false', () async {
        await service.startSession(plannedDurationMinutes: 25);
        service.pauseSession();
        service.resumeSession();
        expect(service.isPaused, isFalse);
      });

      test('resumeSession does nothing when no active session', () {
        service.resumeSession();
        expect(service.isPaused, isFalse);
      });

      test('pauseSession does not clear elapsedMs', () async {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        clock.advance(const Duration(seconds: 5));
        svc.pauseSession();
        // Pausing folds the running segment; it never resets the total.
        expect(svc.elapsedMs, 5000);
        clock.advance(const Duration(minutes: 2));
        expect(svc.elapsedMs, 5000); // suspended time is not study time
      });

      test('a user pause survives a lifecycle pause/resume', () async {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        clock.advance(const Duration(seconds: 5));
        svc.pauseSession();

        // Background and return.
        svc.pauseForLifecycle();
        clock.advance(const Duration(minutes: 2));
        svc.resumeFromLifecycle();

        // The student's pause is still in force and background time was
        // not counted (#204).
        expect(svc.isPaused, isTrue);
        expect(svc.elapsedMs, 5000);

        // Only the student resuming continues the measurement.
        svc.resumeSession();
        clock.advance(const Duration(seconds: 1));
        expect(svc.elapsedMs, 6000);
      });

      test('a lifecycle pause alone resumes when the app returns', () async {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        clock.advance(const Duration(seconds: 1));
        svc.pauseForLifecycle();
        clock.advance(const Duration(minutes: 1));
        expect(svc.elapsedMs, 1000);
        expect(svc.isPaused, isTrue);

        svc.resumeFromLifecycle();
        expect(svc.isPaused, isFalse);
        clock.advance(const Duration(seconds: 1));
        expect(svc.elapsedMs, 2000); // no wall-clock gap added
      });

      test('resumeFromLifecycle without a lifecycle pause keeps a user pause',
          () async {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        clock.advance(const Duration(seconds: 5));
        svc.pauseSession();
        svc.resumeFromLifecycle(); // stray resumed event
        expect(svc.isPaused, isTrue);
        expect(svc.elapsedMs, 5000);
      });

      test('pauseSession persists the studied time to the row (#1884)', () async {
        // Deterministic clock: with the real clock, the running segment
        // folded by reconcileElapsedMs/pauseSession adds real milliseconds,
        // so the stored value was 60000+elapsed and the test failed when
        // isolated (gate-3). The #1370 sibling below uses the same pattern.
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        final started =
            (await svc.startSession(plannedDurationMinutes: 25)).data!;
        svc.reconcileElapsedMs(60000);

        svc.pauseSession();
        // The paused-row save is queued behind the service's persist chain.
        await Future<void>.delayed(Duration.zero);

        final stored = await repository.get(started.id);
        expect(stored.data!.actualDurationMs, 60000,
            reason: 'a paused row must carry its studied time so the '
                'wall-clock pause gap never counts as study time');
        expect(svc.isPaused, isTrue);
      });
    });

    group('restore after restart (#3483)', () {
      test('returns the newest running focus session', () async {
        final now = DateTime.now();
        final rows = [
          Session(
            id: 'focus-old',
            studentId: 'student-1',
            type: SessionType.focus,
            startTime: now.subtract(const Duration(hours: 2)),
            plannedDurationMinutes: 25,
            status: SessionStatus.inProgress,
          ),
          Session(
            id: 'focus-new',
            studentId: 'student-1',
            type: SessionType.focus,
            startTime: now.subtract(const Duration(minutes: 10)),
            plannedDurationMinutes: 25,
            status: SessionStatus.inProgress,
          ),
          // A booked lesson is isActive too, but never started: it must be
          // left to the missed-lessons workflow, not adopted.
          Session(
            id: 'booked',
            studentId: 'student-1',
            type: SessionType.focus,
            startTime: now.add(const Duration(hours: 1)),
            plannedDurationMinutes: 45,
            status: SessionStatus.planned,
          ),
          // A running lesson belongs to the tutor, not the focus timer.
          Session(
            id: 'lesson',
            studentId: 'student-1',
            type: SessionType.tutoring,
            startTime: now.subtract(const Duration(minutes: 5)),
            plannedDurationMinutes: 60,
            status: SessionStatus.inProgress,
          ),
          Session(
            id: 'other-student',
            studentId: 'student-2',
            type: SessionType.focus,
            startTime: now.subtract(const Duration(minutes: 1)),
            plannedDurationMinutes: 25,
            status: SessionStatus.inProgress,
          ),
        ];
        for (final row in rows) {
          await repository.save(row.id, row);
        }
        final svc = StudyTimerService(
            repository: repository, fixedStudentId: 'student-1');

        final result = await svc.getRestorableSession();

        expect(result.isSuccess, isTrue);
        expect(result.data?.id, 'focus-new');
        await svc.dispose();
      });

      test('getRestorableSession is null without a running focus session', () async {
        final svc = StudyTimerService(
            repository: repository, fixedStudentId: 'student-1');
        expect((await svc.getRestorableSession()).data, isNull);
        await svc.dispose();
      });

      test('adoptSession reconciles the elapsed time from startTime', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(
            repository: repository, clock: clock, fixedStudentId: 'student-1');
        fakeAsync((async) {
          final killed = Session(
            id: 'killed',
            studentId: 'student-1',
            type: SessionType.focus,
            startTime: clock.now().subtract(const Duration(minutes: 5)),
            plannedDurationMinutes: 25,
            status: SessionStatus.inProgress,
          );
          unawaited(svc.adoptSession(killed));
          async.flushMicrotasks();

          expect(svc.hasActiveSession, isTrue);
          expect(svc.currentSession?.id, 'killed');
          expect(svc.elapsedMs, const Duration(minutes: 5).inMilliseconds);
          expect(svc.isPaused, isFalse);
          unawaited(svc.dispose());
        });
      });

      test('adoptSession caps at the planned duration and stays paused', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(
            repository: repository, clock: clock, fixedStudentId: 'student-1');
        fakeAsync((async) {
          final killed = Session(
            id: 'killed-long',
            studentId: 'student-1',
            type: SessionType.focus,
            startTime: clock.now().subtract(const Duration(hours: 2)),
            plannedDurationMinutes: 25,
            status: SessionStatus.inProgress,
          );
          unawaited(svc.adoptSession(killed));
          async.flushMicrotasks();

          expect(svc.elapsedMs, const Duration(minutes: 25).inMilliseconds);
          // At the cap the timer would have stopped: a tick must not
          // auto-complete behind the student's back.
          expect(svc.isPaused, isTrue);
          unawaited(svc.dispose());
        });
      });

      test('adoptSession keeps a legacy row running under the max timer cap', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(
            repository: repository, clock: clock, fixedStudentId: 'student-1');
        fakeAsync((async) {
          final killed = Session(
            id: 'killed-legacy',
            studentId: 'student-1',
            type: SessionType.focus,
            startTime: clock.now().subtract(const Duration(minutes: 40)),
            status: SessionStatus.inProgress,
          );
          unawaited(svc.adoptSession(killed));
          async.flushMicrotasks();

          // No planned duration: the canonical cap is the max timer
          // duration, so 40 minutes are still a running session.
          expect(svc.elapsedMs, const Duration(minutes: 40).inMilliseconds);
          expect(svc.isPaused, isFalse);
          unawaited(svc.dispose());
        });
      });

      test('adoptSession refuses to clobber a live session', () async {
        await service.startSession(plannedDurationMinutes: 25);
        final row = Session(
          id: 'other',
          studentId: 'student-1',
          type: SessionType.focus,
          startTime: DateTime.now().subtract(const Duration(minutes: 5)),
          plannedDurationMinutes: 25,
          status: SessionStatus.inProgress,
        );

        final result = await service.adoptSession(row);

        expect(result.isFailure, isTrue);
        expect(service.currentSession?.id, isNot('other'));
      });

      test('completing an adopted session persists the reconciled credit once', () async {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(
            repository: repository, clock: clock, fixedStudentId: 'student-1');
        final killed = Session(
          id: 'killed-credit',
          studentId: 'student-1',
          type: SessionType.focus,
          startTime: clock.now().subtract(const Duration(minutes: 5)),
          plannedDurationMinutes: 25,
          status: SessionStatus.inProgress,
        );
        await repository.save(killed.id, killed);
        await svc.adoptSession(killed);

        final result = await svc.completeSession();

        expect(result.isSuccess, isTrue);
        final stored = (await repository.get('killed-credit')).data!;
        expect(stored.completed, isTrue);
        expect(stored.status, SessionStatus.completed);
        expect(stored.actualDurationMs, const Duration(minutes: 5).inMilliseconds);
        expect(svc.hasActiveSession, isFalse);
        await svc.dispose();
      });
    });

    group('completeSession', () {
      test('returns failure when no active session', () async {
        final result = await service.completeSession();
        expect(result.isFailure, isTrue);
        expect(result.error, 'No_active_session');
      });

      test('completes the active session', () async {
        await service.startSession(
          plannedDurationMinutes: 25,
          studentId: 'student-1',
        );
        final result = await service.completeSession();
        expect(result.isSuccess, true);
        final completed = result.data!;
        expect(completed.completed, isTrue);
        expect(completed.status, SessionStatus.completed);
        expect(completed.endTime, isNotNull);
        expect(service.hasActiveSession, isFalse);
        expect(service.currentSession, isNull);
      });

      test('saves completed session to repository', () async {
        await service.startSession(
          plannedDurationMinutes: 25,
          studentId: 'student-1',
        );
        final result = await service.completeSession();
        expect(result.isSuccess, true);
        final completed = result.data!;
        final storedResult = await repository.get(completed.id);
        expect(storedResult.data, isNotNull);
        expect(storedResult.data!.completed, isTrue);
      });

      // #1370: a completed session must carry its real elapsed time, not 0,
      // or today-stats and the summary card under-count study time.
      test('records the elapsed time as actualDurationMs on completion', () async {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        await svc.startSession(
          plannedDurationMinutes: 25,
          studentId: 'student-1',
        );
        svc.reconcileElapsedMs(120000);
        final result = await svc.completeSession();
        expect(result.isSuccess, true);
        expect(result.data!.actualDurationMs, 120000);
        final storedResult = await repository.get(result.data!.id);
        expect(storedResult.data!.actualDurationMs, 120000);
      });

      // #989: a background resume must never add the suspended gap again.
      // Master folds suspended time out at the lifecycle boundary
      // (ActiveElapsed pause/resume), so a resumed session that reaches its
      // plan saves exactly the plan - not the plan plus the suspended gap.
      test('background resume never adds the suspended gap (#989)', () {
        fakeAsync((async) {
          final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
          final svc = StudyTimerService(repository: repository, clock: clock);
          Session? completed;
          svc.addOnSessionComplete((s) => completed = s);

          unawaited(svc.startSession(
            plannedDurationMinutes: 25,
            studentId: 'student-1',
          ));
          async.flushMicrotasks();
          expect(svc.hasActiveSession, isTrue);

          // 20 of 25 minutes studied in the foreground.
          clock.advance(const Duration(minutes: 20));
          async.elapse(const Duration(minutes: 20));
          final beforeBackground = svc.elapsedMs;
          expect(
            beforeBackground,
            inInclusiveRange(20 * 60 * 1000, 20 * 60 * 1000 + 1000),
          );

          // 30 suspended minutes are not study time.
          svc.pauseForLifecycle();
          clock.advance(const Duration(minutes: 30));
          async.elapse(const Duration(minutes: 30));
          expect(svc.elapsedMs, beforeBackground);

          // Resume continues from the folded total: the remaining 5
          // minutes complete the session at its plan, never at 45+.
          svc.resumeFromLifecycle();
          clock.advance(const Duration(minutes: 5));
          async.elapse(const Duration(minutes: 5));
          async.flushMicrotasks();
          expect(completed, isNotNull);
          expect(completed!.actualDurationMs, 25 * 60 * 1000);

          unawaited(svc.dispose());
          async.flushMicrotasks();
        });
      });

      test('fires onSessionComplete callback', () async {
        Session? captured;
        service.addOnSessionComplete((session) {
          captured = session;
        });
        await service.startSession(plannedDurationMinutes: 25);
        final result = await service.completeSession();
        expect(result.isSuccess, true);
        final completed = result.data!;
        expect(captured, isNotNull);
        expect(captured!.id, completed.id);
      });

      test('completes with zero elapsedMs', () async {
        // A fake clock keeps this deterministic: ActiveElapsed measures from
        // DateTime.now(), so any real millisecond between the two awaits
        // would make the exact-zero assertion flaky (#204 gate-3).
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        final result = await svc.completeSession();
        expect(result.isSuccess, true);
        final completed = result.data!;
        expect(completed.actualDurationMs, 0);
        expect(completed.completed, isTrue);
      });

      test('resets state after completion', () async {
        await service.startSession(plannedDurationMinutes: 25);
        await service.completeSession();
        expect(service.hasActiveSession, isFalse);
        expect(service.currentSession, isNull);
        expect(service.elapsedMs, 0);
        expect(service.isPaused, isFalse);
      });

      test('refreshes lastActivityAt when a session completes', () async {
        final studentIdService = _CountingStudentIdService();
        final svc = TestableStudyTimerService(
          repository: repository,
          studentIdService: studentIdService,
        );
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        final result = await svc.completeSession();
        expect(result.isSuccess, isTrue);
        expect(studentIdService.updateLastActivityCalls, 1);
      });
      test('shows the session-complete notification with the elapsed minutes',
          () async {
        final fakeNotifications = _FakeNotificationService();
        final svc = StudyTimerService(
          repository: repository,
          notificationService: fakeNotifications,
        );
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        svc.reconcileElapsedMs(120000); // 2 minutes elapsed
        await svc.completeSession();
        expect(fakeNotifications.showSessionCompleteCalls, 1);
        expect(fakeNotifications.lastSessionCompleteMinutes, 2);
      });

      test('does not show the session-complete notification for sub-minute sessions',
          () async {
        final fakeNotifications = _FakeNotificationService();
        final svc = StudyTimerService(
          repository: repository,
          notificationService: fakeNotifications,
        );
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        svc.reconcileElapsedMs(30000); // 30 seconds elapsed
        await svc.completeSession();
        expect(fakeNotifications.showSessionCompleteCalls, 0);
      });

      test('does not show the session-complete notification when nothing elapsed',
          () async {
        final fakeNotifications = _FakeNotificationService();
        final svc = StudyTimerService(
          repository: repository,
          notificationService: fakeNotifications,
        );
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        await svc.completeSession();
        expect(fakeNotifications.showSessionCompleteCalls, 0);
      });
    });

    group('cancelSession', () {
      test('returns failure when no active session', () async {
        final result = await service.cancelSession();
        expect(result.isFailure, isTrue);
        expect(result.error, 'No_active_session');
      });

      test('cancels the active session', () async {
        await service.startSession(plannedDurationMinutes: 25);
        final result = await service.cancelSession();
        expect(result.isSuccess, true);
        final cancelled = result.data!;
        expect(cancelled.completed, isFalse);
        expect(cancelled.status, SessionStatus.cancelled);
        expect(cancelled.endTime, isNotNull);
        expect(service.hasActiveSession, isFalse);
      });

      test('cancels with zero elapsedMs', () async {
        // A stopped clock: with the real one a loaded machine can spend a
        // millisecond between start and cancel.
        service = TestableStudyTimerService(
          repository: repository,
          fixedStudentId: 'student-1',
          clock: _FakeClock(DateTime(2026, 1, 1, 10)),
        );
        await service.startSession(plannedDurationMinutes: 25);
        final result = await service.cancelSession();
        expect(result.isSuccess, true);
        expect(result.data!.actualDurationMs, 0);
      });

      test('resets state after cancellation', () async {
        await service.startSession(plannedDurationMinutes: 25);
        await service.cancelSession();
        expect(service.hasActiveSession, isFalse);
        expect(service.currentSession, isNull);
        expect(service.elapsedMs, 0);
        expect(service.isPaused, isFalse);
      });

      test('failed cancel save keeps the tick timer running (fake-async)', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final repo = _SaveFailingRepository();
        final svc = StudyTimerService(repository: repo, clock: clock);
        fakeAsync((async) {
          unawaited(svc.startSession(plannedDurationMinutes: 25));
          async.flushMicrotasks();
          final started = svc.currentSession!;

          // Advance the injected clock in step with the fake timer: each
          // fired tick measures exactly one second.
          for (var i = 0; i < 2; i++) {
            clock.advance(const Duration(seconds: 1));
            async.elapse(const Duration(seconds: 1));
          }
          expect(svc.elapsedMs, 2000);

          repo.failOnSave = true;
          unawaited(svc.cancelSession());
          async.flushMicrotasks();

          // The failed save restored the live session instead of leaving
          // an active-but-frozen one (#2569).
          expect(svc.currentSession!.id, started.id);
          expect(svc.currentSession!.status, SessionStatus.inProgress);
          expect(svc.currentSession!.endTime, isNull);
          expect(svc.elapsedMs, 2000);

          // The periodic timer was restarted: time keeps accruing.
          for (var i = 0; i < 3; i++) {
            clock.advance(const Duration(seconds: 1));
            async.elapse(const Duration(seconds: 1));
          }
          expect(svc.elapsedMs, 5000);

          // And a retry persists the full elapsed time.
          repo.failOnSave = false;
          unawaited(svc.cancelSession());
          async.flushMicrotasks();
          expect(repo._store[started.id]!.actualDurationMs, 5000);
          expect(svc.hasActiveSession, isFalse);

          unawaited(svc.dispose());
          async.flushMicrotasks();
        });
      });
    });

    group('reconcileElapsedMs', () {
      test('does nothing when no active session', () async {
        service.reconcileElapsedMs(5000);
        expect(service.elapsedMs, 0);
      });

      test('does nothing when session is paused', () async {
        await service.startSession(plannedDurationMinutes: 25);
        service.pauseSession();
        // Whatever ran before the pause is already credited, maybe 1 ms.
        final atPause = service.elapsedMs;
        service.reconcileElapsedMs(5000);
        expect(service.elapsedMs, atPause);
      });

      test('increments elapsedMs when active and not paused', () async {
        await service.startSession(plannedDurationMinutes: 25);
        service.reconcileElapsedMs(5000);
        // Credited time is never lost; the running segment can add sub-ms
        // clock drift on top.
        expect(service.elapsedMs, inInclusiveRange(5000, 5500));
      });

      test('auto-completes session when elapsed exceeds planned duration', () async {
        await service.startSession(
          plannedDurationMinutes: 1,
          studentId: 'student-1',
        );
        final sessionId = service.currentSession!.id;
        expect(service.hasActiveSession, isTrue);
        service.reconcileElapsedMs(120000);
        await Future<void>.delayed(Duration.zero);
        final storedResult = await repository.get(sessionId);
        expect(storedResult.data!.completed, isTrue);
      });

      test('background gap never credits beyond the planned duration (#1601)',
          () async {
        await service.startSession(
          plannedDurationMinutes: 25,
          studentId: 'student-1',
        );
        final sessionId = service.currentSession!.id;
        // 20 of 25 minutes elapsed before backgrounding.
        service.reconcileElapsedMs(20 * 60 * 1000);
        // Credited time is never lost; the running segment can add sub-ms
        // clock drift on top.
        expect(
          service.elapsedMs,
          inInclusiveRange(20 * 60 * 1000, 20 * 60 * 1000 + 5000),
        );
        // 30 more minutes pass in the background: only the remaining
        // 5 minutes may be credited, never the full 30 on top.
        service.reconcileElapsedMs(30 * 60 * 1000);
        expect(
          service.elapsedMs,
          inInclusiveRange(25 * 60 * 1000, 25 * 60 * 1000 + 5000),
        );
        await Future<void>.delayed(Duration.zero);
        final storedResult = await repository.get(sessionId);
        expect(storedResult.data!.completed, isTrue);
        expect(
          storedResult.data!.actualDurationMs,
          inInclusiveRange(25 * 60 * 1000, 25 * 60 * 1000 + 5000),
        );
      });

      test('records the full 30 s stall instead of clamping it to 5 s', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        fakeAsync((async) {
          unawaited(svc.startSession(plannedDurationMinutes: 25));
          async.flushMicrotasks();
          expect(svc.hasActiveSession, isTrue);

          // The event loop was blocked for 30 s: the periodic timer
          // delivers one late tick, not a burst of missed ones, and the
          // whole gap must be accounted (#1450).
          clock.advance(const Duration(seconds: 30));
          async.elapse(const Duration(seconds: 1));
          expect(svc.elapsedMs, 30000);

          unawaited(svc.dispose());
        });
      });

      test('a tick after a backwards clock jump never increases elapsed time',
          () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        fakeAsync((async) {
          unawaited(svc.startSession(plannedDurationMinutes: 25));
          async.flushMicrotasks();

          clock.advance(const Duration(seconds: 2));
          async.elapse(const Duration(seconds: 2));
          expect(svc.elapsedMs, 2000);

          // NTP/manual correction jumps the wall clock 10 s backwards.
          clock.advance(const Duration(seconds: -10));
          async.elapse(const Duration(seconds: 1));
          expect(svc.elapsedMs, 2000);

          unawaited(svc.dispose());
        });
      });

      test('a negative reconcile gap never reduces elapsed time', () async {
        // A stopped clock keeps the total exact: with the real clock the
        // running segment adds drift between start and the assertion
        // (observed 5016 ms), which made this test flaky.
        final svc = StudyTimerService(
          repository: repository,
          clock: _FakeClock(DateTime(2026, 1, 1, 10)),
        );
        addTearDown(svc.dispose);
        await svc.startSession(plannedDurationMinutes: 25);
        svc.reconcileElapsedMs(5000);
        svc.reconcileElapsedMs(-3000);
        expect(svc.elapsedMs, 5000);
      });

      test('reports completion when the boundary is reached', () async {
        await service.startSession(plannedDurationMinutes: 1);
        final result = service.reconcileElapsedMs(120000);
        expect(result.isSuccess, isTrue);
        expect(result.data, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(service.hasActiveSession, isFalse);
      });

      test('reports no completion below the planned duration', () async {
        await service.startSession(plannedDurationMinutes: 25);
        final result = service.reconcileElapsedMs(5000);
        expect(result.isSuccess, isTrue);
        expect(result.data, isFalse);
        expect(service.hasActiveSession, isTrue);
      });

      test('does not double-count a background gap on the next tick', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        fakeAsync((async) {
          unawaited(svc.startSession(plannedDurationMinutes: 25));
          async.flushMicrotasks();
          expect(svc.hasActiveSession, isTrue);

          // First tick: one second of true elapsed time.
          clock.advance(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
          expect(svc.elapsedMs, 1000);

          // The app leaves the foreground: the lifecycle observer pauses
          // the measurement, folding the running segment.
          svc.pauseForLifecycle();

          // 60 suspended seconds are not study time.
          clock.advance(const Duration(seconds: 60));
          async.elapse(const Duration(seconds: 60));
          expect(svc.elapsedMs, 1000);

          // Resume continues from the folded total; the next tick adds
          // only real foreground time (no after-the-fact wall-clock gap).
          svc.resumeFromLifecycle();
          clock.advance(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
          expect(svc.elapsedMs, 2000);

          unawaited(svc.dispose());
        });
      });
    });

    group('daily cap - isDailyCapExceededMidSession', () {
      test('returns false when cap is 0', () async {
        expect((await service.isDailyCapExceededMidSession()).data, isFalse);
      });

      test('returns false when under cap', () async {
        service.setDailyCapMinutes(120);
        expect((await service.isDailyCapExceededMidSession()).data, isFalse);
      });

      test('returns true when over cap without current session', () async {
        service.setDailyCapMinutes(10);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 5)),
          actualDurationMs: 600000,
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        expect((await service.isDailyCapExceededMidSession()).data, isTrue);
      });

      test('returns false when over cap but current session keeps total under', () async {
        service.setDailyCapMinutes(15);
        await service.startSession(plannedDurationMinutes: 10);
        service.reconcileElapsedMs(120000);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 5)),
          actualDurationMs: 600000,
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        expect((await service.isDailyCapExceededMidSession()).data, isFalse);
      });

      test('includes the current session elapsed time toward the cap', () async {
        service.setDailyCapMinutes(120);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 100)),
          actualDurationMs: 6000000, // 100 minutes already studied today
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        await service.startSession(plannedDurationMinutes: 60);
        service.reconcileElapsedMs(1200000); // 20 minutes into the session
        // 100 min persisted + 20 min in progress == 120 min cap
        expect((await service.isDailyCapExceededMidSession()).data, isTrue);
      });

      test('current session tips the total over the cap', () async {
        service.setDailyCapMinutes(120);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 100)),
          actualDurationMs: 6000000, // 100 minutes already studied today
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        await service.startSession(plannedDurationMinutes: 60);
        service.reconcileElapsedMs(1500000); // 25 minutes into the session
        // 100 min persisted + 25 min in progress = 125 min > 120 min cap
        expect((await service.isDailyCapExceededMidSession()).data, isTrue);
      });

      test('counts an explicit elapsed from another study surface (#3945)',
          () async {
        service.setDailyCapMinutes(30);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 20)),
          actualDurationMs: 1200000, // 20 minutes already studied today
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        // A practice/exam/tutor surface is not the focus session: its
        // elapsed time is passed explicitly.
        expect(
          (await service.isDailyCapExceeded(
            currentSessionElapsed: const Duration(minutes: 5),
          ))
              .data,
          isFalse,
        );
        expect(
          (await service.isDailyCapExceeded(
            currentSessionElapsed: const Duration(minutes: 10),
          ))
              .data,
          isTrue,
        );
      });

      test('does not double count the running session already in today stats',
          () async {
        final now = DateTime.now();
        final clock = _FakeClock(DateTime(now.year, now.month, now.day, 12));
        final repository = _CanonicalTodayStatsRepository(clock);
        final service = TestableStudyTimerService(
          repository: repository,
          fixedStudentId: 'student-1',
          clock: clock,
        );
        addTearDown(service.dispose);
        service.setDailyCapMinutes(30);
        await service.startSession(
          plannedDurationMinutes: 60,
          studentId: 'student-1',
        );
        clock.advance(const Duration(minutes: 15));
        // 15 active minutes: the canonical total already credits the running
        // row, so the old sum reported 30 and fired the dialog halfway.
        expect((await service.isDailyCapExceededMidSession()).data, isFalse);
        clock.advance(const Duration(minutes: 15));
        expect((await service.isDailyCapExceededMidSession()).data, isTrue);
      });

      test('paused time does not advance the check by wall clock', () async {
        final now = DateTime.now();
        final clock = _FakeClock(DateTime(now.year, now.month, now.day, 12));
        final repository = _CanonicalTodayStatsRepository(clock);
        final service = TestableStudyTimerService(
          repository: repository,
          fixedStudentId: 'student-1',
          clock: clock,
        );
        addTearDown(service.dispose);
        service.setDailyCapMinutes(30);
        await service.startSession(
          plannedDurationMinutes: 60,
          studentId: 'student-1',
        );
        clock.advance(const Duration(minutes: 10));
        service.pauseSession();
        // The persisted row keeps accruing wall clock while paused; the
        // active elapsed is frozen at 10 minutes.
        clock.advance(const Duration(minutes: 30));
        expect((await service.isDailyCapExceededMidSession()).data, isFalse);
      });
    });

    group('getRemainingDailyCapMinutes', () {
      test('returns null when cap is 0 (cap disabled)', () async {
        expect((await service.getRemainingDailyCapMinutes()).data, isNull);
      });

      test('returns a negative remaining when already over the cap', () async {
        service.setDailyCapMinutes(60);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 5)),
          actualDurationMs: 4200000, // 70 minutes already studied
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        final remaining = (await service.getRemainingDailyCapMinutes()).data;
        // Not null: the cap is configured, so the caller must warn -
        // even though the student is already over it (#1457).
        expect(remaining, isNotNull);
        expect(remaining, -10);
      });

      test('returns cap value when no sessions', () async {
        service.setDailyCapMinutes(120);
        expect((await service.getRemainingDailyCapMinutes()).data, 120);
      });

      test('returns reduced remaining after sessions', () async {
        service.setDailyCapMinutes(60);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 5)),
          actualDurationMs: 1800000,
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        final remaining = (await service.getRemainingDailyCapMinutes()).data;
        expect(remaining, 30);
      });

      test('can go to 0 remaining', () async {
        service.setDailyCapMinutes(60);
        final existing = Session(
          id: 'existing',
          studentId: 'student-1',
          startTime: _todayAgo(const Duration(minutes: 5)),
          actualDurationMs: 3600000,
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        expect((await service.getRemainingDailyCapMinutes()).data, 0);
      });
    });

    group('getRecentSessions', () {
      test('returns empty when no sessions', () async {
        expect((await service.getRecentSessions()).data, isEmpty);
      });

      test('returns limited recent sessions', () async {
        for (var i = 0; i < 5; i++) {
          final sess1 = Session(
            id: 's$i',
            studentId: 'student-1',
            startTime: DateTime(2025, 1, 15 + i),
            type: SessionType.focus,
          );
          await repository.save(sess1.id, sess1);
        }
        final recent = (await service.getRecentSessions(limit: 3)).data!;
        expect(recent.length, 3);
      });

      test('returns all sessions when fewer than limit', () async {
        final s1 = Session(
          id: 's1',
          studentId: 'student-1',
          startTime: DateTime(2025, 1, 15),
          type: SessionType.focus,
        );
        await repository.save(s1.id, s1);
        final recent = (await service.getRecentSessions(limit: 10)).data!;
        expect(recent.length, 1);
      });

      test('defaults to limit of 10', () async {
        for (var i = 0; i < 15; i++) {
          final s = Session(
            id: 's$i',
            studentId: 'student-1',
            startTime: DateTime(2025, 1, 15 + i),
            type: SessionType.focus,
          );
          await repository.save(s.id, s);
        }
        final recent = (await service.getRecentSessions()).data!;
        expect(recent.length, 10);
      });

      test('type filter applies before the limit, newest first (#3395)',
          () async {
        // 10 newer practice rows would fill the default limit on their own.
        for (var i = 0; i < 10; i++) {
          await repository.save(
            'p$i',
            Session(
              id: 'p$i',
              studentId: 'student-1',
              startTime: DateTime(2025, 1, 20, i),
              type: SessionType.practice,
            ),
          );
        }
        for (var i = 0; i < 3; i++) {
          await repository.save(
            'f$i',
            Session(
              id: 'f$i',
              studentId: 'student-1',
              startTime: DateTime(2025, 1, 15, i),
              type: SessionType.focus,
            ),
          );
        }
        // Another profile's newer focus row must not leak in (#2876).
        await repository.save(
          'other-student',
          Session(
            id: 'other-student',
            studentId: 'student-2',
            startTime: DateTime(2025, 1, 25),
            type: SessionType.focus,
          ),
        );

        final recent =
            (await service.getRecentSessions(type: SessionType.focus)).data!;

        expect(recent.map((s) => s.id), ['f2', 'f1', 'f0']);
      });

      test('type filter still honors an explicit limit', () async {
        for (var i = 0; i < 5; i++) {
          await repository.save(
            'f$i',
            Session(
              id: 'f$i',
              studentId: 'student-1',
              startTime: DateTime(2025, 1, 15 + i),
              type: SessionType.focus,
            ),
          );
          await repository.save(
            'p$i',
            Session(
              id: 'p$i',
              studentId: 'student-1',
              startTime: DateTime(2025, 2, 15 + i),
              type: SessionType.practice,
            ),
          );
        }

        final recent = (await service.getRecentSessions(
                type: SessionType.focus, limit: 2))
            .data!;

        expect(recent.map((s) => s.id), ['f4', 'f3']);
      });
    });

    group('onTick callbacks', () {
      test('addOnTick registers callback', () {
        final calls = <int>[];
        service.addOnTick((elapsed) => calls.add(elapsed));
        expect(service.hasActiveSession, isFalse);
      });

      test('removeOnTick unregisters callback', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        fakeAsync((async) {
          final removedCalls = <int>[];
          final keptCalls = <int>[];
          void removed(int elapsed) => removedCalls.add(elapsed);
          svc.addOnTick(removed);
          svc.addOnTick(keptCalls.add);
          svc.removeOnTick(removed);

          unawaited(svc.startSession(plannedDurationMinutes: 25));
          async.flushMicrotasks();
          clock.advance(const Duration(seconds: 2));
          async.elapse(const Duration(seconds: 2));

          expect(
            keptCalls,
            isNotEmpty,
            reason: 'ticks must still reach registered callbacks',
          );
          expect(
            removedCalls,
            isEmpty,
            reason: 'a removed callback must not fire on tick',
          );
          unawaited(svc.dispose());
        });
      });

      test('addOnTick registers per call; removeOnTick removes one per call', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final svc = StudyTimerService(repository: repository, clock: clock);
        final calls = <int>[];
        void cb(int elapsed) => calls.add(elapsed);

        fakeAsync((async) {
          unawaited(svc.startSession(plannedDurationMinutes: 25));
          async.flushMicrotasks();

          // Like Flutter's ChangeNotifier.addListener, addOnTick does not
          // dedupe: two registrations mean two notifications per tick.
          svc.addOnTick(cb);
          svc.addOnTick(cb);
          clock.advance(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
          expect(calls.length, 2);

          // Each removeOnTick drops exactly one registration.
          svc.removeOnTick(cb);
          calls.clear();
          clock.advance(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
          expect(calls.length, 1);

          svc.removeOnTick(cb);
          calls.clear();
          clock.advance(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
          expect(calls, isEmpty);

          unawaited(svc.dispose());
        });
      });
    });

    group('onSessionComplete callbacks', () {
      test('addOnSessionComplete registers callback', () async {
        final calls = <Session>[];
        service.addOnSessionComplete((s) => calls.add(s));
        await service.startSession(plannedDurationMinutes: 25);
        await service.completeSession();
        expect(calls.length, 1);
      });

      test('removeOnSessionComplete unregisters callback', () async {
        final calls = <Session>[];
        void cb(Session s) => calls.add(s);
        service.addOnSessionComplete(cb);
        service.removeOnSessionComplete(cb);
        await service.startSession(plannedDurationMinutes: 25);
        await service.completeSession();
        expect(calls, isEmpty);
      });

      test('multiple callbacks all fire', () async {
        final calls = <String>[];
        service.addOnSessionComplete((_) => calls.add('a'));
        service.addOnSessionComplete((_) => calls.add('b'));
        await service.startSession(plannedDurationMinutes: 25);
        await service.completeSession();
        expect(calls.length, 2);
        expect(calls, contains('a'));
        expect(calls, contains('b'));
      });
    });

    group('getDailyCapMinutes', () {
      test('returns 0 when no cap is set', () async {
        expect((await service.getDailyCapMinutes()).data, 0);
      });

      test('returns stored cap value', () async {
        service.setDailyCapMinutes(120);
        expect((await service.getDailyCapMinutes()).data, 120);
      });
    });

    group('isDailyCapReached', () {
      test('returns false when cap is 0', () async {
        expect((await service.isDailyCapReached(30)).data, isFalse);
      });

      test('returns false when under cap', () async {
        service.setDailyCapMinutes(120);
        expect((await service.isDailyCapReached(30)).data, isFalse);
      });

      test('returns true when over cap', () async {
        service.setDailyCapMinutes(60);
        final sess0 = Session(
          id: 'existing-session',
          studentId: 'student-1',
          startTime: DateTime.now(),
          actualDurationMs: 2400000,
          type: SessionType.focus,
        );
        await repository.save(sess0.id, sess0);
        expect((await service.isDailyCapReached(30)).data, isTrue);
      });

      test('returns false when exactly at cap boundary', () async {
        service.setDailyCapMinutes(60);
        final existing = Session(
          id: 'existing-session',
          studentId: 'student-1',
          startTime: DateTime.now(),
          actualDurationMs: 1800000,
          type: SessionType.focus,
        );
        await repository.save(existing.id, existing);
        expect((await service.isDailyCapReached(30)).data, isFalse);
      });

      // #814: today's already-booked (planned) lessons count toward the
      // cap before they happen, not only their actual minutes afterwards.
      test("includes today's planned lessons in the cap check", () async {
        service.setDailyCapMinutes(60);
        final planned = Session(
          id: 'planned-lesson-today',
          studentId: 'student-1',
          startTime: DateTime.now(),
          plannedDurationMinutes: 40,
          type: SessionType.tutoring,
        );
        await repository.save(planned.id, planned);

        // 40 planned + 30 more > 60 cap, despite 0 actual minutes so far.
        expect((await service.isDailyCapReached(30)).data, isTrue);
        // 40 planned + 20 more == 60 cap: not over.
        expect((await service.isDailyCapReached(20)).data, isFalse);
      });

      test("does not double-count a completed session's planned minutes",
          () async {
        service.setDailyCapMinutes(60);
        final completed = Session(
          id: 'completed-lesson-today',
          studentId: 'student-1',
          startTime: DateTime.now(),
          plannedDurationMinutes: 40,
          actualDurationMs: 1200000, // 20 actual minutes
          completed: true,
          type: SessionType.tutoring,
        );
        await repository.save(completed.id, completed);

        // Only the 20 actual minutes count: 20 + 30 <= 60.
        expect((await service.isDailyCapReached(30)).data, isFalse);
      });

      test('cap 0 stays disabled even with planned lessons today', () async {
        service.setDailyCapMinutes(0);
        final planned = Session(
          id: 'planned-lesson-today',
          studentId: 'student-1',
          startTime: DateTime.now(),
          plannedDurationMinutes: 480,
          type: SessionType.tutoring,
        );
        await repository.save(planned.id, planned);

        expect((await service.isDailyCapReached(480)).data, isFalse);
      });

      test("getRemainingDailyCapMinutes subtracts today's planned lessons",
          () async {
        service.setDailyCapMinutes(60);
        final planned = Session(
          id: 'planned-lesson-today',
          studentId: 'student-1',
          startTime: DateTime.now(),
          plannedDurationMinutes: 40,
          type: SessionType.tutoring,
        );
        await repository.save(planned.id, planned);

        expect((await service.getRemainingDailyCapMinutes()).data, 20);
      });
    });

    group('daily cap canonical day attribution (#1458)', () {
      late _DailyCapRepository capRepository;
      late TestableStudyTimerService capService;

      setUp(() {
        capRepository = _DailyCapRepository();
        capService = TestableStudyTimerService(repository: capRepository);
      });

      tearDown(() async {
        await capService.dispose();
      });

      test('counts an overnight running session by its today portion',
          () async {
        capService.setDailyCapMinutes(60);
        // 25 minutes actually studied since midnight.
        capRepository.todayDurationMs = 25 * 60000;
        // Start-day filtering attributes nothing to today: it began
        // yesterday 23:40 and is still running.
        capRepository.todaySessions = [
          Session(
            id: 'overnight',
            studentId: 'student-1',
            startTime: DateTime.now().subtract(const Duration(hours: 2)),
            plannedDurationMinutes: 90,
            status: SessionStatus.inProgress,
            type: SessionType.focus,
          ),
        ];

        // Old code read 0 actual + 90 planned and saw the cap as reached.
        expect((await capService.isDailyCapReached(0)).data, isFalse);
        expect((await capService.getRemainingDailyCapMinutes()).data, 35);
      });

      test('a session started today counts only its today portion', () async {
        capService.setDailyCapMinutes(30);
        // 50 minutes spanned midnight, only 10 of them fall inside today.
        capRepository.todayStats = {'totalMs': 50 * 60000};
        capRepository.todayDurationMs = 10 * 60000;

        expect((await capService.isDailyCapReached(0)).data, isFalse);
        expect((await capService.getRemainingDailyCapMinutes()).data, 20);
      });

      test('a running session is not double counted as planned minutes',
          () async {
        capService.setDailyCapMinutes(30);
        capRepository.todayDurationMs = 10 * 60000;
        capRepository.todaySessions = [
          Session(
            id: 'running',
            studentId: 'student-1',
            startTime: DateTime.now(),
            plannedDurationMinutes: 50,
            status: SessionStatus.inProgress,
            type: SessionType.focus,
          ),
        ];

        // Its 10 elapsed minutes already count via getTodayDurationMs:
        // 10 + 50 planned minutes would wrongly exceed the cap.
        expect((await capService.isDailyCapReached(0)).data, isFalse);
        expect((await capService.getRemainingDailyCapMinutes()).data, 20);
      });

      test('booked planned lessons still count toward the cap', () async {
        capService.setDailyCapMinutes(60);
        capRepository.todaySessions = [
          Session(
            id: 'booked',
            studentId: 'student-1',
            startTime: DateTime.now(),
            plannedDurationMinutes: 40,
            type: SessionType.tutoring,
          ),
        ];

        expect((await capService.isDailyCapReached(30)).data, isTrue);
        expect((await capService.getRemainingDailyCapMinutes()).data, 20);
      });

      test('propagates getTodayDurationMs failures', () async {
        capService.setDailyCapMinutes(60);
        capRepository.failOnTodayDurationMs = true;
        expect((await capService.isDailyCapReached(0)).isFailure, isTrue);
        expect(
          (await capService.getRemainingDailyCapMinutes()).isFailure,
          isTrue,
        );
      });
    });

    group('today stats delegation', () {
      test('getTodayDurationMs returns 0 when no sessions', () async {
        expect((await service.getTodayDurationMs()).data, 0);
      });

      test('getTodayDurationMs delegates to repository', () async {
        final sess2 = Session(
          id: 'today-session',
          studentId: 'student-1',
          startTime: DateTime.now(),
          actualDurationMs: 5000,
          type: SessionType.focus,
        );
        await repository.save(sess2.id, sess2);
        expect((await service.getTodayDurationMs()).data, 5000);
      });

      test('getWeeklyDurationMs returns 0 when no sessions', () async {
        expect((await service.getWeeklyDurationMs(type: null)).data, 0);
      });

      test('getWeeklyDurationMs delegates to repository', () async {
        final sess = Session(
          id: 'week-session',
          studentId: 'student-1',
          startTime: DateTime.now(),
          actualDurationMs: 5000,
          type: SessionType.focus,
        );
        await repository.save(sess.id, sess);
        expect((await service.getWeeklyDurationMs(type: null)).data, 5000);
      });

      test('getWeeklyDurationMs sums the last 7 days, not just today',
          () async {
        final now = DateTime.now();
        final threeDaysAgo = now.subtract(const Duration(days: 3));
        final earlierThisWeek = Session(
          id: 'earlier-week-session',
          studentId: 'student-1',
          startTime: threeDaysAgo,
          actualDurationMs: 5000,
          type: SessionType.focus,
        );
        final todaySession = Session(
          id: 'today-session',
          studentId: 'student-1',
          startTime: now,
          actualDurationMs: 2500,
          type: SessionType.focus,
        );
        await repository.save(earlierThisWeek.id, earlierThisWeek);
        await repository.save(todaySession.id, todaySession);
        // Weekly includes sessions before today; today-only would be 2500.
        expect((await service.getWeeklyDurationMs(type: null)).data, 7500);
        expect((await service.getTodayDurationMs()).data, 2500);
      });

      test('getWeeklyDurationMs excludes sessions older than 7 days',
          () async {
        final eightDaysAgo = DateTime.now().subtract(const Duration(days: 8));
        final staleSession = Session(
          id: 'stale-session',
          studentId: 'student-1',
          startTime: eightDaysAgo,
          actualDurationMs: 5000,
          type: SessionType.focus,
        );
        await repository.save(staleSession.id, staleSession);
        expect((await service.getWeeklyDurationMs(type: null)).data, 0);
      });

      test('getTodaySessionCount delegates to repository', () async {
        final sess3 = Session(
          id: 's1',
          studentId: 'student-1',
          startTime: DateTime.now(),
          type: SessionType.focus,
        );
        await repository.save(sess3.id, sess3);
        final sess4 = Session(
          id: 's2',
          studentId: 'student-1',
          startTime: DateTime.now(),
          type: SessionType.focus,
        );
        await repository.save(sess4.id, sess4);
        expect((await service.getTodaySessionCount()).data, 2);
      });

      test('getTodayCompletedSessionCount delegates to repository', () async {
        final sess5 = Session(
          id: 's1',
          studentId: 'student-1',
          startTime: DateTime.now(),
          completed: true,
          type: SessionType.focus,
        );
        await repository.save(sess5.id, sess5);
        expect((await service.getTodayCompletedSessionCount()).data, 1);
      });

      test('getTodayCompletedSessionCount returns 0 when no completed sessions', () async {
        final sess = Session(
          id: 's1',
          studentId: 'student-1',
          startTime: DateTime.now(),
          completed: false,
          type: SessionType.focus,
        );
        await repository.save(sess.id, sess);
        expect((await service.getTodayCompletedSessionCount()).data, 0);
      });

      test('getTodayStats returns empty map when no sessions', () async {
        final stats = (await service.getTodayStats(type: null)).data!;
        expect(stats, isA<Map<String, dynamic>>());
        expect(stats['totalMs'], 0);
        expect(stats['totalSessions'], 0);
      });

      test('getTodayStats returns accumulated stats', () async {
        final s1 = Session(
          id: 's1',
          studentId: 'student-1',
          startTime: DateTime.now(),
          actualDurationMs: 10000,
          completed: true,
          type: SessionType.focus,
        );
        final s2 = Session(
          id: 's2',
          studentId: 'student-1',
          startTime: DateTime.now(),
          actualDurationMs: 20000,
          completed: false,
          type: SessionType.focus,
        );
        await repository.save(s1.id, s1);
        await repository.save(s2.id, s2);
        final stats = (await service.getTodayStats(type: null)).data!;
        expect(stats['totalMs'], 30000);
        expect(stats['totalSessions'], 2);
        expect(stats['completedSessions'], 1);
      });
    });

    group('dispose', () {
      test('cancels timer', () async {
        await service.startSession(plannedDurationMinutes: 25);
        await service.dispose();
        expect(service.hasActiveSession, isTrue);
      });

      test('can be called when no active session', () async {
        await service.dispose();
        expect(service.currentSession, isNull);
      });

      test('can be called multiple times', () async {
        await service.dispose();
        final second = await service.dispose();
        expect(second.isSuccess, isTrue);
      });
    });

    group('error paths - repository throws', () {
      late _ThrowingFakeRepository throwingRepo;
      late StudyTimerService throwingService;

      setUp(() {
        throwingRepo = _ThrowingFakeRepository();
        throwingService = StudyTimerService(repository: throwingRepo);
      });

      tearDown(() async {
        await throwingService.dispose();
      });

      test('startSession returns failure when repository save throws', () async {
        throwingRepo.throwOnSave = true;
        final result = await throwingService.startSession(
          plannedDurationMinutes: 25,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('StudyTimerService.startSession'));
        // A failed start never leaves a phantom active session (#618, #642).
        expect(throwingService.hasActiveSession, isFalse);
        expect(throwingService.currentSession, isNull);
        expect(throwingService.elapsedMs, 0);
      });

      test('completeSession returns failure and restores state when save throws', () async {
        final session = (await throwingService.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        expect(session, isNotNull);
        throwingService.reconcileElapsedMs(5000);
        throwingRepo.throwOnSave = true;

        final result = await throwingService.completeSession();

        expect(result.isFailure, isTrue);
        // The pre-completion session is restored (not the completed
        // copy) so the caller can retry.
        expect(throwingService.hasActiveSession, isTrue);
        expect(throwingService.currentSession!.id, session.id);
        expect(throwingService.currentSession!.completed, isFalse);
        expect(throwingService.currentSession!.endTime, isNull);
        expect(throwingService.elapsedMs, inInclusiveRange(5000, 5500));

        throwingRepo.throwOnSave = false;
        final retry = await throwingService.completeSession();
        expect(retry.isSuccess, isTrue);
        expect(throwingService.hasActiveSession, isFalse);
      });

      test('getTodayDurationMs returns failure when repository throws', () async {
        throwingRepo.throwOnGetTodayDurationMs = true;
        final result = await throwingService.getTodayDurationMs();
        expect(result.isFailure, isTrue);
      });

      test('getWeeklyDurationMs returns failure when repository throws',
          () async {
        throwingRepo.throwOnGetWeeklyDurationMs = true;
        final result = await throwingService.getWeeklyDurationMs(type: null);
        expect(result.isFailure, isTrue);
      });

      test('getTodaySessionCount returns failure when repository throws', () async {
        throwingRepo.throwOnGetTodaySessionCount = true;
        final result = await throwingService.getTodaySessionCount();
        expect(result.isFailure, isTrue);
      });

      test('getTodayCompletedSessionCount returns failure when repository throws', () async {
        throwingRepo.throwOnGetTodayCompletedSessionCount = true;
        final result = await throwingService.getTodayCompletedSessionCount();
        expect(result.isFailure, isTrue);
      });

      test('getTodayStats returns failure when repository throws', () async {
        throwingRepo.throwOnGetTodayStats = true;
        final result = await throwingService.getTodayStats(type: null);
        expect(result.isFailure, isTrue);
      });

      test('getRecentSessions returns failure when repository throws', () async {
        throwingRepo.throwOnGetByStudent = true;
        final result = await throwingService.getRecentSessions();
        expect(result.isFailure, isTrue);
      });
    });

    group('inner Result failure propagation', () {
      late _FailingResultRepository failingResultRepo;
      late StudyTimerService failingResultService;

      setUp(() {
        failingResultRepo = _FailingResultRepository();
        failingResultService = StudyTimerService(repository: failingResultRepo);
      });

      tearDown(() async {
        await failingResultService.dispose();
      });

      test('getTodayDurationMs propagates inner Result.failure', () async {
        failingResultRepo.failOnGetTodayDurationMs = true;
        final result = await failingResultService.getTodayDurationMs();
        expect(result.isFailure, isTrue);
      });

      test('getTodayDurationMs succeeds with 0 when inner succeeds empty', () async {
        final result = await failingResultService.getTodayDurationMs();
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });

      test('getWeeklyDurationMs propagates inner Result.failure', () async {
        failingResultRepo.failOnGetWeeklyDurationMs = true;
        final result = await failingResultService.getWeeklyDurationMs(type: null);
        expect(result.isFailure, isTrue);
      });

      test('getWeeklyDurationMs succeeds with 0 when inner succeeds empty',
          () async {
        final result = await failingResultService.getWeeklyDurationMs(type: null);
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });

      test('getTodaySessionCount propagates inner failure', () async {
        failingResultRepo.failOnGetTodaySessionCount = true;
        final result = await failingResultService.getTodaySessionCount();
        expect(result.isFailure, isTrue);
      });

      test('getTodayCompletedSessionCount propagates inner failure', () async {
        failingResultRepo.failOnGetTodayCompletedSessionCount = true;
        final result = await failingResultService.getTodayCompletedSessionCount();
        expect(result.isFailure, isTrue);
      });

      test('getTodayStats propagates inner failure', () async {
        failingResultRepo.failOnGetTodayStats = true;
        final result = await failingResultService.getTodayStats(type: null);
        expect(result.isFailure, isTrue);
      });

      test('getTodayStats succeeds with empty map when inner succeeds empty', () async {
        final result = await failingResultService.getTodayStats(type: null);
        expect(result.isSuccess, isTrue);
        expect(result.data, isA<Map<String, dynamic>>());
      });

      test('getRecentSessions propagates inner failure', () async {
        failingResultRepo.failOnGetByStudent = true;
        final result = await failingResultService.getRecentSessions();
        expect(result.isFailure, isTrue);
      });

      test('getRecentSessions succeeds with empty list when inner succeeds empty', () async {
        final result = await failingResultService.getRecentSessions();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });
    });

    group('persistence failure propagation', () {
      late _SaveFailingRepository failingSaveRepo;
      late _FakeNotificationService fakeNotifications;
      late StudyTimerService failingSaveService;

      setUp(() {
        failingSaveRepo = _SaveFailingRepository();
        fakeNotifications = _FakeNotificationService();
        failingSaveService = StudyTimerService(
          repository: failingSaveRepo,
          notificationService: fakeNotifications,
        );
      });

      tearDown(() async {
        await failingSaveService.dispose();
      });

      test('startSession returns failure when save fails', () async {
        failingSaveRepo.failOnSave = true;
        final result = await failingSaveService.startSession(
          plannedDurationMinutes: 25,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, 'save failed');
      });

      test('failed start leaves no active session and no ticking timer', () {
        fakeAsync((async) {
          failingSaveRepo.failOnSave = true;
          final ticks = <int>[];
          failingSaveService.addOnTick(ticks.add);

          Result<Session>? result;
          unawaited(failingSaveService
              .startSession(plannedDurationMinutes: 25)
              .then((r) => result = r));
          async.flushMicrotasks();

          expect(result!.isFailure, isTrue);
          expect(result!.error, 'save failed');
          expect(failingSaveService.hasActiveSession, isFalse);
          expect(failingSaveService.currentSession, isNull);
          expect(failingSaveService.elapsedMs, 0);
          expect(failingSaveService.isPaused, isFalse);

          // The periodic ticker must not survive the failed start.
          async.elapse(const Duration(seconds: 5));
          expect(ticks, isEmpty);
          expect(failingSaveService.elapsedMs, 0);
        });
      });

      test('completeSession returns failure when save fails', () async {
        await failingSaveService.startSession(plannedDurationMinutes: 25);
        failingSaveRepo.failOnSave = true;
        final result = await failingSaveService.completeSession();
        expect(result.isFailure, isTrue);
        expect(result.error, 'save failed');
      });

      test('cancelSession returns failure when save fails', () async {
        await failingSaveService.startSession(plannedDurationMinutes: 25);
        failingSaveService.reconcileElapsedMs(1000);
        final statusBefore = failingSaveService.currentSession!.status;
        failingSaveRepo.failOnSave = true;
        final result = await failingSaveService.cancelSession();
        expect(result.isFailure, isTrue);
        expect(result.error, 'save failed');
        // The pre-cancel session is restored (not the cancelled copy),
        // so the UI keeps showing a live, retryable session (#1456).
        expect(failingSaveService.hasActiveSession, isTrue);
        expect(failingSaveService.currentSession!.endTime, isNull);
        expect(failingSaveService.currentSession!.status, statusBefore);
        expect(failingSaveService.elapsedMs, 1000);
      });

      test('failed cancel restores state and ticks resume', () {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10, 0, 0));
        final repo = _SaveFailingRepository();
        final svc = StudyTimerService(repository: repo, clock: clock);
        fakeAsync((async) {
          unawaited(svc.startSession(plannedDurationMinutes: 25));
          async.flushMicrotasks();
          expect(svc.hasActiveSession, isTrue);

          clock.advance(const Duration(seconds: 2));
          async.elapse(const Duration(seconds: 2));
          expect(svc.elapsedMs, 2000);

          repo.failOnSave = true;
          unawaited(svc.cancelSession());
          async.flushMicrotasks();
          expect(svc.hasActiveSession, isTrue);
          expect(svc.currentSession!.endTime, isNull);

          // The tick timer was restarted by the restore path.
          clock.advance(const Duration(seconds: 1));
          async.elapse(const Duration(seconds: 1));
          expect(svc.elapsedMs, 3000);

          unawaited(svc.dispose());
        });
      });

      test('a completion after a failed cancel succeeds without a second cancel write',
          () async {
        await failingSaveService.startSession(plannedDurationMinutes: 25);
        failingSaveService.reconcileElapsedMs(1000);
        failingSaveRepo.failOnSave = true;
        expect((await failingSaveService.cancelSession()).isFailure, isTrue);

        failingSaveRepo.failOnSave = false;
        failingSaveRepo.saveCalls = 0;
        final result = await failingSaveService.completeSession();
        expect(result.isSuccess, isTrue);
        expect(result.data!.completed, isTrue);
        // Exactly one write: the completion, no re-cancel of the session.
        expect(failingSaveRepo.saveCalls, 1);
        expect(failingSaveService.hasActiveSession, isFalse);
      });

      test('failed cancel save restores the live session for retry', () async {
        final started = (await failingSaveService.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        failingSaveService.reconcileElapsedMs(60000);
        failingSaveService.pauseSession();
        failingSaveRepo.failOnSave = true;

        final result = await failingSaveService.cancelSession();

        expect(result.isFailure, isTrue);
        expect(result.error, 'save failed');
        expect(failingSaveService.hasActiveSession, isTrue);
        expect(failingSaveService.currentSession!.id, started.id);
        expect(
          failingSaveService.currentSession!.status,
          SessionStatus.inProgress,
        );
        expect(failingSaveService.currentSession!.endTime, isNull);
        expect(failingSaveService.elapsedMs, 60000);
        expect(failingSaveService.isPaused, isTrue);

        // The coalescing guard cleared on failure: the retry persists the
        // full elapsed time instead of the frozen snapshot.
        failingSaveRepo.failOnSave = false;
        failingSaveService.resumeSession();
        failingSaveService.reconcileElapsedMs(5000);
        final retry = await failingSaveService.cancelSession();
        expect(retry.isSuccess, isTrue);
        expect(retry.data!.actualDurationMs, 65000);
        expect(failingSaveService.hasActiveSession, isFalse);
        expect(failingSaveService.elapsedMs, 0);
      });

      test('startSession aborts when cancelling the previous session fails',
          () async {
        final first = (await failingSaveService.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        failingSaveService.reconcileElapsedMs(1000);
        failingSaveRepo.failOnSave = true;

        final result = await failingSaveService.startSession(
          plannedDurationMinutes: 30,
        );

        expect(result.isFailure, isTrue);
        expect(result.error, 'save failed');
        // The old session stays current with its elapsed time intact;
        // the new session must not overwrite it.
        expect(failingSaveService.currentSession!.id, first.id);
        expect(failingSaveService.elapsedMs, inInclusiveRange(1000, 1500));
      });

      test('completeSession does not fire onSessionComplete callbacks when save fails',
          () async {
        final calls = <Session>[];
        failingSaveService.addOnSessionComplete((s) => calls.add(s));
        await failingSaveService.startSession(plannedDurationMinutes: 25);
        failingSaveRepo.failOnSave = true;
        await failingSaveService.completeSession();
        expect(calls, isEmpty);
      });

      test('completeSession does not show notification when save fails',
          () async {
        await failingSaveService.startSession(plannedDurationMinutes: 25);
        failingSaveService.reconcileElapsedMs(60000);
        failingSaveRepo.failOnSave = true;
        await failingSaveService.completeSession();
        expect(fakeNotifications.showSessionCompleteCalls, 0);
      });

      test('completeSession shows notification after a successful save',
          () async {
        await failingSaveService.startSession(plannedDurationMinutes: 25);
        failingSaveService.reconcileElapsedMs(60000);
        await failingSaveService.completeSession();
        expect(fakeNotifications.showSessionCompleteCalls, 1);
        expect(fakeNotifications.lastSessionCompleteMinutes, 1);
      });

      test('failed save restores session, elapsed and pause state for retry',
          () async {
        final started = (await failingSaveService.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        failingSaveService.reconcileElapsedMs(60000);
        failingSaveService.pauseSession();
        failingSaveRepo.failOnSave = true;

        final result = await failingSaveService.completeSession();

        expect(result.isFailure, isTrue);
        expect(result.error, 'save failed');
        expect(failingSaveService.hasActiveSession, isTrue);
        expect(failingSaveService.currentSession!.id, started.id);
        expect(failingSaveService.currentSession!.completed, isFalse);
        expect(failingSaveService.currentSession!.endTime, isNull);
        expect(failingSaveService.elapsedMs, inInclusiveRange(60000, 60500));
        expect(failingSaveService.isPaused, isTrue);

        // Not stuck: the coalescing guard cleared on failure, so a
        // retry after the save recovers completes the session.
        failingSaveRepo.failOnSave = false;
        final retry = await failingSaveService.completeSession();
        expect(retry.isSuccess, isTrue);
        expect(failingSaveService.hasActiveSession, isFalse);
        expect(failingSaveService.elapsedMs, 0);
      });

      test('overlapping completeSession calls persist once and never throw',
          () async {
        final started = (await failingSaveService.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        failingSaveService.reconcileElapsedMs(60000);
        final calls = <Session>[];
        failingSaveService.addOnSessionComplete((s) => calls.add(s));

        // Hold the completion save open so both calls overlap, the
        // way a timer-driven completion races a UI completion.
        failingSaveRepo.saveGate = Completer<void>();
        failingSaveRepo.saveCalls = 0;
        final first = failingSaveService.completeSession();
        final second = failingSaveService.completeSession();
        expect(identical(first, second), isTrue);
        expect(failingSaveRepo.saveCalls, 1);

        failingSaveRepo.saveGate!.complete();
        failingSaveRepo.saveGate = null;
        final results = await Future.wait([first, second]);

        expect(results[0].isSuccess, isTrue);
        expect(results[1].isSuccess, isTrue);
        expect(results[0].data!.id, started.id);
        expect(results[1].data!.id, started.id);
        expect(results[0].data!.completed, isTrue);
        expect(failingSaveRepo.saveCalls, 1);
        expect(calls, hasLength(1));
        expect(fakeNotifications.showSessionCompleteCalls, 1);
        expect(failingSaveService.hasActiveSession, isFalse);

        // A call after completion is a clean failure, not a crash.
        final after = await failingSaveService.completeSession();
        expect(after.isFailure, isTrue);
        expect(after.error, 'No_active_session');
      });

      test('overlapping cancelSession calls persist once and never throw',
          () async {
        final started = (await failingSaveService.startSession(
          plannedDurationMinutes: 25,
        )).data!;
        failingSaveService.reconcileElapsedMs(60000);

        // Hold the cancel save open so both calls overlap, as a
        // double-tapped End button does.
        failingSaveRepo.saveGate = Completer<void>();
        failingSaveRepo.saveCalls = 0;
        final first = failingSaveService.cancelSession();
        final second = failingSaveService.cancelSession();
        expect(identical(first, second), isTrue);
        expect(failingSaveRepo.saveCalls, 1);

        failingSaveRepo.saveGate!.complete();
        failingSaveRepo.saveGate = null;
        final results = await Future.wait([first, second]);

        expect(results[0].isSuccess, isTrue);
        expect(results[1].isSuccess, isTrue);
        expect(results[0].data!.id, started.id);
        expect(results[1].data!.id, started.id);
        expect(results[0].data!.status, SessionStatus.cancelled);
        expect(failingSaveRepo.saveCalls, 1);
        expect(failingSaveService.hasActiveSession, isFalse);

        // A call after cancellation is a clean failure, not a crash.
        final after = await failingSaveService.cancelSession();
        expect(after.isFailure, isTrue);
        expect(after.error, 'No_active_session');
      });

      test('cancelSession joins an in-flight completion instead of racing it',
          () async {
        await failingSaveService.startSession(plannedDurationMinutes: 25);
        failingSaveRepo.saveGate = Completer<void>();
        failingSaveRepo.saveCalls = 0;

        final completing = failingSaveService.completeSession();
        final cancelling = failingSaveService.cancelSession();
        expect(identical(completing, cancelling), isTrue);
        expect(failingSaveRepo.saveCalls, 1);

        failingSaveRepo.saveGate!.complete();
        failingSaveRepo.saveGate = null;
        final results = await Future.wait([completing, cancelling]);

        expect(results[0].isSuccess, isTrue);
        expect(results[1].isSuccess, isTrue);
        expect(results[0].data!.completed, isTrue);
        expect(failingSaveRepo.saveCalls, 1);
        expect(failingSaveService.hasActiveSession, isFalse);
      });

      test('reconcile-triggered auto-complete failure restores the session',
          () async {
        final started = (await failingSaveService.startSession(
          plannedDurationMinutes: 1,
        )).data!;
        failingSaveRepo.failOnSave = true;

        // Timer-driven completion: fire-and-forget, save fails.
        failingSaveService.reconcileElapsedMs(120000);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(failingSaveService.hasActiveSession, isTrue);
        expect(failingSaveService.currentSession!.id, started.id);
        expect(failingSaveService.currentSession!.completed, isFalse);
        // Elapsed is clamped to the 1-minute plan (#1601): the failed
        // completion restores the clamped value, never 120000. The
        // canonical measurement folds the real running segment, so the
        // total can exceed the credit by sub-ms clock drift.
        expect(
          failingSaveService.elapsedMs,
          inInclusiveRange(60000, 61000),
        );

        failingSaveRepo.failOnSave = false;
        final retry = await failingSaveService.completeSession();
        expect(retry.isSuccess, isTrue);
        expect(failingSaveService.hasActiveSession, isFalse);
      });

      test('persistently failing auto-complete backs off and stops (#2253)',
          () {
        fakeAsync((async) {
          final repo = _SaveFailingRepository();
          final svc = StudyTimerService(repository: repo);
          unawaited(svc.startSession(plannedDurationMinutes: 1));
          async.flushMicrotasks();
          expect(svc.hasActiveSession, isTrue);
          repo.failOnSave = true;
          repo.saveCalls = 0;

          // Reach the planned duration: the tick path triggers completion.
          svc.reconcileElapsedMs(120000);
          async.flushMicrotasks();
          expect(repo.saveCalls, 1);
          expect(svc.hasActiveSession, isTrue);

          // One second later there is no retry: the old bug retried on
          // every tick because the timer was re-armed at planned duration.
          async.elapse(const Duration(seconds: 1));
          async.flushMicrotasks();
          expect(repo.saveCalls, 1);

          // Bounded exponential backoff: 2s, then 4s, then 8s.
          async.elapse(const Duration(seconds: 1));
          async.flushMicrotasks();
          expect(repo.saveCalls, 2);
          async.elapse(const Duration(seconds: 4));
          async.flushMicrotasks();
          expect(repo.saveCalls, 3);
          async.elapse(const Duration(seconds: 8));
          async.flushMicrotasks();
          expect(repo.saveCalls, 4);

          // Exhausted: no further attempts (4 total), session kept and
          // paused so the user can retry visibly.
          async.elapse(const Duration(minutes: 2));
          async.flushMicrotasks();
          expect(repo.saveCalls, 4);
          expect(svc.hasActiveSession, isTrue);
          expect(svc.isPaused, isTrue);

          // Still retryable manually once the repository recovers.
          repo.failOnSave = false;
          Result<Session>? manual;
          unawaited(svc.completeSession().then((r) => manual = r));
          async.flushMicrotasks();
          expect(manual!.isSuccess, isTrue);
          expect(svc.hasActiveSession, isFalse);

          unawaited(svc.dispose());
          async.flushMicrotasks();
        });
      });
    });

    group('retry wait does not accrue elapsed (#204 gate-3)', () {
      test('failed boundary completion freezes elapsed while awaiting retry',
          () async {
        final clock = _FakeClock(DateTime(2026, 1, 1, 10));
        final repo = _SaveFailingRepository();
        final svc = StudyTimerService(repository: repo, clock: clock);
        addTearDown(svc.dispose);

        final started = await svc.startSession(plannedDurationMinutes: 1);
        expect(started.isSuccess, isTrue);
        clock.advance(const Duration(seconds: 60));
        repo.failOnSave = true;

        // Reach the boundary: completion starts, the save fails and the
        // service restores the session for the bounded backoff retry.
        svc.reconcileElapsedMs(60000);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(svc.hasActiveSession, isTrue);
        // The running segment already covered the 1-minute plan, so the
        // reconcile credits nothing beyond it (#1601 clamp): elapsed stays
        // at the boundary instead of doubling to 120000.
        expect(svc.elapsedMs, 60000);

        // While the retry waits no tick timer runs and no time is studied:
        // the restored segment must stay frozen. At the buggy head it kept
        // running and elapsed grew without any tick.
        clock.advance(const Duration(minutes: 10));
        expect(svc.elapsedMs, 60000);
      });

      test('retry exhaustion pauses and freezes the measurement', () {
        fakeAsync((async) {
          final clock = _FakeClock(DateTime(2026, 1, 1, 10));
          final repo = _SaveFailingRepository();
          final svc = StudyTimerService(repository: repo, clock: clock);
          Session? completed;
          svc.addOnSessionComplete((s) => completed = s);

          unawaited(svc.startSession(plannedDurationMinutes: 1));
          async.flushMicrotasks();
          clock.advance(const Duration(seconds: 60));
          repo.failOnSave = true;
          svc.reconcileElapsedMs(60000);
          async.flushMicrotasks();

          // Exhaust the 3 bounded backoff retries (2s + 4s + 8s).
          async.elapse(const Duration(seconds: 2));
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 4));
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 8));
          async.flushMicrotasks();
          expect(svc.isPaused, isTrue);

          final frozen = svc.elapsedMs;
          clock.advance(const Duration(minutes: 5));
          expect(svc.elapsedMs, frozen);

          // A manual retry after the repository recovers records exactly
          // the pre-failure elapsed, never the waiting time.
          repo.failOnSave = false;
          Result<Session>? manual;
          unawaited(svc.completeSession().then((r) => manual = r));
          async.flushMicrotasks();
          expect(manual!.isSuccess, isTrue);
          expect(completed!.actualDurationMs, frozen);

          unawaited(svc.dispose());
          async.flushMicrotasks();
        });
      });
    });
  });
}

class _ThrowingFakeRepository extends SessionRepository {
  bool throwOnSave = false;
  bool throwOnGetAll = false;
  bool throwOnGetByStudent = false;
  bool throwOnGetTodayDurationMs = false;
  bool throwOnGetWeeklyDurationMs = false;
  bool throwOnGetTodaySessionCount = false;
  bool throwOnGetTodayCompletedSessionCount = false;
  bool throwOnGetTodayStats = false;

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (throwOnSave) throw Exception('save failed');
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    if (throwOnGetAll) throw Exception('getAll failed');
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    if (throwOnGetByStudent) throw Exception('getByStudent failed');
    return Result.success([]);
  }

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    if (throwOnGetTodayDurationMs) throw Exception('getTodayDurationMs failed');
    return Result.success(0);
  }

  @override
  Future<Result<int>> getWeeklyDurationMs({required String studentId, required SessionType? type}) async {
    if (throwOnGetWeeklyDurationMs) throw Exception('getWeeklyDurationMs failed');
    return Result.success(0);
  }

  @override
  Future<Result<int>> getTodaySessionCount(String studentId) async {
    if (throwOnGetTodaySessionCount) throw Exception('getTodaySessionCount failed');
    return Result.success(0);
  }

  @override
  Future<Result<int>> getTodayCompletedSessionCount(String studentId) async {
    if (throwOnGetTodayCompletedSessionCount) throw Exception('getTodayCompletedSessionCount failed');
    return Result.success(0);
  }

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required String studentId, required SessionType? type}) async {
    if (throwOnGetTodayStats) throw Exception('getTodayStats failed');
    return Result.success({});
  }

  @override
  Future<Result<Session?>> get(String id) async => Result.success(null);
}

class _FailingResultRepository extends SessionRepository {
  bool failOnGetAll = false;
  bool failOnGetByStudent = false;
  bool failOnGetTodayDurationMs = false;
  bool failOnGetWeeklyDurationMs = false;
  bool failOnGetTodaySessionCount = false;
  bool failOnGetTodayCompletedSessionCount = false;
  bool failOnGetTodayStats = false;

  @override
  Future<Result<List<Session>>> getAll() async {
    if (failOnGetAll) return Result.failure('getAll failed');
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    if (failOnGetByStudent) return Result.failure('getByStudent failed');
    return Result.success([]);
  }

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    if (failOnGetTodayDurationMs) return Result.failure('getTodayDurationMs failed');
    return Result.success(0);
  }

  @override
  Future<Result<int>> getWeeklyDurationMs({required String studentId, required SessionType? type}) async {
    if (failOnGetWeeklyDurationMs) return Result.failure('getWeeklyDurationMs failed');
    return Result.success(0);
  }

  @override
  Future<Result<int>> getTodaySessionCount(String studentId) async {
    if (failOnGetTodaySessionCount) return Result.failure('getTodaySessionCount failed');
    return Result.success(0);
  }

  @override
  Future<Result<int>> getTodayCompletedSessionCount(String studentId) async {
    if (failOnGetTodayCompletedSessionCount) return Result.failure('getTodayCompletedSessionCount failed');
    return Result.success(0);
  }

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required String studentId, required SessionType? type}) async {
    if (failOnGetTodayStats) return Result.failure('getTodayStats failed');
    return Result.success({});
  }

  @override
  Future<Result<Session?>> get(String id) async => Result.success(null);
}

class _SaveFailingRepository extends SessionRepository {
  bool failOnSave = false;
  int saveCalls = 0;
  Completer<void>? saveGate;
  final Map<String, Session> _store = {};

  @override
  Future<Result<void>> save(String key, Session session) async {
    saveCalls++;
    final gate = saveGate;
    if (gate != null) await gate.future;
    if (failOnSave) return Result.failure('save failed');
    _store[session.id] = session;
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String id) async => Result.success(_store[id]);

  @override
  Future<Result<List<Session>>> getAll() async =>
      Result.success(_store.values.toList());

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async => Result.success(0);

  @override
  Future<Result<int>> getWeeklyDurationMs({required String studentId, required SessionType? type}) async => Result.success(0);

  @override
  Future<Result<int>> getTodaySessionCount(String studentId) async => Result.success(0);

  @override
  Future<Result<int>> getTodayCompletedSessionCount(String studentId) async =>
      Result.success(0);

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required String studentId, required SessionType? type}) async =>
      Result.success({});
}

/// Configurable repository for the daily-cap day-attribution tests
/// (#1458): each read can answer with a different notion of "today", so a
/// test can prove which one the service trusts.
class _DailyCapRepository extends SessionRepository {
  int todayDurationMs = 0;
  List<Session> todaySessions = const [];
  Map<String, dynamic> todayStats = const {};
  bool failOnTodayDurationMs = false;

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    if (failOnTodayDurationMs) return Result.failure('today duration failed');
    return Result.success(todayDurationMs);
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async =>
      Result.success(todaySessions);

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats(
          {required String studentId, required SessionType? type}) async =>
      Result.success(todayStats);
}

class _FakeNotificationService extends NotificationService {
  int showNotificationCalls = 0;
  int showSessionCompleteCalls = 0;
  int? lastSessionCompleteMinutes;

  @override
  Future<Result<void>> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
    String? channelId,
    String? channelName,
    String? channelDescription,
  }) async {
    showNotificationCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showSessionComplete({
    required int id,
    required int minutes,
  }) async {
    showSessionCompleteCalls++;
    lastSessionCompleteMinutes = minutes;
    return Result.success(null);
  }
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
