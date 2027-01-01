import 'dart:io';

import 'package:studyking/features/flashcards/providers/flashcard_providers.dart'
    show flashcardDueCountProvider;
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show mentorProgressTrackerProvider, mentorModelIdProvider, mentorServiceProvider;
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart'
    show plannerServiceProvider;
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdProvider, studentIdServiceProvider, studentIdValueProvider;
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show spacedRepetitionServiceProvider, masteryGraphServiceProvider;
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider;
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart'
    show dataBackupServiceProvider;
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'dart:async';

import 'package:hive/hive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart' show MainScreen, StudyKingShell, StudyKingApp;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/onboarding/providers/onboarding_providers.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/features/dashboard/presentation/dashboard_screen.dart';
import 'package:studyking/features/focus_mode/presentation/focus_timer_screen.dart';
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/features/practice/presentation/screens/practice_screen.dart';
import 'package:studyking/features/subjects/presentation/subject_list_screen.dart';
import 'package:studyking/features/subjects/presentation/subject_selection_screen.dart';

class _FakeSubjectRepository extends SubjectRepository {
  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([]);
}

class _FakeSubjectsRepositoryNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _FakeSubjectsRepositoryNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

class _FakeQuestionRepository extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    return Result.success([]);
  }
}

/// No local backup generations: the post-reset chooser (#3772) then shows its
/// explicit empty state instead of depending on files left in the real
/// documents directory by earlier tests in this file.
class _FakeDataBackupService extends DataBackupService {
  @override
  Future<Result<List<LocalBackupFile>>> listLocalBackupGenerations({
    Directory? directory,
  }) async => Result.success(const <LocalBackupFile>[]);
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  _FakeSpacedRepetitionService()
    : super(
        questionRepo: _FakeQuestionRepository(),
        attemptRepo: _FakeAttemptRepository(),
      );

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    return Result.success(0);
  }

  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
    List<String> subjectIds,
  ) async {
    return Result.success({for (final id in subjectIds) id: 0});
  }

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    return Result.success([]);
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
    String studentId,
  ) async {
    return Result.success({
      'totalTopics': 0,
      'masteredTopics': 0,
      'weakTopics': 0,
      'averageAccuracy': 0.0,
      'avgReadiness': 0.0,
    });
  }

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    return Result.success([]);
  }
}

class _FakeLlmService extends LlmService {
  _FakeLlmService({String apiKey = ''})
    : super(
        config: LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: apiKey,
        ),
      );

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield 'Mock response';
  }
}

class _FakeAttemptRepository extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success([]);
  }
}

/// Tutor-session repository stub recording [getActiveSessions] calls, so
/// tests can prove the orphaned-session check ran (#2272).
class _RecordingTutorSessionRepository extends TutorSessionRepository {
  int getActiveSessionsCalls = 0;
  bool failQuery = false;

  String? lastActiveSessionsStudentId;

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(String studentId) async {
    getActiveSessionsCalls++;
    lastActiveSessionsStudentId = studentId;
    if (failQuery) return Result.failure('read failed');
    return Result.success([]);
  }
}

/// Settings repository stub that never touches Hive, so the settings box
/// stays closed in tests that exercise the closed-box path (#2272).
/// Auxiliary values (e.g. dismissed orphan-session ids, #4156) are kept in
/// memory so their persistence can be asserted.
class _FakeSettingsRepository extends SettingsRepository {
  final Map<String, dynamic> auxiliary = {};

  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(SettingsBox());
  }

  @override
  Result<T> readAuxiliaryValue<T>(String key, {required T defaultValue}) {
    final stored = auxiliary[key];
    return Result.success(stored is T ? stored : defaultValue);
  }

  @override
  Future<Result<void>> saveAuxiliaryValue(String key, dynamic value) async {
    auxiliary[key] = value;
    return Result.success(null);
  }
}

/// Settings repository stub recording API-key banner dismissals, so tests
/// can prove the dismissal goes through the repository instead of raw Hive
/// (#1706) and control the write outcome.
class _RecordingSettingsRepository extends SettingsRepository {
  _RecordingSettingsRepository({Result<void>? result})
      : result = result ?? Result<void>.success(null);

  final Result<void> result;
  final Map<String, Object> saved = {};

  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(SettingsBox());
  }

  @override
  Future<Result<void>> saveApiKeyBannerDismissal(
    String key,
    Object value,
  ) async {
    saved[key] = value;
    return result;
  }
}

class _FocusVisitSettings extends _FakeSettingsRepository {
  int visits = 0;

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (update.firstFocusVisit == false) visits++;
    return Result.success(null);
  }
}

class _FakeStudyProgressTracker extends StudyProgressTracker {
  _FakeStudyProgressTracker()
    : super(
        attemptRepo: _FakeAttemptRepository(),
        masteryService: _FakeMasteryGraphService(),
        l10n: lookupAppLocalizations(const Locale('en')),
      );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    return Result.success({});
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getWeeklyTrend(
    int weeks, {
    String? studentId,
    DateTime? now,
  }) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    return Result.success([]);
  }
}

/// Student-id service stub: hands out a different id than the
/// [MainScreen.fixedStudentId] seam, so tests can prove the seam wins
/// (#2647), and a controllable absence length for the catch-up check
/// (#2649).
class _StubStudentIdService extends StudentIdService {
  _StubStudentIdService({this.daysSinceLastActivity = -1, this.id = 'service-student'});

  final String id;
  final int daysSinceLastActivity;

  // No Hive in widget tests: the real init opens the student-id box.
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Result<String> getStudentId() => Result.success(id);

  @override
  int getDaysSinceLastActivity() => daysSinceLastActivity;
}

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
  String? lastRequestedStudentId;

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(
      String studentId) async {
    lastRequestedStudentId = studentId;
    // One orphaned session regardless of the id: this fake only drives the
    // orphaned-session dialog in its own test.
    return Result.success([session]);
  }

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    saveSessionCalls++;
    return saveResult;
  }
}

/// Tutor-session stub with no in-progress sessions, for flows that must not
/// open the orphaned-session dialog (#3403).
class _NoTutorSessionsRepository extends TutorSessionRepository {
  @override
  Future<Result<List<TutorSession>>> getActiveSessions(
      String studentId) async {
    return Result.success(const <TutorSession>[]);
  }
}

/// Plan service stub recording catch-up extensions and returning
/// [extendResult], so tests can prove a failed extension is surfaced
/// instead of being discarded (#2649).
class _FakePersonalLearningPlanService extends PersonalLearningPlanService {
  _FakePersonalLearningPlanService(this.extendResult);

  final Result<void> extendResult;
  int extendPlanCalls = 0;
  String? lastStudentId;
  int? lastExtraDays;

  @override
  Future<Result<void>> extendPlan(String studentId, int extraDays) async {
    extendPlanCalls++;
    lastStudentId = studentId;
    lastExtraDays = extraDays;
    return extendResult;
  }
}

/// Planner stub serving [planResult] through the injected [planService], so
/// MainScreen's catch-up flow can be driven without Hive (#2649).
class _FakePlannerService extends PlannerService {
  _FakePlannerService({
    required PersonalLearningPlanService planService,
    required this.planResult,
  }) : super(planService: planService, fixedStudentId: 'test-student');

  final Result<PersonalLearningPlan?> planResult;
  int loadExistingPlanCalls = 0;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    loadExistingPlanCalls++;
    return planResult;
  }
}

/// Planner stub recording the booked-lesson restores requested by the
/// orphaned-session discard path (#3662).
class _RecordingRestorePlannerService extends PlannerService {
  _RecordingRestorePlannerService() : super(fixedStudentId: 'test-student');

  final List<String> restoredTutorSessionIds = [];

  @override
  Future<Result<int>> restoreBookedLessonForTutorSession(
    String tutorSessionId,
  ) async {
    restoredTutorSessionIds.add(tutorSessionId);
    return Result.success(1);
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
  Locale? locale = const Locale('en'),
  String? fixedStudentId = 'test-student',
  void Function()? onStudentIdProviderRead,
  List<Override> extraOverrides = const [],
  Map<String, WidgetBuilder>? extraRoutes,
}) {
  final settingsRepo = settingsRepository ?? _FakeSettingsRepository();
  return ProviderScope(
    overrides: [
      // The checklist awaits dashboardInitProvider (#2632); the real init
      // opens Hive boxes whose IO never completes under fake async.
      // Tests may replace it via extraOverrides.
      dashboardInitProvider.overrideWith((ref) => Future.value()),
      ...extraOverrides,
      if (databaseService != null)
        databaseProvider.overrideWithValue(databaseService),
      settingsRepositoryProvider.overrideWithValue(settingsRepo),
      if (studentIdService != null) ...[
        studentIdServiceProvider.overrideWithValue(studentIdService),
        // Resolve the id without the Hive-backed init: real box IO does not
        // complete under the widget-test fake async zone.
        studentIdProvider.overrideWith((ref) async {
          onStudentIdProviderRead?.call();
          return studentIdService.getStudentId().data ?? '';
        }),
      ],
      if (plannerService != null)
        plannerServiceProvider.overrideWithValue(plannerService),
      if (onboardingService != null)
        onboardingServiceProvider.overrideWithValue(onboardingService),
      subjectsRepositoryProvider.overrideWith(
        () => _FakeSubjectsRepositoryNotifier(_FakeSubjectRepository()),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(
        _FakeSpacedRepetitionService(),
      ),
      questionRepositoryProvider.overrideWithValue(_FakeQuestionRepository()),
      masteryGraphServiceProvider.overrideWithValue(_FakeMasteryGraphService()),
      llmServiceProvider.overrideWithValue(_FakeLlmService()),
      mentorProgressTrackerProvider.overrideWithValue(
        _FakeStudyProgressTracker(),
      ),
      mentorModelIdProvider.overrideWithValue('test-model'),
      // Resolve due reviews immediately: the real provider awaits
      // dashboardInitProvider, whose Hive box opens never complete under
      // FakeAsync in this harness. NextUpCard now shows a spinner while
      // loading (previously static "All caught up"), which would block
      // pumpAndSettle in the settings navigation tests below.
      dashboardDueReviewsProvider.overrideWith(
        (ref, id) async =>
            const DueReviewsData(totalDue: 0, subjectBreakdown: []),
      ),
      settingsProvider.overrideWith(
        (ref) => SettingsController(settingsRepo),
      ),
    ],
    child: Consumer(
      builder: (context, ref, _) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale ?? ref.watch(localeProvider),
        routes: {
          AppRoutes.settings: (_) => const SettingsScreen(),
          ...?extraRoutes,
        },
        home: MainScreen(fixedStudentId: fixedStudentId),
      ),
    ),
  );
}

Future<void> pumpAndSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Pumps the root app past a successful startup, with [settings] loaded.
/// [duringStartup] is run while the splash is shown.
Future<void> _pumpRootApp(
  WidgetTester tester, {
  SettingsBox? settings,
  VoidCallback? duringStartup,
}) async {
  final mentor = MentorService(
    database: DatabaseService(
      topicRepository: TopicRepository(),
      questionRepository: QuestionRepository(),
      attemptRepository: AttemptRepository(),
      lessonRepository: LessonRepository(),
      sessionRepository: SessionRepository(),
      subjectRepository: SubjectRepository(),
      conversationRepository: ConversationRepository(),
      tutorSessionRepository: TutorSessionRepository(),
    ),
    llmService: _FakeLlmService(apiKey: 'test-key'),
    masteryService: _FakeMasteryGraphService(),
    progressTracker: _FakeStudyProgressTracker(),
    modelId: 'test-model',
    studentId: 'test-student',
    plannerService: PlannerService(),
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
          () => _FakeSubjectsRepositoryNotifier(_FakeSubjectRepository()),
        ),
        spacedRepetitionServiceProvider.overrideWithValue(
          _FakeSpacedRepetitionService(),
        ),
        questionRepositoryProvider
            .overrideWithValue(_FakeQuestionRepository()),
        masteryGraphServiceProvider
            .overrideWithValue(_FakeMasteryGraphService()),
        llmServiceProvider.overrideWithValue(_FakeLlmService()),
        // #1156: the startup gate awaits this; the shell tests do
        // not exercise real LLM box init.
        llmCoreServicesReadyProvider.overrideWith((ref) => Future<void>.value()),
        mentorProgressTrackerProvider
            .overrideWithValue(_FakeStudyProgressTracker()),
        mentorModelIdProvider.overrideWithValue('test-model'),
        settingsProvider.overrideWith(
          (ref) => SettingsController(
            _FakeSettingsRepository(),
            initialSettings: settings,
          ),
        ),
      ],
      child: StudyKingApp(
        startupInitializer: ({onSettingsLoaded}) async {
          duringStartup?.call();
          return Result<void>.success(null);
        },
      ),
    ),
  );
  // Splash frame, then the successful startup callback, then the
  // initialized shell (which schedules the live-mentor sync).
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await pumpAndSettleSafe(tester);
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

  testWidgets('banner visible: banner starts below the top inset and the tab '
      'AppBar adds no extra top gap (#2667)', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.reset);
    const topInset = 24.0;
    const bannerHeight = 48.0;
    const bannerKey = ValueKey('shell-banner');
    const contentKey = ValueKey('shell-content');

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(375, 800),
            padding: EdgeInsets.only(top: topInset),
            viewPadding: EdgeInsets.only(top: topInset),
          ),
          child: StudyKingShell(
            selectedIndex: 0,
            onSelected: (_) {},
            banner: const SizedBox(key: bannerKey, height: bannerHeight),
            bodyContent: Scaffold(
              appBar: AppBar(title: const Text('Heading')),
              body: const SizedBox(key: contentKey),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The banner consumes the status-bar inset exactly once...
    expect(tester.getTopLeft(find.byKey(bannerKey)).dy, topInset);
    // ...and the tab AppBar starts right below it with no second inset.
    expect(tester.getTopLeft(find.byType(AppBar)).dy, topInset + bannerHeight);
    expect(find.byKey(contentKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'banner hidden: tab AppBar still accounts for the top inset (#2667)',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 800);
      addTearDown(tester.view.reset);
      const topInset = 24.0;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(375, 800),
              padding: EdgeInsets.only(top: topInset),
              viewPadding: EdgeInsets.only(top: topInset),
            ),
            child: StudyKingShell(
              selectedIndex: 0,
              onSelected: (_) {},
              bodyContent: Scaffold(
                appBar: AppBar(title: const Text('Heading')),
                body: const SizedBox(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No banner: the inset is left in the subtree for the tab AppBar,
      // which folds it into its own height exactly once (the AppBar widget
      // itself sits at the top and pads its toolbar internally).
      expect(
        tester.getSize(find.byType(AppBar)).height,
        kToolbarHeight + topInset,
      );
      expect(
        tester.getTopLeft(find.text('Heading')).dy,
        greaterThanOrEqualTo(topInset),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a short, wide window has its navigation at the side (#4331)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const contentKey = ValueKey('landscape-content');
    Future<void> pump(Size size, Locale locale, double scale, int selected,
        ValueChanged<int> onSelected) async {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              padding: const EdgeInsets.only(left: 40),
            ),
            child: child!,
          ),
          home: StudyKingShell(
            selectedIndex: selected,
            onSelected: onSelected,
            bodyContent: const SafeArea(
              child: SizedBox.expand(key: contentKey),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final locale in const [Locale('en'), Locale('es')]) {
      for (final scale in [1.0, 2.0]) {
        int? opened;
        await pump(const Size(800, 375), locale, scale, 0, (i) => opened = i);
        expect(find.byType(NavigationBar), findsNothing);
        final rail = find.byType(NavigationRail);
        // The page has the full height, and the notch is left out once.
        final content = tester.getRect(find.byKey(contentKey));
        expect(content.bottom, 375);
        expect(content.left, closeTo(tester.getRect(rail).right, 2));
        expect(content.width, greaterThan(500));

        final last = find.text(lookupAppLocalizations(locale).focusTab);
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        expect(opened, 4);
        expect(tester.takeException(), isNull);
      }
    }

    // A higher window has room for the bar below the page.
    for (final size in const [Size(375, 800), Size(768, 1024), Size(800, 600)]) {
      await pump(size, const Locale('en'), 1, 0, (_) {});
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
    }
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
    setUpAll(() async {
      HiveInitializer.registerAdapters();
      // Startup normally persists the ID before any recovery checks (#601).
      expect((await StudentIdService.shared.init()).isSuccess, isTrue);
      await SubjectRepository().init();
      await TopicRepository().init();
      await QuestionRepository().init();
      await SourceRepository().init();
      await AttemptRepository().init();
      await LessonRepository().init();
      await LessonFeedbackRepository().init();
      await PlanRepository().init();
      await SessionRepository().init();
      await FocusSessionRepository().init();
      await StudentIdService.shared.init();
      await PlanAdherenceRepository().init();
      await RoadmapRepository().init();
      await PendingActionRepository().init();
      await StudentAvailabilityRepository().init();
      await ConversationRepository().init();
      await TutorSessionRepository().init();
      await LessonRecapRepository().init();
      await QuestionEvaluationRepository().init();
      await MasteryStateRepository().init();
      await QuestionMasteryStateRepository().init();
      await EngagementNudgeRepository().init();
      await BadgeRepository().init();
      await ConceptMapRepository().init();
      await FlashcardRepository().init();
      await StudyGuideRepository().init();
      await StudentIdService.shared.init();
      expect(StudentIdService.shared.getStudentId().isSuccess, isTrue);
    });


    testWidgets('renders NavigationBar with 5 destinations', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await pumpAndSettleSafe(tester);

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationDestination), findsNWidgets(5));
    });

    testWidgets('keeps every nav label at 1.5x and 2.0x in en and es', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 800);
      addTearDown(tester.view.reset);

      for (final locale in AppLocalizations.supportedLocales) {
        for (final scale in [1.5, 2.0]) {
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.lightTheme(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(375, 800),
                  textScaler: TextScaler.linear(scale),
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

          final reason = 'locale=$locale scale=$scale';
          final navBar = tester.widget<NavigationBar>(
            find.byType(NavigationBar),
          );
          expect(
            navBar.labelBehavior,
            NavigationDestinationLabelBehavior.alwaysShow,
            reason: reason,
          );
          // The painted labels stay under the cap of the framework, the name
          // on a long press has the full size (#3422).
          double painted(Finder text) => tester
              .renderObject<RenderParagraph>(text)
              .textScaler
              .scale(10);
          final NavigationDestination(label: home, :tooltip) =
              navBar.destinations.first as NavigationDestination;
          final label = find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(home),
          );
          expect(painted(label), closeTo(13, 1e-6), reason: reason);
          await tester.longPress(label);
          await tester.pumpAndSettle();
          expect(
            painted(find.text(tooltip ?? home).last),
            closeTo(scale * 10, 1e-6),
            reason: reason,
          );
          Tooltip.dismissAllToolTips();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: reason);
        }
      }
    });

    testWidgets('seeds l10nProvider when the locale changes (#2201)', (tester) async {
      // No explicit MaterialApp locale, so the app's localeProvider is
      // observed the way it is at runtime.
      await tester.pumpWidget(_buildTestApp(locale: null));
      await pumpAndSettleSafe(tester);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MainScreen)),
      );
      expect(container.read(l10nProvider)?.localeName, 'en');

      container.read(localeProvider.notifier).state = const Locale('es');
      await pumpAndSettleSafe(tester);

      expect(container.read(l10nProvider)?.localeName, 'es');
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

    testWidgets('checklist Start Practicing switches to the Practice tab', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(extraOverrides: [
        // The checklist awaits dashboardInitProvider (#2632); stub it so the
        // widget test does not open real Hive boxes.
        dashboardInitProvider.overrideWith((ref) => Future.value()),
      ]));
      await pumpAndSettleSafe(tester);

      final startPracticing = find.text('Start Practicing');
      expect(startPracticing, findsOneWidget);
      await tester.ensureVisible(startPracticing);
      await pumpAndSettleSafe(tester);
      await tester.tap(startPracticing);
      await pumpAndSettleSafe(tester);

      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 2);
      expect(find.byType(PracticeScreen), findsOneWidget);
      expect(find.byType(SubjectSelectionScreen), findsNothing);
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

    testWidgets('only opening Focus consumes its first visit (#3516)',
        (tester) async {
      final settings = _FocusVisitSettings();
      await tester.pumpWidget(_buildTestApp(settingsRepository: settings));
      await pumpAndSettleSafe(tester);
      expect(settings.visits, 0);

      await tester.tap(find.text('Focus'));
      await pumpAndSettleSafe(tester);
      expect(settings.visits, 1);
      expect(find.text('Got it'), findsOneWidget);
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
      await tester.pumpWidget(_buildTestApp(extraOverrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
      ]));
      await pumpAndSettleSafe(tester);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await pumpAndSettleSafe(tester);

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
    });

    testWidgets('desktop Settings covers the rail until Back', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildTestApp(extraOverrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
      ]));
      await pumpAndSettleSafe(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.getTopLeft(find.byType(BackButton)).dx, 180);
      await tester.pageBack();
      await tester.pumpAndSettle();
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
      'first-launch check does not setState after dispose during settings box open',
      (tester) async {
        // Capture debugPrint: _handleFirstLaunch swallows the
        // dispose error in its own catch (logging it via the
        // Logger, which uses debugPrint), so takeException
        // alone cannot see the bug.
        final logged = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) {
            logged.add(message);
          }
        };
        try {
          // The real OnboardingService opens the settings box
          // itself (HiveOnboardingStorage), which would shrink
          // the box-open race window at main.dart:536 to a
          // microtask. The in-memory storage reports onboarding
          // as completed so no dialog is shown and the
          // first-launch check proceeds straight to the settings
          // box open. Delete the box (real I/O, so runAsync) to
          // restore the async race window.
          await tester.runAsync(
            () => Hive.deleteBoxFromDisk(HiveBoxNames.settings),
          );

          await tester.pumpWidget(
            _buildTestApp(
              onboardingService: OnboardingService(
                storage: InMemoryOnboardingStorage({
                  OnboardingService.onboardingKey: true,
                }),
              ),
            ),
          );
          // The first frame's postframe callback runs
          // _handleFirstLaunch; it reaches
          // `await Hive.openBox(HiveBoxNames.settings)`, which
          // performs real async file I/O.
          await tester.pump();

          // Session exit (root route replaced) disposes
          // MainScreen while the settings box open is still in
          // flight.
          await tester.pumpWidget(const Placeholder());

          // Drive the in-flight box open to completion: in this
          // environment real I/O events only fire while the real
          // event loop runs (runAsync), and the async chain's
          // continuations only run when pump flushes microtasks.
          // Pre-fix, the chain then called setState on the
          // disposed State ("setState() called after dispose()").
          for (
            var i = 0;
            i < 100 && !Hive.isBoxOpen(HiveBoxNames.settings);
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          // Flush the chain's final continuation (the banner
          // setState).
          await tester.pump();

          expect(
            logged.where((m) => m.contains('setState() called after dispose')),
            isEmpty,
          );
          expect(tester.takeException(), isNull);
        } finally {
          debugPrint = originalDebugPrint;
        }
      },
    );

    testWidgets(
      'closed settings box does not abort later first-launch checks (#2272)',
      (tester) async {
        if (Hive.isBoxOpen(HiveBoxNames.settings)) {
          await tester.runAsync(
            () => Hive.box(HiveBoxNames.settings).close(),
          );
        }
        expect(Hive.isBoxOpen(HiveBoxNames.settings), isFalse);

        final recordingTutorRepo = _RecordingTutorSessionRepository();
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: recordingTutorRepo,
        );

        await tester.pumpWidget(
          _buildTestApp(
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
            databaseService: databaseService,
            // Never opens the settings box, keeping it closed for the
            // whole first-launch check.
            settingsRepository: _FakeSettingsRepository(),
          ),
        );
        await pumpAndSettleSafe(tester);
        await tester.pump(const Duration(milliseconds: 100));

        // The orphaned-session check (which runs after the guarded
        // banner read) still executed, and nothing threw.
        expect(recordingTutorRepo.getActiveSessionsCalls, greaterThan(0));
        // The read is student-scoped: the current student id is passed
        // through instead of scanning every profile's sessions (#2659).
        expect(recordingTutorRepo.lastActiveSessionsStudentId, isNotEmpty);
        expect(find.byType(ApiKeyBanner), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'banner dismissal with a closed settings box keeps the banner (#1706)',
      (tester) async {
        // Open the settings box with the banner-dismissal keys cleared
        // so the API-key banner is shown on first launch.
        await tester.runAsync(() async {
          final box = Hive.isBoxOpen(HiveBoxNames.settings)
              ? Hive.box(HiveBoxNames.settings)
              : await Hive.openBox<dynamic>(HiveBoxNames.settings);
          await box.delete('apiKeyBannerPermanentlyDismissed');
          await box.delete('apiKeyBannerDismissedTime');
        });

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

        expect(find.byType(ApiKeyBanner), findsOneWidget);

        // Close the box, then dismiss: the settings repository cannot
        // persist the dismissal, so the banner must stay visible (the
        // failed write is logged, never silently treated as dismissed)
        // and the tap handler must not throw.
        await tester.runAsync(
          () => Hive.box(HiveBoxNames.settings).close(),
        );
        expect(Hive.isBoxOpen(HiveBoxNames.settings), isFalse);

        await tester.tap(
          find.descendant(
            of: find.byType(ApiKeyBanner),
            matching: find.text('Dismiss'),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(ApiKeyBanner), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'banner dismissal persists through the settings repository (#1706)',
      (tester) async {
        await tester.runAsync(() async {
          final box = Hive.isBoxOpen(HiveBoxNames.settings)
              ? Hive.box(HiveBoxNames.settings)
              : await Hive.openBox<dynamic>(HiveBoxNames.settings);
          await box.delete('apiKeyBannerPermanentlyDismissed');
          await box.delete('apiKeyBannerDismissedTime');
        });
        final repository = _RecordingSettingsRepository();

        await tester.pumpWidget(
          _buildTestApp(
            settingsRepository: repository,
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
          ),
        );
        await pumpAndSettleSafe(tester);

        expect(find.byType(ApiKeyBanner), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(ApiKeyBanner),
            matching: find.text('Dismiss'),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(repository.saved.keys, ['apiKeyBannerDismissedTime']);
        expect(repository.saved['apiKeyBannerDismissedTime'], isA<int>());
        expect(find.byType(ApiKeyBanner), findsNothing);
      },
    );

    testWidgets(
      'a failed banner dismissal write keeps the banner visible (#1706)',
      (tester) async {
        await tester.runAsync(() async {
          final box = Hive.isBoxOpen(HiveBoxNames.settings)
              ? Hive.box(HiveBoxNames.settings)
              : await Hive.openBox<dynamic>(HiveBoxNames.settings);
          await box.delete('apiKeyBannerPermanentlyDismissed');
          await box.delete('apiKeyBannerDismissedTime');
        });
        final logs = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        try {
          final repository = _RecordingSettingsRepository(
            result: Result<void>.failure('disk full'),
          );

          await tester.pumpWidget(
            _buildTestApp(
              settingsRepository: repository,
              onboardingService: OnboardingService(
                storage: InMemoryOnboardingStorage({
                  OnboardingService.onboardingKey: true,
                }),
              ),
            ),
          );
          await pumpAndSettleSafe(tester);

          expect(find.byType(ApiKeyBanner), findsOneWidget);

          await tester.tap(
            find.descendant(
              of: find.byType(ApiKeyBanner),
              matching: find.text('Dismiss'),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(repository.saved.keys, ['apiKeyBannerDismissedTime']);
          // The failed write must not hide the banner for the session.
          expect(find.byType(ApiKeyBanner), findsOneWidget);
          expect(
            logs.any((l) => l.contains('Failed to persist banner dismissal')),
            isTrue,
          );
          expect(tester.takeException(), isNull);
        } finally {
          debugPrint = originalDebugPrint;
        }
      },
    );

    testWidgets(
      'API key banner follows the live key: shows when absent, hides after save (#994)',
      (tester) async {
        // Start from no persisted banner dismissal so the banner is
        // eligible, and onboarding already completed so no dialog covers
        // the shell.
        await tester.runAsync(() async {
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.delete('apiKeyBannerPermanentlyDismissed');
          await box.delete('apiKeyBannerDismissedTime');
        });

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
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        // Empty key (provider default) -> banner visible.
        expect(find.byType(ApiKeyBanner), findsOneWidget);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MainScreen)),
          listen: false,
        );

        // Saving a key (as ApiConfigScreen does) hides it without any
        // manual dismissal.
        container.read(apiKeyProvider.notifier).state =
            const ApiCredential('saved-key');
        await tester.pump();
        expect(find.byType(ApiKeyBanner), findsNothing);

        // Removing the key brings it back: visibility is derived live.
        container.read(apiKeyProvider.notifier).state =
            const ApiCredential('');
        await tester.pump();
        expect(find.byType(ApiKeyBanner), findsOneWidget);
      },
    );

    testWidgets(
      'initialized root app builds the shell and resolves the live mentor (#1127)',
      (tester) async {
        await _pumpRootApp(
          tester,
          settings: SettingsBox(
            apiBaseUrl: 'https://seeded.example',
            selectedModel: 'seeded-model',
            taskModelConfigJson: const TaskModelConfig(
              evaluationModelId: 'seeded-grader',
            ).encode(),
          ),
        );

        expect(find.byType(MainScreen), findsOneWidget);
        // Startup seeds the AI configuration providers from the loaded
        // settings once the app is live (#1436).
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MainScreen)),
          listen: false,
        );
        expect(container.read(apiBaseUrlProvider), 'https://seeded.example');
        expect(container.read(selectedModelProvider), 'seeded-model');
        expect(
          container.read(modelRouterProvider).resolve(LlmTaskType.evaluation),
          'seeded-grader',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'an unknown stored provider name is reported, not silently switched (#3152)',
      (tester) async {
        final mentor = MentorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: _FakeLlmService(apiKey: 'test-key'),
          masteryService: _FakeMasteryGraphService(),
          progressTracker: _FakeStudyProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: PlannerService(),
          localeName: 'en',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentIdValueProvider.overrideWithValue('test-student'),
              mentorServiceProvider('test-student').overrideWithValue(mentor),
              subjectsRepositoryProvider.overrideWith(
                () => _FakeSubjectsRepositoryNotifier(_FakeSubjectRepository()),
              ),
              spacedRepetitionServiceProvider.overrideWithValue(
                _FakeSpacedRepetitionService(),
              ),
              questionRepositoryProvider
                  .overrideWithValue(_FakeQuestionRepository()),
              masteryGraphServiceProvider
                  .overrideWithValue(_FakeMasteryGraphService()),
              llmServiceProvider.overrideWithValue(_FakeLlmService()),
              mentorProgressTrackerProvider
                  .overrideWithValue(_FakeStudyProgressTracker()),
              mentorModelIdProvider.overrideWithValue('test-model'),
              // #1156: the startup gate awaits this; the shell tests do
              // not exercise real LLM box init.
              llmCoreServicesReadyProvider
                  .overrideWith((ref) => Future<void>.value()),
              llmProviderProvider.overrideWith((ref) => LlmProvider.ollama),
              settingsProvider.overrideWith(
                (ref) => SettingsController(
                  _FakeSettingsRepository(),
                  initialSettings: SettingsBox(
                    llmProviderName: 'notAProvider',
                  ),
                ),
              ),
            ],
            child: StudyKingApp(
              startupInitializer: ({onSettingsLoaded}) async => Result<void>.success(null),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await pumpAndSettleSafe(tester);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MainScreen)),
          listen: false,
        );
        // The corrupt stored name must not silently switch the provider...
        expect(container.read(llmProviderProvider), LlmProvider.ollama);
        // ...and it is surfaced for Settings to show instead of being lost.
        expect(container.read(llmProviderNameErrorProvider), 'notAProvider');
        expect(tester.takeException(), isNull);
      },
    );

    for (final language in ['de', 'es', 'zh']) {
      testWidgets('a saved language is back after a restart: $language (#3339)', (
        tester,
      ) async {
        // The device speaks English, and the splash is built before the profile
        // is read.
        addTearDown(() => setInitialLanguageCode(''));
        await _pumpRootApp(
          tester,
          duringStartup: () => setInitialLanguageCode(language),
        );
        final context = tester.element(find.byType(MainScreen));
        expect(Localizations.localeOf(context).languageCode, language);
        expect(AppLocalizations.of(context)!.localeName, language);
      });
    }

    testWidgets('without a saved language the app speaks like the device', (
      tester,
    ) async {
      await _pumpRootApp(tester);
      final context = tester.element(find.byType(MainScreen));
      expect(Localizations.localeOf(context).languageCode, 'en');
    });

    for (final (name, highContrast, experimental, expected) in [
      ('a stored 1999 style dresses the whole app', false, true, true),
      ('1999 waits for experimental mode', false, false, false),
      ('high contrast wins over 1999', true, true, false),
    ]) {
      testWidgets(name, (tester) async {
        addTearDown(() => AppRadius.squareCorners = false);
        await _pumpRootApp(
          tester,
          settings: SettingsBox(
            experimentalModeEnabled: experimental,
            uiStyle: '1999',
            highContrastEnabled: highContrast,
            reduceMotion: true,
          ),
        );

        final context = tester.element(find.byType(MainScreen));
        expect(R99Style.maybeOf(context) != null, expected);
        expect(AppRadius.squareCorners, expected);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('only foreground heartbeats refresh student activity (#3455)',
        (tester) async {
      final service = StudentIdService.shared;
      final box = Hive.box(HiveBoxNames.studentId);
      final old = DateTime.now().subtract(const Duration(days: 3));
      await tester.runAsync(() => box.put('lastActivityAt', old.toIso8601String()));
      await _pumpRootApp(tester);
      final binding = tester.binding;
      try {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(hours: 25));
        expect(service.getLastActivityAt(), old);
        expect(service.getDaysSinceLastActivity(), greaterThanOrEqualTo(1));
      } finally {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await tester.pump();
      expect(service.getDaysSinceLastActivity(), 0);

      final resumedAt = service.getLastActivityAt()!;
      await tester.pump(const Duration(hours: 1));
      expect(service.getLastActivityAt()!.isAfter(resumedAt), isTrue);
    });

    testWidgets(
      'keyless mentor still reaches the scheduler for local wellbeing checks (#3343)',
      (tester) async {
        // A keyless student: the mentor cannot call the LLM, but the
        // scheduler's only mentor use is the local wellbeing check, so it
        // must still receive it.
        final mentor = MentorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: _FakeLlmService(),
          masteryService: _FakeMasteryGraphService(),
          progressTracker: _FakeStudyProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: PlannerService(),
          localeName: 'en',
        );
        expect(mentor.hasApiKey, isFalse);
        final recordingScheduler = _RecordingEngagementScheduler();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              engagementSchedulerProvider.overrideWithValue(
                recordingScheduler,
              ),
              studentIdValueProvider.overrideWithValue('test-student'),
              mentorServiceProvider('test-student').overrideWithValue(mentor),
              subjectsRepositoryProvider.overrideWith(
                () => _FakeSubjectsRepositoryNotifier(_FakeSubjectRepository()),
              ),
              spacedRepetitionServiceProvider.overrideWithValue(
                _FakeSpacedRepetitionService(),
              ),
              questionRepositoryProvider
                  .overrideWithValue(_FakeQuestionRepository()),
              masteryGraphServiceProvider
                  .overrideWithValue(_FakeMasteryGraphService()),
              llmServiceProvider.overrideWithValue(_FakeLlmService()),
              // #1156: the startup gate awaits this; the shell tests do
              // not exercise real LLM box init.
              llmCoreServicesReadyProvider
                  .overrideWith((ref) => Future<void>.value()),
              mentorProgressTrackerProvider
                  .overrideWithValue(_FakeStudyProgressTracker()),
              mentorModelIdProvider.overrideWithValue('test-model'),
              // #1156: the startup gate awaits this; the shell tests do
              // not exercise real LLM box init.
              llmCoreServicesReadyProvider
                  .overrideWith((ref) => Future<void>.value()),
              settingsProvider.overrideWith(
                (ref) => SettingsController(_FakeSettingsRepository()),
              ),
              // Startup awaits the box-backed LLM core services (#1156);
              // real box opens do not complete under the widget-test fake
              // async zone.
              llmCoreServicesReadyProvider
                  .overrideWith((ref) => Future<void>.value()),
            ],
            child: StudyKingApp(
              startupInitializer: ({onSettingsLoaded}) async => Result<void>.success(null),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await pumpAndSettleSafe(tester);
        await tester.pump(const Duration(milliseconds: 100));

        // Pre-#3343 main.dart gated this on `hasApiKey`, so the scheduler
        // never got a mentor and `_sendMentorNudges` returned immediately.
        expect(recordingScheduler.lastMentor, same(mentor));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a reset-initiated startup offers the backup restore entry (#3403)',
      (tester) async {
        const pickerChannel = MethodChannel(
          'miguelruivo.flutter.plugins.filepicker',
          StandardMethodCodec(),
        );
        var pickerCalls = 0;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          pickerChannel,
          (call) async {
            if (call.method == 'custom') pickerCalls++;
            // The user dismisses the picker.
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger
              .setMockMethodCallHandler(pickerChannel, null),
        );

        var startupCalls = 0;
        var resetCalls = 0;
        final mentor = MentorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: _FakeLlmService(apiKey: 'test-key'),
          masteryService: _FakeMasteryGraphService(),
          progressTracker: _FakeStudyProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: PlannerService(),
          localeName: 'en',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentIdValueProvider.overrideWithValue('test-student'),
              // Resolve the id without the Hive-backed init: real box IO
              // does not complete under the widget-test fake async zone
              // (#3403).
              studentIdProvider.overrideWith((ref) async => 'test-student'),
              // The fixed-id startup seam reads the tutor-session
              // repository; real Hive IO never completes in a widget test's
              // fake-async zone (#3403), so keep the read on an in-memory
              // stub.
              databaseProvider.overrideWithValue(
                DatabaseService(
                  topicRepository: TopicRepository(),
                  questionRepository: QuestionRepository(),
                  attemptRepository: AttemptRepository(),
                  lessonRepository: LessonRepository(),
                  sessionRepository: SessionRepository(),
                  subjectRepository: SubjectRepository(),
                  conversationRepository: ConversationRepository(),
                  tutorSessionRepository: _NoTutorSessionsRepository(),
                ),
              ),
              mentorServiceProvider('test-student').overrideWithValue(mentor),
              subjectsRepositoryProvider.overrideWith(
                () => _FakeSubjectsRepositoryNotifier(_FakeSubjectRepository()),
              ),
              spacedRepetitionServiceProvider.overrideWithValue(
                _FakeSpacedRepetitionService(),
              ),
              questionRepositoryProvider
                  .overrideWithValue(_FakeQuestionRepository()),
              masteryGraphServiceProvider
                  .overrideWithValue(_FakeMasteryGraphService()),
              llmServiceProvider.overrideWithValue(_FakeLlmService()),
              // #1156: the startup gate awaits this; the shell tests do
              // not exercise real LLM box init.
              llmCoreServicesReadyProvider
                  .overrideWith((ref) => Future<void>.value()),
              mentorProgressTrackerProvider
                  .overrideWithValue(_FakeStudyProgressTracker()),
              mentorModelIdProvider.overrideWithValue('test-model'),
              settingsProvider.overrideWith(
                (ref) => SettingsController(_FakeSettingsRepository()),
              ),
              // #3772: the post-reset restore entry lists the app's own
              // backup generations before the picker; none here.
              dataBackupServiceProvider.overrideWithValue(
                _FakeDataBackupService(),
              ),
              // No onboarding modal over the shell: it would block the
              // restore entry this test taps.
              onboardingServiceProvider.overrideWithValue(
                OnboardingService(
                  storage: InMemoryOnboardingStorage({
                    OnboardingService.onboardingKey: true,
                  }),
                ),
              ),
            ],
            child: StudyKingApp(
              startupInitializer: ({onSettingsLoaded}) async {
                startupCalls++;
                if (startupCalls == 1) {
                  throw const HiveKeyUnavailableException.missingKey();
                }
                return Result<void>.success(null);
              },
              storageResetter: () async => resetCalls++,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Permanent key loss: the destructive action is offered.
        expect(find.text('Reset local data'), findsOneWidget);
        await tester.tap(find.text('Reset local data'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'RESET');
        await tester.pump();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Reset local data'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await pumpAndSettleSafe(tester);

        expect(resetCalls, 1);
        expect(startupCalls, 2);
        expect(find.byType(MainScreen), findsOneWidget);

        // The shell points the user at the existing backup import.
        expect(
          find.text(
            'Local data was reset. You can restore a backup if you have one.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Restore backup'));
        await tester.pumpAndSettle();

        expect(find.byType(SettingsScreen), findsOneWidget);
        // #3772: the entry offers the app's own generations first; with none
        // present the empty state is explicit and the picker only opens from
        // "Browse files".
        expect(
          find.text('No automatic backups were found on this device.'),
          findsOneWidget,
        );
        expect(pickerCalls, 0);

        await tester.tap(find.text('Browse files'));
        await tester.pumpAndSettle();

        expect(pickerCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Escape closes a dialog in the initialized shell without throwing (#2633)',
      (tester) async {
        final mentor = MentorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
          llmService: _FakeLlmService(apiKey: 'test-key'),
          masteryService: _FakeMasteryGraphService(),
          progressTracker: _FakeStudyProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          plannerService: PlannerService(),
          localeName: 'en',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentIdValueProvider.overrideWithValue('test-student'),
              mentorServiceProvider('test-student').overrideWithValue(mentor),
              subjectsRepositoryProvider.overrideWith(
                () => _FakeSubjectsRepositoryNotifier(_FakeSubjectRepository()),
              ),
              spacedRepetitionServiceProvider.overrideWithValue(
                _FakeSpacedRepetitionService(),
              ),
              questionRepositoryProvider
                  .overrideWithValue(_FakeQuestionRepository()),
              masteryGraphServiceProvider
                  .overrideWithValue(_FakeMasteryGraphService()),
              llmServiceProvider.overrideWithValue(_FakeLlmService()),
              // #1156: the startup gate awaits this; the shell tests do
              // not exercise real LLM box init.
              llmCoreServicesReadyProvider
                  .overrideWith((ref) => Future<void>.value()),
              mentorProgressTrackerProvider
                  .overrideWithValue(_FakeStudyProgressTracker()),
              mentorModelIdProvider.overrideWithValue('test-model'),
              settingsProvider.overrideWith(
                (ref) => SettingsController(_FakeSettingsRepository()),
              ),
            ],
            child: StudyKingApp(
              startupInitializer: ({onSettingsLoaded}) async => Result<void>.success(null),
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
      'a tab Navigator survives a switch away past the fade and back (#2011)',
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

        // Push a route onto the dashboard tab's own Navigator and keep the
        // state instance to prove it is the same one after the switch.
        final dashboardNavigator =
            Navigator.of(tester.element(find.byType(DashboardScreen)));
        dashboardNavigator.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Center(child: Text('rapid-switch-route'))),
          ),
        );
        await pumpAndSettleSafe(tester);

        final practiceTab = find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Practice'),
        );
        final homeTab = find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Home'),
        );

        // Switch away, wait out the old 200 ms fade, then switch back.
        // With the pre-#2635 AnimatedSwitcher the outgoing tab stayed
        // mounted during the fade and was disposed when it finished, so
        // switching back after the fade remounted the tab at its root and
        // lost the Navigator (and the route pushed in it). Switching back
        // inside the fade still passes on the old mechanism, so the 300 ms
        // pump is what makes this test discriminate.
        await tester.tap(practiceTab);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(homeTab);
        await tester.pump();

        expect(tester.takeException(), isNull);

        await pumpAndSettleSafe(tester);

        // The tab's Navigator was never unmounted or rebuilt, and the route
        // pushed in it is still on the stack.
        expect(dashboardNavigator.mounted, isTrue);
        expect(dashboardNavigator.canPop(), isTrue);
        expect(find.text('rapid-switch-route'), findsOneWidget);
      },
    );

    testWidgets(
      'fixedStudentId is used instead of the student id service (#2647)',
      (tester) async {
        final studentIdService = _StubStudentIdService();
        final recordingTutorRepo = _RecordingTutorSessionRepository();
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: recordingTutorRepo,
        );
        await tester.pumpWidget(
          _buildTestApp(
            studentIdService: studentIdService,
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

        final dashboard = tester.widget<DashboardScreen>(
          find.byType(DashboardScreen),
        );
        // The service would hand out 'service-student'; the tab root must
        // receive the widget's fixed seam value instead.
        expect(dashboard.studentId, 'test-student');
        expect(dashboard.studentId, isNot('service-student'));

        // The first-launch orphaned-session check is a shell consumer too:
        // it must resolve the same seam instead of the singleton (#599).
        expect(recordingTutorRepo.getActiveSessionsCalls, greaterThan(0));
        expect(recordingTutorRepo.lastActiveSessionsStudentId, 'test-student');
      },
    );

    testWidgets(
      'the orphaned-session check never reads the Hive-backed student id '
      'provider (#599)',
      (tester) async {
        var studentIdProviderReads = 0;
        final recordingTutorRepo = _RecordingTutorSessionRepository();
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: recordingTutorRepo,
        );
        await tester.pumpWidget(
          _buildTestApp(
            // No fixed seam: the check must resolve through the sync service
            // instead of the Hive-backed async provider (#2272, #599).
            fixedStudentId: null,
            studentIdService: _StubStudentIdService(),
            databaseService: databaseService,
            onStudentIdProviderRead: () => studentIdProviderReads++,
            // The dashboard's due-card count is per student and reads the
            // provider for its own reasons; this test is about the check.
            extraOverrides: [
              flashcardDueCountProvider.overrideWith((ref) async => 0),
            ],
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
          ),
        );
        await pumpAndSettleSafe(tester);
        await tester.pump(const Duration(milliseconds: 100));

        // The orphaned-session check ran and used the service's id...
        expect(recordingTutorRepo.getActiveSessionsCalls, greaterThan(0));
        expect(
          recordingTutorRepo.lastActiveSessionsStudentId,
          'service-student',
        );
        // ...without ever touching the Hive-backed provider: reading it
        // aborted the check on a closed settings box (#2272).
        expect(studentIdProviderReads, 0);
      },
    );

    for (final missingId in [true, false]) {
      testWidgets('catch-up logs and stops on ${missingId ? "no ID" : "read failure"} (#602)',
          (tester) async {
        final logged = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logged.add(message);
        };
        try {
          final planService =
              _FakePersonalLearningPlanService(Result.success(null));
          final planner = _FakePlannerService(
            planService: planService,
            planResult: missingId
                ? Result.success(_testPlan())
                : Result.failure('read failed'),
          );
          await tester.pumpWidget(_buildTestApp(
            fixedStudentId: null,
            studentIdService: _StubStudentIdService(
              daysSinceLastActivity: 10, id: missingId ? '' : 'student',
            ),
            plannerService: planner,
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage(
                  {OnboardingService.onboardingKey: true}),
            ),
          ));
          await pumpAndSettleSafe(tester);
          await tester.pump(const Duration(milliseconds: 100));
          expect(
              logged,
              contains(contains(missingId
                  ? 'Skipping plan extension without a student id'
                  : 'Failed to load plan for extension')));
          expect(
              find.text(lookupAppLocalizations(const Locale('en'))
                  .absenceDetectedTitle),
              findsNothing);
          expect(planService.extendPlanCalls, 0);
        } finally {
          // Restore before the framework verifies foundation debug vars.
          debugPrint = original;
        }
      });
    }

    testWidgets(
      'a failed catch-up extension surfaces an error instead of success (#2649)',
      (tester) async {
        final planService = _FakePersonalLearningPlanService(
          Result<void>.failure('no daily plans to extend'),
        );
        final plannerService = _FakePlannerService(
          planService: planService,
          planResult: Result.success(_testPlan()),
        );
        final studentIdService = _StubStudentIdService(
          id: 'test-student',
          daysSinceLastActivity: 10,
        );

        await tester.pumpWidget(
          _buildTestApp(
            // The absence gate needs the real service path; the fixed-id
            // seam deliberately skips it (#1566).
            fixedStudentId: null,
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

    testWidgets('active session query failure offers a working retry (#601)',
      (tester) async {
        final tutorRepo = _RecordingTutorSessionRepository()..failQuery = true;
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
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
        expect(find.text(l10n.orphanedSessionFound), findsNothing);
        expect(find.widgetWithText(SnackBar, l10n.somethingWentWrong), findsOneWidget);
        final before = tutorRepo.getActiveSessionsCalls;
        tutorRepo.failQuery = false;
        await tester.tap(find.widgetWithText(SnackBarAction, l10n.retry));
        await pumpAndSettleSafe(tester);
        expect(tutorRepo.getActiveSessionsCalls, before + 1);
      },
    );

    testWidgets(
      'fixedStudentId skips the Hive-backed absence check (#1566)',
      (tester) async {
        final planService = _FakePersonalLearningPlanService(
          Result<void>.success(null),
        );
        final plannerService = _FakePlannerService(
          planService: planService,
          planResult: Result.success(_testPlan()),
        );

        await tester.pumpWidget(
          _buildTestApp(
            studentIdService: _StubStudentIdService(daysSinceLastActivity: 10),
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
        expect(find.text(l10n.absenceDetectedTitle), findsNothing);
        expect(planService.extendPlanCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a failed orphaned-session discard surfaces an error with retry (#2650)',
      (tester) async {
        final tutorRepo = _OrphanedSessionTutorSessionRepository(
          saveResult: Result<void>.failure('disk full'),
        );
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );

        await tester.pumpWidget(
          _buildTestApp(
            databaseService: databaseService,
            // The orphaned-session check reads studentIdProvider; the real
            // service needs Hive, which widget tests do not set up.
            studentIdService: _StubStudentIdService(),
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
        // The fixed-id seam reaches the repository instead of a UUID minted
        // by the shared service (#1566).
        expect(tutorRepo.lastRequestedStudentId, 'test-student');

        await tester.tap(
          find.widgetWithText(TextButton, l10n.discardAndExit),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tutorRepo.saveSessionCalls, 1);
        expect(find.text(l10n.failedToSaveSession('disk full')), findsOneWidget);

        // Retry re-attempts the persisted cancel instead of pretending it
        // succeeded. Scope to the SnackBar: the settings-load error banner
        // (#2646) can also render a Retry action.
        await tester.tap(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(l10n.retry),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tutorRepo.saveSessionCalls, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'discarding an orphaned session restores its booked lesson (#3662)',
      (tester) async {
        final tutorRepo = _OrphanedSessionTutorSessionRepository(
          saveResult: Result<void>.success(null),
        );
        final planner = _RecordingRestorePlannerService();
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );

        await tester.pumpWidget(
          _buildTestApp(
            databaseService: databaseService,
            plannerService: planner,
            studentIdService: _StubStudentIdService(),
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

        // Discard is a TextButton now that Resume carries the filled style (#4156).
        await tester.tap(
          find.widgetWithText(TextButton, l10n.discardAndExit),
        );
        await tester.pumpAndSettle();

        expect(tutorRepo.saveSessionCalls, 1);
        // The booked planner row is a separate record: the discard must ask
        // the planner to release it for rescheduling.
        expect(planner.restoredTutorSessionIds, ['orphan-session']);
      },
    );

    testWidgets(
      'dismissing an orphaned session persists the id so it is not offered '
      'again every launch (#4156)',
      (tester) async {
        final settingsRepo = _FakeSettingsRepository();
        final tutorRepo = _OrphanedSessionTutorSessionRepository(
          saveResult: Result<void>.success(null),
        );
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );

        await tester.pumpWidget(
          _buildTestApp(
            databaseService: databaseService,
            studentIdService: _StubStudentIdService(),
            settingsRepository: settingsRepo,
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

        await tester.tap(find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, l10n.dismiss),
        ));
        await tester.pumpAndSettle();

        expect(find.text(l10n.orphanedSessionFound), findsNothing);
        expect(
          settingsRepo.auxiliary['orphanedSessionDismissedIds'],
          contains('orphan-session'),
        );
        // Dismiss keeps the lesson in progress; only the prompt is suppressed.
        expect(tutorRepo.saveSessionCalls, 0);
      },
    );

    testWidgets(
      'resuming an orphaned session opens the tutor for the same session id '
      '(#4156)',
      (tester) async {
        final tutorRepo = _OrphanedSessionTutorSessionRepository(
          saveResult: Result<void>.success(null),
        );
        final databaseService = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        RouteSettings? captured;

        await tester.pumpWidget(
          _buildTestApp(
            databaseService: databaseService,
            studentIdService: _StubStudentIdService(),
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
            extraRoutes: {
              AppRoutes.tutor: (context) {
                captured = ModalRoute.of(context)!.settings;
                return const Scaffold(body: Text('tutor-stub'));
              },
            },
          ),
        );
        await pumpAndSettleSafe(tester);
        await tester.pump(const Duration(milliseconds: 100));

        final l10n = lookupAppLocalizations(const Locale('en'));
        await tester.tap(find.widgetWithText(FilledButton, l10n.resume));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('tutor-stub'), findsOneWidget);
        final args = captured!.arguments as TutorArgs;
        expect(args.resumeSessionId, 'orphan-session');
        expect(args.topicId, 'topic-1');
        expect(args.topicTitle, 'Fractions');
        expect(args.subjectId, 'subject-1');
      },
    );

  });
}

/// Minimal [EngagementScheduler] double: records the mentor the root app
/// pushes into the scheduler, so the wiring can be asserted without the real
/// scheduler's Hive/plugin side effects.
class _RecordingEngagementScheduler implements EngagementScheduler {
  MentorService? lastMentor;

  @override
  Future<Result<void>> updateSettings(SettingsBox settingsBox) async =>
      Result.success(null);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> updateMentorService(MentorService? mentorService) async {
    lastMentor = mentorService;
    return Result.success(null);
  }

  // main.dart arms the periodic proactive-trigger evaluation on every build;
  // the real scheduler no-ops without a usable student id, so the double
  // reports success without starting a timer (#3512).
  @override
  Future<Result<void>> startProactiveTriggerChecks({
    Duration interval = const Duration(minutes: 15),
  }) async => Result.success(null);

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
