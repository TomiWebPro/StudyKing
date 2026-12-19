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

    test('unsupported saved language falls back to English (#1921)', () {
      expect(resolveInitialLanguageCode('fr', const Locale('es')), 'en');
      expect(resolveInitialLanguageCode('zz', const Locale('es')), 'en');
    });

    test('region variant saved language resolves to its base language (#1921)',
        () {
      expect(resolveInitialLanguageCode('es-MX', const Locale('en')), 'es');
      expect(resolveInitialLanguageCode('es_MX', const Locale('en')), 'es');
      expect(resolveInitialLanguageCode('en-US', const Locale('es')), 'en');
    });
  });
}
