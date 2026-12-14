import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';

class _FixedClock implements Clock {
  _FixedClock(this.nowValue);
  final DateTime nowValue;
  @override
  DateTime now() => nowValue;
}

void main() {
  group('StudentIdService awaited persistence (atomic-writes)', () {
    test('getStudentId is stable and read-only (no fire-and-forget side effect)',
        () {
      final svc = StudentIdService(
        clock: _FixedClock(DateTime(2026, 1, 1)),
      );
      final first = svc.getStudentId();
      final second = svc.getStudentId();
      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      // Behavioral: repeated reads return the same in-memory id without
      // requiring Hive I/O.
      expect(first.data, isNotEmpty);
      expect(second.data, first.data);
    });

    test('persistStudentId caches id for later sync reads', () async {
      final svc = StudentIdService(
        clock: _FixedClock(DateTime(2026, 1, 1)),
      );
      await svc.persistStudentId('fixed-id-123');
      final read = svc.getStudentId();
      expect(read.isSuccess, isTrue);
      expect(read.data, 'fixed-id-123');
    });
  });
}
