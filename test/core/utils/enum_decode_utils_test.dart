import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/enum_decode_utils.dart';

enum _Color { red, green, blue }

void main() {
  group('EnumDecodeUtils.enumAt (#335, #565)', () {
    test('returns the value for every in-range index', () {
      for (var i = 0; i < _Color.values.length; i++) {
        expect(
          EnumDecodeUtils.enumAt(_Color.values, i, fallback: _Color.red),
          _Color.values[i],
        );
      }
    });

    test('null falls back', () {
      expect(
        EnumDecodeUtils.enumAt(_Color.values, null, fallback: _Color.green),
        _Color.green,
      );
    });

    test('wrong type falls back', () {
      expect(
        EnumDecodeUtils.enumAt(_Color.values, 'x', fallback: _Color.green),
        _Color.green,
      );
      expect(
        EnumDecodeUtils.enumAt(_Color.values, true, fallback: _Color.green),
        _Color.green,
      );
    });

    test('non-int num falls back instead of truncating', () {
      expect(
        EnumDecodeUtils.enumAt(_Color.values, 1.9, fallback: _Color.blue),
        _Color.blue,
      );
    });

    test('negative index falls back', () {
      expect(
        EnumDecodeUtils.enumAt(_Color.values, -1, fallback: _Color.blue),
        _Color.blue,
      );
    });

    test('out-of-range index falls back', () {
      expect(
        EnumDecodeUtils.enumAt(_Color.values, 999, fallback: _Color.red),
        _Color.red,
      );
    });

    test('empty values list falls back', () {
      expect(
        EnumDecodeUtils.enumAt<_Color>([], 0, fallback: _Color.red),
        _Color.red,
      );
    });
  });
}
