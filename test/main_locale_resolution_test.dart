import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/main.dart' show resolveInitialLanguageCode;

void main() {
  group('resolveInitialLanguageCode (#764)', () {
    test('returning user keeps saved Spanish language', () {
      expect(resolveInitialLanguageCode('es', const Locale('en')), 'es');
    });

    test('returning user keeps saved English language', () {
      expect(resolveInitialLanguageCode('en', const Locale('es')), 'en');
    });

    test('fresh install with unset language detects Spanish device locale', () {
      expect(resolveInitialLanguageCode('', const Locale('es')), 'es');
    });

    test('fresh install with no profile detects Spanish device locale', () {
      expect(resolveInitialLanguageCode(null, const Locale('es')), 'es');
    });

    test('fresh install on English device detects English', () {
      expect(resolveInitialLanguageCode('', const Locale('en')), 'en');
    });

    test('unsupported device locale falls back to English', () {
      expect(resolveInitialLanguageCode('', const Locale('fr')), 'en');
    });

    test('saved language is normalized', () {
      expect(resolveInitialLanguageCode('  ES ', const Locale('en')), 'es');
    });
  });
}
