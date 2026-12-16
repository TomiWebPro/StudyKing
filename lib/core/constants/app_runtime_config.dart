import 'package:flutter/material.dart';

class UiConfig {
  const UiConfig._();

  static const ThemeMode defaultThemeMode = ThemeMode.system;
  static const bool defaultNotificationsEnabled = true;
  static const Duration notificationReminderLeadTime = Duration(minutes: 10);

  static const double minFontSize = 10.0;
  static const double maxFontSize = 30.0;
}

class CacheConfig {
  const CacheConfig._();

  static const Duration cacheExpiration = Duration(hours: 24);
  static const int maxCacheSizeMb = 100;
  static const int databaseCacheSizeMb = 100;

  /// Per-feature TTL for LLM response caching.
  static const Duration classificationCacheTtl = Duration(hours: 24);
  static const Duration lessonPlanCacheTtl = Duration(hours: 1);
  static const Duration tutorCacheTtl = Duration(minutes: 5);
  static const Duration evaluationCacheTtl = Duration(hours: 1);
  static const Duration generationCacheTtl = Duration(hours: 24);
  static const Duration summarizationCacheTtl = Duration(hours: 1);
  static const Duration defaultCacheTtl = Duration(minutes: 10);

  /// Upper bound on entries kept in the LLM response cache during a
  /// session. `set()` evicts expired entries first, then the oldest
  /// entries, so the box cannot grow without limit between launches.
  static const int llmResponseCacheMaxEntries = 500;

  /// Responses larger than this are not cached at all: a single entry
  /// must not be able to dominate the bounded response cache.
  static const int llmResponseCacheMaxResponseBytes = 1024 * 1024;
}
