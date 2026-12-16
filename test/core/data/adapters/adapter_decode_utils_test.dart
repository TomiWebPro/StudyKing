import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';

enum _Color { red, green, blue }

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

  group('AdapterDecodeUtils.enumAt (#2578)', () {
    test('returns the value at a valid index', () {
      expect(
        AdapterDecodeUtils.enumAt(_Color.values, 1,
            fallback: _Color.red, context: 'test'),
        _Color.green,
      );
    });

    test('out-of-range index falls back instead of throwing RangeError', () {
      expect(
        AdapterDecodeUtils.enumAt(_Color.values, 99,
            fallback: _Color.red, context: 'test'),
        _Color.red,
      );
      expect(
        AdapterDecodeUtils.enumAt(_Color.values, -1,
            fallback: _Color.blue, context: 'test'),
        _Color.blue,
      );
    });

    test('null index (legacy frame without the field) falls back', () {
      expect(
        AdapterDecodeUtils.enumAt(_Color.values, null,
            fallback: _Color.green, context: 'test'),
        _Color.green,
      );
    });

    test('supports a nullable fallback for optional enums', () {
      expect(
        AdapterDecodeUtils.enumAt<_Color?>(_Color.values, 99,
            fallback: null, context: 'test'),
        isNull,
      );
    });
  });

  group('AdapterDecodeUtils.safeString (#2740)', () {
    test('returns a String unchanged', () {
      expect(
        AdapterDecodeUtils.safeString('badge',
            fallback: '', context: 'test'),
        'badge',
      );
    });

    test('null (legacy frame without the field) uses the fallback', () {
      expect(
        AdapterDecodeUtils.safeString(null, fallback: 'x', context: 'test'),
        'x',
      );
    });

    test('wrong-typed value uses the fallback instead of throwing', () {
      expect(
        AdapterDecodeUtils.safeString(42, fallback: '', context: 'test'),
        '',
      );
      expect(
        AdapterDecodeUtils.safeString({'a': 1}, fallback: 'x', context: 'test'),
        'x',
      );
    });
  });
}
