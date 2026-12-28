import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/storage_key.dart';

void main() {
  group('buildStorageKey', () {
    test('joins parts with a length prefix', () {
      expect(buildStorageKey(['s1', 't1']), '2:s12:t1');
    });

    test('is unambiguous when a part contains the old separator', () {
      expect(
        buildStorageKey(['s1', 't1']),
        isNot(buildStorageKey(['s1_t1'])),
      );
      expect(
        buildStorageKey(['s1_t', '1']),
        isNot(buildStorageKey(['s1', 't_1'])),
      );
    });

    test('keeps distinct id pairs distinct (no s1/s10 collision)', () {
      expect(
        buildStorageKey(['s1', 'topic']),
        isNot(buildStorageKey(['s10', 'topic'])),
      );
    });

    test('handles empty parts', () {
      expect(buildStorageKey(['']), '0:');
      expect(buildStorageKey([]), '');
    });
  });
}
