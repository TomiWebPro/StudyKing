import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';

void main() {
  group('Session cancelled vs completed (atomic-writes)', () {
    test('cancelled is distinct and excluded from stats', () {
      final cancelled = Session(
        id: 'c1',
        studentId: 's1',
        startTime: DateTime(2026, 1, 1),
        completed: false,
        status: SessionStatus.cancelled,
      );
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.isCompletedForStats, isFalse);
      expect(cancelled.isActive, isFalse);
    });

    test('completed still counts', () {
      final done = Session(
        id: 'd1',
        studentId: 's1',
        startTime: DateTime(2026, 1, 1),
        completed: true,
        status: SessionStatus.completed,
      );
      expect(done.isCompletedForStats, isTrue);
      expect(done.isCancelled, isFalse);
    });

    test('failure-path guard: legacy completed:true without cancelled status stays counted',
        () {
      // Old data wrote cancelled as completed:true + planned status. It
      // remains counted (cannot be distinguished) — new writes must use the
      // distinct cancelled status so future stats stay truthful.
      final legacy = Session(
        id: 'l1',
        studentId: 's1',
        startTime: DateTime(2026, 1, 1),
        completed: true,
        status: SessionStatus.planned,
      );
      expect(legacy.isCompletedForStats, isTrue);
    });

    test('in-progress is active and not counted as completed', () {
      final planned = Session(
        id: 'p1',
        studentId: 's1',
        startTime: DateTime(2026, 1, 1),
        status: SessionStatus.planned,
      );
      expect(planned.isActive, isTrue);
      expect(planned.isCompletedForStats, isFalse);
      expect(planned.isCancelled, isFalse);
    });
  });
}
