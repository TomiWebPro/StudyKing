import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/config/locale_config.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  group('AppLocale', () {
    test('has correct enum values', () {
      expect(AppLocale.en.locale, equals(const Locale('en')));
      expect(AppLocale.en.displayName, equals('English'));
      expect(AppLocale.es.locale, equals(const Locale('es')));
      expect(AppLocale.es.displayName, equals('Español'));
      expect(AppLocale.zh.locale, equals(const Locale('zh')));
      expect(AppLocale.zh.displayName, equals('简体中文'));
      expect(AppLocale.de.locale, equals(const Locale('de')));
      expect(AppLocale.de.displayName, equals('Deutsch'));
    });

    test('supportedLocales returns all locales', () {
      final locales = AppLocale.supportedLocales;
      expect(locales, contains(const Locale('en')));
      expect(locales, contains(const Locale('es')));
      expect(locales, contains(const Locale('zh')));
      expect(locales, contains(const Locale('de')));
    });

    test('fromLocale returns correct enum for en', () {
      expect(AppLocale.fromLocale(const Locale('en')), equals(AppLocale.en));
    });

    test('fromLocale returns correct enum for es', () {
      expect(AppLocale.fromLocale(const Locale('es')), equals(AppLocale.es));
    });

    test('fromLocale returns en for unsupported locale', () {
      expect(AppLocale.fromLocale(const Locale('fr')), equals(AppLocale.en));
    });

    test('fromLocale returns en for locale with unsupported language', () {
      expect(AppLocale.fromLocale(const Locale('it')), equals(AppLocale.en));
    });

    test('fromLocale looks at the language, not at the script or region', () {
      expect(
        AppLocale.fromLocale(
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        ),
        equals(AppLocale.zh),
      );
      expect(
        AppLocale.fromLocale(const Locale('de', 'CH')),
        equals(AppLocale.de),
      );
    });

    test('resolveLocaleList falls back through the preferred list (#2084)',
        () {
      final supported = [const Locale('en'), const Locale('es')];
      expect(
        AppLocale.resolveLocaleList(
          [const Locale('fr'), const Locale('es')],
          supported,
        ),
        equals(const Locale('es')),
      );
    });

    test('resolveLocaleList picks the first supported preference', () {
      final supported = [const Locale('en'), const Locale('es')];
      expect(
        AppLocale.resolveLocaleList([const Locale('es')], supported),
        equals(const Locale('es')),
      );
    });

    test('resolveLocaleList falls back to the first supported locale', () {
      final supported = [const Locale('en'), const Locale('es')];
      expect(
        AppLocale.resolveLocaleList([const Locale('fr')], supported),
        equals(const Locale('en')),
      );
      expect(
        AppLocale.resolveLocaleList(null, supported),
        equals(const Locale('en')),
      );
    });

    group('resolveSupportedLocale (#1921)', () {
      test('returns the locale for a supported language code', () {
        expect(AppLocale.resolveSupportedLocale('es'), const Locale('es'));
        expect(AppLocale.resolveSupportedLocale('en'), const Locale('en'));
      });

      test('normalizes case and whitespace', () {
        expect(AppLocale.resolveSupportedLocale('  ES '), const Locale('es'));
      });

      test('resolves region variants to their base language', () {
        expect(AppLocale.resolveSupportedLocale('es-MX'), const Locale('es'));
        expect(AppLocale.resolveSupportedLocale('en_US'), const Locale('en'));
        expect(AppLocale.resolveSupportedLocale('zh-CN'), const Locale('zh'));
        expect(AppLocale.resolveSupportedLocale('de_AT'), const Locale('de'));
      });

      test('falls back to English for unsupported languages', () {
        expect(AppLocale.resolveSupportedLocale('fr'), const Locale('en'));
        expect(AppLocale.resolveSupportedLocale('zz-ZZ'), const Locale('en'));
      });

      test('falls back to English for empty or null codes', () {
        expect(AppLocale.resolveSupportedLocale(''), const Locale('en'));
        expect(AppLocale.resolveSupportedLocale(null), const Locale('en'));
      });

      test('every result is a generated AppLocalizations locale', () {
        for (final raw in ['en', 'es', 'zh', 'de', 'fr', 'es-MX', 'zz', '', 'xx-YY']) {
          final resolved = AppLocale.resolveSupportedLocale(raw);
          expect(
            AppLocalizations.supportedLocales,
            contains(resolved),
            reason: '"$raw" must resolve to a lookupAppLocalizations-safe locale',
          );
        }
      });
    });

    test('AppLocale.values matches AppLocalizations.supportedLocales', () {
      final appLocaleCodes = AppLocale.values.map((l) => l.locale.languageCode).toSet();
      final generatedCodes = AppLocalizations.supportedLocales.map((l) => l.languageCode).toSet();

      expect(appLocaleCodes.length, equals(AppLocale.values.length),
          reason: 'AppLocale should have unique language codes');
      expect(generatedCodes.length, equals(AppLocalizations.supportedLocales.length),
          reason: 'AppLocalizations should have unique supported locales');

      expect(appLocaleCodes.length, equals(generatedCodes.length),
          reason: 'AppLocale.values count must match AppLocalizations.supportedLocales count. '
              'If adding a new locale, update AppLocale enum AND regenerate l10n.');
      for (final code in appLocaleCodes) {
        expect(generatedCodes, contains(code),
            reason: 'Locale "$code" is defined in AppLocale but missing from '
                'AppLocalizations.supportedLocales. Run flutter gen-l10n to regenerate.');
      }
    });

  });
}
