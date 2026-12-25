import 'package:flutter/material.dart';
import 'package:studyking/core/utils/string_extensions.dart';

enum AppLocale {
  en(Locale('en'), 'English'),
  es(Locale('es'), 'Español');

  final Locale locale;
  final String displayName;

  const AppLocale(this.locale, this.displayName);

  static List<Locale> get supportedLocales =>
      AppLocale.values.map((l) => l.locale).toList();

  static AppLocale fromLocale(Locale locale) {
    for (final appLocale in AppLocale.values) {
      if (appLocale.locale.languageCode == locale.languageCode) {
        return appLocale;
      }
    }
    return AppLocale.en;
  }

  /// Resolves the best supported locale from the device's ordered
  /// preference list. The previous single-locale callback only inspected the
  /// first preference, so a device preferring `[fr, es]` fell back to `en`
  /// instead of `es`; [basicLocaleListResolution] already implements the
  /// correct list fallback (#2084).
  static Locale? resolveLocaleList(
    List<Locale>? locales,
    Iterable<Locale> supportedLocales,
  ) =>
      basicLocaleListResolution(locales ?? const [], supportedLocales);

  static Locale? resolveLocale(Locale? locale, Iterable<Locale> supportedLocales) {
    if (locale == null) return supportedLocales.first;
    for (final supported in supportedLocales) {
      if (supported.languageCode == locale.languageCode) return supported;
    }
    return supportedLocales.first;
  }

  /// Resolves a persisted or raw language tag to a supported app locale.
  ///
  /// Region variants resolve to their base language (`es-MX` → `es`,
  /// `en_US` → `en`) because [AppLocalizations] looks translations up by
  /// language code only. Unsupported or malformed tags resolve to English.
  /// The returned locale is always one of [supportedLocales], so it is safe
  /// to hand to `lookupAppLocalizations` (which throws for anything else).
  static Locale resolveSupportedLocale(String? rawLanguageCode) {
    final normalized = rawLanguageCode?.normalized ?? '';
    if (normalized.isEmpty) return en.locale;
    final baseLanguage = normalized.replaceAll('_', '-').split('-').first;
    for (final appLocale in values) {
      if (appLocale.locale.languageCode == baseLanguage) {
        return appLocale.locale;
      }
    }
    return en.locale;
  }
}
