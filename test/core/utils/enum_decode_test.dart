import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/enum_decode.dart';
import 'package:studyking/core/utils/logger.dart';

enum _Color { red, green, blue }

void main() {
  final logger = const Logger('EnumDecodeTest');

  group('tryDecodeEnumValue', () {
    test('decodes a valid index', () {
      expect(tryDecodeEnumValue(_Color.values, 0), _Color.red);
      expect(tryDecodeEnumValue(_Color.values, 2), _Color.blue);
    });

    test('decodes an enum member name', () {
      expect(tryDecodeEnumValue(_Color.values, 'green'), _Color.green);
      expect(tryDecodeEnumValue(_Color.values, '  BLUE '), _Color.blue);
    });

    test('returns an already decoded instance', () {
      expect(tryDecodeEnumValue(_Color.values, _Color.green), _Color.green);
    });

    test('returns null for out-of-range indexes instead of clamping', () {
      expect(tryDecodeEnumValue(_Color.values, 3), isNull);
      expect(tryDecodeEnumValue(_Color.values, 999), isNull);
      expect(tryDecodeEnumValue(_Color.values, -1), isNull);
    });

    test('returns null for unsupported types and null', () {
      expect(tryDecodeEnumValue(_Color.values, 1.5), isNull);
      expect(tryDecodeEnumValue(_Color.values, true), isNull);
      expect(tryDecodeEnumValue(_Color.values, 'purple'), isNull);
      expect(tryDecodeEnumValue(_Color.values, null), isNull);
    });
  });

  group('decodeEnumValue', () {
    test('returns the decoded value without logging', () {
      final messages = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) =>
          messages.add(message ?? '');
      addTearDown(() => debugPrint = original);

      expect(
        decodeEnumValue(
          _Color.values,
          1,
          fallback: _Color.red,
          context: 'test',
          logger: logger,
        ),
        _Color.green,
      );
      expect(messages, isEmpty);
    });

    test('falls back to the explicit fallback, never the last member', () {
      expect(
        decodeEnumValue(
          _Color.values,
          99,
          fallback: _Color.red,
          context: 'test',
          logger: logger,
        ),
        _Color.red,
      );
    });

    test('logs a warning when a present value cannot be decoded', () {
      final messages = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) =>
          messages.add(message ?? '');
      addTearDown(() => debugPrint = original);

      final result = decodeEnumValue(
        _Color.values,
        42,
        fallback: _Color.green,
        context: 'ColorAdapter.field',
        logger: logger,
      );

      expect(result, _Color.green);
      expect(messages, hasLength(1));
      expect(messages.single, contains('ColorAdapter.field'));
      expect(messages.single, contains('42'));
      expect(messages.single, contains('green'));
    });

    test('does not log for a missing (null) value', () {
      final messages = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) =>
          messages.add(message ?? '');
      addTearDown(() => debugPrint = original);

      expect(
        decodeEnumValue(
          _Color.values,
          null,
          fallback: _Color.blue,
          context: 'test',
          logger: logger,
        ),
        _Color.blue,
      );
      expect(messages, isEmpty);
    });
  });
}
