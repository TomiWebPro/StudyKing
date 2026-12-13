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
import 'package:studyking/core/data/models/session_model.dart';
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
    show masteryGraphServiceProvider, readinessScorerProvider;
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show sourceRepositoryProvider;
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
Widget _buildMentorScreen(
  Locale locale,
  ThemeMode theme,
  double textScale, {
  FakeLlmService? llm,
  List<Session> lessons = const [],
}) {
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
        sourceRepositoryProvider.overrideWithValue(
          FakeMentorSourceRepository(),
        ),
        readinessScorerProvider.overrideWithValue(
          ReadinessScorer(topicMasteryMap: {}),
        ),
        learningMethodAnalyticsServiceProvider.overrideWithValue(
          FakeMentorAnalytics(),
        ),
        llmServiceProvider.overrideWithValue(llm ?? FakeLlmService()),
        settingsProvider.overrideWith(
          (ref) => SettingsController(FakeSettingsRepo()),
        ),
        plannerServiceProvider.overrideWithValue(
          FakePlannerService(lessons: lessons),
        ),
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

  for (final retry in [false, true]) {
    interactiveGoldens(
      retry ? 'mentor_retry' : 'mentor_conversation',
      (locale) => _buildMentorScreen(
        locale,
        ThemeMode.light,
        1,
        llm: FakeLlmService(
          shouldThrow: retry,
          reply: locale.languageCode == 'es'
              ? 'Empieza con dos puntos de la recta. Calcula cuánto cambia la altura y divide ese cambio por la distancia horizontal.\n\nDespués dibuja otra recta con la misma pendiente. ¿Qué observas al compararlas?'
              : 'Start with two points on the line. Find the change in height, then divide it by the horizontal distance between the points.\n\nNow draw another line with the same slope. What do you notice when you compare them?',
        ),
      ),
      (tester, locale) async {
        final l10n = lookupAppLocalizations(locale);
        final question = locale.languageCode == 'es'
            ? '¿Cómo puedo practicar la pendiente?'
            : 'How can I practice finding the slope?';
        await tester.enterText(find.byType(TextField), question);
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(l10n.dismiss).first);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(find.textContaining(question, findRichText: true), findsWidgets);
        expect(
          find.textContaining(
            retry
                ? l10n.messageFailedRetry
                : locale.languageCode == 'es'
                ? 'Después dibuja'
                : 'Now draw',
            findRichText: true,
          ),
          findsWidgets,
        );
      },
    );
  }
  interactiveGoldens(
    'mentor_upcoming',
    (locale) => _buildMentorScreen(
      locale,
      ThemeMode.light,
      1,
      lessons: [
        Session(
          id: 'algebra',
          studentId: 'student',
          type: SessionType.tutoring,
          topicId: locale.languageCode == 'es' ? 'Rectas' : 'Lines',
          startTime: DateTime(2027, 1, 15, 14),
        ),
      ],
    ),
    (tester, locale) async {
      final l10n = lookupAppLocalizations(locale);
      expect(find.text(l10n.upcomingLessons), findsOneWidget);
      expect(find.text(l10n.rescheduleLesson), findsOneWidget);
    },
  );
}
