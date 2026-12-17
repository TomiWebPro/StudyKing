import 'package:flutter/material.dart';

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
}
