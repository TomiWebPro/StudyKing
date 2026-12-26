import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';

class _FixedClock implements Clock {
  _FixedClock(this.nowValue);
  final DateTime nowValue;
  @override
  DateTime now() => nowValue;
}

class _MemoryBox extends Fake implements Box<dynamic> {
  final Map<dynamic, dynamic> store = {};

  @override
  bool get isOpen => true;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      store[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    store[key] = value;
  }
}

void main() {
  group('StudentIdService awaited persistence (#588)', () {
    test('getStudentId refuses to mint a volatile id before persistence', () {
      final svc = StudentIdService(
        clock: _FixedClock(DateTime(2026, 1, 1)),
      );
      expect(svc.getStudentId().isFailure, isTrue);
    });

    test('persistStudentId persists and caches id for later sync reads',
        () async {
      final box = _MemoryBox();
      final svc = StudentIdService.withBox(box);
      expect((await svc.persistStudentId('fixed-id-123')).isSuccess, isTrue);
      expect(box.store['id'], 'fixed-id-123');
      final read = svc.getStudentId();
      expect(read.isSuccess, isTrue);
      expect(read.data, 'fixed-id-123');
    });
  });
}
