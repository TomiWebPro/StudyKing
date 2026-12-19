import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/study_time.dart';

void main() {
  final now = DateTime(2026, 12, 18, 12, 0);

  Session session({
    SessionStatus status = SessionStatus.planned,
    DateTime? startTime,
    DateTime? endTime,
    int actualDurationMs = 0,
    int? plannedDurationMinutes,
    bool completed = false,
  }) {
    return Session(
      id: 's1',
      studentId: 'stu1',
      startTime: startTime ?? now,
      endTime: endTime,
      actualDurationMs: actualDurationMs,
      plannedDurationMinutes: plannedDurationMinutes,
      status: status,
      completed: completed,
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
