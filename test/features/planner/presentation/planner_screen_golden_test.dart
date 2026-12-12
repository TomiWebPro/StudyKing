// Golden (visual) tests for `PlannerScreen` using the `flutter_to_image`
// package — the third top-level screen with golden coverage
// (per `docs/vision_next_term.md` §1.1: at least one golden test per
// top-level screen: dashboard, planner, teaching, mentor, practice, lessons).
//
// These goldens catch pixel-level regressions (layout overflow in the
// roadmap/roadmap-labels section at narrow widths, contrast regressions in
// dark mode, stale-l10n strings after locale switch, desktop-width truncation)
// that the structural widget tests in `planner_screen_test.dart` cannot.
//
// See: docs/development/visual-testing.md

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/presentation/planner_screen.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import 'planner_screen_test_helpers.dart';
import '../../../helpers/visual_goldens.dart';

/// Fixed clock so golden renders are deterministic (no DST-dependent dates).
class _FixedClock implements Clock {
  const _FixedClock();
  @override
  DateTime now() => DateTime(2026, 1, 15, 12, 0, 0);
}

/// Builds `PlannerScreen` wrapped in `MaterialApp` + `ProviderScope` with
/// hand-written fakes — no Hive I/O, deterministic via [_FixedClock] and
/// `fixedStudentId: 'test-student'` per `AGENTS.md`.
///
/// `MaterialApp` is required because `PlannerScreen`'s `AppBar` contains a
/// `PopupMenuButton` / `Tooltip` that need an `Overlay` ancestor.
///
/// Since `MaterialApp` creates its own Theme/MediaQuery/Locale, we loop
/// manually instead of using `renderGoldenMatrixFull` — each matrix cell
/// gets its own `MaterialApp` widget tree.
Widget _buildPlannerScreen(
  Locale locale,
  ThemeMode theme,
  double textScale,
  String studentId, {
  int tab = 0,
}) {
  final themeData = theme == ThemeMode.dark
      ? AppTheme.darkTheme()
      : AppTheme.lightTheme();

  // Build a PlannerService with hand-written fakes (no Hive I/O), mirroring
  // the approach in `planner_screen_test_helpers.dart` `buildPlannerTestApp`.
  final svc = PlannerService(
    planRepo: FakePlanRepository(),
    masteryService: MasteryGraphService(),
    repository: FakeMasteryGraphRepository(),
    topicRepository: FakeTopicRepository(),
    roadmapRepo: FakeRoadmapRepository(),
    sessionRepo: FakeSessionRepository(),
    pendingActionRepo: FakePendingActionRepository(),
    planOrchestrator: FakePlanAdherenceOrchestrator(),
    adherenceRepo: FakeAdherenceRepo(),
    planContextRepo: FakePlanContextRepository(),
    planService: PersonalLearningPlanService(
      repository: FakeMasteryGraphRepository(),
      topicRepository: FakeTopicRepository(),
      planRepository: FakePlanRepository(),
      // QuestionRepository defaults to an in-memory instance that won't
      // init Hive until a method is called (and plan generation isn't
      // triggered during a static golden render).
      l10n: AppLocalizationsEn(),
      clock: const _FixedClock(),
    ),
    fixedStudentId: studentId,
  );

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
    home: ProviderScope(
      overrides: [
        plannerServiceProvider.overrideWithValue(svc),
        subjectRepositoryProvider.overrideWith(
          (ref) => FakeSubjectRepository(),
        ),
        topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository()),
        clockProvider.overrideWithValue(const _FixedClock()),
      ],
      child: PlannerScreen(fixedStudentId: studentId, initialTab: tab),
    ),
  );
}

void main() {
  setUpAll(loadScreenshotFonts);
  visualMatrix(
    'planner_screen',
    (locale, mode, scale) =>
        _buildPlannerScreen(locale, mode, scale, 'test-student'),
  );
  for (final (tab, name) in [(1, 'calendar'), (2, 'roadmaps')]) {
    visualMatrix(
      'planner_$name',
      (locale, mode, scale) =>
          _buildPlannerScreen(locale, mode, scale, 'test-student', tab: tab),
      sizes: const [phone, desktop],
      sweep: const [],
    );
  }
}
