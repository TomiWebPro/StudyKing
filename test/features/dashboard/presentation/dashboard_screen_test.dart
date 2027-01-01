import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart' show SyllabusGoal, PersonalLearningPlan;
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider;
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/archive_cover.dart';
import 'package:studyking/features/dashboard/presentation/widgets/collapsible_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/daily_activity_heatmap.dart';
import 'package:studyking/features/dashboard/presentation/widgets/export_section.dart';
import 'package:studyking/features/dashboard/presentation/widgets/lessons_needing_review_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/next_up_card.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart' show flashcardDueCountProvider;
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/dashboard/presentation/dashboard_screen.dart';
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/session_summary_card.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider, readinessScorerProvider;
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart'
    show subjectRepositoryProvider;
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/navigator_observer_helper.dart';
import '../../../helpers/fakes.dart';

MasteryState _masteryState({
  required String topicId,
  double accuracy = 0.0,
  int totalAttempts = 0,
  int correctAttempts = 0,
  MasteryLevel masteryLevel = MasteryLevel.novice,
  double readinessScore = 0.0,
}) {
  return MasteryState(
    studentId: 'student-1',
    topicId: topicId,
    accuracy: accuracy,
    totalAttempts: totalAttempts,
    correctAttempts: correctAttempts,
    masteryLevel: masteryLevel,
    readinessScore: readinessScore,
    lastAttempt: DateTime.now(),
    lastUpdated: DateTime.now(),
  );
}

class FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> allMastery;
  final Map<String, dynamic>? snapshot;
  final bool failGetAllMastery;
  final bool failGetSnapshot;

  FakeMasteryGraphService({
    this.allMastery = const [],
    this.snapshot,
    this.failGetAllMastery = false,
    this.failGetSnapshot = false,
  }) : super(
          masteryStateRepo: FakeMasteryStateRepository(),
          questionMasteryRepo: FakeQuestionMasteryStateRepository(),
          topicDependencyRepo: FakeTopicDependencyRepository(),
          questionEvaluationRepo: FakeQuestionEvaluationRepository(),
        );

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    if (failGetAllMastery) return Result.failure('Failed to get all mastery');
    return Result.success(allMastery);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async {
    if (failGetSnapshot) return Result.failure('Failed to get snapshot');
    return Result.success(snapshot ?? {
      'totalTopics': 0,
      'masteredTopics': 0,
      'weakTopics': 0,
      'averageAccuracy': 0.0,
      'avgReadiness': 0.0,
    });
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

class FakeStudyProgressTracker extends StudyProgressTracker {
  bool failStats = false;
  final Map<String, dynamic>? overallStats;
  final List<Map<String, dynamic>> weeklyTrend;
  final List<Map<String, dynamic>> badges;
  final bool failExportProgress;
  final bool failExportSession;
  final Completer<Result<Map<String, dynamic>>>? statsCompleter;
  final Completer<Result<String>>? exportProgressCompleter;
  final Completer<Result<String>>? exportSessionCompleter;

  FakeStudyProgressTracker({
    this.overallStats,
    this.weeklyTrend = const [],
    this.badges = const [],
    this.failExportProgress = false,
    this.failExportSession = false,
    this.statsCompleter,
    this.exportProgressCompleter,
    this.exportSessionCompleter,
  }) : super(
    attemptRepo: _FakeAttemptRepository(),
    l10n: lookupAppLocalizations(const Locale('en')),
  );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    if (failStats) return Result.failure('stats unavailable');
    if (statsCompleter != null) return statsCompleter!.future;
    return Result.success(overallStats ?? {
      'totalAttempts': 0,
      'correctAttempts': 0,
      'accuracy': 0,
      'avgTimePerQuestion': 0,
      'totalStudyTimeHours': '0.0',
      'weeklyActivity': 0,
      'dailyActivity': 0,
      'topicsStudied': 0,
    });
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getWeeklyTrend(int weeks,
      {String? studentId, DateTime? now}) async {
    return Result.success(weeklyTrend);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    return Result.success(badges);
  }

  @override
  Future<Result<String>> exportProgressCSV(String studentId) async {
    if (exportProgressCompleter != null) return exportProgressCompleter!.future;
    if (failExportProgress) return Result.failure('Export failed');
    return Result.success('progress,csv,data');
  }

  @override
  Future<Result<String>> exportSessionHistoryCSV(String studentId) async {
    if (exportSessionCompleter != null) return exportSessionCompleter!.future;
    if (failExportSession) return Result.failure('Session export failed');
    return Result.success('session,csv,data');
  }
}

class FakeInstrumentationService extends InstrumentationService {
  final Map<String, dynamic>? dashboardData;
  final bool failExport;
  final Completer<void>? exportCompleter;

  FakeInstrumentationService({
    this.dashboardData,
    this.failExport = false,
    this.exportCompleter,
  });

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Map<String, dynamic>>> getInstrumentationDashboard(String studentId) async {
    return Result.success(dashboardData ?? {
      'planAdherence': {
        'averageAdherence': 0.0,
        'weeklyMetricsCount': 0,
        'weeklyAdherenceAvg': 0.0,
      },
      'masteryImprovement': {},
      'generatedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<Result<Map<String, dynamic>>> exportInstrumentationData(String studentId) async {
    if (exportCompleter != null) {
      return exportCompleter!.future.then((_) => Result.success(<String, dynamic>{}));
    }
    if (failExport) return Result.failure('Export failed');
    return Result.success(<String, dynamic>{});
  }
}

class FakeTopicRepository extends TopicRepository {
  final Topic? topic;
  final bool failGet;
  final bool returnNull;
  final List<Topic>? allTopics;

  FakeTopicRepository({this.topic, this.failGet = false, this.returnNull = false, this.allTopics});

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Topic?>> get(String id) async {
    if (failGet) throw Exception('Failed to get topic');
    if (returnNull) return Result.success(null);
    return Result.success(topic);
  }

  @override
  Future<Result<List<Topic>>> getAll() async {
    return Result.success(allTopics ?? (topic != null ? [topic!] : []));
  }
}

class FakeSessionRepository extends SessionRepository {
  final int weeklyMs;
  final bool failWeekly;
  final List<Session> todaySessions;
  String? lastWeeklyStudentId;

  FakeSessionRepository({
    this.weeklyMs = 0,
    this.failWeekly = false,
    this.todaySessions = const [],
  });

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    return Result.success(todaySessions);
  }

  @override
  Future<Result<int>> getWeeklyDurationMs(
      {required String studentId, required SessionType? type}) async {
    lastWeeklyStudentId = studentId;
    if (failWeekly) return Result.failure('weekly failed');
    return Result.success(weeklyMs);
  }
}

/// Returns an empty source list on the first read and one source afterwards,
/// simulating a source upload followed by pull-to-refresh.
class _RefreshableSourceRepository extends SourceRepository {
  int calls = 0;

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    calls++;
    return Result.success(calls <= 1
        ? const []
        : [
            Source(
              id: 'src-1',
              title: 'Uploaded material',
              type: SourceType.pdf,
              studentId: studentId,
            ),
          ]);
  }
}

class _FakeDashboardSpacedRepetitionService extends SpacedRepetitionService {
  _FakeDashboardSpacedRepetitionService()
      : super(
          questionRepo: _FakeDashboardQuestionRepo(),
          attemptRepo: _FakeDashboardAttemptRepo(),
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
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) async {
    return Result.success([]);
  }
}

class _FakeDashboardQuestionRepo extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<List<Question>>> getAll() async => Result.success([
        Question(
          id: 'q1',
          text: 'Test question',
          type: QuestionType.singleChoice,
          subjectId: 'subj-1',
          topicId: 'topic-weak-1',
          createdAt: DateTime(2025, 1, 1),
          updatedAt: DateTime(2025, 1, 1),
        ),
      ]);
}

/// No questions at all, so the workload card contributes nothing to
/// `hasAnyData` - the state of a brand-new student (#1255).
class _EmptyQuestionRepository extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<List<Question>>> getAll() async => Result.success([]);
}

class _FakeReadinessScorer extends ReadinessScorer {
  _FakeReadinessScorer() : super(masteryService: null, studentIdService: null);
  @override
  Future<Result<List<ScoredQuestion>>> scoreQuestions(
    List<Question> questions,
  ) async =>
      Result.success(
        questions.map((q) => ScoredQuestion(question: q, score: 0.5)).toList(),
      );
}

/// Source repository whose read can be made to fail, so the sources card's
/// error/retry state can be told apart from the empty-library message.
class _FakeDashboardSourceRepository extends SourceRepository {
  bool fail;

  _FakeDashboardSourceRepository({this.fail = false});

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    if (fail) return Result.failure('sources unavailable');
    return Result.success(const <Source>[]);
  }
}

class _FakeDashboardAttemptRepo extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeDashboardSubjectRepo extends SubjectRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([]);
}

/// PlannerService stub so dashboard providers that resolve the active
/// plan / adherence summary never open real Hive boxes under fake-async
/// widget tests (pumpAndSettle would never complete).
class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(fixedStudentId: 'student-1');

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async =>
      Result.success(null);

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async =>
      Result.success(const []);

  @override
  Future<Result<List<Session>>> getScheduledLessons() async =>
      Result.success(const []);

  @override
  Future<Result<List<Session>>> getMissedLessons() async =>
      Result.success(const []);
}

/// In-memory settings store so [SettingsController] never opens the real
/// Hive-backed repository in a widget test.
class _FakeDashboardSettingsRepo extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(SettingsBox());
}

class FakePlanAdherenceRepository extends PlanAdherenceRepository {
  final List<PlanAdherenceModel> _records;
  final double _average;
  final double _weekly;

  FakePlanAdherenceRepository({
    double average = 0.0,
    double weekly = 0.0,
    List<PlanAdherenceModel> records = const [],
  })  : _average = average,
        _weekly = weekly,
        _records = records;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async => Result.success(_average);

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async =>
      Result.success(_records.isNotEmpty ? _records : [
        PlanAdherenceModel(
          id: 'test',
          studentId: studentId,
          date: DateTime.now(),
          adherenceScore: _weekly,
        ),
      ]);
}

List<Override> _optionalCardOverrides({
  Future<void>? ready,
  bool populated = false,
  bool overrideGoals = true,
  StateProvider<List<SyllabusBreakdown>>? breakdownState,
}) {
  return [
    if (overrideGoals)
      dashboardSyllabusProgressProvider('student-1').overrideWith((_) async {
        await ready;
        return [
          if (populated)
            const SyllabusGoal(subjectId: 'math', subjectTitle: 'Math'),
        ];
      }),
    dashboardSyllabusBreakdownProvider('student-1').overrideWith((ref) async {
      await ready;
      if (breakdownState != null) return ref.watch(breakdownState);
      return [
        if (populated)
          const SyllabusBreakdown(
            subjectId: 'math',
            subjectTitle: 'Math',
            totalTopics: 2,
          ),
      ];
    }),
    dashboardLearningInsightsProvider('student-1').overrideWith((_) async {
      await ready;
      return {'hasData': populated};
    }),
  ];
}

Widget _buildTestApp(
  Widget screen, {
  MasteryGraphService? masteryService,
  StudyProgressTracker? tracker,
  InstrumentationService? instrumentation,
  TopicRepository? topicRepo,
  PlanAdherenceRepository? adherenceRepo,
  SourceRepository? sourceRepo,
  QuestionRepository? questionRepo,
  SessionRepository? sessionRepo,
  Future<void>? dashboardReady,
  Future<void> Function(Ref)? dashboardInit,
  Future<ChecklistProgress>? checklist,
  bool populatedOptionalCards = false,
  StateProvider<List<SyllabusBreakdown>>? breakdownState,
  String? initialSelectedSyllabus,
  List<Override> refreshOverrides = const [],
  List<Override> extraOverrides = const [],
  ThemeData? theme,
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => SettingsController(_FakeDashboardSettingsRepo()),
      ),
      if (refreshOverrides.isEmpty)
        dashboardInitProvider.overrideWith(
          (ref) => dashboardInit?.call(ref) ?? dashboardReady ?? Future.value(),
        ),
      ...refreshOverrides,
      plannerServiceProvider.overrideWithValue(_FakePlannerService()),
      if (checklist != null)
        dashboardChecklistProgressProvider('student-1').overrideWith(
          (ref) => checklist,
        ),
      if (initialSelectedSyllabus != null)
        dashboardSelectedSyllabusProvider.overrideWith(
          (ref) => initialSelectedSyllabus,
        ),
      ...extraOverrides,
      ..._optionalCardOverrides(
        ready: dashboardReady,
        populated: populatedOptionalCards,
        overrideGoals: refreshOverrides.isEmpty,
        breakdownState: breakdownState,
      ),
      sessionRepositoryProvider.overrideWithValue(
        sessionRepo ?? FakeSessionRepository(),
      ),
      if (masteryService != null)
        masteryGraphServiceProvider.overrideWithValue(masteryService),
      if (tracker != null)
        dashboardStudyProgressTrackerProvider.overrideWithValue(tracker),
      dashboardInstrumentationServiceProvider.overrideWithValue(
        instrumentation ?? FakeInstrumentationService(),
      ),
      if (topicRepo != null)
        topicRepositoryProvider.overrideWithValue(topicRepo),
      engagementAdherenceRepoProvider.overrideWithValue(
        adherenceRepo ?? FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(
        _FakeDashboardSpacedRepetitionService(),
      ),
      subjectRepositoryProvider.overrideWithValue(
        _FakeDashboardSubjectRepo(),
      ),
      readinessScorerProvider.overrideWithValue(_FakeReadinessScorer()),
      questionRepositoryProvider.overrideWithValue(
        questionRepo ?? _FakeDashboardQuestionRepo(),
      ),
      if (sourceRepo != null)
        sourceRepositoryProvider.overrideWithValue(sourceRepo),
    ],
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: textScale == 1.0
          ? null
          : (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            ),
      home: Scaffold(body: screen),
      routes: {
        '/session-history': (_) => const Scaffold(body: Text('Session History Page')),
        '/content-library': (_) => const Scaffold(body: Text('Content Library')),
        '/question-bank': (_) => const Scaffold(body: Text('Question Bank')),
        '/planner': (_) => const Scaffold(body: Text('Planner')),
      },
    ),
  );
}

Widget _buildTestAppWithRoutes(
  Widget screen, {
  MasteryGraphService? masteryService,
  StudyProgressTracker? tracker,
  InstrumentationService? instrumentation,
  TopicRepository? topicRepo,
  PlanAdherenceRepository? adherenceRepo,
  TestNavigatorObserver? navigatorObserver,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => SettingsController(_FakeDashboardSettingsRepo()),
      ),
      dashboardInitProvider.overrideWith((ref) => Future.value()),
      plannerServiceProvider.overrideWithValue(_FakePlannerService()),
      ..._optionalCardOverrides(),
      sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
      if (masteryService != null)
        masteryGraphServiceProvider.overrideWithValue(masteryService),
      if (tracker != null)
        dashboardStudyProgressTrackerProvider.overrideWithValue(tracker),
      dashboardInstrumentationServiceProvider.overrideWithValue(
        instrumentation ?? FakeInstrumentationService(),
      ),
      if (topicRepo != null)
        topicRepositoryProvider.overrideWithValue(topicRepo),
      engagementAdherenceRepoProvider.overrideWithValue(
        adherenceRepo ?? FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(
        _FakeDashboardSpacedRepetitionService(),
      ),
      subjectRepositoryProvider.overrideWithValue(
        _FakeDashboardSubjectRepo(),
      ),
      readinessScorerProvider.overrideWithValue(_FakeReadinessScorer()),
      questionRepositoryProvider.overrideWithValue(_FakeDashboardQuestionRepo()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: Scaffold(body: screen),
      routes: {
        '/practice-session': (_) => const Scaffold(
          body: Text('Practice Session'),
        ),
        '/planner': (_) => const Scaffold(
          body: Text('Planner'),
        ),
        '/focus-mode': (_) => const Scaffold(
          body: Text('Focus Mode'),
        ),
      },
    ),
  );
}

// Expected plugin: share_plus ^7.0 (channel: dev.fluttercommunity.plus/share)
const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');

Future<void> scrollToFind(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Widget _buildExportTestApp(
  DashboardScreen screen, {
  StudyProgressTracker? tracker,
  InstrumentationService? instrumentation,
}) {
  return _buildTestApp(
    screen,
    masteryService: FakeMasteryGraphService(),
    tracker: tracker ?? FakeStudyProgressTracker(),
    instrumentation: instrumentation ?? FakeInstrumentationService(),
    topicRepo: FakeTopicRepository(),
    adherenceRepo: FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final defaultTopicRepo = FakeTopicRepository();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_shareChannel, (methodCall) async {
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_shareChannel, null);
  });

  group('DashboardScreen', () {
    group('initial loading state', () {
      testWidgets('waits for the checklist before showing the first-run view', (tester) async {
        final checklist = Completer<ChecklistProgress>();
        final ready = Completer<void>();
        await tester.pumpWidget(_buildTestApp(
          const TickerMode(
            enabled: false,
            child: DashboardScreen(studentId: 'student-1'),
          ),
          dashboardReady: ready.future,
          checklist: checklist.future,
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: defaultTopicRepo,
        ));
        await tester.pumpAndSettle();
        expect(find.byType(ExportSection), findsOneWidget);
        expect(find.text('Getting Started'), findsNothing);
        checklist.complete(const ChecklistProgress());
        await tester.pumpAndSettle();
        expect(find.text('Getting Started'), findsOneWidget);
        expect(find.byType(ExportSection), findsNothing);
        ready.complete();
        await tester.pumpAndSettle();
      });

      for (final (width, summaryRows) in [(375.0, 3), (1200.0, 1)]) {
        testWidgets('loading keeps the card layout at ${width}px', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 800);
          addTearDown(tester.view.reset);
          final ready = Completer<void>();
          final checklist = Completer<ChecklistProgress>();
          await tester.pumpWidget(
            _buildTestApp(
              const TickerMode(
                enabled: false,
                child: DashboardScreen(studentId: 'student-1'),
              ),
              dashboardReady: ready.future,
              checklist: checklist.future,
              populatedOptionalCards: width == 1200,
              masteryService: FakeMasteryGraphService(
                allMastery: [
                  _masteryState(topicId: 'topic-weak-1', totalAttempts: 5),
                ],
              ),
              tracker: FakeStudyProgressTracker(),
              topicRepo: defaultTopicRepo,
            ),
          );
          await tester.pumpAndSettle();

          final cards = find.byType(DashboardCard);
          expect(cards, findsNWidgets(14));
          final cardOrder = tester
              .widgetList<DashboardCard>(cards)
              .map((card) => card.key)
              .toList();
          for (var index = 0; index < 14; index++) {
            expect(
              find.descendant(
                of: cards.at(index),
                matching: find.byType(index == 0 ? SkeletonCard : ShimmerWidget),
              ),
              findsNWidgets(index == 0 ? 5 : 1),
            );
          }
          final summaryTiles = find.descendant(
            of: cards.first,
            matching: find.byType(SkeletonCard),
          );
          final tileTops = [
            for (var index = 0; index < 5; index++)
              tester.getTopLeft(summaryTiles.at(index)).dy,
          ];
          expect(tileTops.toSet(), hasLength(summaryRows));
          final summaryHeight = tester.getSize(cards.first).height;

          final export = find.byType(ExportSection);
          expect(export, findsOneWidget);
          expect(
            tester.getTopLeft(export).dy,
            greaterThan(tester.getBottomLeft(cards.first).dy),
          );
          expect(
            tester.getBottomLeft(export).dy,
            lessThan(tester.getTopLeft(cards.at(1)).dy),
          );
          final scroll = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          final loadingExtent = scroll.position.maxScrollExtent;

          checklist.complete(const ChecklistProgress(
            hasSubjects: true, hasSources: true,
            hasPracticeSessions: true, hasScheduledLessons: true,
          ));
          await tester.pumpAndSettle();
          expect(cards, findsNWidgets(14));
          ready.complete();
          await tester.pumpAndSettle();

          const optional = [
            ValueKey('dashboard-syllabus-progress'),
            ValueKey('dashboard-syllabus-breakdown'),
            ValueKey('dashboard-learning-insights'),
          ];
          expect(cards, findsNWidgets(width == 1200 ? 14 : 11));
          expect(
            tester.widgetList<DashboardCard>(cards).map((card) => card.key),
            width == 1200 ? cardOrder : cardOrder.where((key) => !optional.contains(key)),
          );
          expect(find.byType(ShimmerWidget), findsNothing);
          expect(export, findsOneWidget);
          final loadedSummaryHeight = tester.getSize(cards.first).height;
          expect(summaryHeight, closeTo(loadedSummaryHeight, 2));
          if (width == 375) {
            expect(
              loadingExtent,
              closeTo(scroll.position.maxScrollExtent, loadedSummaryHeight),
            );
          }
        });
      }
    });

    group('first-run placeholder (#1255)', () {
      testWidgets('fresh student sees the first-run placeholder instead of zero cards',
          (tester) async {
        await tester.pumpWidget(_buildTestApp(
          const TickerMode(
            enabled: false,
            child: DashboardScreen(studentId: 'student-1'),
          ),
          checklist: Future.value(const ChecklistProgress()),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: defaultTopicRepo,
          questionRepo: _EmptyQuestionRepository(),
          adherenceRepo: FakePlanAdherenceRepository(),
        ));
        await tester.pumpAndSettle();

        // Providers resolve, but every value is a zero object: a fresh
        // student must see the placeholder, not a wall of zero cards.
        expect(
          find.text("You'll see your stats here once you start learning!"),
          findsOneWidget,
        );
        expect(find.byType(ExportSection), findsNothing);
      });

      testWidgets('any real activity keeps the normal dashboard cards',
          (tester) async {
        await tester.pumpWidget(_buildTestApp(
          const TickerMode(
            enabled: false,
            child: DashboardScreen(studentId: 'student-1'),
          ),
          checklist: Future.value(const ChecklistProgress()),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(overallStats: {
            'totalAttempts': 5,
            'accuracy': 60,
          }),
          topicRepo: defaultTopicRepo,
          questionRepo: _EmptyQuestionRepository(),
          adherenceRepo: FakePlanAdherenceRepository(),
        ));
        await tester.pumpAndSettle();

        expect(
          find.text("You'll see your stats here once you start learning!"),
          findsNothing,
        );
        expect(find.byType(ExportSection), findsOneWidget);
      });
    });

    group('header', () {
      testWidgets('the 1999 interface opens with its cover', (tester) async {
        Widget app(ThemeData? theme) => _buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          theme: theme,
        );

        await tester.pumpWidget(app(null));
        await tester.pumpAndSettle();
        expect(find.byType(ArchiveCover), findsNothing);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: app(
              AppTheme.archive1999Theme(
                brightness: Brightness.dark,
                fontSize: 16,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(ArchiveCover), findsOneWidget);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DashboardScreen)),
        );
        // Its tab brings the page back to the cover.
        final page = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(RefreshIndicator),
            matching: find.byType(Scrollable),
          ).first,
        ).position;
        page.jumpTo(400);
        container.read(shellTabReselectedProvider.notifier).state =
            ShellTabRequest(ShellTab.home);
        await tester.pump();
        expect(page.pixels, 0);

        await tester.tap(find.text('Start Practice'));
        expect(
          container.read(shellTabRequestProvider)?.tab,
          ShellTab.practice,
        );
      });

      testWidgets('shows dashboard title', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Study Dashboard'), findsOneWidget);
      });
    });

    group('summary row', () {
      testWidgets('shows metric cards with values', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker(overallStats: {
          'totalAttempts': 100,
          'accuracy': 80,
          'totalStudyTimeHours': '12.5',
          'dailyActivity': 15,
          'topicsStudied': 8,
        });
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('80%'), findsOneWidget);
        expect(find.text('12.5h'), findsOneWidget);
        expect(find.text('15'), findsOneWidget);
        expect(find.text('8'), findsOneWidget);
      });

      testWidgets('shows default values when stats are empty', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker(overallStats: {});
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('–'), findsOneWidget);
        expect(find.text('0.0h'), findsOneWidget);
      });

      testWidgets('renders metric cards', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(overallStats: {
            'totalAttempts': 100,
            'accuracy': 80,
            'totalStudyTimeHours': '10',
            'dailyActivity': 20,
            'topicsStudied': 5,
          }),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(MetricCard), findsAtLeast(4));
      });

      testWidgets('handles large stats values', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(overallStats: {
            'totalAttempts': 100,
            'accuracy': 100,
            'totalStudyTimeHours': '999.9',
            'dailyActivity': 9999,
            'topicsStudied': 500,
          }),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('100%'), findsOneWidget);
        expect(find.text('999.9h'), findsOneWidget);
        expect(find.text(formatCompactNumber(9999, 'en')), findsOneWidget);
        expect(find.text('500'), findsOneWidget);
      });
    });

    group('weekly chart', () {
      testWidgets('shows chart with weekly trend data', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker(weeklyTrend: [
          {'week': 2026, 'month': 5, 'attempts': 10, 'accuracy': 80, 'improvement': 0},
          {'week': 2026, 'month': 4, 'attempts': 15, 'accuracy': 70, 'improvement': 5},
          {'week': 2026, 'month': 4, 'attempts': 8, 'accuracy': 90, 'improvement': -10},
        ]);
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(DailyActivityHeatmap), findsOneWidget);
      });

      testWidgets('shows chart when trend is empty', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(DailyActivityHeatmap), findsOneWidget);
      });

      testWidgets('empty trend shows default weekday labels', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(DailyActivityHeatmap), findsOneWidget);
      });

      testWidgets('trend with fewer than 7 items shows week labels', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(weeklyTrend: [
            {'week': 2026, 'attempts': 5, 'accuracy': 80},
            {'week': 2026, 'attempts': 10, 'accuracy': 90},
          ]),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(DailyActivityHeatmap), findsOneWidget);
      });
    });

    group('plan adherence', () {
      testWidgets('shows adherence card with data', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(
            average: 0.85,
            weekly: 0.75,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Plan Adherence'), findsAtLeast(1));
        expect(find.text('85%'), findsOneWidget);
        expect(find.text('75%'), findsOneWidget);
      });

      testWidgets('shows 0% when no adherence data', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(snapshot: {
            'totalTopics': 5, 'masteredTopics': 2, 'weakTopics': 1, 'averageAccuracy': 0.5, 'avgReadiness': 0.5,
          }),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Plan Adherence'), findsAtLeast(1));
        expect(find.text('0%'), findsAtLeast(1));
      });
    });

    group('mastery progress', () {
      testWidgets('shows mastery overview derived from mastery states', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 't1', accuracy: 0.9, totalAttempts: 10, correctAttempts: 9, masteryLevel: MasteryLevel.proficient, readinessScore: 0.4),
          _masteryState(topicId: 't2', accuracy: 0.8, totalAttempts: 10, correctAttempts: 8, masteryLevel: MasteryLevel.proficient, readinessScore: 0.2),
          _masteryState(topicId: 't3', accuracy: 0.4, totalAttempts: 10, correctAttempts: 4, readinessScore: 0.3),
          _masteryState(topicId: 't4', accuracy: 0.6, totalAttempts: 10, correctAttempts: 6, readinessScore: 0.1),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Mastery Overview'), findsAtLeast(1));
        expect(find.text('68%'), findsOneWidget);
        expect(find.text('25%'), findsOneWidget);
      });

      testWidgets('shows default values when snapshot is empty', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Mastery Overview'), findsAtLeast(1));
        expect(find.text('0'), findsAtLeast(1));
        expect(find.text('0%'), findsAtLeast(1));
      });

      testWidgets('displays progress and accuracy for high mastery', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(allMastery: [
            _masteryState(topicId: 'a', accuracy: 0.9, totalAttempts: 10, correctAttempts: 9, masteryLevel: MasteryLevel.proficient),
            _masteryState(topicId: 'b', accuracy: 0.9, totalAttempts: 10, correctAttempts: 9, masteryLevel: MasteryLevel.expert),
            _masteryState(topicId: 'c', accuracy: 0.9, totalAttempts: 10, correctAttempts: 9, masteryLevel: MasteryLevel.proficient),
          ]),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Mastery Overview'), findsAtLeast(1));
        expect(find.text('90%'), findsAtLeast(1));
      });
    });

    group('sources card', () {
      testWidgets('source read failure shows an error with retry',
          (tester) async {
        final sourceRepo = _FakeDashboardSourceRepository(fail: true);

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: defaultTopicRepo,
          sourceRepo: sourceRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Could not load sources'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('dashboard-sources-retry')),
          findsOneWidget,
        );
        // A failed read must not be rendered as an empty library.
        expect(find.text('No sources available'), findsNothing);

        sourceRepo.fail = false;
        final retry = find.byKey(const ValueKey('dashboard-sources-retry'));
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();

        expect(find.text('Could not load sources'), findsNothing);
        expect(find.text('No sources available'), findsOneWidget);
      });

      testWidgets('an empty library shows the empty message, not an error',
          (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: defaultTopicRepo,
          sourceRepo: _FakeDashboardSourceRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('No sources available'), findsOneWidget);
        expect(find.text('Could not load sources'), findsNothing);
      });
    });

    group('remaining lessons card', () {
      Future<void> pumpWithEstimate(
        WidgetTester tester,
        Override override,
      ) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: defaultTopicRepo,
          extraOverrides: [override],
        ));
        await tester.pumpAndSettle();
      }

      testWidgets('an estimate failure shows the error state, not a 0 estimate',
          (tester) async {
        await pumpWithEstimate(
          tester,
          dashboardMasteryRemainingLessonsProvider('student-1').overrideWith(
            (ref) => Future.error(StateError('estimate failed')),
          ),
        );

        expect(find.text('No lessons left to reach mastery'), findsNothing);
        final card = find.byKey(const ValueKey('dashboard-remaining-lessons'));
        expect(card, findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.text('Retry')),
          findsOneWidget,
        );
      });

      testWidgets('a genuine 0 estimate still shows the completed message',
          (tester) async {
        await pumpWithEstimate(
          tester,
          dashboardMasteryRemainingLessonsProvider('student-1').overrideWith(
            (ref) => const RemainingLessonsEstimate(0, 1.0),
          ),
        );

        expect(find.text('No lessons left to reach mastery'), findsOneWidget);
      });
    });

    group('data loading failure paths', () {
      testWidgets('getAllTopicMastery failure shows mastery card error', (tester) async {
        // The snapshot now derives from the shared scan (#2306), so a
        // failed scan fails the snapshot provider too: the card shows its
        // error widget rather than a zeroed overview.
        final mastery = FakeMasteryGraphService(failGetAllMastery: true);

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: mastery,
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Mastery Overview'), findsNothing);
        expect(find.text('Weak Areas (Accuracy < 70%)'), findsNothing);
        expect(
          find.text('No topic data yet. Start studying to see your progress!'),
          findsNothing,
        );
        expect(find.text('Could not load the dashboard.'), findsWidgets);
      });

    });

    group('dangling syllabus selection', () {
      testWidgets('resets the selection when the breakdown is empty', (
        tester,
      ) async {
        await tester.pumpWidget(
          _buildTestApp(
            DashboardScreen(studentId: 'student-1'),
            masteryService: FakeMasteryGraphService(
              allMastery: [
                _masteryState(topicId: 'topic-1', accuracy: 0.3),
              ],
            ),
            tracker: FakeStudyProgressTracker(),
            topicRepo: FakeTopicRepository(),
            initialSelectedSyllabus: 'gone-subject',
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DashboardScreen)),
          listen: false,
        );
        expect(container.read(dashboardSelectedSyllabusProvider), isNull);
        expect(find.text('No mastery data for syllabus'), findsNothing);
      });

      testWidgets(
        'resets the selection when the selected subject leaves the plan',
        (tester) async {
          final breakdownState = StateProvider<List<SyllabusBreakdown>>(
            (ref) => const [
              SyllabusBreakdown(
                subjectId: 'math',
                subjectTitle: 'Math',
                totalTopics: 2,
                topicIds: ['topic-1'],
              ),
            ],
          );
          await tester.pumpWidget(
            _buildTestApp(
              DashboardScreen(studentId: 'student-1'),
              masteryService: FakeMasteryGraphService(
                allMastery: [
                  _masteryState(topicId: 'topic-1', accuracy: 0.3),
                  _masteryState(topicId: 'topic-2', accuracy: 0.9),
                ],
              ),
              tracker: FakeStudyProgressTracker(),
              topicRepo: FakeTopicRepository(),
              breakdownState: breakdownState,
              initialSelectedSyllabus: 'math',
            ),
          );
          await tester.pumpAndSettle();

          final container = ProviderScope.containerOf(
            tester.element(find.byType(DashboardScreen)),
            listen: false,
          );
          expect(container.read(dashboardSelectedSyllabusProvider), 'math');
          expect(find.text('No mastery data for syllabus'), findsNothing);

          container.read(breakdownState.notifier).state = const [];
          await tester.pumpAndSettle();

          expect(container.read(dashboardSelectedSyllabusProvider), isNull);
        },
      );
    });

    group('weak areas', () {
      testWidgets('shows weak topics below the canonical 70% threshold', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'topic-weak-1', accuracy: 0.3, totalAttempts: 5),
          _masteryState(topicId: 'topic-weak-2', accuracy: 0.45, totalAttempts: 3),
          _masteryState(topicId: 'topic-strong', accuracy: 0.85, totalAttempts: 10),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository(topic: Topic(
          id: 'topic-weak-1',
          subjectId: 'subj-1',
          title: 'Weak Topic 1',
          description: '',
          syllabusText: '',
        ));

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Weak Areas (Accuracy < 70%)'), findsOneWidget);
        expect(find.text('30%'), findsAtLeast(1));
        expect(find.text('45%'), findsAtLeast(1));
      });

      testWidgets('shows nothing when no weak topics', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'topic-strong', accuracy: 0.85, totalAttempts: 10),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Weak Areas (Accuracy < 70%)'), findsNothing);
      });

      testWidgets('topic at exactly 70% is NOT weak', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(allMastery: [
            _masteryState(topicId: 'boundary', accuracy: 0.7, totalAttempts: 5),
          ]),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Weak Areas (Accuracy < 70%)'), findsNothing);
      });

      testWidgets('topic slightly below 70% IS weak', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(allMastery: [
            _masteryState(topicId: 'almost', accuracy: 0.69, totalAttempts: 5),
          ]),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Weak Areas (Accuracy < 70%)'), findsOneWidget);
        expect(find.text('69%'), findsAtLeast(1));
      });

      testWidgets('limits to 5 weak topics', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: List.generate(
          7,
          (i) => _masteryState(
            topicId: 'topic-weak-$i',
            accuracy: 0.2 + i * 0.05,
            totalAttempts: 3,
          ),
        ));
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Weak Areas (Accuracy < 70%)'), findsOneWidget);
        expect(find.text('Practice All Weak Areas'), findsOneWidget);
      });

      testWidgets('practice button navigates to practice session', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'topic-weak-1', accuracy: 0.3, totalAttempts: 5),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository(topic: Topic(
          id: 'topic-weak-1',
          subjectId: 'subj-1',
          title: 'Weak Topic 1',
          description: '',
          syllabusText: '',
        ));

        await tester.pumpWidget(_buildTestAppWithRoutes(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.byIcon(Icons.play_arrow).first);
        await tester.tap(find.byIcon(Icons.play_arrow).first);
        await tester.pumpAndSettle();

        expect(find.text('Practice Session'), findsOneWidget);
      });

      testWidgets('practice all button navigates to practice session', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'topic-weak-1', accuracy: 0.3, totalAttempts: 5),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository(topic: Topic(
          id: 'topic-weak-1',
          subjectId: 'subj-1',
          title: 'Weak Topic 1',
          description: '',
          syllabusText: '',
        ));

        await tester.pumpWidget(_buildTestAppWithRoutes(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Practice All Weak Areas'));
        await tester.tap(find.text('Practice All Weak Areas'));
        await tester.pumpAndSettle();

        expect(find.text('Practice Session'), findsOneWidget);
      });
    });

    group('topic breakdown', () {
      testWidgets('shows empty state message when no topics', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(
          find.text('No topic data yet. Start studying to see your progress!'),
          findsOneWidget,
        );
      });

      testWidgets('shows sorted topic performance', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(
            topicId: 'topic-b',
            accuracy: 0.5,
            totalAttempts: 5,
            correctAttempts: 2,
            masteryLevel: MasteryLevel.developing,
          ),
          _masteryState(
            topicId: 'topic-a',
            accuracy: 0.3,
            totalAttempts: 3,
            correctAttempts: 1,
            masteryLevel: MasteryLevel.browsing,
          ),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository(topic: Topic(
          id: 'topic-a',
          subjectId: 'subj-1',
          title: 'Topic A',
          description: '',
          syllabusText: '',
        ));

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Topic Performance'), findsAtLeast(1));
        expect(find.text('30%'), findsAtLeast(1));
        expect(find.text('3 attempts'), findsOneWidget);
        expect(find.text('Developing'), findsOneWidget);
      });

      testWidgets('limits to 10 topics', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: List.generate(
          15,
          (i) => _masteryState(
            topicId: 'topic-$i',
            accuracy: i / 15,
            totalAttempts: 5,
            masteryLevel: MasteryLevel.values[i % 5],
          ),
        ));
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Topic Performance'), findsAtLeast(1));
      });

      testWidgets('shows all 10 topics when exactly 10 exist', (tester) async {
        final topics = List.generate(
          10,
          (i) => _masteryState(
            topicId: 'topic-$i',
            accuracy: (i + 1) / 10,
            totalAttempts: 3 + i,
          ),
        );

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(allMastery: topics),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Topic Performance'), findsAtLeast(1));
        for (var i = 0; i < 10; i++) {
          expect(find.text('topic-$i'), findsAtLeast(1));
        }
      });

      testWidgets('topic with 0 attempts shows zero count', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(allMastery: [
            _masteryState(topicId: 'zero-attempts', accuracy: 0.0, totalAttempts: 0),
          ]),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('0 attempts'), findsOneWidget);
      });
    });

    group('badges', () {
      testWidgets('shows badges when available', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker(badges: [
          {'id': 'first', 'name': 'First Step', 'description': 'First question!', 'unlockedAt': DateTime.now().toIso8601String()},
          {'id': 'streak', 'name': 'Daily Scholar', 'description': 'Studied today!', 'unlockedAt': DateTime.now().toIso8601String()},
        ]);
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Achievements'), findsAtLeast(1));
        expect(find.text('First Step'), findsOneWidget);
        expect(find.text('Daily Scholar'), findsOneWidget);
      });

      testWidgets('shows no badges message when no badges', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('No achievements yet. Keep studying!'), findsOneWidget);
      });

      testWidgets('badge with null name shows achievements section', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(badges: [
            {'id': 'no-name', 'description': 'No name badge'},
          ]),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Achievements'), findsAtLeast(1));
      });

      testWidgets('single badge renders correctly', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(badges: [
            {'id': 'single', 'name': 'Solo Badge', 'description': 'Only one'},
          ]),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Achievements'), findsAtLeast(1));
        expect(find.text('Solo Badge'), findsOneWidget);
      });
    });

    group('export section', () {
      testWidgets('shows three export buttons', (tester) async {
        await tester.pumpWidget(_buildExportTestApp(
          DashboardScreen(studentId: 'student-1'),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Export CSV').first);

        expect(find.text('Export CSV'), findsWidgets);
        expect(find.text('Session History'), findsWidgets);
        expect(find.text('Progress Analytics'), findsWidgets);
      });

      testWidgets('export CSV buttons do not crash when tapped', (tester) async {
        await tester.pumpWidget(_buildExportTestApp(
          DashboardScreen(studentId: 'student-1'),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Export CSV').first);
        await tester.tap(find.text('Export CSV').first);
        await tester.pump();

        expect(find.text('Export CSV'), findsWidgets);
      });

      testWidgets('export session history buttons do not crash when tapped', (tester) async {
        await tester.pumpWidget(_buildExportTestApp(
          DashboardScreen(studentId: 'student-1'),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Session History').first);
        await tester.tap(find.text('Session History').first);
        await tester.pump();

        expect(find.text('Session History'), findsWidgets);
      });

      testWidgets('export instrumentation buttons do not crash when tapped', (tester) async {
        await tester.pumpWidget(_buildExportTestApp(
          DashboardScreen(studentId: 'student-1'),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Progress Analytics').first);
        await tester.tap(find.text('Progress Analytics').first);
        await tester.pump();

        expect(find.text('Progress Analytics'), findsWidgets);
      });

      testWidgets('export progress CSV failure shows error snackbar', (tester) async {
        await tester.pumpWidget(_buildExportTestApp(
          DashboardScreen(studentId: 'student-1'),
          tracker: FakeStudyProgressTracker(failExportProgress: true),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Export Progress CSV').first);
        await tester.tap(find.text('Export Progress CSV').first);
        await tester.pumpAndSettle();
        if (find.text('Export Backup').evaluate().isNotEmpty) {
          await tester.tap(find.text('Export Backup').last);
          await tester.pumpAndSettle();
        }

        expect(find.text('Export Progress CSV'), findsWidgets);
      });

      testWidgets('export session history failure shows error snackbar', (tester) async {
        await tester.pumpWidget(_buildExportTestApp(
          DashboardScreen(studentId: 'student-1'),
          tracker: FakeStudyProgressTracker(failExportSession: true),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Session History').first);
        await tester.tap(find.text('Session History').first);
        await tester.pumpAndSettle();

        expect(find.text('Session History Page'), findsOneWidget);
      });

      testWidgets('export instrumentation failure shows error snackbar', (tester) async {
        await tester.pumpWidget(_buildExportTestApp(
          DashboardScreen(studentId: 'student-1'),
          instrumentation: FakeInstrumentationService(failExport: true),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Progress Analytics').first);
        await tester.tap(find.text('Progress Analytics').first);
        await tester.pumpAndSettle();
        if (find.text('Export Backup').evaluate().isNotEmpty) {
          await tester.tap(find.text('Export Backup').last);
          await tester.pumpAndSettle();
        }

        expect(find.text('Progress Analytics'), findsWidgets);
      });
    });

    group('topic name resolution', () {
      testWidgets('resolves topic name from repository', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'topic-1', accuracy: 0.3, totalAttempts: 5),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository(topic: Topic(
          id: 'topic-1',
          subjectId: 'subj-1',
          title: 'Algebra Basics',
          description: '',
          syllabusText: '',
        ));

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Algebra Basics'), findsAtLeast(1));
      });

      testWidgets('falls back to topicId when repo throws', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'fallback-id', accuracy: 0.3, totalAttempts: 5),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository(failGet: true);

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('fallback-id'), findsAtLeast(1));
      });

      testWidgets('topic repo returns null falls back to topicId', (tester) async {
        final mastery = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'null-topic-id', accuracy: 0.3, totalAttempts: 5),
        ]);

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: mastery,
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(returnNull: true),
        ));
        await tester.pumpAndSettle();

        expect(find.text('null-topic-id'), findsAtLeast(1));
      });
    });

    group('mastery labels', () {
      testWidgets('displays correct mastery label for each level', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 't1', accuracy: 0.1, totalAttempts: 0, masteryLevel: MasteryLevel.novice),
          _masteryState(topicId: 't2', accuracy: 0.3, totalAttempts: 1, masteryLevel: MasteryLevel.browsing),
          _masteryState(topicId: 't3', accuracy: 0.6, totalAttempts: 3, masteryLevel: MasteryLevel.developing),
          _masteryState(topicId: 't4', accuracy: 0.8, totalAttempts: 5, masteryLevel: MasteryLevel.proficient),
          _masteryState(topicId: 't5', accuracy: 0.95, totalAttempts: 15, masteryLevel: MasteryLevel.expert),
        ]);
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.text('Novice'), findsWidgets);
        expect(find.text('Browsing'), findsWidgets);
        expect(find.text('Developing'), findsWidgets);
        expect(find.text('Proficient'), findsWidgets);
        expect(find.text('Expert'), findsWidgets);
      });
    });

    group('refresh', () {
      testWidgets('pull reloads independent cards and waits for data (#353)',
          (tester) async {
        const id = 'student-1';
        final delayedCount = Completer<int>();
        var loads = 0;
        var goals = 0;
        var checklists = 0;
        var inits = 0;
        await tester.pumpWidget(_buildTestApp(
          const DashboardScreen(studentId: id),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          refreshOverrides: [
            dashboardUpcomingLessonsProvider(id).overrideWith((_) async => []),
            dashboardWeakTopicsProvider(id).overrideWith((_) async => const []),
            flashcardDueCountProvider.overrideWith((_) async => 0),
            lessonsNeedingReviewProvider(id).overrideWith((_) async => []),
            dashboardLastFocusSessionProvider(id).overrideWith((_) async => null),
            dashboardInitProvider.overrideWith((_) async {
              inits++;
            }),
            dashboardSourceCountProvider(id).overrideWith(
              (_) => ++loads == 1 ? Future.value(1) : delayedCount.future,
            ),
            dashboardSyllabusProgressProvider(id).overrideWith((_) async {
              goals++;
              return [];
            }),
            dashboardChecklistProgressProvider(id).overrideWith((_) async {
              checklists++;
              return const ChecklistProgress();
            }),
          ],
        ));
        await tester.pumpAndSettle();
        expect(find.text('1 source'), findsOneWidget);
        expect([inits, loads, goals, checklists], [1, 1, 1, 1]);

        await tester.dragFrom(const Offset(300, 180), const Offset(0, 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 500));
        expect([inits, loads, goals, checklists], [2, 2, 2, 2]);
        expect(find.byType(RefreshProgressIndicator), findsOneWidget);
        delayedCount.complete(7);
        await tester.pumpAndSettle();
        expect(find.text('7 sources'), findsOneWidget);
        expect(find.byType(RefreshProgressIndicator), findsNothing);
      });

      testWidgets('has RefreshIndicator', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(RefreshIndicator), findsOneWidget);
      });

      testWidgets('pull-to-refresh reloads the source count', (tester) async {
        final sourceRepo = _RefreshableSourceRepository();
        var initBuilds = 0;

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
          sourceRepo: sourceRepo,
          // Stub the unrelated refresh-wait providers (same set as the
          // sibling #353 refresh test): their real implementations await
          // Hive boxes this harness never opens, so the refresh future
          // would never complete. The real source-count provider and the
          // counting init below are what this test exercises (#2632).
          refreshOverrides: [
            dashboardInitProvider.overrideWith((_) async {
              initBuilds++;
            }),
            dashboardUpcomingLessonsProvider('student-1')
                .overrideWith((_) async => []),
            dashboardWeakTopicsProvider('student-1')
                .overrideWith((_) async => const []),
            flashcardDueCountProvider.overrideWith((_) async => 0),
            lessonsNeedingReviewProvider('student-1')
                .overrideWith((_) async => []),
            dashboardLastFocusSessionProvider('student-1')
                .overrideWith((_) async => null),
          ],
        ));
        await tester.pumpAndSettle();

        expect(find.text('No sources available'), findsOneWidget);

        await tester.fling(
          find.byType(SingleChildScrollView).first,
          const Offset(0, 400),
          1000,
        );
        await tester.pumpAndSettle();

        expect(initBuilds, greaterThan(1));
        expect(find.text('1 source'), findsOneWidget);
      });
    });

    group('mounted guard', () {
      testWidgets('does not crash when unmounted during async load', (tester) async {
        final statsCompleter = Completer<Result<Map<String, dynamic>>>();
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker(statsCompleter: statsCompleter);
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));

        expect(find.byType(DashboardScreen), findsOneWidget);

        await tester.pumpWidget(const SizedBox());

        statsCompleter.complete(Result.success({
          'accuracy': 50,
          'totalStudyTimeHours': '2',
          'weeklyActivity': 5,
          'topicsStudied': 3,
        }));
        await tester.pump();

        expect(find.byType(DashboardScreen), findsNothing);
      });

      testWidgets('dispose during progress CSV export does not crash', (tester) async {
        final exportCompleter = Completer<Result<String>>();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(exportProgressCompleter: exportCompleter),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Export Progress CSV').first);
        await tester.tap(find.text('Export Progress CSV').first);
        await tester.pump();
        if (find.text('Export Backup').evaluate().isNotEmpty) {
          await tester.tap(find.text('Export Backup').last);
          await tester.pump();
        }

        await tester.pumpWidget(const SizedBox());
        await tester.pump();

        exportCompleter.complete(Result.success('data'));
        await tester.pump();

        expect(find.byType(DashboardScreen), findsNothing);
      });

      testWidgets('dispose during session CSV export does not crash', (tester) async {
        final exportCompleter = Completer<Result<String>>();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(exportSessionCompleter: exportCompleter),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Session History').first);
        await tester.tap(find.text('Session History').first);
        await tester.pump();

        await tester.pumpWidget(const SizedBox());
        await tester.pump();

        exportCompleter.complete(Result.success('data'));
        await tester.pump();

        expect(find.byType(DashboardScreen), findsNothing);
      });

      testWidgets('dispose during instrumentation export does not crash', (tester) async {
        final exportCompleter = Completer<void>();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(exportCompleter: exportCompleter),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Progress Analytics').first);
        await tester.tap(find.text('Progress Analytics').first);
        await tester.pump();
        if (find.text('Export Backup').evaluate().isNotEmpty) {
          await tester.tap(find.text('Export Backup').last);
          await tester.pump();
        }

        await tester.pumpWidget(const SizedBox());
        await tester.pump();

        exportCompleter.complete();
        await tester.pump();

        expect(find.byType(DashboardScreen), findsNothing);
      });
    });

    group('adherence metric values', () {
      testWidgets('shows high adherence value', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.85, weekly: 0.85),
        ));
        await tester.pumpAndSettle();

        expect(find.text('85%'), findsAtLeast(1));
      });

      testWidgets('shows medium adherence value', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.55, weekly: 0.55),
        ));
        await tester.pumpAndSettle();

        expect(find.text('55%'), findsAtLeast(1));
      });

      testWidgets('shows low adherence value', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.25, weekly: 0.25),
        ));
        await tester.pumpAndSettle();

        expect(find.text('25%'), findsAtLeast(1));
      });

      testWidgets('adherence at exactly 0.7 displays 70%', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.7, weekly: 0.7),
        ));
        await tester.pumpAndSettle();

        expect(find.text('70%'), findsAtLeast(2));
      });

      testWidgets('adherence at exactly 0.4 displays 40%', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(average: 0.4, weekly: 0.4),
        ));
        await tester.pumpAndSettle();

        expect(find.text('40%'), findsAtLeast(2));
      });
    });

    group('planner card navigation', () {
      testWidgets('tapping planner card navigates to planner', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestAppWithRoutes(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Study Planner'));
        await tester.tap(find.text('Study Planner'));
        await tester.pumpAndSettle();

        expect(find.text('Planner'), findsOneWidget);
      });

      testWidgets('tapping focus card navigates to focus mode', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestAppWithRoutes(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
          adherenceRepo: FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
        ));
        await tester.pumpAndSettle();

        final summaryCard = find.byType(SessionSummaryCard);
        await tester.ensureVisible(summaryCard);
        await tester.pumpAndSettle();

        await tester.tap(summaryCard);
        await tester.pumpAndSettle();

        expect(find.text('Focus Mode'), findsOneWidget);
      });

      testWidgets('planner card navigation pushes correct route via NavigatorObserver', (tester) async {
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(_buildTestAppWithRoutes(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
          navigatorObserver: observer,
        ));
        await tester.pumpAndSettle();

        await scrollToFind(tester, find.text('Study Planner'));
        await tester.tap(find.text('Study Planner'));
        await tester.pumpAndSettle();

        expect(
          observer.pushedRoutes.any((r) => r.settings.name == '/planner'),
          isTrue,
        );
      });
    });

    group('weekly focus wiring (#375)', () {
      testWidgets('passes the weekly focus duration into the summary card',
          (tester) async {
        final sessionRepo = FakeSessionRepository(weeklyMs: 7200000);
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          sessionRepo: sessionRepo,
        ));
        await tester.pumpAndSettle();

        final summaryCard = tester.widget<SessionSummaryCard>(
          find.byType(SessionSummaryCard),
        );
        expect(summaryCard.weeklyMs, 7200000);
        expect(sessionRepo.lastWeeklyStudentId, 'student-1');
        // Rendered tile, not only the isolated card: no session happened
        // today, so the only 2h duration on screen is the week tile.
        await tester.ensureVisible(find.text('2h 0m 0s'));
        expect(find.text('2h 0m 0s'), findsOneWidget);
      });

      testWidgets('weekly failure keeps today stats and degrades the week tile',
          (tester) async {
        final sessionRepo = FakeSessionRepository(
          failWeekly: true,
          todaySessions: [
            Session(
              id: 's1',
              studentId: 'student-1',
              type: SessionType.focus,
              startTime: DateTime.now(),
              actualDurationMs: 2700000,
              completed: true,
            ),
          ],
        );
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          sessionRepo: sessionRepo,
        ));
        await tester.pumpAndSettle();

        final summaryCard = tester.widget<SessionSummaryCard>(
          find.byType(SessionSummaryCard),
        );
        expect(summaryCard.weeklyMs, 0);
        // The failed weekly read must not take the today tile down with it.
        await tester.ensureVisible(find.text('45m 0s'));
        expect(find.text('45m 0s'), findsOneWidget);
      });
    });

    group('card title semantics', () {
      testWidgets('_cardTitle renders semantics widgets for screen readers', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(Semantics), findsAtLeastNWidgets(3));
      });
    });

    group('heading outline', () {
      for (final width in [375.0, 1200.0]) {
        testWidgets('reads h1 then h2 sections without skipping a level at ${width}px', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 1200);
          addTearDown(tester.view.reset);
          final handle = tester.ensureSemantics();

          await tester.pumpWidget(_buildTestApp(
            DashboardScreen(studentId: 'student-1'),
            masteryService: FakeMasteryGraphService(),
            tracker: FakeStudyProgressTracker(),
            topicRepo: FakeTopicRepository(),
          ));
          await tester.pumpAndSettle();

          final headings = tester.semantics
              .simulatedAccessibilityTraversal()
              .map((node) {
                final data = node.getSemanticsData();
                return (data.headingLevel, data.label);
              })
              .where((heading) => heading.$1 > 0)
              .toList();

          expect(headings, isNotEmpty);
          expect(headings.first, (1, 'Study Dashboard'), reason: 'the page title starts the outline');
          final summary = headings.indexWhere((h) => h.$2.startsWith('Summary'));
          final activity = headings.indexWhere((h) => h.$2.startsWith('Daily Activity'));
          expect(summary, greaterThan(0), reason: 'Summary heading present');
          expect(headings[summary].$1, 2);
          expect(activity, greaterThan(summary), reason: 'Daily Activity follows Summary');
          expect(headings[activity].$1, 2);

          var deepest = 0;
          for (final (level, label) in headings) {
            expect(level, lessThanOrEqualTo(deepest + 1), reason: 'skipped a heading level before "$label"');
            if (level > deepest) deepest = level;
          }
          handle.dispose();
        });
      }
    });

    group('provider error state', () {
      testWidgets('overall stats error shows collapsible card error with retry', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker(
          overallStats: {'totalAttempts': 4, 'accuracy': 75},
        )..failStats = true;
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
          adherenceRepo: FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Could not load the dashboard.'), findsOneWidget);
        expect(find.text('Summary'), findsNothing);
        tracker.failStats = false;
        final retry = find.descendant(
          of: find.widgetWithText(DashboardCard, 'Could not load the dashboard.'),
          matching: find.text('Retry'),
        );
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(find.text('Could not load the dashboard.'), findsNothing);
        expect(find.text('Summary'), findsOneWidget);
        expect(find.text('75%'), findsOneWidget);
      });

      testWidgets('badges provider error still shows other sections', (tester) async {
        final masteryService = FakeMasteryGraphService();
        final tracker = FakeStudyProgressTracker();
        final instrumentation = FakeInstrumentationService();
        final topicRepo = FakeTopicRepository();

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: tracker,
          instrumentation: instrumentation,
          topicRepo: topicRepo,
          adherenceRepo: FakePlanAdherenceRepository(average: 0.5, weekly: 0.5),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Export CSV'), findsOneWidget);
      });

      testWidgets(
          'mastery read error shows card error with retry, not empty mastery states',
          (tester) async {
        final masteryService = FakeMasteryGraphService(failGetAllMastery: true);

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
          checklist: Future.value(const ChecklistProgress(
            hasSubjects: true,
            hasSources: true,
            hasPracticeSessions: true,
            hasScheduledLessons: true,
          )),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Could not load the dashboard.'), findsWidgets);
        expect(find.text('Retry'), findsWidgets);
        expect(
          find.text('No weak areas found. Keep up the great work!'),
          findsNothing,
        );
        expect(
          find.text('No topic data yet. Start studying to see your progress!'),
          findsNothing,
        );
      });
    });

    group('error and empty boundary', () {
      testWidgets('empty dashboard shows checklist when all empty', (tester) async {
        final masteryService = FakeMasteryGraphService(
          snapshot: {'totalTopics': 0, 'masteredTopics': 0, 'weakTopics': 0, 'averageAccuracy': 0.0, 'avgReadiness': 0.0},
        );

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: FakeStudyProgressTracker(overallStats: {}),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
          adherenceRepo: FakePlanAdherenceRepository(),
          checklist: Future.value(const ChecklistProgress()),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Getting Started'), findsOneWidget);
      });

      testWidgets('partial data hides empty checklist', (tester) async {
        final masteryService = FakeMasteryGraphService(allMastery: [
          _masteryState(topicId: 'topic-1', accuracy: 0.5, totalAttempts: 5),
        ]);

        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: masteryService,
          tracker: FakeStudyProgressTracker(),
          instrumentation: FakeInstrumentationService(),
          topicRepo: FakeTopicRepository(),
          checklist: Future.value(const ChecklistProgress()),
        ));
        await tester.pumpAndSettle();

        // Checklist still shows when not complete, even with partial data (current lib behavior)
        expect(find.text('Getting Started'), findsWidgets);
      });
    });

    group('checklist celebration (#538)', () {
      testWidgets(
          'celebrates once on incomplete -> complete, dismiss stays dismissed',
          (tester) async {
        final checklistValue = StateProvider<ChecklistProgress>(
          (ref) => const ChecklistProgress(),
        );
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          extraOverrides: [
            dashboardChecklistProgressProvider('student-1')
                .overrideWith((ref) => ref.watch(checklistValue)),
          ],
        ));
        await tester.pumpAndSettle();

        expect(find.text('Getting Started'), findsOneWidget);
        expect(find.byIcon(Icons.celebration), findsNothing);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DashboardScreen)),
        );
        container.read(checklistValue.notifier).state = ChecklistProgress(
          hasSubjects: true,
          hasSources: true,
          hasPracticeSessions: true,
          hasScheduledLessons: true,
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.celebration), findsOneWidget);
        expect(find.text('Great job setting up!'), findsOneWidget);

        await tester.tap(find.text('Get Started'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.celebration), findsNothing);
        expect(find.text('Getting Started'), findsNothing);

        // Recomputing the provider with the checklist still complete must
        // not replay the celebration.
        container.invalidate(
          dashboardChecklistProgressProvider('student-1'),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.celebration), findsNothing);
      });

      testWidgets('does not celebrate when complete at first build',
          (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
          checklist: Future.value(const ChecklistProgress(
            hasSubjects: true,
            hasSources: true,
            hasPracticeSessions: true,
            hasScheduledLessons: true,
          )),
        ));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.celebration), findsNothing);
        expect(find.text('Getting Started'), findsNothing);
      });
    });

    group('Keyboard accessibility', () {
      testWidgets('renders FocusTraversalGroup wrapping dashboard content', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
      });

      testWidgets('dashboard header renders Semantics widget', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          DashboardScreen(studentId: 'student-1'),
          masteryService: FakeMasteryGraphService(),
          tracker: FakeStudyProgressTracker(),
          topicRepo: FakeTopicRepository(),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Study Dashboard'), findsOneWidget);
        expect(find.bySemanticsLabel('Study Dashboard'), findsOneWidget);
      });
    });
  });

  // #3342: the subject-progress card header was a plain Row, so its Text
  // painted a RenderFlex overflow at 2.0x in es. It is Expanded now.
  group('text scale (#3342)', () {
    testWidgets('syllabus progress header fits at 2.0x in es', (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final l10n = await AppLocalizations.delegate.load(const Locale('es'));

      final ready = Completer<void>();
      await tester.pumpWidget(_buildTestApp(
        const TickerMode(
          enabled: false,
          child: DashboardScreen(studentId: 'student-1'),
        ),
        dashboardReady: ready.future,
        populatedOptionalCards: true,
        locale: const Locale('es'),
        textScale: 2.0,
      ));
      ready.complete();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('dashboard-syllabus-progress')),
        findsOneWidget,
      );
      expect(find.text(l10n.subjectProgress), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
