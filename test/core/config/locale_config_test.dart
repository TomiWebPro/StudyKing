import 'package:flutter/material.dart';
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
    });

    test('supportedLocales returns all locales', () {
      final locales = AppLocale.supportedLocales;
      expect(locales, contains(const Locale('en')));
      expect(locales, contains(const Locale('es')));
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
      expect(AppLocale.fromLocale(const Locale('de')), equals(AppLocale.en));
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
