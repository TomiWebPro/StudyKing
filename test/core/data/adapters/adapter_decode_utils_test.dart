import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';

enum _Sample { alpha, beta, gamma }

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

  group('AdapterDecodeUtils.enumByIndex (#785)', () {
    test('resolves an in-range int index', () {
      expect(
        AdapterDecodeUtils.enumByIndex(
          _Sample.values,
          1,
          fallback: _Sample.alpha,
        ),
        _Sample.beta,
      );
    });

    test('accepts a legacy raw enum instance', () {
      expect(
        AdapterDecodeUtils.enumByIndex(
          _Sample.values,
          _Sample.gamma,
          fallback: _Sample.alpha,
        ),
        _Sample.gamma,
      );
    });

    test('accepts a persisted enum name', () {
      expect(
        AdapterDecodeUtils.enumByIndex(
          _Sample.values,
          'beta',
          fallback: _Sample.alpha,
        ),
        _Sample.beta,
      );
    });

    test('null and unknown names fall back', () {
      expect(
        AdapterDecodeUtils.enumByIndex(
          _Sample.values,
          null,
          fallback: _Sample.alpha,
        ),
        _Sample.alpha,
      );
      expect(
        AdapterDecodeUtils.enumByIndex(
          _Sample.values,
          'doesNotExist',
          fallback: _Sample.gamma,
        ),
        _Sample.gamma,
      );
    });

    test('out-of-range and wrong-typed values fall back instead of throwing',
        () {
      for (final corrupt in <dynamic>[-1, 3, 999, 1.5, <String>['beta']]) {
        expect(
          AdapterDecodeUtils.enumByIndex(
            _Sample.values,
            corrupt,
            fallback: _Sample.gamma,
          ),
          _Sample.gamma,
          reason: '$corrupt',
        );
      }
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

  group('AdapterDecodeUtils.safeString (#2740)', () {
    test('returns a String unchanged', () {
      expect(
        AdapterDecodeUtils.safeString('badge', fallback: '', context: 'test'),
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

  group('AdapterDecodeUtils.enumOrNull (#2578)', () {
    test('returns the value at a valid index', () {
      expect(AdapterDecodeUtils.enumOrNull(_Sample.values, 1), _Sample.beta);
    });

    test('out-of-range, null and wrong-typed values return null', () {
      expect(AdapterDecodeUtils.enumOrNull(_Sample.values, 99), isNull);
      expect(AdapterDecodeUtils.enumOrNull(_Sample.values, -1), isNull);
      expect(AdapterDecodeUtils.enumOrNull(_Sample.values, null), isNull);
      expect(AdapterDecodeUtils.enumOrNull(_Sample.values, 'beta'), isNull);
    });
  });
}
