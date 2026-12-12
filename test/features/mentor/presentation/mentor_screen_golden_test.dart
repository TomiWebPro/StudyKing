// Golden (visual) tests for `MentorScreen` using the `flutter_to_image`
// package — the second top-level screen with golden coverage
// (per `docs/vision_next_term.md` §1.1: at least one golden test per
// top-level screen: dashboard, planner, teaching, mentor, practice, lessons).
//
// These goldens catch pixel-level regressions (layout overflow, contrast,
// density, stale-l10n, desktop-width truncation) that the structural widget
// tests in `mentor_screen_basic_test.dart` etc. cannot.
//
// See: docs/development/visual-testing.md

import 'package:flutter/material.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show
        mentorEngagementNudgeRepoProvider,
        mentorSessionRepositoryProvider,
        mentorProgressTrackerProvider;
import 'package:studyking/features/planner/providers/planner_providers.dart'
    show plannerServiceProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show llmAgentProvider, longTermMemoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'mentor_screen_test_helpers.dart';
import '../../../helpers/visual_goldens.dart';

/// Builds `MentorScreen` wrapped in `MaterialApp` + `ProviderScope` with the
/// same hand-written fakes from `mentor_screen_test_helpers.dart`.
///
/// `MaterialApp` is required because `MentorScreen`'s `AppBar` contains
/// `Tooltip` widgets that need an `Overlay` ancestor. Since `MaterialApp`
/// creates its own Theme/MediaQuery/Locale, we loop manually instead of using
/// the package's `renderGoldenMatrixFull`/`renderGoldenTextScaleSweep` — each
/// matrix cell builds a fresh `MaterialApp` with the correct locale/theme.
///
/// All Riverpod overrides use hand-written fakes (not `mockito`/`mocktail`) per
/// `AGENTS.md`. No Hive I/O: `StudentIdService.getStudentId()` returns a UUID
/// without requiring Hive box initialization.
Widget _buildMentorScreen(Locale locale, ThemeMode theme, double textScale) {
  final themeData = theme == ThemeMode.dark
      ? AppTheme.darkTheme()
      : AppTheme.lightTheme();
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: themeData,
    darkTheme: themeData,
    themeMode: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    // MentorScreen already contains its own Scaffold.
    home: ProviderScope(
      overrides: [
        learningMethodAnalyticsServiceProvider.overrideWithValue(
          FakeMentorAnalytics(),
        ),
        llmServiceProvider.overrideWithValue(FakeLlmService()),
        settingsProvider.overrideWith(
          (ref) => SettingsController(FakeSettingsRepo()),
        ),
        plannerServiceProvider.overrideWithValue(FakePlannerService()),
        mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
        mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
        masteryGraphServiceProvider.overrideWithValue(
          FakeMasteryGraphService(),
        ),
        mentorProgressTrackerProvider.overrideWithValue(
          FakeProgressTracker()..setRecommendations([
            {
              'message': lookupAppLocalizations(locale).mentorDoingWell,
              'type': 'generic',
            },
          ]),
        ),
        llmAgentProvider.overrideWith((ref, studentId) => null),
        longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
      ],
      child: const MentorScreen(),
    ),
  );
}

void main() {
  setUpAll(loadScreenshotFonts);
  visualMatrix('mentor_screen', _buildMentorScreen);
}
