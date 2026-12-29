import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/study_time.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';

class _FakeClock implements Clock {
  final DateTime fixed;
  _FakeClock(this.fixed);
  @override
  DateTime now() => fixed;
}

class InMemorySessionRepository extends SessionRepository {
  final Map<String, Session> _store = {};
  final Clock _clock;
  bool _failNextOperations = false;

  InMemorySessionRepository({super.clock})
    : _clock = clock ?? _FakeClock(DateTime(2024, 6, 15, 12, 0));

  void setFailNextOperations(bool fail) {
    _failNextOperations = fail;
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> save(String key, Session item) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    _store[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String key) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    return Result.success(_store[key]);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    _store.remove(key);
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final sessions = _store.values.toList();
    sessions.sort((a, b) => b.startTime.compareTo(a.startTime));
    return Result.success(sessions);
  }

  @override
  Future<Result<List<Session>>> getByDate(
    String studentId,
    DateTime date,
  ) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final start = DateTime(date.year, date.month, date.day);
    final end = DateTime(start.year, start.month, start.day + 1);
    final filtered = _store.values
        .where((s) => !s.startTime.isBefore(start) && s.startTime.isBefore(end))
        .toList();
    return Result.success(filtered);
  }

  @override
  Future<Result<List<Session>>> getByType(SessionType type) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    return Result.success(_store.values.where((s) => s.type == type).toList());
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    return Result.success(
      _store.values.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<Session>>> getBySubject(String subjectId) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    return Result.success(
      _store.values.where((s) => s.subjectId == subjectId).toList(),
    );
  }

  @override
  Future<Result<List<Session>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    return Result.success(
      _store.values
          .where((s) => s.studentId == studentId && s.subjectId == subjectId)
          .toList(),
    );
  }

  @override
  Future<Result<List<Session>>> getRecentSessionsForSubject(
    String subjectId, {
    int limit = 10,
  }) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final filtered = _store.values
        .where((s) => s.subjectId == subjectId)
        .toList();
    filtered.sort(
      (a, b) => b.startTime.millisecondsSinceEpoch.compareTo(
        a.startTime.millisecondsSinceEpoch,
      ),
    );
    return Result.success(filtered.take(limit).toList());
  }

  @override
  Future<Result<int>> getTotalStudyTimeForSubject(String subjectId) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final total = _store.values
        .where((s) => s.subjectId == subjectId)
        .fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    return Result.success(total);
  }

  @override
  Future<Result<List<Session>>> getActive(String studentId) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    return Result.success(_store.values.where((s) => s.isActive).toList());
  }

  // getTodayDurationMs is intentionally NOT overridden: the real
  // SessionRepository implementation computes it (interval-clipped to the
  // clock's calendar day) from getAll(), which this fake serves from _store.
  // Keeping the fake on the real code path is what lets the regression
  // tests below exercise running/cross-midnight sessions.

  @override
  Future<Result<List<Session>>> getScheduledLessons(String studentId) async {
    return Result.success(
      _store.values.where((s) => s.status == SessionStatus.planned).toList(),
    );
  }

  @override
  Future<Result<int>> getTodaySessionCount(String studentId) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final now = _clock.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(start.year, start.month, start.day + 1);
    final today = _store.values
        .where((s) => !s.startTime.isBefore(start) && s.startTime.isBefore(end))
        .toList();
    return Result.success(today.length);
  }

  @override
  Future<Result<int>> getTodayCompletedSessionCount(String studentId) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final now = _clock.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(start.year, start.month, start.day + 1);
    final today = _store.values
        .where(
          (s) =>
              !s.startTime.isBefore(start) &&
              s.startTime.isBefore(end) &&
              s.completed,
        )
        .toList();
    return Result.success(today.length);
  }

  @override
  Future<Result<int>> getWeeklyDurationMs({
    required String studentId,
    required SessionType? type,
  }) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    // Mirror of the real implementation: the calendar week (#1148).
    final now = _clock.now();
    final weekStart = startOfWeek(now);
    final weekEnd = startOfNextWeek(now);
    final total = _store.values
        .where(
          (s) =>
              !s.startTime.isBefore(weekStart) &&
              s.startTime.isBefore(weekEnd) &&
              (type == null || s.type == type),
        )
        .fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    return Result.success(total);
  }

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({
    required String studentId,
    required SessionType? type,
  }) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final now = _clock.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(start.year, start.month, start.day + 1);
    final sessions = _store.values
        .where(
          (s) =>
              !s.startTime.isBefore(start) &&
              s.startTime.isBefore(end) &&
              (type == null || s.type == type),
        )
        .toList();
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    final completed = sessions.where((s) => s.completed).length;
    final plannedMinutes = sessions.fold<int>(
      0,
      (sum, s) => sum + (s.plannedDurationMinutes ?? 0),
    );
    return Result.success({
      'totalMs': totalMs,
      'totalSeconds': totalMs ~/ 1000,
      'completedSessions': completed,
      'totalSessions': sessions.length,
      'plannedMinutes': plannedMinutes,
    });
  }

  @override
  Future<Result<Map<String, dynamic>>> getSubjectStats(
    String studentId,
    String subjectId,
  ) async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final sessions = _store.values
        .where((s) => s.subjectId == subjectId)
        .toList();
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    final totalQuestions = sessions.fold<int>(
      0,
      (sum, s) => sum + s.questionsAnswered,
    );
    final totalCorrect = sessions.fold<int>(
      0,
      (sum, s) => sum + s.correctAnswers,
    );
    return Result.success({
      'totalSessions': sessions.length,
      'totalDurationMs': totalMs,
      'totalQuestions': totalQuestions,
      'totalCorrect': totalCorrect,
      'avgScore': totalQuestions > 0
          ? (totalCorrect / totalQuestions * 100)
          : 0.0,
    });
  }

  @override
  Future<Result<List<Session>>> getStaleOrphaned() async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    final now = _clock.now();
    return Result.success(
      _store.values
          .where(
            (s) =>
                s.endTime == null &&
                !s.completed &&
                s.startTime.isBefore(now.subtract(const Duration(hours: 1))),
          )
          .toList(),
    );
  }

  @override
  Future<Result<void>> clearAll() async {
    if (_failNextOperations) return Result.failure('Simulated failure');
    _store.clear();
    return Result.success(null);
  }
}

Session createSession({
  String id = 's1',
  String studentId = 'stu1',
  String? subjectId = 'sub1',
  String? topicId,
  SessionType type = SessionType.practice,
  DateTime? startTime,
  DateTime? endTime,
  int? plannedDurationMinutes,
  int actualDurationMs = 0,
  int questionsAnswered = 0,
  int correctAnswers = 0,
  bool completed = false,
  SessionStatus status = SessionStatus.planned,
}) {
  return Session(
    id: id,
    studentId: studentId,
    subjectId: subjectId,
    topicId: topicId,
    type: type,
    startTime: startTime ?? DateTime(2024, 1, 1, 10, 0),
    endTime: endTime,
    plannedDurationMinutes: plannedDurationMinutes,
    actualDurationMs: actualDurationMs,
    questionsAnswered: questionsAnswered,
    correctAnswers: correctAnswers,
    completed: completed,
    status: status,
  );
}

void main() {
  group('InMemorySessionRepository', () {
    late _FakeClock clock;
    late InMemorySessionRepository repo;

    setUp(() {
      clock = _FakeClock(DateTime(2024, 6, 15, 12, 0));
      repo = InMemorySessionRepository(clock: clock);
    });

    group('save and get', () {
      test('stores and retrieves a session', () async {
        final session = createSession(id: 's1');
        await repo.save('s1', session);
        final result = await repo.get('s1');
        expect(result.isSuccess, isTrue);
        expect(result.data?.id, 's1');
      });

      test('returns null for non-existent', () async {
        final result = await repo.get('none');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('overwrites existing session', () async {
        await repo.save('s1', createSession(id: 's1', actualDurationMs: 100));
        await repo.save('s1', createSession(id: 's1', actualDurationMs: 200));
        final result = await repo.get('s1');
        expect(result.data?.actualDurationMs, 200);
      });
    });

    group('getAll', () {
      test('returns empty when store is empty', () async {
        final result = await repo.getAll();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('returns all sessions sorted by startTime desc', () async {
        await repo.save(
          's1',
          createSession(id: 's1', startTime: DateTime(2024, 1, 1, 10, 0)),
        );
        await repo.save(
          's2',
          createSession(id: 's2', startTime: DateTime(2024, 1, 2, 10, 0)),
        );
        await repo.save(
          's3',
          createSession(id: 's3', startTime: DateTime(2024, 1, 3, 10, 0)),
        );
        final result = await repo.getAll();
        expect(result.data?.length, 3);
        expect(result.data![0].id, 's3');
        expect(result.data![2].id, 's1');
      });
    });

    group('getByDate', () {
      final day = DateTime(2024, 1, 15);

      test('returns sessions for given date', () async {
        await repo.save(
          's1',
          createSession(id: 's1', startTime: DateTime(2024, 1, 15, 10, 0)),
        );
        await repo.save(
          's2',
          createSession(id: 's2', startTime: DateTime(2024, 1, 15, 14, 0)),
        );
        await repo.save(
          's3',
          createSession(id: 's3', startTime: DateTime(2024, 1, 16, 10, 0)),
        );
        final result = await repo.getByDate('stu1', day);
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 2);
      });

      test('returns empty when no sessions match date', () async {
        await repo.save(
          's1',
          createSession(id: 's1', startTime: DateTime(2024, 1, 10)),
        );
        final result = await repo.getByDate('stu1', day);
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('handles date boundaries correctly', () async {
        await repo.save(
          's1',
          createSession(id: 's1', startTime: DateTime(2024, 1, 15, 0, 0, 0)),
        );
        await repo.save(
          's2',
          createSession(id: 's2', startTime: DateTime(2024, 1, 15, 23, 59, 59)),
        );
        final result = await repo.getByDate('stu1', day);
        expect(result.data?.length, 2);
      });
    });

    group('getByType', () {
      test('filters by session type', () async {
        await repo.save(
          's1',
          createSession(id: 's1', type: SessionType.practice),
        );
        await repo.save(
          's2',
          createSession(id: 's2', type: SessionType.tutoring),
        );
        await repo.save(
          's3',
          createSession(id: 's3', type: SessionType.practice),
        );
        final result = await repo.getByType(SessionType.practice);
        expect(result.data?.length, 2);
      });
    });

    group('getByStudent', () {
      test('filters by student', () async {
        await repo.save('s1', createSession(id: 's1', studentId: 'stu1'));
        await repo.save('s2', createSession(id: 's2', studentId: 'stu2'));
        final result = await repo.getByStudent('stu1');
        expect(result.data?.length, 1);
      });
    });

    group('getBySubject', () {
      test('filters by subject', () async {
        await repo.save('s1', createSession(id: 's1', subjectId: 'math'));
        await repo.save('s2', createSession(id: 's2', subjectId: 'physics'));
        final result = await repo.getBySubject('math');
        expect(result.data?.length, 1);
      });
    });

    group('getByStudentAndSubject', () {
      test('filters by both student and subject', () async {
        await repo.save(
          's1',
          createSession(id: 's1', studentId: 'stu1', subjectId: 'math'),
        );
        await repo.save(
          's2',
          createSession(id: 's2', studentId: 'stu1', subjectId: 'physics'),
        );
        await repo.save(
          's3',
          createSession(id: 's3', studentId: 'stu2', subjectId: 'math'),
        );
        final result = await repo.getByStudentAndSubject('stu1', 'math');
        expect(result.data?.length, 1);
      });
    });

    group('getRecentSessionsForSubject', () {
      test('returns most recent sessions within limit', () async {
        await repo.save(
          's1',
          createSession(
            id: 's1',
            subjectId: 'math',
            startTime: DateTime(2024, 1, 1),
          ),
        );
        await repo.save(
          's2',
          createSession(
            id: 's2',
            subjectId: 'math',
            startTime: DateTime(2024, 1, 2),
          ),
        );
        await repo.save(
          's3',
          createSession(
            id: 's3',
            subjectId: 'math',
            startTime: DateTime(2024, 1, 3),
          ),
        );
        final result = await repo.getRecentSessionsForSubject('math', limit: 2);
        expect(result.data?.length, 2);
        expect(result.data![0].id, 's3');
      });
    });

    group('getActive', () {
      test('returns active sessions', () async {
        await repo.save(
          's1',
          createSession(
            id: 's1',
            endTime: DateTime(2024, 1, 1),
            completed: true,
          ),
        );
        await repo.save(
          's2',
          createSession(id: 's2', endTime: null, completed: false),
        );
        final result = await repo.getActive('stu1');
        expect(result.data?.length, 1);
        expect(result.data![0].id, 's2');
      });
    });

    group('getTodayDurationMs', () {
      test('returns total duration for today', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(id: 's1', startTime: today, actualDurationMs: 5000),
        );
        await repo.save(
          's2',
          createSession(id: 's2', startTime: today, actualDurationMs: 3000),
        );
        final result = await repo.getTodayDurationMs('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 8000);
      });

      test('returns 0 when no sessions today', () async {
        final result = await repo.getTodayDurationMs('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });

      test(
        'counts a running session up to now even though it persisted 0ms',
        () async {
          // Regression (#879): a session still in progress is persisted with
          // actualDurationMs == 0 until it completes, so summing persisted
          // durations missed it entirely at the evening overwork check.
          final eveningRepo = InMemorySessionRepository(
            clock: _FakeClock(DateTime(2024, 6, 15, 21, 0)),
          );
          await eveningRepo.save(
            'running',
            createSession(
              id: 'running',
              startTime: DateTime(2024, 6, 15, 16, 0),
              endTime: null,
              actualDurationMs: 0,
              status: SessionStatus.inProgress,
            ),
          );
          // This process started the session at 16:00 and is still running it.
          eveningRepo.registerLiveSession(
            'running',
            at: DateTime(2024, 6, 15, 16, 0),
          );

          final result = await eveningRepo.getTodayDurationMs('stu1');

          expect(result.isSuccess, isTrue);
          expect(result.data, const Duration(hours: 5).inMilliseconds);
        },
      );

      test('caps a running timer session at its planned duration (#3483)', () async {
        // The timer would have stopped at the planned duration,
        // so counting past it made today's total drop on finalization.
        final repoWithClock = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 15, 15, 0)),
        );
        await repoWithClock.save('killed', createSession(
          id: 'killed',
          startTime: DateTime(2024, 6, 15, 13, 0),
          endTime: null,
          plannedDurationMinutes: 25,
          actualDurationMs: 0,
          status: SessionStatus.inProgress,
        ));
        repoWithClock.registerLiveSession('killed', at: DateTime(2024, 6, 15, 13, 0));

        final result = await repoWithClock.getTodayDurationMs('stu1');

        expect(result.isSuccess, isTrue);
        expect(result.data, const Duration(minutes: 25).inMilliseconds);
      });

      test('a crashed in-progress row never counts its downtime (#1884)', () async {
        // Start 16:00, planned 30 min, crash, re-open 21:00: without live
        // tracking the row credited 5h of app downtime as study time.
        final eveningRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 15, 21, 0)),
        );
        await eveningRepo.save('crashed', createSession(
          id: 'crashed',
          startTime: DateTime(2024, 6, 15, 16, 0),
          endTime: null,
          plannedDurationMinutes: 30,
          actualDurationMs: 0,
          status: SessionStatus.inProgress,
        ));
        // This process started the session at 16:00 and is still running it.
        eveningRepo.registerLiveSession('running', at: DateTime(2024, 6, 15, 16, 0));

        final result = await eveningRepo.getTodayDurationMs('stu1');

        expect(result.isSuccess, isTrue);
        expect(result.data, 0,
            reason: 'an in-progress row this process did not start is an '
                'orphan; its downtime is not study time');
      });

      test('a crashed row with persisted studied time counts only that time (#1884)', () async {
        final eveningRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 15, 21, 0)),
        );
        await eveningRepo.save('crashed', createSession(
          id: 'crashed',
          startTime: DateTime(2024, 6, 15, 16, 0),
          endTime: null,
          plannedDurationMinutes: 30,
          actualDurationMs: const Duration(minutes: 20).inMilliseconds,
          status: SessionStatus.inProgress,
        ));

        final result = await eveningRepo.getTodayDurationMs('stu1');

        expect(result.data, const Duration(minutes: 20).inMilliseconds);
      });

      test('paused time is not counted once actualDurationMs is persisted (#1884)', () async {
        final eveningRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 15, 21, 0)),
        );
        await eveningRepo.save('paused', createSession(
          id: 'paused',
          startTime: DateTime(2024, 6, 15, 16, 0),
          endTime: null,
          plannedDurationMinutes: 60,
          actualDurationMs: const Duration(minutes: 15).inMilliseconds,
          status: SessionStatus.inProgress,
        ));
        // The row was unregistered on pause: 5h wall clock, 15min studied.
        final result = await eveningRepo.getTodayDurationMs('stu1');

        expect(result.data, const Duration(minutes: 15).inMilliseconds,
            reason: 'a paused row counts its persisted studied time, not '
                'the wall-clock span including the pause');
      });

      test('a live session resumed after a pause excludes the pause gap (#1884)', () async {
        final eveningRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 15, 21, 0)),
        );
        await eveningRepo.save('live', createSession(
          id: 'live',
          startTime: DateTime(2024, 6, 15, 16, 0),
          endTime: null,
          plannedDurationMinutes: 60,
          actualDurationMs: const Duration(minutes: 15).inMilliseconds,
          status: SessionStatus.inProgress,
        ));
        // Resumed at 20:50 with 15 studied minutes: count 15min + 10min.
        eveningRepo.registerLiveSession(
          'live',
          baseElapsedMs: const Duration(minutes: 15).inMilliseconds,
          at: DateTime(2024, 6, 15, 20, 50),
        );

        final result = await eveningRepo.getTodayDurationMs('stu1');

        expect(result.data, const Duration(minutes: 25).inMilliseconds,
            reason: 'the 4h50 pause must not be credited');
      });

      test('splits a session spanning midnight between the two days', () async {
        // Regression (#879): 23:00-02:00 used to be attributed wholly to
        // its start day, leaving the spill-over day at 0.
        Session crossMidnight() => createSession(
          id: 'cross',
          startTime: DateTime(2024, 6, 15, 23, 0),
          endTime: DateTime(2024, 6, 16, 2, 0),
          actualDurationMs: const Duration(hours: 3).inMilliseconds,
          completed: true,
          status: SessionStatus.completed,
        );

        final beforeMidnightRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 15, 23, 30)),
        );
        await beforeMidnightRepo.save('cross', crossMidnight());
        // 23:00 to midnight is the first day's 1h share of the 3h session.
        expect(
          (await beforeMidnightRepo.getTodayDurationMs('stu1')).data,
          const Duration(hours: 1).inMilliseconds,
        );

        final afterMidnightRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 16, 2, 0)),
        );
        await afterMidnightRepo.save('cross', crossMidnight());
        expect(
          (await afterMidnightRepo.getTodayDurationMs('stu1')).data,
          const Duration(hours: 2).inMilliseconds,
        );
      });

      test('planned lessons that never started do not count', () async {
        // Regression (#879): a merely booked lesson — earlier today and
        // missed, or still upcoming tonight — contributes no study time.
        final eveningRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2024, 6, 15, 21, 0)),
        );
        await eveningRepo.save(
          'missed',
          createSession(
            id: 'missed',
            startTime: DateTime(2024, 6, 15, 10, 0),
            endTime: null,
            actualDurationMs: 0,
            status: SessionStatus.planned,
          ),
        );
        await eveningRepo.save(
          'upcoming',
          createSession(
            id: 'upcoming',
            startTime: DateTime(2024, 6, 15, 22, 0),
            endTime: null,
            actualDurationMs: 0,
            status: SessionStatus.planned,
          ),
        );

        final result = await eveningRepo.getTodayDurationMs('stu1');

        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });

      test(
        'finished sessions keep their recorded duration, not wall-clock span',
        () async {
          // A completed session whose timer excluded paused time: 2h wall
          // clock, 30min recorded. The recorded duration must win.
          final repoWithClock = InMemorySessionRepository(
            clock: _FakeClock(DateTime(2024, 6, 15, 21, 0)),
          );
          await repoWithClock.save(
            'paused',
            createSession(
              id: 'paused',
              startTime: DateTime(2024, 6, 15, 10, 0),
              endTime: DateTime(2024, 6, 15, 12, 0),
              actualDurationMs: const Duration(minutes: 30).inMilliseconds,
              completed: true,
              status: SessionStatus.completed,
            ),
          );

          final result = await repoWithClock.getTodayDurationMs('stu1');

          expect(result.data, const Duration(minutes: 30).inMilliseconds);
        },
      );
    });

    group('getConsecutiveStudyDays', () {
      test('propagates a failed session read as Result.failure, never a '
          '0-day streak (architect-marker: failure-as-empty)', () async {
        repo.setFailNextOperations(true);

        final result = await repo.getConsecutiveStudyDays();

        expect(result.isFailure, isTrue);
        // The whole point of the marker: a failure must not masquerade
        // as a plausible empty streak.
        expect(result.data, isNull);
      });

      test('bridges a planned rest day between study days (#3958)', () async {
        final restRepo = InMemorySessionRepository(
          clock: _FakeClock(DateTime(2026, 3, 21, 12, 0)),
        );
        await restRepo.save(
          'before-rest',
          createSession(
            id: 'before-rest',
            startTime: DateTime(2026, 3, 19, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );

        // Without rest days the missing 20th breaks the run: 0.
        final withoutRest = await restRepo.getConsecutiveStudyDays();
        expect(withoutRest.isSuccess, isTrue);
        expect(withoutRest.data, 0);

        // The planned rest day is neutral: the run before it survives.
        final withRest = await restRepo.getConsecutiveStudyDays(
          restDays: {DateTime(2026, 3, 20)},
        );
        expect(withRest.isSuccess, isTrue);
        expect(withRest.data, 1);
      });
    });

    group('getTodayDurationBySubject', () {
      test('returns per-subject durations for today', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(
            id: 's1',
            startTime: today,
            subjectId: 'math',
            actualDurationMs: 5000,
          ),
        );
        await repo.save(
          's2',
          createSession(
            id: 's2',
            startTime: today,
            subjectId: 'physics',
            actualDurationMs: 3000,
          ),
        );
        await repo.save(
          's3',
          createSession(
            id: 's3',
            startTime: today,
            subjectId: 'math',
            actualDurationMs: 2000,
          ),
        );
        final result = await repo.getTodayDurationBySubject('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, containsPair('math', 7000));
        expect(result.data, containsPair('physics', 3000));
      });

      test('returns empty map when no sessions today', () async {
        final result = await repo.getTodayDurationBySubject('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('omits sessions without subjectId', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(
            id: 's1',
            startTime: today,
            subjectId: null,
            actualDurationMs: 5000,
          ),
        );
        await repo.save(
          's2',
          createSession(
            id: 's2',
            startTime: today,
            subjectId: 'math',
            actualDurationMs: 3000,
          ),
        );
        final result = await repo.getTodayDurationBySubject('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, containsPair('math', 3000));
        // Sessions without subjectId are excluded from the per-subject map.
        expect(result.data!.keys, isNotEmpty);
        expect(result.data!.keys, everyElement(isA<String>()));
      });

      test('partitions the same interval as getTodayDurationMs for '
          'completed, running and midnight-spanning sessions', () async {
        // clock is fixed at 2024-06-15 12:00.
        await repo.save(
          'done',
          createSession(
            id: 'done',
            startTime: DateTime(2024, 6, 15, 9, 0),
            endTime: DateTime(2024, 6, 15, 10, 0),
            actualDurationMs: const Duration(hours: 1).inMilliseconds,
            completed: true,
            status: SessionStatus.completed,
            subjectId: 'math',
          ),
        );
        await repo.save(
          'running',
          createSession(
            id: 'running',
            startTime: DateTime(2024, 6, 15, 10, 0),
            endTime: null,
            actualDurationMs: 0,
            status: SessionStatus.inProgress,
            subjectId: 'physics',
          ),
        );
        // actually running it (#1884): register it like the timer service.
        repo.registerLiveSession('running', at: DateTime(2024, 6, 15, 10, 0));
        await repo.save(
          'cross',
          createSession(
            id: 'cross',
            startTime: DateTime(2024, 6, 14, 23, 30),
            endTime: DateTime(2024, 6, 15, 0, 30),
            actualDurationMs: const Duration(hours: 1).inMilliseconds,
            completed: true,
            status: SessionStatus.completed,
            subjectId: 'math',
          ),
        );

        final bySubject = await repo.getTodayDurationBySubject('stu1');
        final total = await repo.getTodayDurationMs('stu1');

        expect(bySubject.isSuccess, isTrue);
        expect(total.isSuccess, isTrue);
        // completed 1h + running 2h + half of the midnight session.
        expect(
          bySubject.data,
          containsPair('physics', const Duration(hours: 2).inMilliseconds),
        );
        expect(
          bySubject.data,
          containsPair('math', const Duration(minutes: 90).inMilliseconds),
        );
        expect(
          bySubject.data!.values.fold<int>(0, (sum, ms) => sum + ms),
          total.data,
        );
      });
    });

    group('getTodaySessionCount', () {
      test('returns count of today sessions', () async {
        final today = clock.now();
        await repo.save('s1', createSession(id: 's1', startTime: today));
        await repo.save('s2', createSession(id: 's2', startTime: today));
        final result = await repo.getTodaySessionCount('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 2);
      });

      test('returns 0 when no sessions today', () async {
        final result = await repo.getTodaySessionCount('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });
    });

    group('getTodayCompletedSessionCount', () {
      test('returns count of completed today sessions', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(id: 's1', startTime: today, completed: true),
        );
        await repo.save(
          's2',
          createSession(id: 's2', startTime: today, completed: false),
        );
        final result = await repo.getTodayCompletedSessionCount('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 1);
      });

      test('returns 0 when no completed sessions today', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(id: 's1', startTime: today, completed: false),
        );
        final result = await repo.getTodayCompletedSessionCount('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });
    });

    group('getWeeklyDurationMs', () {
      test('sums weekly session durations', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(id: 's1', startTime: today, actualDurationMs: 1000),
        );
        await repo.save(
          's2',
          createSession(
            id: 's2',
            startTime: today.subtract(const Duration(days: 3)),
            actualDurationMs: 2000,
          ),
        );
        final result = await repo.getWeeklyDurationMs(
          studentId: 'stu1',
          type: null,
        );
        expect(result.isSuccess, isTrue);
        expect(result.data, 3000);
      });

      test('excludes sessions older than 7 days', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(id: 's1', startTime: today, actualDurationMs: 1000),
        );
        await repo.save(
          's2',
          createSession(
            id: 's2',
            startTime: today.subtract(const Duration(days: 10)),
            actualDurationMs: 5000,
          ),
        );
        final result = await repo.getWeeklyDurationMs(
          studentId: 'stu1',
          type: null,
        );
        expect(result.isSuccess, isTrue);
        expect(result.data, 1000);
      });

      test('returns 0 when no sessions this week', () async {
        final result = await repo.getWeeklyDurationMs(
          studentId: 'stu1',
          type: null,
        );
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });

      test('uses the calendar week, not a rolling 7 days (#1148)', () async {
        // Clock is Saturday 2024-06-15: the calendar week runs Mon
        // 2024-06-10 to Mon 2024-06-17.
        final weekStart = startOfWeek(clock.now());
        await repo.save(
          'in',
          createSession(id: 'in', startTime: weekStart, actualDurationMs: 1000),
        );
        await repo.save(
          'out',
          createSession(
            id: 'out',
            startTime: weekStart.subtract(const Duration(minutes: 1)),
            actualDurationMs: 2000,
          ),
        );
        final result = await repo.getWeeklyDurationMs(
          studentId: 'stu1',
          type: null,
        );
        expect(
          result.data,
          1000,
          reason: 'the Sunday-before record is outside the Monday-based week',
        );
      });

      test(
        'filters by explicit type; null counts every type (#2686)',
        () async {
          final today = clock.now();
          await repo.save(
            'f1',
            createSession(
              id: 'f1',
              type: SessionType.focus,
              startTime: today,
              actualDurationMs: 1000,
            ),
          );
          await repo.save(
            't1',
            createSession(
              id: 't1',
              type: SessionType.tutoring,
              startTime: today.subtract(const Duration(days: 3)),
              actualDurationMs: 2000,
            ),
          );

          final focusOnly = await repo.getWeeklyDurationMs(
            studentId: 'stu1',
            type: SessionType.focus,
          );
          final all = await repo.getWeeklyDurationMs(
            studentId: 'stu1',
            type: null,
          );

          expect(focusOnly.data, 1000);
          expect(all.data, 3000);
        },
      );
    });

    group('getScheduledLessons', () {
      test('returns only planned sessions', () async {
        await repo.save(
          's1',
          createSession(id: 's1', status: SessionStatus.planned),
        );
        await repo.save(
          's2',
          createSession(id: 's2', status: SessionStatus.inProgress),
        );
        await repo.save(
          's3',
          createSession(id: 's3', status: SessionStatus.completed),
        );
        final lessons = await repo.getScheduledLessons('stu1');
        expect(lessons.data!.length, 1);
        expect(lessons.data!.first.id, 's1');
      });

      test('returns empty when no planned sessions', () async {
        await repo.save(
          's1',
          createSession(id: 's1', status: SessionStatus.completed),
        );
        final lessons = await repo.getScheduledLessons('stu1');
        expect(lessons.data, isEmpty);
      });
    });

    group('getStaleOrphaned', () {
      test('returns sessions with no endTime and older than 1 hour', () async {
        final oldStart = clock.now().subtract(const Duration(hours: 2));
        await repo.save(
          's1',
          createSession(id: 's1', startTime: oldStart, completed: false),
        );
        await repo.save(
          's2',
          createSession(id: 's2', startTime: clock.now(), completed: false),
        );
        final result = await repo.getStaleOrphaned();
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 1);
        expect(result.data![0].id, 's1');
      });

      test('excludes completed sessions', () async {
        final oldStart = clock.now().subtract(const Duration(hours: 2));
        await repo.save(
          's1',
          createSession(id: 's1', startTime: oldStart, completed: true),
        );
        final result = await repo.getStaleOrphaned();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('excludes sessions with endTime set', () async {
        final oldStart = clock.now().subtract(const Duration(hours: 2));
        await repo.save(
          's1',
          createSession(
            id: 's1',
            startTime: oldStart,
            endTime: oldStart.add(const Duration(hours: 1)),
            completed: false,
          ),
        );
        final result = await repo.getStaleOrphaned();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });
    });

    group('getTodayStats', () {
      test('returns correct stats', () async {
        final today = clock.now();
        await repo.save(
          's1',
          createSession(
            id: 's1',
            startTime: today,
            actualDurationMs: 5000,
            completed: true,
            plannedDurationMinutes: 30,
          ),
        );
        final result = await repo.getTodayStats(studentId: 'stu1', type: null);
        expect(result.isSuccess, isTrue);
        expect(result.data!['totalMs'], 5000);
        expect(result.data!['completedSessions'], 1);
        expect(result.data!['totalSessions'], 1);
      });

      test(
        'filters by explicit type; tutor session does not count (#2686)',
        () async {
          final today = clock.now();
          await repo.save(
            'f1',
            createSession(
              id: 'f1',
              type: SessionType.focus,
              startTime: today,
              actualDurationMs: 5000,
              completed: true,
              plannedDurationMinutes: 30,
            ),
          );
          await repo.save(
            't1',
            createSession(
              id: 't1',
              type: SessionType.tutoring,
              startTime: today,
              actualDurationMs: 3000,
              completed: true,
              plannedDurationMinutes: 45,
            ),
          );

          final focusOnly = await repo.getTodayStats(
            studentId: 'stu1',
            type: SessionType.focus,
          );
          expect(focusOnly.data!['totalMs'], 5000);
          expect(focusOnly.data!['completedSessions'], 1);
          expect(focusOnly.data!['totalSessions'], 1);
          expect(focusOnly.data!['plannedMinutes'], 30);

          final all = await repo.getTodayStats(studentId: 'stu1', type: null);
          expect(all.data!['totalMs'], 8000);
          expect(all.data!['totalSessions'], 2);
        },
      );
    });

    group('getSubjectStats', () {
      test('returns correct subject stats', () async {
        await repo.save(
          's1',
          createSession(
            id: 's1',
            subjectId: 'math',
            actualDurationMs: 5000,
            questionsAnswered: 10,
            correctAnswers: 7,
          ),
        );
        final result = await repo.getSubjectStats('stu1', 'math');
        expect(result.isSuccess, isTrue);
        expect(result.data!['totalSessions'], 1);
        expect(result.data!['totalDurationMs'], 5000);
        expect(result.data!['avgScore'], 70.0);
      });
    });

    group('delete and clear', () {
      test('removes a session', () async {
        await repo.save('s1', createSession(id: 's1'));
        await repo.delete('s1');
        expect((await repo.get('s1')).data, isNull);
      });

      test('clearAll removes all sessions', () async {
        await repo.save('s1', createSession(id: 's1'));
        await repo.save('s2', createSession(id: 's2'));
        await repo.clearAll();
        final result = await repo.getAll();
        expect(result.data, isEmpty);
      });
    });

    group('error-state: edge cases', () {
      test('get returns null for missing key', () async {
        expect((await repo.get('missing')).data, isNull);
      });

      test('delete on missing key does not throw', () async {
        final existing = createSession(id: 'keep', startTime: clock.now());
        await repo.save('keep', existing);

        final result = await repo.delete('nonexistent');

        expect(result.isSuccess, isTrue);
        expect((await repo.get('nonexistent')).data, isNull);
        expect((await repo.get('keep')).data?.id, 'keep');
      });

      test('getAll on empty returns empty list', () async {
        final result = await repo.getAll();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getByType with no matches returns empty', () async {
        final result = await repo.getByType(SessionType.tutoring);
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getTodayDurationMs with no sessions returns 0', () async {
        final result = await repo.getTodayDurationMs('stu1');
        expect(result.data, 0);
      });
    });

    group('error-state: store failure propagation', () {
      setUp(() {
        repo.setFailNextOperations(true);
      });

      test('getAll returns failure', () async {
        final result = await repo.getAll();
        expect(result.isFailure, isTrue);
      });

      test('get returns failure', () async {
        final result = await repo.get('s1');
        expect(result.isFailure, isTrue);
      });

      test('save returns failure', () async {
        final result = await repo.save('s1', createSession());
        expect(result.isFailure, isTrue);
      });

      test('delete returns failure', () async {
        final result = await repo.delete('s1');
        expect(result.isFailure, isTrue);
      });

      test('getByDate returns failure', () async {
        final result = await repo.getByDate('stu1', DateTime(2024, 1, 15));
        expect(result.isFailure, isTrue);
      });

      test('getByType returns failure', () async {
        final result = await repo.getByType(SessionType.practice);
        expect(result.isFailure, isTrue);
      });

      test('getByStudent returns failure', () async {
        final result = await repo.getByStudent('stu1');
        expect(result.isFailure, isTrue);
      });

      test('getBySubject returns failure', () async {
        final result = await repo.getBySubject('sub1');
        expect(result.isFailure, isTrue);
      });

      test('getByStudentAndSubject returns failure', () async {
        final result = await repo.getByStudentAndSubject('stu1', 'sub1');
        expect(result.isFailure, isTrue);
      });

      test('getRecentSessionsForSubject returns failure', () async {
        final result = await repo.getRecentSessionsForSubject('sub1');
        expect(result.isFailure, isTrue);
      });

      test('getTotalStudyTimeForSubject returns failure', () async {
        final result = await repo.getTotalStudyTimeForSubject('sub1');
        expect(result.isFailure, isTrue);
      });

      test('getActive returns failure', () async {
        final result = await repo.getActive('stu1');
        expect(result.isFailure, isTrue);
      });

      test('getTodayDurationMs returns failure', () async {
        final result = await repo.getTodayDurationMs('stu1');
        expect(result.isFailure, isTrue);
      });

      test('getTodaySessionCount returns failure', () async {
        final result = await repo.getTodaySessionCount('stu1');
        expect(result.isFailure, isTrue);
      });

      test('getTodayCompletedSessionCount returns failure', () async {
        final result = await repo.getTodayCompletedSessionCount('stu1');
        expect(result.isFailure, isTrue);
      });

      test('getWeeklyDurationMs returns failure', () async {
        final result = await repo.getWeeklyDurationMs(
          studentId: 'stu1',
          type: null,
        );
        expect(result.isFailure, isTrue);
      });

      test('getTodayDurationBySubject returns failure', () async {
        final result = await repo.getTodayDurationBySubject('stu1');
        expect(result.isFailure, isTrue);
        expect(result.error, 'Simulated failure');
      });

      test('getTodayStats returns failure', () async {
        final result = await repo.getTodayStats(studentId: 'stu1', type: null);
        expect(result.isFailure, isTrue);
      });

      test('getSubjectStats returns failure', () async {
        final result = await repo.getSubjectStats('stu1', 'sub1');
        expect(result.isFailure, isTrue);
      });

      test('clearAll returns failure', () async {
        final result = await repo.clearAll();
        expect(result.isFailure, isTrue);
      });

      test('getStaleOrphaned returns failure', () async {
        final result = await repo.getStaleOrphaned();
        expect(result.isFailure, isTrue);
      });

      test(
        'getConsecutiveStudyDays returns failure instead of success 0',
        () async {
          // Regression (#979): a failed session read was returned as a
          // successful 0-day streak, silently suppressing streak nudges.
          final result = await repo.getConsecutiveStudyDays();
          expect(result.isFailure, isTrue);
          expect(result.data, isNull);
          expect(result.error, 'Simulated failure');
        },
      );
    });

    group('getConsecutiveStudyDays', () {
      test(
        'returns success 0 for an empty store (distinct from failure)',
        () async {
          final result = await repo.getConsecutiveStudyDays();
          expect(result.isSuccess, isTrue);
          expect(result.data, 0);
        },
      );
    });
  });

  group('SessionRepository.getByDate (Hive-backed, calendar days)', () {
    late SessionRepository repository;

    setUpAll(() {
      Hive.registerAdapter(SessionAdapter());
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('session_repo_test_');
      Hive.init(dir.path);
      repository = SessionRepository();
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk(HiveBoxNames.sessionsTyped);
    });

    test('fall-back day: a session in the final local hour belongs to that day only', () async {
      // 2025-10-26 is 25 hours long in DST-observing zones (EU fall-back).
      // A fixed 24h span would end at 23:00 local and drop this session
      // from every day's query.
      await repository.save(
        'late',
        createSession(id: 'late', startTime: DateTime(2025, 10, 26, 23, 30)),
      );

      final ownDay = await repository.getByDate('stu1', DateTime(2025, 10, 26));
      expect(ownDay.isSuccess, isTrue);
      expect(ownDay.data!.map((s) => s.id), ['late']);

      final nextDay = await repository.getByDate(
        'stu1',
        DateTime(2025, 10, 27),
      );
      expect(nextDay.data, isEmpty);
    });

    test('spring-forward day: a session in the next day\'s first hour is not double-counted', () async {
      // 2025-03-30 is 23 hours long in DST-observing zones (EU spring-forward).
      // A fixed 24h span would end at 01:00 local on 2025-03-31 and count
      // this session in both days.
      await repository.save(
        'early',
        createSession(id: 'early', startTime: DateTime(2025, 3, 31, 0, 30)),
      );

      final transitionDay = await repository.getByDate(
        'stu1',
        DateTime(2025, 3, 30),
      );
      expect(transitionDay.data, isEmpty);

      final ownDay = await repository.getByDate('stu1', DateTime(2025, 3, 31));
      expect(ownDay.data!.map((s) => s.id), ['early']);
    });

    test('each session is attributed to exactly one calendar day', () async {
      await repository.save(
        'a',
        createSession(id: 'a', startTime: DateTime(2025, 10, 26, 1, 0)),
      );
      await repository.save(
        'b',
        createSession(id: 'b', startTime: DateTime(2025, 10, 26, 23, 30)),
      );
      await repository.save(
        'c',
        createSession(id: 'c', startTime: DateTime(2025, 10, 27, 0, 30)),
      );
      await repository.save(
        'd',
        createSession(id: 'd', startTime: DateTime(2025, 10, 27, 12, 0)),
      );

      final day1 = await repository.getByDate('stu1', DateTime(2025, 10, 26));
      final day2 = await repository.getByDate('stu1', DateTime(2025, 10, 27));
      expect(day1.data!.map((s) => s.id).toSet(), {'a', 'b'});
      expect(day2.data!.map((s) => s.id).toSet(), {'c', 'd'});
    });

    group('hasSchedulingConflict', () {
      test('returns false when no overlap', () async {
        await repository.save(
          's1',
          createSession(
            id: 's1',
            startTime: DateTime(2024, 1, 1, 10, 0),
            endTime: DateTime(2024, 1, 1, 11, 0),
          ),
        );
        final conflict = await repository.hasSchedulingConflict(
          studentId: 'stu1',
          startTime: DateTime(2024, 1, 1, 11, 30),
          durationMinutes: 30,
        );
        expect(conflict.data, isFalse);
      });

      test('returns true when overlapping', () async {
        await repository.save(
          's1',
          createSession(
            id: 's1',
            startTime: DateTime(2024, 1, 1, 10, 0),
            endTime: DateTime(2024, 1, 1, 11, 0),
          ),
        );
        final conflict = await repository.hasSchedulingConflict(
          studentId: 'stu1',
          startTime: DateTime(2024, 1, 1, 10, 30),
          durationMinutes: 30,
        );
        expect(conflict.data, isTrue);
      });

      test('excludes session by id', () async {
        await repository.save(
          's1',
          createSession(
            id: 's1',
            startTime: DateTime(2024, 1, 1, 10, 0),
            endTime: DateTime(2024, 1, 1, 11, 0),
          ),
        );
        final conflict = await repository.hasSchedulingConflict(
          studentId: 'stu1',
          startTime: DateTime(2024, 1, 1, 10, 30),
          durationMinutes: 30,
          excludeSessionId: 's1',
        );
        expect(conflict.data, isFalse);
      });
    });

    test('only the student booked at 10 has a conflict', () async {
      final ten = DateTime(2025, 1, 1, 10);
      await repository.save(
        'a',
        createSession(
          id: 'a',
          studentId: 'A',
          startTime: ten,
          plannedDurationMinutes: 30,
        ),
      );
      await repository.save(
        'b',
        createSession(
          id: 'b',
          studentId: 'B',
          startTime: ten.add(const Duration(hours: 1)),
          plannedDurationMinutes: 30,
        ),
      );
      for (final student in ['A', 'B']) {
        final result = await repository.hasSchedulingConflict(
          studentId: student,
          startTime: ten,
          durationMinutes: 30,
        );
        expect(result.data, student == 'A');
      }
    });

    test('two-student box: per-student reads never mix profiles, even after a restore', () async {
      // The sessions box is shared by every profile. getByDate,
      // getTodayStats and getWeeklyDurationMs must scope at the repository
      // boundary (#2876) instead of letting one profile's rows feed
      // another's daily cap, mentor context or dashboard.
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 10);
      await repository.save(
        'a1',
        createSession(
          id: 'a1',
          studentId: 'stuA',
          startTime: today,
          actualDurationMs: 1000,
          completed: true,
        ),
      );
      await repository.save(
        'b1',
        createSession(
          id: 'b1',
          studentId: 'stuB',
          startTime: today,
          actualDurationMs: 5000,
          completed: true,
        ),
      );

      expect(
        (await repository.getByDate('stuA', today)).data!.map((s) => s.id),
        ['a1'],
      );
      expect(
        (await repository.getByDate('stuB', today)).data!.map((s) => s.id),
        ['b1'],
      );
      expect(
        (await repository.getTodayStats(
          studentId: 'stuA',
          type: null,
        )).data!['totalMs'],
        1000,
      );
      expect(
        (await repository.getWeeklyDurationMs(
          studentId: 'stuA',
          type: null,
        )).data,
        1000,
      );
      expect(
        (await repository.getWeeklyDurationMs(
          studentId: 'stuB',
          type: null,
        )).data,
        5000,
      );

      // Restore: another device's sessions are imported, but the
      // student_id box is not part of the backup, so the current profile
      // must never inherit those rows.
      await repository.save(
        'restored',
        createSession(
          id: 'restored',
          studentId: 'other-device-student',
          startTime: today,
          actualDurationMs: 9000,
          completed: true,
        ),
      );
      expect(
        (await repository.getByDate('stuA', today)).data!.map((s) => s.id),
        ['a1'],
      );
      expect(
        (await repository.getTodayStats(
          studentId: 'stuA',
          type: null,
        )).data!['totalMs'],
        1000,
      );
      expect(
        (await repository.getWeeklyDurationMs(
          studentId: 'stuA',
          type: null,
        )).data,
        1000,
      );
    });

    test(
      'consecutive-day streak survives the EU spring-forward transition day',
      () async {
        // 2026-03-29 is 23h long in DST-observing zones. An absolute
        // 24h span back from 2026-03-30 midnight lands on 23:00 of the
        // transition day, which can never equal the stored calendar
        // midnight of a session started that day.
        repository = SessionRepository(
          clock: _FakeClock(DateTime(2026, 3, 30, 12, 0)),
        );
        await repository.init();
        await repository.save(
          'yesterday',
          createSession(
            id: 'yesterday',
            startTime: DateTime(2026, 3, 29, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );
        await repository.save(
          'today',
          createSession(
            id: 'today',
            startTime: DateTime(2026, 3, 30, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );

        final result = await repository.getConsecutiveStudyDays();
        expect(result.isSuccess, isTrue);
        expect(result.data, 2);
      },
    );

    test(
      'consecutive-day streak survives the EU fall-back transition day',
      () async {
        // 2026-10-25 is 25h long; an absolute 24h span back from
        // 2026-10-26 midnight lands on 01:00 of the transition day.
        repository = SessionRepository(
          clock: _FakeClock(DateTime(2026, 10, 26, 12, 0)),
        );
        await repository.init();
        await repository.save(
          'yesterday',
          createSession(
            id: 'yesterday',
            startTime: DateTime(2026, 10, 25, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );
        await repository.save(
          'today',
          createSession(
            id: 'today',
            startTime: DateTime(2026, 10, 26, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );

        final result = await repository.getConsecutiveStudyDays();
        expect(result.isSuccess, isTrue);
        expect(result.data, 2);
      },
    );

    test(
      'consecutive-day streak spans a transition day across three days',
      () async {
        repository = SessionRepository(
          clock: _FakeClock(DateTime(2026, 3, 30, 12, 0)),
        );
        await repository.init();
        await repository.save(
          'd-2',
          createSession(
            id: 'd-2',
            startTime: DateTime(2026, 3, 28, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );
        await repository.save(
          'd-1',
          createSession(
            id: 'd-1',
            startTime: DateTime(2026, 3, 29, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );
        await repository.save(
          'd0',
          createSession(
            id: 'd0',
            startTime: DateTime(2026, 3, 30, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );

        final result = await repository.getConsecutiveStudyDays();
        expect(result.isSuccess, isTrue);
        expect(result.data, 3);
      },
    );

    test('consecutive-day streak stops at a one-day gap', () async {
      repository = SessionRepository(
        clock: _FakeClock(DateTime(2026, 3, 30, 12, 0)),
      );
      await repository.init();
      await repository.save(
        'today',
        createSession(
          id: 'today',
          startTime: DateTime(2026, 3, 30, 10, 0),
          completed: true,
          actualDurationMs: 60000,
        ),
      );
      await repository.save(
        'two-days-ago',
        createSession(
          id: 'two-days-ago',
          startTime: DateTime(2026, 3, 28, 10, 0),
          completed: true,
          actualDurationMs: 60000,
        ),
      );

      final result = await repository.getConsecutiveStudyDays();
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });

    test('streak ending yesterday is preserved before studying today '
        '(#351 today-or-yesterday anchor)', () async {
      repository = SessionRepository(
        clock: _FakeClock(DateTime(2026, 3, 30, 9, 0)),
      );
      await repository.init();
      await repository.save(
        'd-2',
        createSession(
          id: 'd-2',
          startTime: DateTime(2026, 3, 28, 10, 0),
          completed: true,
          actualDurationMs: 60000,
        ),
      );
      await repository.save(
        'd-1',
        createSession(
          id: 'd-1',
          startTime: DateTime(2026, 3, 29, 10, 0),
          completed: true,
          actualDurationMs: 60000,
        ),
      );

      final result = await repository.getConsecutiveStudyDays();
      expect(result.isSuccess, isTrue);
      expect(result.data, 2);
    });

    test('yesterday-only streak survives the spring-forward day '
        '(#351 DST + anchor)', () async {
      repository = SessionRepository(
        clock: _FakeClock(DateTime(2026, 3, 30, 9, 0)),
      );
      await repository.init();
      await repository.save(
        'd-1',
        createSession(
          id: 'd-1',
          startTime: DateTime(2026, 3, 29, 10, 0),
          completed: true,
          actualDurationMs: 60000,
        ),
      );

      final result = await repository.getConsecutiveStudyDays();
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });

    test(
      'a cancelled lesson today does not extend the streak (#351)',
      () async {
        repository = SessionRepository(
          clock: _FakeClock(DateTime(2026, 3, 30, 12, 0)),
        );
        await repository.init();
        await repository.save(
          'yesterday',
          createSession(
            id: 'yesterday',
            startTime: DateTime(2026, 3, 29, 10, 0),
            completed: true,
            actualDurationMs: 60000,
          ),
        );
        // Explicit cancelled status, as cancelLesson now persists it.
        await repository.save(
          'cancelled-today',
          createSession(
            id: 'cancelled-today',
            startTime: DateTime(2026, 3, 30, 10, 0),
            completed: true,
            actualDurationMs: 0,
            status: SessionStatus.cancelled,
          ),
        );

        final result = await repository.getConsecutiveStudyDays();
        expect(result.isSuccess, isTrue);
        // Yesterday's real study still counts (grace anchor); the
        // cancelled lesson adds no day.
        expect(result.data, 1);
      },
    );

    test('a legacy cancelled lesson (completed:true, zero duration) '
        'does not count as a study day (#351)', () async {
      repository = SessionRepository(
        clock: _FakeClock(DateTime(2026, 3, 30, 12, 0)),
      );
      await repository.init();
      await repository.save(
        'today',
        createSession(
          id: 'today',
          startTime: DateTime(2026, 3, 30, 10, 0),
          completed: true,
          actualDurationMs: 0,
        ),
      );

      final result = await repository.getConsecutiveStudyDays();
      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
    });
  });

  // #2562 (architect-marker: canonical-study-time): the duration folds must
  // credit exactly [creditedStudyDurationMs], not the raw actualDurationMs.
  group('SessionRepository credited study-time folds (Hive-backed)', () {
    late SessionRepository repository;
    final now = DateTime(2026, 12, 18, 12, 0);

    setUpAll(() {
      if (!Hive.isAdapterRegistered(SessionAdapter().typeId)) {
        Hive.registerAdapter(SessionAdapter());
      }
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp(
        'session_repo_credit_test_',
      );
      Hive.init(dir.path);
      repository = SessionRepository(clock: _FakeClock(now));
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk(HiveBoxNames.sessionsTyped);
    });

    Future<void> seedMixedMathSessions() async {
      // Recorded duration: the measured value wins over the 1h span.
      await repository.save(
        'recorded',
        createSession(
          id: 'recorded',
          subjectId: 'math',
          startTime: now.subtract(const Duration(hours: 1)),
          endTime: now,
          actualDurationMs: 5000,
          completed: true,
        ),
      );
      // Legacy ended row: no recorded duration, credits its span.
      await repository.save(
        'legacy-ended',
        createSession(
          id: 'legacy-ended',
          subjectId: 'math',
          startTime: now.subtract(const Duration(minutes: 20)),
          endTime: now,
          status: SessionStatus.completed,
        ),
      );
      // Running row: credits capped elapsed time.
      await repository.save(
        'running',
        createSession(
          id: 'running',
          subjectId: 'math',
          startTime: now.subtract(const Duration(minutes: 10)),
          status: SessionStatus.inProgress,
          plannedDurationMinutes: 180,
        ),
      );
      // Dismissed missed lesson: cancelled + endTime must credit nothing.
      await repository.save(
        'dismissed-missed',
        createSession(
          id: 'dismissed-missed',
          subjectId: 'math',
          startTime: now.subtract(const Duration(days: 1)),
          endTime: now,
          status: SessionStatus.cancelled,
          plannedDurationMinutes: 45,
        ),
      );
      // Booked lesson: planned minutes are never studied minutes.
      await repository.save(
        'future-planned',
        createSession(
          id: 'future-planned',
          subjectId: 'math',
          startTime: now.add(const Duration(days: 1)),
          plannedDurationMinutes: 30,
        ),
      );
      // Another subject must not leak into the subject fold.
      await repository.save(
        'science',
        createSession(
          id: 'science',
          subjectId: 'science',
          startTime: now.subtract(const Duration(hours: 1)),
          actualDurationMs: 9999,
          completed: true,
        ),
      );
    }

    test(
      'getTotalStudyTimeForSubject credits canonical durations only',
      () async {
        await seedMixedMathSessions();

        final result = await repository.getTotalStudyTimeForSubject('math');
        expect(result.isSuccess, isTrue);
        expect(
          result.data,
          5000 +
              const Duration(minutes: 20).inMilliseconds +
              const Duration(minutes: 10).inMilliseconds,
        );
      },
    );

    test('getSubjectStats credits canonical durations', () async {
      await repository.save(
        'scored',
        createSession(
          id: 'scored',
          subjectId: 'math',
          startTime: now.subtract(const Duration(hours: 2)),
          actualDurationMs: 5000,
          completed: true,
          questionsAnswered: 10,
          correctAnswers: 7,
        ),
      );
      // Dismissed missed lesson: its endTime span is not study time.
      await repository.save(
        'dismissed-missed',
        createSession(
          id: 'dismissed-missed',
          subjectId: 'math',
          startTime: now.subtract(const Duration(days: 1)),
          endTime: now,
          status: SessionStatus.cancelled,
        ),
      );

      final result = await repository.getSubjectStats('stu1', 'math');
      expect(result.isSuccess, isTrue);
      expect(result.data!['totalDurationMs'], 5000);
      expect(result.data!['avgScore'], 70.0);
    });
  });

  group('Canonical study time (#2241)', () {
    final now = DateTime(2024, 6, 15, 21, 0);

    test('completed session counts its recorded duration', () {
      final s = createSession(
        id: 'completed',
        startTime: DateTime(2024, 6, 15, 10, 0),
        endTime: DateTime(2024, 6, 15, 11, 0),
        actualDurationMs: const Duration(minutes: 45).inMilliseconds,
        completed: true,
        status: SessionStatus.completed,
      );
      expect(
        creditedStudyDurationMs(s, now),
        const Duration(minutes: 45).inMilliseconds,
      );
    });

    test('completed session without a recorded duration counts its span', () {
      final s = createSession(
        id: 'completed-span',
        startTime: DateTime(2024, 6, 15, 10, 0),
        endTime: DateTime(2024, 6, 15, 11, 0),
        completed: true,
        status: SessionStatus.completed,
      );
      expect(
        creditedStudyDurationMs(s, now),
        const Duration(hours: 1).inMilliseconds,
      );
    });

    test(
      'running session counts only elapsed time, never a planned length',
      () {
        final s = createSession(
          id: 'running',
          startTime: DateTime(2024, 6, 15, 20, 0),
          plannedDurationMinutes: 90,
          status: SessionStatus.inProgress,
        );
        expect(
          creditedStudyDurationMs(s, now),
          const Duration(hours: 1).inMilliseconds,
        );
      },
    );

    test('future planned lesson counts nothing', () {
      final s = createSession(
        id: 'future',
        startTime: DateTime(2024, 6, 16, 10, 0),
        plannedDurationMinutes: 90,
      );
      expect(creditedStudyDurationMs(s, now), 0);
    });

    test('cancelled session counts nothing even with an end time', () {
      final s = createSession(
        id: 'cancelled',
        startTime: DateTime(2024, 6, 15, 10, 0),
        endTime: DateTime(2024, 6, 15, 11, 0),
        status: SessionStatus.cancelled,
      );
      expect(creditedStudyDurationMs(s, now), 0);
    });

    test(
      'midnight-spanning session is split across days and sums to its total',
      () {
        final s = createSession(
          id: 'cross',
          startTime: DateTime(2024, 6, 15, 23, 0),
          endTime: DateTime(2024, 6, 16, 2, 0),
          actualDurationMs: const Duration(hours: 3).inMilliseconds,
          completed: true,
          status: SessionStatus.completed,
        );
        final day1 = creditedStudyMsInWindow(
          s,
          DateTime(2024, 6, 15),
          DateTime(2024, 6, 16),
          now,
        );
        final day2 = creditedStudyMsInWindow(
          s,
          DateTime(2024, 6, 16),
          DateTime(2024, 6, 17),
          now,
        );
        expect(day1, const Duration(hours: 1).inMilliseconds);
        expect(day2, const Duration(hours: 2).inMilliseconds);
        expect(day1 + day2, creditedStudyDurationMs(s, now));
      },
    );
  });
}
