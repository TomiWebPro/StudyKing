import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/id_generator.dart';

void main() {
  tearDown(() {
    IdGenerator.debugSetClock(null);
    IdGenerator.reset();
  });

  group('IdGenerator', () {
    test('generate produces id with correct prefix', () {
      final id = IdGenerator.generate('user');
      expect(id, startsWith('user_'));
    });

    test('generate produces id with underscore separators', () {
      final id = IdGenerator.generate('topic');
      final parts = id.split('_');
      expect(parts.length, greaterThanOrEqualTo(3));
      expect(parts[0], 'topic');
    });

    test('increments counter for sequential calls', () {
      final id1 = IdGenerator.generate('q');
      final id2 = IdGenerator.generate('q');
      expect(id1, isNot(equals(id2)));
    });

    test('reset restarts the sequence', () {
      final frozen = DateTime.utc(2026, 1, 1, 12);
      IdGenerator.debugSetClock(() => frozen);
      IdGenerator.generate('x');
      final second = IdGenerator.generate('x');
      expect(second, contains('_1_'));
      IdGenerator.reset();
      final id2 = IdGenerator.generate('x');
      expect(id2, startsWith('x_'));
      expect(id2, contains('_0_'));
    });

    // Issue #1942 (class ad-hoc-entity-ids): the id source must stay unique
    // even when the clock is frozen, where a bare timestamp id would collide.
    test('generates unique ids under a frozen clock', () {
      final frozen = DateTime.utc(2026, 1, 1, 12);
      IdGenerator.debugSetClock(() => frozen);
      final ids = List.generate(100, (_) => IdGenerator.generate('nudge'));
      expect(ids.toSet(), hasLength(100));
    });

    test('generates unique ids when the clock moves backwards', () {
      var current = DateTime.utc(2026, 1, 1, 12, 0, 5);
      IdGenerator.debugSetClock(() => current);
      final first = IdGenerator.generate('x');
      current = current.subtract(const Duration(seconds: 3));
      final second = IdGenerator.generate('x');
      expect(first, isNot(equals(second)));
    });

    test('different prefixes generate independently', () {
      final id1 = IdGenerator.generate('a');
      final id2 = IdGenerator.generate('b');
      expect(id1, startsWith('a_'));
      expect(id2, startsWith('b_'));
    });

    test('generate works with empty prefix', () {
      final id = IdGenerator.generate('');
      expect(id, startsWith('_'));
    });

    test('generate does not throw with any string prefix', () {
      expect(() => IdGenerator.generate('test-prefix-123'), returnsNormally);
    });
  });
}
