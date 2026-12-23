import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/utils/study_time.dart';

void main() {
  final now = DateTime(2026, 12, 18, 12, 0);

  Session session({
    String id = 's1',
    SessionStatus status = SessionStatus.planned,
    DateTime? startTime,
    DateTime? endTime,
    int actualDurationMs = 0,
    int? plannedDurationMinutes,
    bool completed = false,
    SessionType type = SessionType.practice,
  }) {
    return Session(
      id: id,
      studentId: 'stu1',
      type: type,
      startTime: startTime ?? now,
      endTime: endTime,
      actualDurationMs: actualDurationMs,
      plannedDurationMinutes: plannedDurationMinutes,
      status: status,
      completed: completed,
    );
  }

  StudentAttempt attempt({
    String id = 'a1',
    DateTime? timestamp,
    int timeSpentMs = 0,
  }) {
    return StudentAttempt(
      id: id,
      studentId: 'stu1',
      questionId: 'q1',
      subjectId: 'sub1',
      timeSpentMs: timeSpentMs,
      timestamp: timestamp ?? now,
    );
  }

  group('creditedStudyDurationMs', () {
    test('a recorded duration wins over status and wall-clock span', () {
      final s = session(
        status: SessionStatus.cancelled,
        startTime: now.subtract(const Duration(hours: 2)),
        endTime: now,
        actualDurationMs: const Duration(minutes: 25).inMilliseconds,
      );
      expect(creditedStudyDurationMs(s, now),
          const Duration(minutes: 25).inMilliseconds);
    });

    test('a recorded duration wins over the planned cap', () {
      final s = session(
        status: SessionStatus.completed,
        startTime: now.subtract(const Duration(hours: 1)),
        endTime: now,
        plannedDurationMinutes: 10,
        actualDurationMs: const Duration(minutes: 40).inMilliseconds,
      );
      expect(creditedStudyDurationMs(s, now),
          const Duration(minutes: 40).inMilliseconds);
    });

    test('a cancelled session with no recorded duration credits 0', () {
      // A never-started lesson dismissed from history is stored cancelled
      // with endTime == dismissal time: the span must not become study time.
      final s = session(
        status: SessionStatus.cancelled,
        startTime: now.subtract(const Duration(days: 1)),
        endTime: now,
      );
      expect(creditedStudyDurationMs(s, now), 0);
    });

    test('an ended legacy session credits its wall-clock span', () {
      final s = session(
        startTime: now.subtract(const Duration(minutes: 45)),
        endTime: now,
      );
      expect(creditedStudyDurationMs(s, now),
          const Duration(minutes: 45).inMilliseconds);
    });

    test('an ended session with end before start credits 0', () {
      final s = session(
        startTime: now,
        endTime: now.subtract(const Duration(minutes: 5)),
      );
      expect(creditedStudyDurationMs(s, now), 0);
    });

    test('a running session credits elapsed time', () {
      final s = session(
        status: SessionStatus.inProgress,
        startTime: now.subtract(const Duration(minutes: 10)),
        plannedDurationMinutes: 180,
      );
      expect(creditedStudyDurationMs(s, now),
          const Duration(minutes: 10).inMilliseconds);
    });

    test('a running session caps elapsed at its planned duration', () {
      final s = session(
        status: SessionStatus.inProgress,
        startTime: now.subtract(const Duration(hours: 3)),
        plannedDurationMinutes: 45,
      );
      expect(creditedStudyDurationMs(s, now),
          const Duration(minutes: 45).inMilliseconds);
    });

    test('a running session without planned duration caps at the timer max',
        () {
      final s = session(
        status: SessionStatus.inProgress,
        startTime: now.subtract(const Duration(hours: 10)),
      );
      expect(creditedStudyDurationMs(s, now),
          maxTimerSessionDuration.inMilliseconds);
    });

    test('a running session started in the future credits 0', () {
      final s = session(
        status: SessionStatus.inProgress,
        startTime: now.add(const Duration(minutes: 5)),
      );
      expect(creditedStudyDurationMs(s, now), 0);
    });

    test('a booked planned lesson credits 0, planned minutes are not studied',
        () {
      final s = session(
        startTime: now.add(const Duration(days: 1)),
        plannedDurationMinutes: 30,
      );
      expect(creditedStudyDurationMs(s, now), 0);
    });

    test('a completed status without endTime or recorded duration credits 0',
        () {
      final s = session(
        status: SessionStatus.completed,
        completed: true,
      );
      expect(creditedStudyDurationMs(s, now), 0);
    });
  });

  group('creditedStudyMsInWindow', () {
    final dayStart = DateTime(2026, 12, 18);
    final dayEnd = DateTime(2026, 12, 19);

    test('splits a session spanning midnight between the two windows', () {
      // 23:00-02:00 with a recorded 3h: one hour belongs to the first day,
      // two to the second.
      final s = session(
        startTime: DateTime(2026, 12, 18, 23),
        endTime: DateTime(2026, 12, 19, 2),
        actualDurationMs: const Duration(hours: 3).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      expect(
        creditedStudyMsInWindow(s, dayStart, dayEnd, now),
        const Duration(hours: 1).inMilliseconds,
      );
      expect(
        creditedStudyMsInWindow(
            s, dayEnd, DateTime(2026, 12, 20), DateTime(2026, 12, 19, 2)),
        const Duration(hours: 2).inMilliseconds,
      );
    });

    test('scales a shorter recorded duration into the window overlap', () {
      // 4h wall clock, 2h recorded (paused time). Half the session falls in
      // today's window, so half the recorded time is credited.
      final s = session(
        startTime: DateTime(2026, 12, 17, 22),
        endTime: DateTime(2026, 12, 18, 2),
        actualDurationMs: const Duration(hours: 2).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      expect(
        creditedStudyMsInWindow(s, dayStart, dayEnd, now),
        const Duration(hours: 1).inMilliseconds,
      );
    });

    test('a booked planned lesson credits nothing', () {
      final s = session(
        startTime: DateTime(2026, 12, 18, 9),
        plannedDurationMinutes: 60,
        status: SessionStatus.planned,
      );
      expect(creditedStudyMsInWindow(s, dayStart, dayEnd, now), 0);
    });

    test('a cancelled lesson credits nothing', () {
      final s = session(
        startTime: DateTime(2026, 12, 18, 9),
        endTime: DateTime(2026, 12, 18, 10),
        status: SessionStatus.cancelled,
      );
      expect(creditedStudyMsInWindow(s, dayStart, dayEnd, now), 0);
    });

    test('a running session credits elapsed time, capped at now', () {
      final s = session(
        startTime: DateTime(2026, 12, 18, 11, 30),
        status: SessionStatus.inProgress,
      );
      expect(
        creditedStudyMsInWindow(s, dayStart, dayEnd, now),
        const Duration(minutes: 30).inMilliseconds,
      );
      // Started in the future: no elapsed time yet.
      final future = session(
        startTime: DateTime(2026, 12, 18, 13),
        status: SessionStatus.inProgress,
      );
      expect(creditedStudyMsInWindow(future, dayStart, dayEnd, now), 0);
    });

    test('caps a running timer session at its planned duration (#3483)', () {
      // Two hours of wall clock, but the timer stops at 25 minutes: the
      // extra time made today's total drop when the row was finalized.
      final s = session(
        startTime: DateTime(2026, 12, 18, 10),
        plannedDurationMinutes: 25,
        status: SessionStatus.inProgress,
      );
      expect(
        creditedStudyMsInWindow(s, dayStart, dayEnd, now),
        const Duration(minutes: 25).inMilliseconds,
      );
      // A recorded actual duration still wins over the cap.
      final recorded = session(
        startTime: DateTime(2026, 12, 18, 10),
        plannedDurationMinutes: 25,
        actualDurationMs: const Duration(minutes: 30).inMilliseconds,
        status: SessionStatus.inProgress,
      );
      expect(
        creditedStudyMsInWindow(recorded, dayStart, dayEnd, now),
        const Duration(minutes: 30).inMilliseconds,
      );
    });

    test('a session entirely outside the window credits 0', () {
      final s = session(
        startTime: DateTime(2026, 12, 17, 9),
        endTime: DateTime(2026, 12, 17, 10),
        actualDurationMs: const Duration(hours: 1).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      expect(creditedStudyMsInWindow(s, dayStart, dayEnd, now), 0);
    });
  });

  group('combinedStudyMs', () {
    final dayStart = DateTime(2026, 12, 18);
    final dayEnd = DateTime(2026, 12, 19);

    int total({
      List<Session> sessions = const [],
      List<StudentAttempt> attempts = const [],
      DateTime? windowStart,
      DateTime? windowEnd,
    }) {
      return combinedStudyMs(
        sessions: sessions,
        attempts: attempts,
        windowStart: windowStart ?? dayStart,
        windowEnd: windowEnd ?? dayEnd,
        now: now,
      );
    }

    test('absorbs attempt time inside a session that happened', () {
      // 10 min practice session with 3 attempts (6 min) inside it: the
      // timer measured the session, the attempts must not add on top.
      final practice = session(
        startTime: DateTime(2026, 12, 18, 9),
        endTime: DateTime(2026, 12, 18, 9, 10),
        actualDurationMs: const Duration(minutes: 10).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      final attempts = [
        for (var i = 0; i < 3; i++)
          attempt(
            id: 'a$i',
            timestamp: DateTime(2026, 12, 18, 9, 2 + (i * 3)),
            timeSpentMs: const Duration(minutes: 2).inMilliseconds,
          ),
      ];
      expect(
        total(sessions: [practice], attempts: attempts),
        const Duration(minutes: 10).inMilliseconds,
      );
    });

    test('keeps attempt time outside every session', () {
      // Inline practice without a session is not lost.
      final practice = session(
        startTime: DateTime(2026, 12, 18, 9),
        endTime: DateTime(2026, 12, 18, 9, 10),
        actualDurationMs: const Duration(minutes: 10).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      final outside = attempt(
        timestamp: DateTime(2026, 12, 18, 11),
        timeSpentMs: const Duration(minutes: 5).inMilliseconds,
      );
      expect(
        total(sessions: [practice], attempts: [outside]),
        const Duration(minutes: 15).inMilliseconds,
      );
    });

    test('counts only the part of an attempt outside a session', () {
      // Session 09:00-09:10, attempt [09:05, 09:15]: only 09:10-09:15 counts.
      final practice = session(
        startTime: DateTime(2026, 12, 18, 9),
        endTime: DateTime(2026, 12, 18, 9, 10),
        actualDurationMs: const Duration(minutes: 10).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      final overlapping = attempt(
        timestamp: DateTime(2026, 12, 18, 9, 15),
        timeSpentMs: const Duration(minutes: 10).inMilliseconds,
      );
      expect(
        total(sessions: [practice], attempts: [overlapping]),
        const Duration(minutes: 15).inMilliseconds,
      );
    });

    test('a planned or cancelled session absorbs nothing', () {
      final planned = session(
        startTime: DateTime(2026, 12, 18, 9),
        plannedDurationMinutes: 60,
        status: SessionStatus.planned,
      );
      final cancelled = session(
        id: 's2',
        startTime: DateTime(2026, 12, 18, 10),
        endTime: DateTime(2026, 12, 18, 11),
        status: SessionStatus.cancelled,
      );
      final inside = attempt(
        timestamp: DateTime(2026, 12, 18, 9, 30),
        timeSpentMs: const Duration(minutes: 5).inMilliseconds,
      );
      expect(
        total(sessions: [planned, cancelled], attempts: [inside]),
        const Duration(minutes: 5).inMilliseconds,
      );
    });

    test('clips attempt time to the window', () {
      // Attempt [23:00, 01:00] next day: today's window holds only one hour.
      final acrossMidnight = attempt(
        timestamp: DateTime(2026, 12, 19, 1),
        timeSpentMs: const Duration(hours: 2).inMilliseconds,
      );
      expect(
        total(attempts: [acrossMidnight]),
        const Duration(hours: 1).inMilliseconds,
      );
    });

    test('without sessions it is the plain attempt sum', () {
      expect(
        total(attempts: [
          attempt(id: 'a1', timeSpentMs: 1000),
          attempt(id: 'a2', timeSpentMs: 2000),
        ]),
        3000,
      );
    });

    test('parity fixture: session and attempt time counted once', () {
      // The #530 acceptance fixture: 1 practice session (10 min) + 3
      // attempts inside it (6 min) + 1 booked lesson (planned 60 min,
      // actual 0) + 1 focus session (30 min) -> 40 min, not 46.
      final practice = session(
        id: 'practice',
        startTime: DateTime(2026, 12, 18, 9),
        endTime: DateTime(2026, 12, 18, 9, 10),
        actualDurationMs: const Duration(minutes: 10).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      final booked = session(
        id: 'booked',
        startTime: DateTime(2026, 12, 18, 10),
        plannedDurationMinutes: 60,
        status: SessionStatus.planned,
      );
      final focus = session(
        id: 'focus',
        type: SessionType.focus,
        startTime: DateTime(2026, 12, 18, 8),
        endTime: DateTime(2026, 12, 18, 8, 30),
        actualDurationMs: const Duration(minutes: 30).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      final attempts = [
        for (var i = 0; i < 3; i++)
          attempt(
            id: 'a$i',
            timestamp: DateTime(2026, 12, 18, 9, 2 + (i * 3)),
            timeSpentMs: const Duration(minutes: 2).inMilliseconds,
          ),
      ];
      final sessions = [practice, booked, focus];

      // The canonical repository aggregator (getTodayDurationMs) is the sum
      // of the per-session window credit; the combined projection equals it
      // and absorbs the attempts.
      final aggregatorMs = sessions.fold<int>(
        0,
        (sum, s) => sum + creditedStudyMsInWindow(s, dayStart, dayEnd, now),
      );
      expect(aggregatorMs, const Duration(minutes: 40).inMilliseconds);
      expect(
        total(sessions: sessions, attempts: attempts),
        aggregatorMs,
      );
      // The old arithmetic (raw session durations + every attempt) would
      // have reported 46 minutes.
      final oldArithmeticMs =
          sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs) +
              attempts.fold<int>(0, (sum, a) => sum + a.timeSpentMs);
      expect(oldArithmeticMs, const Duration(minutes: 46).inMilliseconds);
    });

    test('partitions across midnight like the window credit', () {
      // 23:00-02:00 session (3h) + a 1h attempt at 00:30 next day (inside
      // the session): each window gets its share, the attempt is absorbed
      // only in the second.
      final crossMidnight = session(
        startTime: DateTime(2026, 12, 18, 23),
        endTime: DateTime(2026, 12, 19, 2),
        actualDurationMs: const Duration(hours: 3).inMilliseconds,
        status: SessionStatus.completed,
        completed: true,
      );
      final insideAttempt = attempt(
        timestamp: DateTime(2026, 12, 19, 0, 30),
        timeSpentMs: const Duration(hours: 1).inMilliseconds,
      );
      expect(
        total(sessions: [crossMidnight], attempts: [insideAttempt]),
        const Duration(hours: 1).inMilliseconds,
      );
      expect(
        total(
          sessions: [crossMidnight],
          attempts: [insideAttempt],
          windowStart: dayEnd,
          windowEnd: DateTime(2026, 12, 20),
        ),
        const Duration(hours: 2).inMilliseconds,
      );
    });
  });
  group('sessionSpanMs', () {
    int span({
      SessionStatus status = SessionStatus.planned,
      DateTime? startTime,
      DateTime? endTime,
      int actualDurationMs = 0,
      Duration? runningCap,
    }) {
      return sessionSpanMs(
        startTime: startTime ?? now,
        endTime: endTime,
        status: status,
        now: now,
        actualDurationMs: actualDurationMs,
        runningCap: runningCap,
      );
    }

    test('recorded duration wins over status and wall-clock span', () {
      expect(
        span(
          status: SessionStatus.cancelled,
          startTime: now.subtract(const Duration(hours: 2)),
          endTime: now,
          actualDurationMs: const Duration(minutes: 25).inMilliseconds,
        ),
        const Duration(minutes: 25).inMilliseconds,
      );
    });

    test('cancelled credits 0 even with an end time', () {
      expect(
        span(
          status: SessionStatus.cancelled,
          startTime: now.subtract(const Duration(days: 1)),
          endTime: now,
        ),
        0,
      );
    });

    test('ended session credits its span', () {
      expect(
        span(
          startTime: now.subtract(const Duration(minutes: 45)),
          endTime: now,
        ),
        const Duration(minutes: 45).inMilliseconds,
      );
    });

    test('ended session with end before start credits 0', () {
      expect(
        span(startTime: now, endTime: now.subtract(const Duration(minutes: 5))),
        0,
      );
    });

    test('running session credits elapsed time', () {
      expect(
        span(
          status: SessionStatus.inProgress,
          startTime: now.subtract(const Duration(minutes: 10)),
        ),
        const Duration(minutes: 10).inMilliseconds,
      );
    });

    test('running session honours a given cap', () {
      expect(
        span(
          status: SessionStatus.inProgress,
          startTime: now.subtract(const Duration(hours: 3)),
          runningCap: const Duration(minutes: 45),
        ),
        const Duration(minutes: 45).inMilliseconds,
      );
    });

    test('running session is uncapped when no cap is given', () {
      // A lesson may legitimately run over its planned duration.
      expect(
        span(
          status: SessionStatus.inProgress,
          startTime: now.subtract(const Duration(hours: 4)),
        ),
        const Duration(hours: 4).inMilliseconds,
      );
    });

    test('running session started in the future credits 0', () {
      expect(
        span(
          status: SessionStatus.inProgress,
          startTime: now.add(const Duration(minutes: 5)),
        ),
        0,
      );
    });

    test('planned session credits 0', () {
      expect(span(startTime: now.subtract(const Duration(hours: 1))), 0);
    });

    test('terminal session without end time credits 0', () {
      expect(
        span(
          status: SessionStatus.completed,
          startTime: now.subtract(const Duration(hours: 1)),
        ),
        0,
      );
    });

    test('creditedStudyDurationMs delegates with the planned timer cap', () {
      final s = session(
        status: SessionStatus.inProgress,
        startTime: now.subtract(const Duration(hours: 5)),
        plannedDurationMinutes: 30,
      );
      expect(
        creditedStudyDurationMs(s, now),
        sessionSpanMs(
          startTime: s.startTime,
          endTime: s.endTime,
          status: s.status,
          now: now,
          actualDurationMs: s.actualDurationMs,
          runningCap: const Duration(minutes: 30),
        ),
      );
    });
  });
}
