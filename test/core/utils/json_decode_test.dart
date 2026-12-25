import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/json_decode.dart';

enum _TestStatus { queued, running, done }

void main() {
  group('JsonDecodeException', () {
    test('is a FormatException carrying the field context', () {
      final error = JsonDecodeException('inputTokens', 'many', 'an int');
      expect(error, isA<FormatException>());
      expect(error.field, equals('inputTokens'));
      expect(error.message, contains('inputTokens'));
      expect(error.message, contains('many'));
      expect(error.message, contains('an int'));
    });

    test('omits the expectation when none is given', () {
      final error = JsonDecodeException('cost', null);
      expect(error.message, equals('Invalid cost: null'));
    });
  });

  group('JsonDecode.requireString', () {
    test('returns the string as-is', () {
      expect(JsonDecode.requireString('abc', 'id'), equals('abc'));
    });

    test('throws for null', () {
      expect(
        () => JsonDecode.requireString(null, 'id'),
        throwsA(isA<JsonDecodeException>().having((e) => e.field, 'field', 'id')),
      );
    });

    test('throws for a non-string value', () {
      expect(
        () => JsonDecode.requireString(42, 'id'),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('JsonDecode.nullableString', () {
    test('returns null for null', () {
      expect(JsonDecode.nullableString(null, 'error'), isNull);
    });

    test('returns the string as-is', () {
      expect(JsonDecode.nullableString('boom', 'error'), equals('boom'));
    });

    test('throws for a non-string value', () {
      expect(
        () => JsonDecode.nullableString(1, 'error'),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('JsonDecode.toInt', () {
    test('accepts int and double values', () {
      expect(JsonDecode.toInt(7, 'n'), equals(7));
      expect(JsonDecode.toInt(7.9, 'n'), equals(7));
    });

    test('accepts numeric strings', () {
      expect(JsonDecode.toInt('100', 'n'), equals(100));
      expect(JsonDecode.toInt('100.5', 'n'), equals(100));
    });

    test('returns the fallback only for null', () {
      expect(JsonDecode.toInt(null, 'n', fallback: 3), equals(3));
    });

    test('throws for null without a fallback', () {
      expect(
        () => JsonDecode.toInt(null, 'n'),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('throws for a present but unparseable value, even with a fallback', () {
      expect(
        () => JsonDecode.toInt('many', 'n', fallback: 3),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('JsonDecode.toDouble', () {
    test('accepts num values and numeric strings', () {
      expect(JsonDecode.toDouble(2, 'n'), equals(2.0));
      expect(JsonDecode.toDouble(2.5, 'n'), equals(2.5));
      expect(JsonDecode.toDouble('0.25', 'n'), equals(0.25));
    });

    test('returns the fallback only for null', () {
      expect(JsonDecode.toDouble(null, 'n', fallback: 1.5), equals(1.5));
    });

    test('throws for null without a fallback', () {
      expect(
        () => JsonDecode.toDouble(null, 'n'),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('throws for a present but unparseable value', () {
      expect(
        () => JsonDecode.toDouble('NaN?', 'n', fallback: 1.5),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('JsonDecode.toDateTime', () {
    test('accepts DateTime instances', () {
      final value = DateTime(2026, 5, 19);
      expect(JsonDecode.toDateTime(value, 't'), equals(value));
    });

    test('accepts ISO-8601 strings', () {
      expect(
        JsonDecode.toDateTime('2026-05-19T10:00:00.000', 't'),
        equals(DateTime(2026, 5, 19, 10)),
      );
    });

    test('returns the fallback only for null', () {
      final fallback = DateTime(2026, 1, 1);
      expect(JsonDecode.toDateTime(null, 't', fallback: fallback), equals(fallback));
    });

    test('throws for null without a fallback', () {
      expect(
        () => JsonDecode.toDateTime(null, 't'),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('throws for a malformed timestamp', () {
      expect(
        () => JsonDecode.toDateTime('not-a-timestamp', 't'),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('JsonDecode.nullableDateTime', () {
    test('returns null for null', () {
      expect(JsonDecode.nullableDateTime(null, 'endTime'), isNull);
    });

    test('accepts DateTime instances and ISO strings', () {
      final value = DateTime(2026, 5, 19);
      expect(JsonDecode.nullableDateTime(value, 'endTime'), equals(value));
      expect(
        JsonDecode.nullableDateTime('2026-05-19T10:00:00.000', 'endTime'),
        equals(DateTime(2026, 5, 19, 10)),
      );
    });

    test('throws for a malformed timestamp instead of silently nulling it', () {
      expect(
        () => JsonDecode.nullableDateTime('not-a-timestamp', 'endTime'),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('throws for a wrong-typed value', () {
      expect(
        () => JsonDecode.nullableDateTime(42, 'endTime'),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('JsonDecode.toBool', () {
    test('accepts bool values', () {
      expect(JsonDecode.toBool(true, 'success'), isTrue);
      expect(JsonDecode.toBool(false, 'success'), isFalse);
    });

    test('returns the fallback only for null', () {
      expect(JsonDecode.toBool(null, 'success', fallback: true), isTrue);
    });

    test('throws for null without a fallback', () {
      expect(
        () => JsonDecode.toBool(null, 'success'),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('throws for a non-bool value', () {
      expect(
        () => JsonDecode.toBool('true', 'success', fallback: true),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('JsonDecode.toEnum', () {
    test('resolves a value by name', () {
      expect(
        JsonDecode.toEnum('running', 'status', _TestStatus.values),
        equals(_TestStatus.running),
      );
    });

    test('returns the fallback for null', () {
      expect(
        JsonDecode.toEnum(null, 'status', _TestStatus.values,
            fallback: _TestStatus.queued),
        equals(_TestStatus.queued),
      );
    });

    test('throws for null without a fallback', () {
      expect(
        () => JsonDecode.toEnum(null, 'status', _TestStatus.values),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('throws for an unknown name instead of resetting to the first value', () {
      expect(
        () => JsonDecode.toEnum('no-such-status', 'status', _TestStatus.values),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('throws for a non-string value', () {
      expect(
        () => JsonDecode.toEnum(1, 'status', _TestStatus.values),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });
}
