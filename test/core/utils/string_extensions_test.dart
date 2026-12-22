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
