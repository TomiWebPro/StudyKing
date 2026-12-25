import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/string_extensions.dart';

void main() {
  test('search folds Latin accents without changing identity (#3374)', () {
    expect(' Biología '.searchFold, 'biologia'.searchFold);
    expect('ÁLGEBRA, café!'.searchFold, 'algebra, cafe!');
    expect('A\u0301lgebra'.searchFold, 'algebra');
    expect('Niño'.searchFold.searchFold, 'nino');
    expect(''.searchFold, '');
    expect('Café'.normalized, isNot('cafe'.normalized));
    expect('東京'.searchFold, '東京');
  });

  group('StringExtension.truncateGraphemes (#318)', () {
    test('keeps short text unchanged and adds no suffix', () {
      expect('abcdef'.truncateGraphemes(6), 'abcdef');
      expect('abc'.truncateGraphemes(120), 'abc');
      expect(''.truncateGraphemes(3), '');
    });

    test('cuts ASCII at the limit and appends the suffix', () {
      expect('abcdef'.truncateGraphemes(3), 'abc...');
      expect('abcdef'.truncateGraphemes(3, suffix: '…'), 'abc…');
    });

    test('never splits a surrogate pair (emoji)', () {
      final truncated = '😀😀😀'.truncateGraphemes(2);
      // Equality with the expected string also proves no lone surrogate
      // remains: a split pair would not equal the two whole emoji.
      expect(truncated, '😀😀...');
      expect(truncated.runes.length, 5); // two emoji + the three dots
    });

    test('counts a ZWJ family as one grapheme cluster', () {
      const family = '👨‍👩‍👧';
      expect(family.truncateGraphemes(1), family);
      expect('$family$family'.truncateGraphemes(1), '$family...');
      expect('$family$family'.truncateGraphemes(2), '$family$family');
    });

    test('keeps combining marks attached to their base letter', () {
      // "é" as e + U+0301: cutting after the base would leave a bare "e".
      const decomposed = 'e\u0301x';
      expect(decomposed.truncateGraphemes(1), 'e\u0301...');
    });

    test('keeps a flag (regional indicator pair) whole', () {
      const flag = '🇪🇸';
      expect(flag.truncateGraphemes(1), flag);
      expect('$flag$flag'.truncateGraphemes(1), '$flag...');
    });

    test('mixed text cuts only at cluster boundaries', () {
      const text = 'a😀e\u0301🇪🇸z';
      expect(text.truncateGraphemes(3), 'a😀e\u0301...');
    });
  });

  group('StringExtension.normalized', () {
    test('trims whitespace', () {
      expect('  hello  '.normalized, 'hello');
    });

    test('lowercases', () {
      expect('HELLO'.normalized, 'hello');
    });

    test('handles empty string', () {
      expect(''.normalized, '');
    });

    test('handles mixed case with surrounding whitespace', () {
      expect('  Hello World  '.normalized, 'hello world');
    });

    test('does not throw on special characters', () {
      expect('  Café 123!  '.normalized, 'café 123!');
    });

    test('handles newlines and tabs', () {
      expect('\n\tHello\n\t'.normalized, 'hello');
    });

    test('handles string with only whitespace', () {
      expect('   '.normalized, '');
    });
  });
}
