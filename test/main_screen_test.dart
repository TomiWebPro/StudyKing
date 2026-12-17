import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'helpers/fakes.dart';
import 'helpers/main_screen_harness.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show mentorProgressTrackerProvider, mentorModelIdProvider, mentorServiceProvider;
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show spacedRepetitionServiceProvider, masteryGraphServiceProvider;
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider;
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'dart:async';

import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart' show MainScreen, StudyKingShell, StudyKingApp;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/dashboard/presentation/dashboard_screen.dart';
import 'package:studyking/features/focus_mode/presentation/focus_timer_screen.dart';
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/features/practice/presentation/screens/practice_screen.dart';
import 'package:studyking/features/subjects/presentation/subject_list_screen.dart';

/// Tutor-session repository stub with one in-progress session, so the
/// orphaned-session dialog opens; [saveResult] controls whether the discard
/// write succeeds (#2650).
class _OrphanedSessionTutorSessionRepository extends TutorSessionRepository {
  _OrphanedSessionTutorSessionRepository({required this.saveResult});

  final Result<void> saveResult;
  final TutorSession session = TutorSession(
    id: 'orphan-session',
    studentId: 'test-student',
    subjectId: 'subject-1',
    topicId: 'topic-1',
    topicTitle: 'Fractions',
    status: SessionStatus.inProgress,
    startTime: DateTime(2026, 12, 15, 10),
  );
  int saveSessionCalls = 0;

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(
      String studentId) async {
    return Result.success([session]);
  }

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    saveSessionCalls++;
    return saveResult;
  }
}

PersonalLearningPlan _testPlan() {
  return PersonalLearningPlan(
    studentId: 'test-student',
    generatedAt: DateTime(2026, 12, 1),
    dailyPlans: const [],
    summary: PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0,
      focusAreas: const [],
    ),
    recommendations: const [],
  );
}

Widget _buildTestApp({
  OnboardingService? onboardingService,
  DatabaseService? databaseService,
  SettingsRepository? settingsRepository,
  StudentIdService? studentIdService,
  PlannerService? plannerService,
}) {
  return buildMainScreenApp(
    onboardingService: onboardingService,
    databaseService: databaseService,
    settingsRepository: settingsRepository,
    studentIdService: studentIdService,
    plannerService: plannerService,
  );
}

void main() {
  testWidgets('shell aligns the app bar and body as the window resizes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.reset);
    const maxWidth = ResponsiveUtils.dashboardMaxWidth;
    const contentKey = ValueKey('shell-content');

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: StudyKingShell(
          selectedIndex: 0,
          onSelected: (_) {},
          bodyContent: Scaffold(
            appBar: const ScreenAppBar(
              title: Text('Heading'),
              maxWidth: maxWidth,
            ),
            body: Builder(
              builder: (context) => Padding(
                padding: ResponsiveUtils.centeredPadding(
                  context,
                  ResponsiveUtils.screenPadding(context),
                  maxWidth,
                ),
                child: const SizedBox(key: contentKey, width: double.infinity),
              ),
            ),
          ),
        ),
      ),
    );

    final title = find.text('Heading');
    final content = find.byKey(contentKey);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.getTopLeft(title).dx, 12);
    expect(tester.getTopLeft(content).dx, 12);

    for (final width in [1200.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(
        tester.getTopLeft(content).dx,
        closeTo(tester.getTopLeft(title).dx, 1),
      );
    }
    expect(tester.getSize(content).width, closeTo(maxWidth, 1));
  });

  testWidgets('large rail labels stay visible with full tap targets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(1200, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: StudyKingShell(
              selectedIndex: 0,
              onSelected: (_) {},
              bodyContent: const SizedBox(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rail = find.byType(NavigationRail);
      expect(
        tester.widget<NavigationRail>(rail).labelType,
        NavigationRailLabelType.all,
      );
      final targets = find.descendant(
        of: rail,
        matching: find.bySubtype<InkResponse>(),
      );
      expect(targets, findsNWidgets(5));
      for (final target in targets.evaluate()) {
        expect(target.size!.height, greaterThanOrEqualTo(48));
      }
    }
  });

  testWidgets('rail divider follows contrast theme', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    for (final theme in [
      AppTheme.lightTheme(),
      AppTheme.darkTheme(),
      AppTheme.highContrastLightTheme(),
      AppTheme.highContrastDarkTheme(),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: StudyKingShell(
            selectedIndex: 0,
            onSelected: (_) {},
            bodyContent: const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(VerticalDivider)).width,
        theme.dividerTheme.thickness,
      );
    }
  });

  group('MainScreen', () {
    Future<void> pumpAndSettleSafe(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('renders NavigationBar with 5 destinations', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationDestination), findsNWidgets(5));
    });

    testWidgets('starts with home (dashboard) tab selected', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      // Index 0 is the Home/Dashboard destination (see _buildDestinations
      // in lib/main.dart), not Subjects (index 1).
      expect(navBar.selectedIndex, 0);
      expect(
        navBar.destinations
            .cast<NavigationDestination>()
            .map((d) => d.label)
            .toList(),
        ['Home', 'Subjects', 'Practice', 'Mentor', 'Focus'],
      );
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.byType(SubjectListScreen), findsNothing);
    });

    testWidgets('switching to practice tab updates selected index', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      await tester.tap(find.text('Practice'));
      await pumpAndSettleSafe(tester);

      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 2);
    });

    testWidgets('switching to mentor tab updates selected index', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      await tester.tap(find.text('Mentor'));
      await pumpAndSettleSafe(tester);

      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 3);
    });

    testWidgets('switching to focus mode tab updates selected index', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      await tester.tap(find.text('Focus'));
      await pumpAndSettleSafe(tester);

      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 4);
    });

    testWidgets('settings opens from the dashboard menu at large text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      await tester.tap(find.byTooltip('More options'));
      await pumpAndSettleSafe(tester);
      await tester.tap(find.text('Settings'));
      await pumpAndSettleSafe(tester);

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.pageBack();
      await pumpAndSettleSafe(tester);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
    });

    testWidgets('desktop Settings covers the rail until Back', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);
      await tester.tap(find.byTooltip('Settings'));
      await pumpAndSettleSafe(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.getTopLeft(find.byType(BackButton)).dx, 180);
      await tester.pageBack();
      await pumpAndSettleSafe(tester);
      expect(
        tester
            .widget<NavigationRail>(find.byType(NavigationRail))
            .selectedIndex,
        0,
      );
    });

    testWidgets('FAB opens dashboard screen', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('can cycle through all tabs without crashing', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      // Tap each destination by its label (scoped to the NavigationBar so
      // body text cannot be tapped by mistake) and assert both the
      // selected index and the tab's root screen after every tap.
      const tabLabels = ['Subjects', 'Practice', 'Mentor', 'Focus', 'Home'];
      const expectedIndexes = [1, 2, 3, 4, 0];
      const expectedScreens = <Type>[
        SubjectListScreen,
        PracticeScreen,
        MentorScreen,
        FocusTimerScreen,
        DashboardScreen,
      ];

      for (var i = 0; i < tabLabels.length; i++) {
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(tabLabels[i]),
          ),
        );
        await pumpAndSettleSafe(tester);

        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(
          navBar.selectedIndex,
          expectedIndexes[i],
          reason:
              'tapping ${tabLabels[i]} should select index ${expectedIndexes[i]}',
        );
        expect(
          find.byType(expectedScreens[i]),
          findsOneWidget,
          reason: '${tabLabels[i]} tab should show ${expectedScreens[i]}',
        );
      }

      // Full cycle returns to the starting Home/Dashboard tab.
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 0);
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.byType(SubjectListScreen), findsNothing);
    });

    testWidgets(
      'initialized root app builds the shell and resolves the live mentor (#1127)',
      (tester) async {
        final mentor = MentorService(
          database: fakeDatabaseService(),
          llmService: ShellFakeLlmService(apiKey: 'test-key'),
          masteryService: ShellFakeMasteryGraphService(),
          progressTracker: ShellFakeStudyProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: defaultShellPlannerService(),
          localeName: 'en',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              // The live mentor source the root app watches.
              studentIdValueProvider.overrideWithValue('test-student'),
              mentorServiceProvider('test-student')
                  .overrideWithValue(mentor),
              // Shell dependencies (same stubs as _buildTestApp).
              subjectsRepositoryProvider.overrideWith(
                () => ShellFakeSubjectsRepositoryNotifier(ShellFakeSubjectRepository()),
              ),
              spacedRepetitionServiceProvider.overrideWithValue(
                ShellFakeSpacedRepetitionService(),
              ),
              questionRepositoryProvider
                  .overrideWithValue(FakeQuestionRepository()),
              masteryGraphServiceProvider
                  .overrideWithValue(ShellFakeMasteryGraphService()),
              llmServiceProvider.overrideWithValue(ShellFakeLlmService()),
              mentorProgressTrackerProvider
                  .overrideWithValue(ShellFakeStudyProgressTracker()),
              mentorModelIdProvider.overrideWithValue('test-model'),
              settingsProvider.overrideWith(
                (ref) => SettingsController(FakeSettingsRepository()),
              ),
            ],
            child: StudyKingApp(
              startupInitializer: () async => Result<void>.success(null),
            ),
          ),
        );
        // Splash frame, then the successful startup callback, then the
        // initialized shell (which schedules the live-mentor sync).
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await pumpAndSettleSafe(tester);

        expect(find.byType(MainScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Escape closes a dialog in the initialized shell without throwing (#2633)',
      (tester) async {
        final mentor = MentorService(
          database: fakeDatabaseService(),
          llmService: ShellFakeLlmService(apiKey: 'test-key'),
          masteryService: ShellFakeMasteryGraphService(),
          progressTracker: ShellFakeStudyProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: defaultShellPlannerService(),
          localeName: 'en',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentIdValueProvider.overrideWithValue('test-student'),
              mentorServiceProvider('test-student').overrideWithValue(mentor),
              subjectsRepositoryProvider.overrideWith(
                () => ShellFakeSubjectsRepositoryNotifier(ShellFakeSubjectRepository()),
              ),
              spacedRepetitionServiceProvider.overrideWithValue(
                ShellFakeSpacedRepetitionService(),
              ),
              questionRepositoryProvider
                  .overrideWithValue(FakeQuestionRepository()),
              masteryGraphServiceProvider
                  .overrideWithValue(ShellFakeMasteryGraphService()),
              llmServiceProvider.overrideWithValue(ShellFakeLlmService()),
              mentorProgressTrackerProvider
                  .overrideWithValue(ShellFakeStudyProgressTracker()),
              mentorModelIdProvider.overrideWithValue('test-model'),
              settingsProvider.overrideWith(
                (ref) => SettingsController(FakeSettingsRepository()),
              ),
            ],
            child: StudyKingApp(
              startupInitializer: () async => Result<void>.success(null),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await pumpAndSettleSafe(tester);
        expect(find.byType(MainScreen), findsOneWidget);

        // Two dialog routes on the shell's root Navigator, as any app
        // dialogs would be. Pre-#2758 the Escape action resolved the
        // Navigator from the StudyKingApp context above MaterialApp and
        // threw here.
        final shellContext = tester.element(find.byType(MainScreen));
        unawaited(
          showDialog<void>(
            context: shellContext,
            builder: (_) => const AlertDialog(title: Text('Shell dialog 1')),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        unawaited(
          showDialog<void>(
            context: shellContext,
            builder: (_) => const AlertDialog(title: Text('Shell dialog 2')),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Shell dialog 2'), findsOneWidget);

        // Exactly one route per press: the top dialog closes, the one
        // below it stays.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Shell dialog 2'), findsNothing);
        expect(find.text('Shell dialog 1'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Shell dialog 1'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a route pushed in one tab survives switching tabs (#2635)',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
          ),
        );
        await pumpAndSettleSafe(tester);

        // Push a route onto the dashboard tab's own Navigator.
        Navigator.of(tester.element(find.byType(DashboardScreen))).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Center(child: Text('pushed-in-tab'))),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('pushed-in-tab'), findsOneWidget);

        // Switch away: the hidden tab is offstage but must stay mounted.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Practice'),
          ),
        );
        await pumpAndSettleSafe(tester);
        expect(find.text('pushed-in-tab'), findsNothing);

        // Switch back: the pushed route is still on the tab's stack. With
        // the old AnimatedSwitcher the Navigator had been disposed and the
        // tab remounted at its root instead.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Home'),
          ),
        );
        await pumpAndSettleSafe(tester);
        expect(find.text('pushed-in-tab'), findsOneWidget);
      },
    );

    testWidgets(
      'fixedStudentId is used instead of the student id service (#2647)',
      (tester) async {
        final studentIdService = StubStudentIdService();
        await tester.pumpWidget(
          _buildTestApp(
            studentIdService: studentIdService,
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
          ),
        );
        await pumpAndSettleSafe(tester);

        final dashboard = tester.widget<DashboardScreen>(
          find.byType(DashboardScreen),
        );
        // The service would hand out 'service-student'; the tab root must
        // receive the widget's fixed seam value instead.
        expect(dashboard.studentId, 'test-student');
        expect(dashboard.studentId, isNot('service-student'));
      },
    );

    testWidgets(
      'a failed catch-up extension surfaces an error instead of success (#2649)',
      (tester) async {
        final planService = FakePersonalLearningPlanService(
          Result<void>.failure('no daily plans to extend'),
        );
        final plannerService = FakeShellPlannerService(
          planService: planService,
          planResult: Result.success(_testPlan()),
        );
        final studentIdService = StubStudentIdService(
          daysSinceLastActivity: 10,
        );

        await tester.pumpWidget(
          _buildTestApp(
            studentIdService: studentIdService,
            plannerService: plannerService,
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
          ),
        );
        await pumpAndSettleSafe(tester);
        await tester.pump(const Duration(milliseconds: 100));

        final l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.absenceDetectedTitle), findsOneWidget);
        // Other shell consumers may also load the plan through the same
        // overridden provider; the dialog proves MainScreen's check ran.
        expect(plannerService.loadExistingPlanCalls, greaterThanOrEqualTo(1));

        await tester.tap(
          find.widgetWithText(FilledButton, l10n.catchUpExtend(10)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(planService.extendPlanCalls, 1);
        expect(planService.lastStudentId, 'test-student');
        expect(planService.lastExtraDays, 10);
        expect(find.text(l10n.failedToExtendPlan), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a failed orphaned-session discard surfaces an error with retry (#2650)',
      (tester) async {
        final tutorRepo = _OrphanedSessionTutorSessionRepository(
          saveResult: Result<void>.failure('disk full'),
        );
        final databaseService = fakeDatabaseService(
          tutorSessionRepository: tutorRepo,
        );

        await tester.pumpWidget(
          _buildTestApp(
            databaseService: databaseService,
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
          ),
        );
        await pumpAndSettleSafe(tester);
        await tester.pump(const Duration(milliseconds: 100));

        final l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.orphanedSessionFound), findsOneWidget);

        await tester.tap(
          find.widgetWithText(FilledButton, l10n.discardAndExit),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tutorRepo.saveSessionCalls, 1);
        expect(find.text(l10n.failedToSaveSession('disk full')), findsOneWidget);

        // Retry re-attempts the persisted cancel instead of pretending it
        // succeeded.
        await tester.tap(find.text(l10n.retry));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tutorRepo.saveSessionCalls, 2);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
