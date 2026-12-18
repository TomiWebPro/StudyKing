import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';

void main() {
  group('AdapterDecodeUtils.filterTypedList (#2820)', () {
    test('keeps correctly typed elements eagerly', () {
      final result = AdapterDecodeUtils.filterTypedList<String>(['a', 'b']);
      // Materialised (not a lazy cast view): safe to iterate later.
      expect(result, ['a', 'b']);
      expect(result, isA<List<String>>());
    });

    test('drops wrong-typed elements', () {
      final result = AdapterDecodeUtils.filterTypedList<int>([
        1,
        'bad',
        2,
        3.5,
      ]);
      expect(result, [1, 2]);
    });

    test('null degrades to an empty list', () {
      expect(AdapterDecodeUtils.filterTypedList<String>(null), isEmpty);
    });

    test('non-list degrades to an empty list', () {
      expect(AdapterDecodeUtils.filterTypedList<String>('corrupt'), isEmpty);
      expect(AdapterDecodeUtils.filterTypedList<int>(42), isEmpty);
    });
  });

  group('AdapterDecodeUtils.safeStringMap (#2821)', () {
    test('converts a String-keyed map', () {
      expect(AdapterDecodeUtils.safeStringMap({'a': 1, 'b': 'x'}), {
        'a': 1,
        'b': 'x',
      });
    });

    test('null stays null', () {
      expect(AdapterDecodeUtils.safeStringMap(null), isNull);
    });

    test('non-map falls back to null instead of throwing TypeError', () {
      expect(AdapterDecodeUtils.safeStringMap('corrupt'), isNull);
      expect(AdapterDecodeUtils.safeStringMap(['x']), isNull);
      expect(AdapterDecodeUtils.safeStringMap(123), isNull);
    });

    test('non-String keys fall back to null', () {
      expect(AdapterDecodeUtils.safeStringMap({1: 'x'}), isNull);
      expect(AdapterDecodeUtils.safeStringMap({'a': 1, 2: 'x'}), isNull);
    });
  });
}
