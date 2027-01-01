import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart'
    show focusSessionRepositoryProvider;
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart' show topicRepositoryProvider;
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show learningMethodAnalyticsServiceProvider;
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/learning_method_analytics_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/lesson_pace_estimator.dart';
import 'package:studyking/core/services/remaining_workload_estimator.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show attemptRepositoryProvider, masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart'
    show subjectRepositoryProvider;
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/providers/day_boundary_providers.dart' show dayBoundaryProvider;
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider, activePlanIdProvider, clockProvider;
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

class _FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState>? _allMastery;
  final Map<String, dynamic>? _snapshot;
  final bool _failAllMastery;
  final bool _failSnapshot;
  final bool _failInit;
  final bool _throwOnGetAllMastery;

  /// Number of full mastery-box walks requested, so tests can assert the
  /// dashboard scans the box once and shares the result (#2306).
  int getAllTopicMasteryCalls = 0;

  _FakeMasteryGraphService({
    List<MasteryState>? allMastery,
    Map<String, dynamic>? snapshot,
    bool failAllMastery = false,
    bool failSnapshot = false,
    bool failInit = false,
    bool throwOnGetAllMastery = false,
  })  : _allMastery = allMastery,
        _snapshot = snapshot,
        _failAllMastery = failAllMastery,
        _failSnapshot = failSnapshot,
        _failInit = failInit,
        _throwOnGetAllMastery = throwOnGetAllMastery;

  @override
  Future<Result<void>> init() async {
    if (_failInit) return Result.failure('init failed');
    return Result.success(null);
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    getAllTopicMasteryCalls++;
    if (_throwOnGetAllMastery) throw Exception('getAllTopicMastery error');
    if (_failAllMastery) return Result.failure('fail');
    return Result.success(_allMastery ?? []);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async {
    if (_failSnapshot) return Result.failure('fail');
    return Result.success(_snapshot ?? {});
  }
}

class _FakeAttemptRepo extends AttemptRepository {
  final List<StudentAttempt> attempts;
  final bool failGet;

  _FakeAttemptRepo([this.attempts = const [], this.failGet = false]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    if (failGet) return Result.failure('attempts read failed');
    return Result.success(
      attempts.where((a) => a.studentId == studentId).toList(),
    );
  }
}

class _FakeProgressTracker extends StudyProgressTracker {
  final Map<String, dynamic>? _overallStats;
  final List<Map<String, dynamic>> _weeklyTrend;
  final List<Map<String, dynamic>> _dailyTrend;
  final List<Map<String, dynamic>> _badges;
  final bool failStats;
  final bool _failGetBadges;
  final bool _throwOnGetDailyTrend;

  _FakeProgressTracker({
    Map<String, dynamic>? overallStats,
    List<Map<String, dynamic>> weeklyTrend = const [],
    List<Map<String, dynamic>> dailyTrend = const [],
    List<Map<String, dynamic>> badges = const [],
    this.failStats = false,
    bool failGetBadges = false,
    bool throwOnGetDailyTrend = false,
  })  : _overallStats = overallStats,
        _weeklyTrend = weeklyTrend,
        _dailyTrend = dailyTrend,
        _badges = badges,
        _failGetBadges = failGetBadges,
        _throwOnGetDailyTrend = throwOnGetDailyTrend,
        super(attemptRepo: _FakeAttemptRepo(), l10n: lookupAppLocalizations(const Locale('en')));

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    if (failStats) return Result.failure('stats unavailable');
    return Result.success(_overallStats ?? {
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
    return Result.success(_weeklyTrend);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getDailyTrend(int days,
      {String? studentId, DateTime? now}) async {
    if (_throwOnGetDailyTrend) throw Exception('getDailyTrend error');
    return Result.success(_dailyTrend);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    if (_failGetBadges) return Result.failure('Badges error');
    return Result.success(_badges);
  }
}

class _FakeInstrumentationService extends InstrumentationService {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeTopicRepo extends TopicRepository {
  final List<Topic> _topics;

  _FakeTopicRepo({List<Topic> topics = const []}) : _topics = topics;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(_topics);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(_topics.where((t) => t.subjectId == subjectId).toList());
}

class _FakePlanAdherenceRepo extends PlanAdherenceRepository {
  final double _avgAdherence;
  final List<PlanAdherenceModel> _weeklyRecords;
  final bool failAverage;
  final bool failWeekly;
  final List<PlanAdherenceModel> _records;

  _FakePlanAdherenceRepo({
    double avgAdherence = 0.0,
    List<PlanAdherenceModel> weeklyRecords = const [],
    this.failAverage = false,
    this.failWeekly = false,
    List<PlanAdherenceModel> records = const [],
  })  : _avgAdherence = avgAdherence,
        _weeklyRecords = weeklyRecords,
        _records = records;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async {
    if (failAverage) return Result.failure('avg unavailable');
    return Result.success(_avgAdherence);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async {
    if (failWeekly) return Result.failure('weekly unavailable');
    return Result.success(_weeklyRecords);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async =>
      Result.success(_records.where((m) => m.studentId == studentId).toList());

  @override
  Future<Result<double>> getAverageAdherenceForPlan(
      String studentId, String planId) async {
    final metrics = _records
        .where((m) =>
            m.studentId == studentId &&
            PlanAdherenceRepository.matchesPlan(m, planId))
        .toList();
    if (metrics.isEmpty) return Result.success(0.0);
    return Result.success(
        metrics.fold<double>(0.0, (s, m) => s + m.adherenceScore) /
            metrics.length);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeeklyForPlan(
      String studentId, String planId) async {
    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    return Result.success(_records
        .where((m) =>
            m.studentId == studentId &&
            PlanAdherenceRepository.matchesPlan(m, planId) &&
            m.date.isAfter(weekAgo) &&
            m.date.isBefore(now.add(const Duration(seconds: 1))))
        .toList());
  }
}

class _FakeSessionRepo extends SessionRepository {
  final List<Session> _sessions;
  final bool _throwOnGetByDate;
  final int _weeklyMs;
  final bool _failWeekly;
  final bool _throwOnWeekly;
  SessionType? lastWeeklyType;
  String? lastWeeklyStudentId;
  final bool _returnFailureOnGetByDate;
  bool used = false;

  _FakeSessionRepo({
    List<Session> sessions = const [],
    bool throwOnGetByDate = false,
    int weeklyMs = 0,
    bool failWeekly = false,
    bool throwOnWeekly = false,
    bool returnFailureOnGetByDate = false,
  })  : _sessions = sessions,
        _throwOnGetByDate = throwOnGetByDate,
        _weeklyMs = weeklyMs,
        _failWeekly = failWeekly,
        _throwOnWeekly = throwOnWeekly,
        _returnFailureOnGetByDate = returnFailureOnGetByDate;

  @override
  Future<Result<int>> getWeeklyDurationMs(
      {required String studentId, required SessionType? type}) async {
    lastWeeklyType = type;
    lastWeeklyStudentId = studentId;
    if (_throwOnWeekly) throw Exception('getWeeklyDurationMs error');
    if (_failWeekly) return Result.failure('weekly failed');
    return Result.success(_weeklyMs);
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    if (_throwOnGetByDate) throw Exception('getByDate error');
    if (_returnFailureOnGetByDate) {
      return Result.failure('getByDate failure');
    }
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    // Mirror the real repository: getByDate is student-scoped (#2631).
    return Result.success(_sessions.where((s) =>
        s.studentId == studentId &&
        s.startTime.isAfter(start.subtract(const Duration(seconds: 1))) &&
        s.startTime.isBefore(end)).toList());
  }


  @override
  Future<Result<List<Session>>> getAll() async {
    used = true;
    return Result.success(_sessions);
  }
}

class _FixedClock implements Clock {
  DateTime fixed;
  _FixedClock(this.fixed);
  @override
  DateTime now() => fixed;
}

ProviderContainer _createContainer({
  MasteryGraphService? masteryService,
  StudyProgressTracker? tracker,
  InstrumentationService? instrumentation,
  TopicRepository? topicRepo,
  PlanAdherenceRepository? adherenceRepo,
  SessionRepository? sessionRepo,
  SpacedRepetitionService? srService,
  SubjectRepository? subjectRepo,
  QuestionRepository? questionRepo,
  PlannerService? plannerServiceParam,
  SourceRepository? sourceRepo,
  EngagementNudgeRepository? nudgeRepo,
  LearningMethodAnalyticsService? learningAnalytics,
  AttemptRepository? attemptRepo,
  int? lessonDurationMinutes,
  Clock? clock,
  bool stubDashboardInit = true,
}) {
  return ProviderContainer(
    overrides: [
      masteryGraphServiceProvider.overrideWithValue(
        masteryService ?? _FakeMasteryGraphService(),
      ),
      dashboardStudyProgressTrackerProvider.overrideWithValue(
        tracker ?? _FakeProgressTracker(),
      ),
      dashboardInstrumentationServiceProvider.overrideWithValue(
        instrumentation ?? _FakeInstrumentationService(),
      ),
      topicRepositoryProvider.overrideWithValue(
        topicRepo ?? _FakeTopicRepo(),
      ),
      engagementAdherenceRepoProvider.overrideWithValue(
        adherenceRepo ?? _FakePlanAdherenceRepo(),
      ),
      if (stubDashboardInit)
        dashboardInitProvider.overrideWith((ref) => Future.value()),
      if (sessionRepo != null)
        sessionRepositoryProvider.overrideWithValue(sessionRepo),
      if (srService != null)
        spacedRepetitionServiceProvider.overrideWithValue(srService),
      if (subjectRepo != null)
        subjectRepositoryProvider.overrideWithValue(subjectRepo),
      if (questionRepo != null)
        questionRepositoryProvider.overrideWithValue(questionRepo),
      if (sourceRepo != null)
        sourceRepositoryProvider.overrideWithValue(sourceRepo),
      if (nudgeRepo != null)
        engagementNudgeRepoProvider.overrideWithValue(nudgeRepo),
      // Default to a null-plan stub: dashboardAdherenceDataProvider
      // resolves the active plan through plannerService, and the real
      // service would open Hive boxes this unit test never initialised.
      plannerServiceProvider
          .overrideWithValue(plannerServiceParam ?? _FakePlannerService()),
      if (learningAnalytics != null)
        learningMethodAnalyticsServiceProvider
            .overrideWithValue(learningAnalytics),
      if (attemptRepo != null)
        attemptRepositoryProvider.overrideWithValue(attemptRepo),
      if (lessonDurationMinutes != null)
        dashboardLessonDurationProvider
            .overrideWithValue(lessonDurationMinutes),
      if (clock != null) clockProvider.overrideWithValue(clock),
    ],
  );
}

/// Hand-written fake analytics service so the dashboard insights provider can
/// be asserted without opening the Hive box.
class _FakeLearningMethodAnalyticsService
    extends LearningMethodAnalyticsService {
  Map<String, dynamic>? insights;
  bool failInsights = false;
  int initCalls = 0;

  _FakeLearningMethodAnalyticsService({this.insights});

  @override
  Future<void> init() async {
    initCalls++;
  }

  @override
  Future<Result<Map<String, dynamic>>> getLearningInsights(
    String studentId,
  ) async {
    if (failInsights) return Result.failure('insights unavailable');
    return Result.success(insights ?? const {'hasData': false});
  }
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  final Map<String, int> _dueCounts;
  final bool failDueCount;

  _FakeSpacedRepetitionService(this._dueCounts, {this.failDueCount = false})
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: _FakeAttemptRepo(),
        );

  int subjectScans = 0;
  int countScans = 0;

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    subjectScans++;
    return Result.success(_dueCounts[subjectId] ?? 0);
  }

  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
      List<String> subjectIds) async {
    countScans++;
    if (failDueCount) return Result.failure('due count unavailable');
    return Result.success({
      for (final id in subjectIds) id: _dueCounts[id] ?? 0,
    });
  }

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) async {
    return Result.success(const []);
  }
}

class _FakeSubjectRepo extends SubjectRepository {
  final List<Subject> _subjects;
  final bool _throwOnGetAll;
  final bool failGetAll;
  bool used = false;

  _FakeSubjectRepo(
      {List<Subject> subjects = const [],
      bool throwOnGetAll = false,
      this.failGetAll = false})
      : _subjects = subjects,
        _throwOnGetAll = throwOnGetAll;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async {
    used = true;
    if (_throwOnGetAll) throw Exception('getAll error');
    if (failGetAll) return Result.failure('getAll failed');
    return Result.success(_subjects);
  }
}

class _FakeSourceRepo extends SourceRepository {
  final bool _throwOnGetByStudent;
  final bool _failOnGetByStudent;
  final List<Source> _sources;
  bool used = false;
  int calls = 0;

  _FakeSourceRepo({
    bool throwOnGetByStudent = false,
    bool failOnGetByStudent = false,
    List<Source> sources = const [],
  })  : _throwOnGetByStudent = throwOnGetByStudent,
        _failOnGetByStudent = failOnGetByStudent,
        _sources = sources;

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    used = true;
    calls++;
    if (_throwOnGetByStudent) throw Exception('getByStudent error');
    if (_failOnGetByStudent) return Result.failure('sources unavailable');
    return Result.success([..._sources]);
  }
}

class _FakeNudgeRepo extends EngagementNudgeRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FailingInitNudgeRepo extends EngagementNudgeRepository {
  @override
  Future<Result<void>> init() async => Result.failure('nudge box failed');
}

class _FakeFocusSessionRepo extends FocusSessionRepository {
  bool used = false;

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async {
    used = true;
    return Result.success(const PartialResult(null));
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions;

  _FakeQuestionRepository({List<Question> questions = const []}) : _questions = questions;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(_questions);
}

class _FakePlannerService extends PlannerService {
  final PersonalLearningPlan? _plan;
  final List<Session> _scheduledLessons;
  final bool _loadExistingPlanThrows;

  _FakePlannerService({
    PersonalLearningPlan? plan,
    List<Session> scheduledLessons = const [],
    bool loadExistingPlanThrows = false,
  })  : _plan = plan,
        _scheduledLessons = scheduledLessons,
        _loadExistingPlanThrows = loadExistingPlanThrows,
        super();

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    if (_loadExistingPlanThrows) throw Exception('loadExistingPlan error');
    return Result.success(_plan);
  }

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success(_scheduledLessons);
  }
}

void main() {
  group('dashboardAllMasteryProvider', () {
    test('returns list of MasteryState on success', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now),
          MasteryState(studentId: 's1', topicId: 't2', lastAttempt: now, lastUpdated: now),
        ],
      );
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final result = await container.read(dashboardAllMasteryProvider('s1').future);
      expect(result.length, 2);
    });

    test('propagates getAllTopicMastery failure as an async error, not []',
        () async {
      final masteryService = _FakeMasteryGraphService(failAllMastery: true);
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final provider = dashboardAllMasteryProvider('s1');
      await expectLater(
        container.read(provider.future),
        throwsA(isA<StateError>()),
      );
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });
  });

  group('dashboardMasterySnapshotProvider', () {
    test('derives the snapshot from the shared mastery scan', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            accuracy: 0.9,
            readinessScore: 0.8,
            totalAttempts: 10,
            correctAttempts: 9,
            masteryLevel: MasteryLevel.proficient,
            lastAttempt: now,
            lastUpdated: now,
          ),
          MasteryState(
            studentId: 's1',
            topicId: 't2',
            accuracy: 0.4,
            readinessScore: 0.2,
            totalAttempts: 5,
            correctAttempts: 2,
            masteryLevel: MasteryLevel.novice,
            lastAttempt: now,
            lastUpdated: now,
          ),
        ],
      );
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardMasterySnapshotProvider('s1').future);
      expect(result.totalTopics, 2);
      expect(result.masteredTopics, 1);
      expect(result.weakTopics, 1);
      // Pooled over the 15 answers, not the mean of the two topics (#1739).
      expect(result.averageAccuracy, closeTo(11 / 15, 0.0001));
      expect(result.avgReadiness, closeTo(0.5, 0.0001));
      expect(result.lastUpdated, isNotNull);
    });

    test('returns an empty snapshot when no mastery states exist', () async {
      final masteryService = _FakeMasteryGraphService(failAllMastery: true);
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      // The shared scan propagates failures (master requireData semantics),
      // so a failed read surfaces as an async error, never a zero snapshot.
      final provider = dashboardMasterySnapshotProvider('s1');
      await expectLater(
        container.read(provider.future),
        throwsA(isA<StateError>()),
      );
      expect(container.read(provider).hasError, isTrue);
    });
  });

  group('shared mastery scan (#2306)', () {
    test(
        'snapshot, remaining lessons and syllabus breakdown reuse one '
        'mastery box read', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            accuracy: 0.9,
            totalAttempts: 5,
            masteryLevel: MasteryLevel.proficient,
            lastAttempt: now,
            lastUpdated: now,
          ),
        ],
      );
      final plan = PersonalLearningPlan(
        studentId: 's1',
        generatedAt: now,
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0,
          totalMinutes: 0,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0,
          focusAreas: [],
        ),
        recommendations: [],
        metadata: {
          'syllabus_goals': [
            {'subjectId': 'subj1', 'subjectTitle': 'Math'},
          ],
        },
      );
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: _FakeTopicRepo(topics: [
          Topic(id: 't1', subjectId: 'subj1', title: 'A', description: '', syllabusText: ''),
        ]),
        sessionRepo: _FakeSessionRepo(),
        srService: _FakeSpacedRepetitionService(const {}),
        plannerServiceParam: _FakePlannerService(plan: plan),
      );
      addTearDown(container.dispose);

      await container.read(dashboardAllMasteryProvider('s1').future);
      await container.read(dashboardMasterySnapshotProvider('s1').future);
      await container.read(dashboardMasteryRemainingLessonsProvider('s1').future);
      await container.read(dashboardSyllabusBreakdownProvider('s1').future);

      expect(masteryService.getAllTopicMasteryCalls, 1);
    });
  });

  group('dashboardLearningInsightsProvider', () {
    test('initializes the analytics box and returns recorded insights', () async {
      final analytics = _FakeLearningMethodAnalyticsService(
        insights: const {
          'hasData': true,
          'preferredBlockType': 'visual',
          'prefersVisual': true,
        },
      );
      final container = _createContainer(learningAnalytics: analytics);
      addTearDown(container.dispose);

      final result = await container.read(
        dashboardLearningInsightsProvider('s1').future,
      );

      expect(analytics.initCalls, greaterThan(0));
      expect(result!['hasData'], isTrue);
      expect(result['preferredBlockType'], 'visual');
    });

    test('propagates a failed insights read instead of returning null',
        () async {
      final analytics = _FakeLearningMethodAnalyticsService()
        ..failInsights = true;
      final container = _createContainer(learningAnalytics: analytics);
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardLearningInsightsProvider('s1').future),
        throwsStateError,
      );
    });
  });

  group('dashboardOverallStatsProvider', () {
    test('exposes tracker failure as a retryable async error', () async {
      final container = _createContainer(tracker: _FakeProgressTracker(failStats: true));
      addTearDown(container.dispose);
      final provider = dashboardOverallStatsProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('returns OverallStats from tracker', () async {
      final tracker = _FakeProgressTracker(
        overallStats: {
          'totalAttempts': 100,
          'correctAttempts': 75,
          'accuracy': 75,
          'avgTimePerQuestion': 30,
          'totalStudyTimeHours': '12.5',
          'weeklyActivity': 5,
          'dailyActivity': 1,
          'topicsStudied': 8,
        },
      );
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardOverallStatsProvider('s1').future);
      expect(result!.totalAttempts, 100);
      expect(result.accuracy, 75);
      expect(result.topicsStudied, 8);
    });
  });

  group('dashboardWeeklyTrendProvider', () {
    test('returns list of WeeklyTrendEntry from tracker', () async {
      final tracker = _FakeProgressTracker(
        weeklyTrend: [
          {'week': 1, 'month': 1, 'attempts': 10, 'accuracy': 80, 'improvement': 0.1},
          {'week': 2, 'month': 1, 'attempts': 15, 'accuracy': 85, 'improvement': 0.05},
        ],
      );
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardWeeklyTrendProvider('s1').future);
      expect(result.length, 2);
      expect(result[0].week, 1);
      expect(result[1].accuracy, 85);
    });
  });

  group('dashboardFocusStatsProvider', () {
    test('returns null when no sessions today', () async {
      final sessionRepo = _FakeSessionRepo(sessions: []);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final result = await container.read(dashboardFocusStatsProvider('s1').future);
      expect(result, isNull);
    });

    test('reports a failed session read instead of an empty day', () async {
      final sessionRepo =
          _FakeSessionRepo(returnFailureOnGetByDate: true);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardFocusStatsProvider('s1').future),
        throwsA(isA<StateError>()),
      );
    });

    test('only counts sessions of the given studentId', () async {
      final clock = _FixedClock(DateTime(2026, 1, 15, 12));
      final sessionRepo = _FakeSessionRepo(sessions: [
        Session(
          id: 'mine',
          studentId: 's1',
          type: SessionType.focus,
          startTime: DateTime(2026, 1, 15, 9),
          actualDurationMs: 600000,
          completed: true,
          plannedDurationMinutes: 10,
        ),
        Session(
          id: 'other-student',
          studentId: 's2',
          type: SessionType.focus,
          startTime: DateTime(2026, 1, 15, 10),
          actualDurationMs: 3600000,
          completed: true,
          plannedDurationMinutes: 60,
        ),
      ]);
      final container = _createContainer(sessionRepo: sessionRepo, clock: clock);
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardFocusStatsProvider('s1').future);
      expect(result, isA<FocusTodayStats>());
      expect(result!.totalSeconds, 600);
      expect(result.totalSessions, 1);
      expect(result.completedSessions, 1);
      expect(result.plannedMinutes, 10);
    });

    test('reads "today" from the injected clock', () async {
      final clock = _FixedClock(DateTime(2026, 1, 15, 12));
      final sessionRepo = _FakeSessionRepo(sessions: [
        // Yesterday relative to the injected clock: must not count.
        Session(
          id: 'yesterday',
          studentId: 's1',
          type: SessionType.focus,
          startTime: DateTime(2026, 1, 14, 23),
          actualDurationMs: 1800000,
          completed: true,
        ),
      ]);
      final container = _createContainer(sessionRepo: sessionRepo, clock: clock);
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardFocusStatsProvider('s1').future);
      expect(result, isNull);
    });

    test('rolls over at midnight instead of keeping yesterday (#2294)',
        () async {
      final clock = _FixedClock(DateTime(2026, 1, 15, 23, 50));
      final container = _createContainer(
        sessionRepo: _FakeSessionRepo(sessions: [
          Session(
            id: 'late',
            studentId: 's1',
            type: SessionType.focus,
            startTime: DateTime(2026, 1, 15, 22),
            actualDurationMs: 1800000,
            completed: true,
          ),
        ]),
        nudgeRepo: _FakeNudgeRepo(),
        clock: clock,
        stubDashboardInit: false,
      );
      addTearDown(container.dispose);
      final provider = dashboardFocusStatsProvider('s1');
      container.listen(provider, (_, __) {});
      var trendReads = 0;
      container.listen(dashboardDailyTrendProvider('s1'), (_, next) {
        if (next is AsyncData) trendReads++;
      });
      expect((await container.read(provider.future))!.totalSeconds, 1800);
      await container.read(dashboardDailyTrendProvider('s1').future);
      final before = trendReads;

      clock.fixed = DateTime(2026, 1, 16, 0, 1);
      container.read(dayBoundaryProvider.notifier).refresh();

      expect(await container.read(provider.future), isNull);
      await container.read(dashboardDailyTrendProvider('s1').future);
      expect(trendReads, before + 1);
    });

    test('returns null when no focus sessions today', () async {
      final now = DateTime.now();
      final sessionRepo = _FakeSessionRepo(sessions: [
        Session(
          id: 's1',
          studentId: 's1',
          type: SessionType.practice,
          startTime: now,
          actualDurationMs: 1800000,
          completed: true,
        ),
      ]);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final result = await container.read(dashboardFocusStatsProvider('s1').future);
      expect(result, isNull);
    });

    test('returns FocusTodayStats when focus sessions exist', () async {
      final now = DateTime.now();
      final sessionRepo = _FakeSessionRepo(sessions: [
        Session(
          id: 's1',
          studentId: 's1',
          type: SessionType.focus,
          startTime: now,
          actualDurationMs: 1800000,
          completed: true,
          plannedDurationMinutes: 30,
        ),
        Session(
          id: 's2',
          studentId: 's1',
          type: SessionType.focus,
          startTime: now,
          actualDurationMs: 900000,
          completed: false,
          plannedDurationMinutes: 15,
        ),
      ]);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final result = await container.read(dashboardFocusStatsProvider('s1').future);
      expect(result, isA<FocusTodayStats>());
      expect(result!.completedSessions, 1);
      expect(result.totalSessions, 2);
      expect(result.plannedMinutes, 45);
    });

    test('propagates a session repository error', () async {
      final sessionRepo = _FakeSessionRepo(throwOnGetByDate: true);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardFocusStatsProvider('s1').future),
        throwsA(isA<Exception>()),
      );
    });

    test('computes totalMs and totalSeconds correctly', () async {
      final now = DateTime.now();
      final sessionRepo = _FakeSessionRepo(sessions: [
        Session(
          id: 's1',
          studentId: 's1',
          type: SessionType.focus,
          startTime: now,
          actualDurationMs: 3600000,
          completed: true,
          plannedDurationMinutes: 60,
        ),
      ]);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final result = await container.read(dashboardFocusStatsProvider('s1').future);
      expect(result!.totalSeconds, 3600);
      expect(result.totalSessions, 1);
      expect(result.completedSessions, 1);
      expect(result.plannedMinutes, 60);
    });
  });

  group('dashboardWeeklyFocusMsProvider', () {
    test('returns the weekly focus duration and asks for focus sessions',
        () async {
      final sessionRepo = _FakeSessionRepo(weeklyMs: 5400000);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardWeeklyFocusMsProvider('s1').future);

      expect(result, 5400000);
      expect(sessionRepo.lastWeeklyType, SessionType.focus);
      expect(sessionRepo.lastWeeklyStudentId, 's1');
    });

    test('returns 0 when the repository reports a failure', () async {
      final sessionRepo = _FakeSessionRepo(failWeekly: true);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardWeeklyFocusMsProvider('s1').future);

      expect(result, 0);
    });

    test('returns 0 when the repository throws', () async {
      final sessionRepo = _FakeSessionRepo(throwOnWeekly: true);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardWeeklyFocusMsProvider('s1').future);

      expect(result, 0);
    });
  });

  group('dashboardInitProvider', () {
    test('surfaces a Result.failure init step as an async error', () async {
      final masteryService = _FakeMasteryGraphService(failInit: true);
      final container = _createContainer(
        masteryService: masteryService,
        nudgeRepo: _FakeNudgeRepo(),
        stubDashboardInit: false,
      );
      addTearDown(container.dispose);

      // A step that reports Result.failure must not complete silently:
      // dependents await this future and render their retry widgets.
      final provider = dashboardInitProvider;
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test('completes without error when all init steps succeed', () async {
      final container = _createContainer(
        nudgeRepo: _FakeNudgeRepo(),
        stubDashboardInit: false,
      );
      addTearDown(container.dispose);

      await container.read(dashboardInitProvider.future);
      expect(container.read(dashboardInitProvider).hasError, isFalse);
    });

    test('downstream providers surface a failed init as an error', () async {
      final masteryService = _FakeMasteryGraphService(failInit: true);
      final container = _createContainer(
        masteryService: masteryService,
        nudgeRepo: _FakeNudgeRepo(),
        stubDashboardInit: false,
      );
      addTearDown(container.dispose);

      final provider = dashboardAdherenceDataProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test('degrades gracefully when the nudge repository init fails', () async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = original);

      final container = _createContainer(
        nudgeRepo: _FailingInitNudgeRepo(),
        stubDashboardInit: false,
      );
      addTearDown(container.dispose);

      await container.read(dashboardInitProvider.future);

      expect(container.read(dashboardInitProvider).hasError, isFalse);
      expect(
        logs.any((l) =>
            l.contains('Dashboard init step failed') &&
            l.contains('nudge box failed')),
        isTrue,
        reason: 'the failed init must be logged, not silently discarded',
      );
    });
  });

  group('dashboardWeeklyTrendProvider', () {
    test('returns empty list when no weekly trend data', () async {
      final tracker = _FakeProgressTracker(weeklyTrend: []);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardWeeklyTrendProvider('s1').future);
      expect(result, isEmpty);
    });
  });

  group('dashboardOverallStatsProvider', () {
    test('returns OverallStats with default values when stats are empty', () async {
      final tracker = _FakeProgressTracker(
        overallStats: {
          'totalAttempts': 0,
          'correctAttempts': 0,
          'accuracy': 0,
          'avgTimePerQuestion': 0,
          'totalStudyTimeHours': '0',
          'weeklyActivity': 0,
          'dailyActivity': 0,
          'topicsStudied': 0,
        },
      );
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardOverallStatsProvider('s1').future);
      expect(result!.totalAttempts, 0);
      expect(result.accuracy, 0);
      expect(result.topicsStudied, 0);
      expect(result.isEmpty, isTrue);
    });

    test('returns OverallStats with partial stats map', () async {
      final tracker = _FakeProgressTracker(
        overallStats: {
          'totalAttempts': 10,
        },
      );
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardOverallStatsProvider('s1').future);
      expect(result!.totalAttempts, 10);
      expect(result.correctAttempts, 0);
      expect(result.accuracy, 0);
      expect(result.totalStudyTimeHours, 0);
    });
  });

  group('dashboardAdherenceDataProvider', () {
    test('returns AdherenceData with correct values', () async {
      final adherenceRepo = _FakePlanAdherenceRepo(
        avgAdherence: 0.85,
        weeklyRecords: [
          PlanAdherenceModel(
            id: 'w1',
            studentId: 's1',
            date: DateTime.now(),
            adherenceScore: 0.9,
          ),
          PlanAdherenceModel(
            id: 'w2',
            studentId: 's1',
            date: DateTime.now(),
            adherenceScore: 0.8,
          ),
          PlanAdherenceModel(
            id: 'w3',
            studentId: 's1',
            date: DateTime.now(),
            adherenceScore: 0.7,
          ),
        ],
      );
      final container = _createContainer(adherenceRepo: adherenceRepo);
      addTearDown(container.dispose);

      final result = await container.read(dashboardAdherenceDataProvider('s1').future);
      expect(result.averageAdherence, 0.85);
      expect(result.weeklyAdherence, closeTo(0.8, 0.001));
    });

    test('weeklyAdherence is 0 when no weekly records', () async {      final adherenceRepo = _FakePlanAdherenceRepo(
        avgAdherence: 0.5,
        weeklyRecords: [],
      );
      final container = _createContainer(adherenceRepo: adherenceRepo);
      addTearDown(container.dispose);

      final result = await container.read(dashboardAdherenceDataProvider('s1').future);
      expect(result.averageAdherence, 0.5);
      expect(result.weeklyAdherence, 0.0);
    });
    test('surfaces average adherence failure as a retryable async error',
        () async {
      final container = _createContainer(
        adherenceRepo: _FakePlanAdherenceRepo(failAverage: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardAdherenceDataProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('surfaces weekly adherence failure as a retryable async error',
        () async {
      final container = _createContainer(
        adherenceRepo: _FakePlanAdherenceRepo(failWeekly: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardAdherenceDataProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('scopes average and weekly to the active plan (#1800)', () async {
      final now = DateTime.now();
      final adherenceRepo = _FakePlanAdherenceRepo(
        records: [
          PlanAdherenceModel(
            id: 'a1', studentId: 's1', planId: 'plan-a', date: now,
            adherenceScore: 0.9,
          ),
          PlanAdherenceModel(
            id: 'a2', studentId: 's1', planId: 'plan-a', date: now,
            adherenceScore: 0.7,
          ),
          PlanAdherenceModel(
            id: 'b1', studentId: 's1', planId: 'plan-b', date: now,
            adherenceScore: 0.1,
          ),
          PlanAdherenceModel(
            id: 'legacy', studentId: 's1', date: now,
            adherenceScore: 0.5,
          ),
        ],
      );
      final container = _createContainer(adherenceRepo: adherenceRepo);
      addTearDown(container.dispose);
      container.read(activePlanIdProvider.notifier).state = 'plan-a';

      final result =
          await container.read(dashboardAdherenceDataProvider('s1').future);
      // plan-a + legacy only: (0.9 + 0.7 + 0.5) / 3.
      expect(result.averageAdherence, closeTo(0.7, 0.001));
      expect(result.weeklyAdherence, closeTo(0.7, 0.001));
    });
  });

  group('dashboardTopicNamesProvider', () {
    test('builds topic name map from topics and mastery data', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now),
          MasteryState(studentId: 's1', topicId: 't2', lastAttempt: now, lastUpdated: now),
          MasteryState(studentId: 's1', topicId: 't3', lastAttempt: now, lastUpdated: now),
        ],
      );
      final topicRepo = _FakeTopicRepo(
        topics: [
          Topic(id: 't1', subjectId: 'sub1', title: 'Topic 1', description: '', syllabusText: ''),
          Topic(id: 't2', subjectId: 'sub1', title: 'Topic 2', description: '', syllabusText: ''),
        ],
      );
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardTopicNamesProvider('s1').future);
      expect(result['t1'], 'Topic 1');
      expect(result['t2'], 'Topic 2');
      expect(result['t3'], 't3');
    });

    test('handles empty topics and mastery data', () async {
      final masteryService = _FakeMasteryGraphService(
        allMastery: [],
      );
      final topicRepo = _FakeTopicRepo(topics: []);
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardTopicNamesProvider('s1').future);
      expect(result, isEmpty);
    });

    test('propagates mastery read failure instead of an empty map', () async {
      final masteryService = _FakeMasteryGraphService(failAllMastery: true);
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final provider = dashboardTopicNamesProvider('s1');
      await expectLater(
        container.read(provider.future),
        throwsA(isA<StateError>()),
      );
      expect(container.read(provider).hasError, isTrue);
    });
  });

  group('dashboardBadgesProvider', () {
    test('returns list of BadgeDisplay on success', () async {
      final tracker = _FakeProgressTracker(
        badges: [
          {'name': 'Badge 1', 'description': 'First badge', 'category': 'achievement'},
          {'name': 'Badge 2', 'description': 'Second badge', 'category': 'general'},
        ],
      );
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardBadgesProvider('s1').future);
      expect(result.length, 2);
      expect(result[0].name, 'Badge 1');
      expect(result[0].category, 'achievement');
    });

    test('handles empty badges list', () async {
      final tracker = _FakeProgressTracker(badges: []);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardBadgesProvider('s1').future);
      expect(result, isEmpty);
    });

    test('propagates tracker error instead of returning an empty list',
        () async {
      final tracker = _FakeProgressTracker(failGetBadges: true);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardBadgesProvider('s1').future),
        throwsStateError,
      );
    });

    test('handles badge with null fields gracefully', () async {
      final tracker = _FakeProgressTracker(
        badges: [
          {'name': null, 'description': null},
        ],
      );
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardBadgesProvider('s1').future);
      expect(result.length, 1);
      expect(result[0].name, '');
      expect(result[0].description, '');
      expect(result[0].category, 'general');
    });
  });

  group('dashboardDueReviewsProvider', () {
    test('returns DueReviewsData with correct totals', () async {
      final subjects = [
        Subject(id: 'subj-1', name: 'Mathematics', code: 'MATH'),
        Subject(id: 'subj-2', name: 'Physics', code: 'PHY'),
      ];
      final srService = _FakeSpacedRepetitionService({
        'subj-1': 5,
        'subj-2': 3,
      });
      final subjectRepo = _FakeSubjectRepo(subjects: subjects);
      final container = _createContainer(
        srService: srService,
        subjectRepo: subjectRepo,
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardDueReviewsProvider('s1').future);

      expect(result, isA<DueReviewsData>());
      expect(result!.totalDue, 8);
      expect(result.subjectBreakdown.length, 2);
      expect(result.subjectBreakdown[0].subjectName, 'Mathematics');
      expect(result.subjectBreakdown[0].dueCount, 5);
      expect(result.subjectBreakdown[1].subjectName, 'Physics');
      expect(result.subjectBreakdown[1].dueCount, 3);
      // One pass over the question box, not one per subject (#2297).
      expect(srService.countScans, 1);
      expect(srService.subjectScans, 0);
    });

    test('returns 0 total when no subjects exist', () async {
      final container = _createContainer(
        srService: _FakeSpacedRepetitionService({}),
        subjectRepo: _FakeSubjectRepo(subjects: []),
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardDueReviewsProvider('s1').future);

      expect(result, isA<DueReviewsData>());
      expect(result!.totalDue, 0);
      expect(result.subjectBreakdown, isEmpty);
    });

    test('surfaces subject list failure as a retryable async error', () async {
      final container = _createContainer(
        srService: _FakeSpacedRepetitionService({}),
        subjectRepo: _FakeSubjectRepo(subjects: [], failGetAll: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardDueReviewsProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('surfaces thrown subject list errors as a retryable async error',
        () async {
      final container = _createContainer(
        srService: _FakeSpacedRepetitionService({}),
        subjectRepo:
            _FakeSubjectRepo(subjects: [], throwOnGetAll: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardDueReviewsProvider('s1');
      await expectLater(container.read(provider.future), throwsA(isA<Exception>()));
      expect(container.read(provider).hasError, isTrue);
    });

    test('surfaces a due-count failure instead of counting zero',
        () async {
      final subjects = [
        Subject(id: 'subj-1', name: 'Mathematics', code: 'MATH'),
        Subject(id: 'subj-2', name: 'Physics', code: 'PHY'),
      ];
      final container = _createContainer(
        srService: _FakeSpacedRepetitionService(
          {'subj-1': 5, 'subj-2': 3},
          failDueCount: true,
        ),
        subjectRepo: _FakeSubjectRepo(subjects: subjects),
      );
      addTearDown(container.dispose);

      final provider = dashboardDueReviewsProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('includes subjects with zero due count', () async {
      final subjects = [
        Subject(id: 'subj-1', name: 'English', code: 'ENG'),
      ];
      final srService = _FakeSpacedRepetitionService({'subj-1': 0});
      final subjectRepo = _FakeSubjectRepo(subjects: subjects);
      final container = _createContainer(
        srService: srService,
        subjectRepo: subjectRepo,
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardDueReviewsProvider('s1').future);

      expect(result!.totalDue, 0);
      expect(result.subjectBreakdown.length, 1);
      expect(result.subjectBreakdown[0].dueCount, 0);
    });
  });

  group('dashboardWorkloadProvider', () {
    test('returns null when question repo has no questions', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now),
        ],
      );
      final topicRepo = _FakeTopicRepo(topics: [
        Topic(id: 't1', subjectId: 'subj1', title: 'Topic 1', description: '', syllabusText: ''),
      ]);
      final questionRepo = _FakeQuestionRepository(questions: []);
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
        questionRepo: questionRepo,
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardWorkloadProvider('s1').future);
      expect(result, isA<SubjectWorkload>());
      expect(result!.totalQuestions, 0);
    });

    test('returns workload with question counts', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now),
        ],
      );
      final topicRepo = _FakeTopicRepo(topics: [
        Topic(id: 't1', subjectId: 'subj1', title: 'Topic 1', description: '', syllabusText: ''),
      ]);
      final questionRepo = _FakeQuestionRepository(questions: [
        Question(
          id: 'q1', text: 'Q1', type: QuestionType.singleChoice,
          subjectId: 'subj1', topicId: 't1',
          createdAt: now, updatedAt: now,
        ),
        Question(
          id: 'q2', text: 'Q2', type: QuestionType.singleChoice,
          subjectId: 'subj1', topicId: 't1',
          createdAt: now, updatedAt: now,
        ),
      ]);
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
        questionRepo: questionRepo,
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardWorkloadProvider('s1').future);
      expect(result, isA<SubjectWorkload>());
      expect(result!.totalQuestions, 2);
      expect(result.topicWorkloads.length, 1);
    });

    test('two correct answers do not finish a 100-question topic (#1798)',
        () async {
      final now = DateTime.now();
      Future<SubjectWorkload> workload(MasteryState state) async {
        final container = _createContainer(
          masteryService: _FakeMasteryGraphService(allMastery: [state]),
          topicRepo: _FakeTopicRepo(topics: [
            Topic(id: 't1', subjectId: 'subj1', title: 'Topic 1', description: '', syllabusText: ''),
          ]),
          questionRepo: _FakeQuestionRepository(questions: [
            for (var i = 0; i < 100; i++)
              Question(
                id: 'q$i', text: 'Q$i', type: QuestionType.singleChoice,
                subjectId: 'subj1', topicId: 't1',
                createdAt: now, updatedAt: now,
              ),
          ]),
          attemptRepo: _FakeAttemptRepo([]),
          lessonDurationMinutes: 30,
        );
        addTearDown(container.dispose);
        final result =
            await container.read(dashboardWorkloadProvider('s1').future);
        return result!;
      }

      int canonicalLessons(MasteryState state) =>
          MasteryRemainingLessonsEstimator.estimateForTopic(
            RemainingLessonsTopicInput.fromMasteryState(state,
                dueQuestionCount: 0),
          ).data!.lessonsRemaining;

      final started = MasteryState(
        studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now,
        accuracy: 1.0, totalAttempts: 2, correctAttempts: 2,
      );
      final novice = await workload(started);
      expect(novice.masteredQuestions, 0);
      expect(novice.estimatedLessonsRemaining, greaterThan(0));
      expect(canonicalLessons(started), greaterThan(0));

      // Both cards agree at the other end as well.
      final expert = started.copyWith(masteryLevel: MasteryLevel.expert);
      expect((await workload(expert)).estimatedLessonsRemaining, 0);
      expect(canonicalLessons(expert), 0);
    });

    test('propagates mastery read error instead of returning null', () async {
      final masteryService = _FakeMasteryGraphService(throwOnGetAllMastery: true);
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final provider = dashboardWorkloadProvider('s1');
      await expectLater(
        container.read(provider.future),
        throwsA(isA<Exception>()),
      );
      expect(container.read(provider).hasError, isTrue);
    });

    test('lesson duration changes the lesson count at a fixed pace', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
              studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now),
        ],
      );
      final topicRepo = _FakeTopicRepo(topics: [
        Topic(id: 't1', subjectId: 'subj1', title: 'Topic 1', description: '', syllabusText: ''),
      ]);
      final questionRepo = _FakeQuestionRepository(questions: [
        for (var i = 0; i < 40; i++)
          Question(
            id: 'q$i', text: 'Q$i', type: QuestionType.singleChoice,
            subjectId: 'subj1', topicId: 't1',
            createdAt: now, updatedAt: now,
          ),
      ]);
      final attemptRepo = _FakeAttemptRepo([
        for (var i = 0; i < 12; i++)
          StudentAttempt(
            id: 'a$i', studentId: 's1', questionId: 'q$i', subjectId: 'subj1',
            timeSpentMs: 2 * 60 * 1000, timestamp: now,
          ),
      ]);
      final shortContainer = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
        questionRepo: questionRepo,
        attemptRepo: attemptRepo,
        lessonDurationMinutes: 15,
      );
      final longContainer = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
        questionRepo: questionRepo,
        attemptRepo: attemptRepo,
        lessonDurationMinutes: 60,
      );
      addTearDown(shortContainer.dispose);
      addTearDown(longContainer.dispose);

      final short =
          await shortContainer.read(dashboardWorkloadProvider('s1').future);
      final long =
          await longContainer.read(dashboardWorkloadProvider('s1').future);

      // 40 remaining questions at 2 min/question: 7 per lesson vs 30.
      expect(short!.estimatedLessonsMin, 6);
      expect(long!.estimatedLessonsMin, 2);
      expect(short.estimatedLessonsMin,
          greaterThan(long.estimatedLessonsMin));
      expect(short.paceIsAssumed, isFalse);
    });

    test('flags the assumed pace when the student has no attempts', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
              studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now),
        ],
      );
      final topicRepo = _FakeTopicRepo(topics: [
        Topic(id: 't1', subjectId: 'subj1', title: 'Topic 1', description: '', syllabusText: ''),
      ]);
      final questionRepo = _FakeQuestionRepository(questions: [
        Question(
          id: 'q1', text: 'Q1', type: QuestionType.singleChoice,
          subjectId: 'subj1', topicId: 't1',
          createdAt: now, updatedAt: now,
        ),
      ]);
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
        questionRepo: questionRepo,
        attemptRepo: _FakeAttemptRepo([]),
        lessonDurationMinutes: 30,
      );
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardWorkloadProvider('s1').future);
      expect(result!.paceIsAssumed, isTrue);
      expect(result.paceSampleSize, 0);
    });
  });

  group('dashboardQuestionPaceProvider', () {
    test('keeps subject paces isolated', () async {
      final now = DateTime.now();
      final container = _createContainer(
        attemptRepo: _FakeAttemptRepo([
          for (var i = 0; i < 10; i++)
            StudentAttempt(
              id: 'fast$i', studentId: 's1', questionId: 'q$i',
              subjectId: 'fast', timeSpentMs: 60 * 1000, timestamp: now,
            ),
          for (var i = 0; i < 10; i++)
            StudentAttempt(
              id: 'slow$i', studentId: 's1', questionId: 'q$i',
              subjectId: 'slow', timeSpentMs: 4 * 60 * 1000, timestamp: now,
            ),
        ]),
      );
      addTearDown(container.dispose);

      final paces =
          await container.read(dashboardQuestionPaceProvider('s1').future);

      expect(paces['fast']!.minutesPerQuestion, closeTo(1.0, 1e-9));
      expect(paces['slow']!.minutesPerQuestion, closeTo(4.0, 1e-9));
      expect(
        paces[LessonPaceEstimator.allSubjectsKey]!.minutesPerQuestion,
        greaterThan(1.0),
      );
    });

    test('falls back to the assumption when attempts cannot be read',
        () async {
      final container = _createContainer(
        attemptRepo: _FakeAttemptRepo(const [], true),
      );
      addTearDown(container.dispose);

      final paces =
          await container.read(dashboardQuestionPaceProvider('s1').future);
      final pace = paces[LessonPaceEstimator.allSubjectsKey]!;
      expect(pace.sampleSize, 0);
      expect(pace.isObserved, isFalse);
    });
  });

  group('dashboardSourceCountProvider', () {
    test('propagates source repository failure', () async {
      final sourceRepo = _FakeSourceRepo(throwOnGetByStudent: true);
      final container = _createContainer(sourceRepo: sourceRepo);
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardSourceCountProvider('s1').future),
        throwsA(isA<Exception>()),
      );
    });

    test('surfaces a thrown source read as an error, not an empty library',
        () async {
      final sourceRepo = _FakeSourceRepo(throwOnGetByStudent: true);
      final container = _createContainer(sourceRepo: sourceRepo);
      addTearDown(container.dispose);

      final provider = dashboardSourceCountProvider('s1');
      await expectLater(
        container.read(provider.future),
        throwsA(isA<Exception>()),
      );
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('surfaces a failed source read as an error, not an empty library',
        () async {
      final sourceRepo = _FakeSourceRepo(failOnGetByStudent: true);
      final container = _createContainer(sourceRepo: sourceRepo);
      addTearDown(container.dispose);

      final provider = dashboardSourceCountProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test('returns 0 for an empty library', () async {
      final sourceRepo = _FakeSourceRepo();
      final container = _createContainer(sourceRepo: sourceRepo);
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardSourceCountProvider('s1').future);
      expect(result, 0);
    });
  });

  group('dashboardSyllabusProgressProvider', () {
    test('returns empty list when plan is null', () async {
      final plannerService = _FakePlannerService(plan: null);
      final container = _createContainer(plannerServiceParam: plannerService);
      addTearDown(container.dispose);

      final result = await container.read(dashboardSyllabusProgressProvider('s1').future);
      expect(result, isEmpty);
    });

    test('returns syllabus goals from plan', () async {
      final plan = PersonalLearningPlan(
        studentId: 's1',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(totalQuestions: 0, totalMinutes: 0, newTopics: 0, reviewTopics: 0, estimatedCoverage: 0, focusAreas: []),
        recommendations: [],
        metadata: {
          'syllabus_goals': [
            {'subjectId': 'subj1', 'subjectTitle': 'Math'},
            {'subjectId': 'subj2', 'subjectTitle': 'Science'},
          ],
        },
      );
      final plannerService = _FakePlannerService(plan: plan);
      final container = _createContainer(plannerServiceParam: plannerService);
      addTearDown(container.dispose);

      final result = await container.read(dashboardSyllabusProgressProvider('s1').future);
      expect(result.length, 2);
      expect(result[0].subjectId, 'subj1');
      expect(result[0].subjectTitle, 'Math');
      expect(result[1].subjectId, 'subj2');
    });

    test('propagates planner service errors', () async {
      final plannerService = _FakePlannerService(loadExistingPlanThrows: true);
      final container = _createContainer(plannerServiceParam: plannerService);
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardSyllabusProgressProvider('s1').future),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('dashboardSyllabusBreakdownProvider', () {
    PersonalLearningPlan planWithGoals() => PersonalLearningPlan(
          studentId: 's1',
          generatedAt: DateTime.now(),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              {'subjectId': 'subj1', 'subjectTitle': 'Math'},
              {'subjectId': 'subj2', 'subjectTitle': 'Science'},
            ],
          },
        );

    test('returns empty list when plan is null', () async {
      final container = _createContainer(
        plannerServiceParam: _FakePlannerService(plan: null),
      );
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardSyllabusBreakdownProvider('s1').future);
      expect(result, isEmpty);
    });

    test('derives per-syllabus stats scoped to each goal subject', () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            accuracy: 0.9,
            totalAttempts: 100,
            correctAttempts: 90,
            masteryLevel: MasteryLevel.proficient,
          ),
          MasteryState(
            studentId: 's1',
            topicId: 't2',
            lastAttempt: now,
            lastUpdated: now,
            totalAttempts: 1,
          ),
          MasteryState(
            studentId: 's1',
            topicId: 't3',
            lastAttempt: now,
            lastUpdated: now,
            accuracy: 0.8,
          ),
        ],
      );
      final topicRepo = _FakeTopicRepo(topics: [
        Topic(id: 't1', subjectId: 'subj1', title: 'A', description: '', syllabusText: ''),
        Topic(id: 't2', subjectId: 'subj1', title: 'B', description: '', syllabusText: ''),
        Topic(id: 't3', subjectId: 'subj2', title: 'C', description: '', syllabusText: ''),
      ]);
      final sessionRepo = _FakeSessionRepo(sessions: [
        Session(
          id: 's1',
          studentId: 's1',
          type: SessionType.practice,
          startTime: now,
          actualDurationMs: 7200000,
          completed: true,
          subjectId: 'subj1',
        ),
        Session(
          id: 's2',
          studentId: 's1',
          type: SessionType.practice,
          startTime: now,
          actualDurationMs: 3600000,
          completed: true,
          subjectId: 'subj2',
        ),
      ]);
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
        sessionRepo: sessionRepo,
        plannerServiceParam: _FakePlannerService(plan: planWithGoals()),
      );
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardSyllabusBreakdownProvider('s1').future);
      expect(result.length, 2);

      final math = result.firstWhere((b) => b.subjectId == 'subj1');
      expect(math.subjectTitle, 'Math');
      expect(math.totalTopics, 2);
      expect(math.masteredTopics, 1);
      expect(math.weakTopics, 1);
      // 90 of 101 answers, not the mean of 90% and 0% (#1739).
      expect(math.accuracy, closeTo(90 / 101, 0.001));
      expect(math.studyHours, closeTo(2.0, 0.001));
      expect(math.topicIds, containsAll(['t1', 't2']));
      expect(math.weakTopicIds, contains('t2'));

      final science = result.firstWhere((b) => b.subjectId == 'subj2');
      expect(science.totalTopics, 1);
      expect(science.studyHours, closeTo(1.0, 0.001));

      final other = await container.read(dashboardSyllabusBreakdownProvider('s2').future);
      expect(other.map((b) => b.studyHours), [0, 0]);
    });
  });

  group('dashboardChecklistProgressProvider', () {
    test('propagates repository failures instead of a default', () async {
      final subjectRepo = _FakeSubjectRepo(throwOnGetAll: true);
      final sourceRepo = _FakeSourceRepo(throwOnGetByStudent: true);
      final sessionRepo = _FakeSessionRepo(throwOnGetByDate: true);
      final container = _createContainer(
        subjectRepo: subjectRepo,
        sourceRepo: sourceRepo,
        sessionRepo: sessionRepo,
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardChecklistProgressProvider('s1').future),
        throwsA(isA<Exception>()),
      );
    });

    test('tells material without questions from material with some', () async {
      final now = DateTime(2026, 12, 23);
      for (final questions in [
        <Question>[],
        [
          Question(
            id: 'q1', text: 'Q1', type: QuestionType.singleChoice,
            subjectId: 'subj1', topicId: 't1',
            createdAt: now, updatedAt: now,
          ),
        ],
      ]) {
        final container = _createContainer(
          subjectRepo: _FakeSubjectRepo(),
          sourceRepo: _FakeSourceRepo(sources: [
            Source(id: 'src', title: 'Notes', type: SourceType.values.first),
          ]),
          sessionRepo: _FakeSessionRepo(),
          questionRepo: _FakeQuestionRepository(questions: questions),
        );
        addTearDown(container.dispose);

        final result = await container
            .read(dashboardChecklistProgressProvider('s1').future);
        expect(result.hasSources, isTrue);
        expect(result.hasQuestions, questions.isNotEmpty);
      }
    });
  });

  group('dashboard refresh cascade', () {
    test(
        'source count and checklist recompute when dashboardInitProvider is invalidated',
        () async {
      // Pull-to-refresh invalidates dashboardInitProvider; these two providers
      // must depend on it or the sources card and checklist stay stale for the
      // life of the kept-alive dashboard tab.
      final sourceRepo = _FakeSourceRepo();
      final container = _createContainer(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        sessionRepo: _FakeSessionRepo(),
        plannerServiceParam: _FakePlannerService(),
      );
      addTearDown(container.dispose);
      final sourceSub =
          container.listen(dashboardSourceCountProvider('s1'), (_, __) {});
      final checklistSub = container.listen(
          dashboardChecklistProgressProvider('s1'), (_, __) {});
      addTearDown(sourceSub.close);
      addTearDown(checklistSub.close);

      await container.read(dashboardSourceCountProvider('s1').future);
      await container.read(dashboardChecklistProgressProvider('s1').future);
      final callsBeforeRefresh = sourceRepo.calls;
      expect(callsBeforeRefresh, greaterThanOrEqualTo(2));

      container.invalidate(dashboardInitProvider);
      await container.read(dashboardSourceCountProvider('s1').future);
      await container.read(dashboardChecklistProgressProvider('s1').future);

      expect(sourceRepo.calls, callsBeforeRefresh + 2);
    });
  });

  group('dashboard provider singleton wiring', () {
    test(
        'dashboardSourceCountProvider uses the injected sourceRepositoryProvider singleton',
        () async {
      final fakeSourceRepo = _FakeSourceRepo();
      final container = ProviderContainer(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(fakeSourceRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardSourceCountProvider('s1').future);
      expect(result, 0);
      expect(fakeSourceRepo.used, isTrue);
      expect(container.read(sourceRepositoryProvider), same(fakeSourceRepo));
    });

    test(
        'dashboardChecklistProgressProvider uses the injected subject/source/session singletons',
        () async {
      final fakeSourceRepo = _FakeSourceRepo();
      final fakeSubjectRepo = _FakeSubjectRepo(subjects: [
        Subject(id: 'subj-1', name: 'Math', code: 'MATH'),
      ]);
      final fakeSessionRepo = _FakeSessionRepo(sessions: [
        Session(
          id: 's1',
          studentId: 's1',
          type: SessionType.practice,
          startTime: DateTime.now(),
          actualDurationMs: 1000,
          completed: true,
        ),
      ]);
      final container = _createContainer(
        subjectRepo: fakeSubjectRepo,
        sourceRepo: fakeSourceRepo,
        sessionRepo: fakeSessionRepo,
        plannerServiceParam: _FakePlannerService(),
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardChecklistProgressProvider('s1').future);
      expect(result.hasSubjects, isTrue);
      expect(result.hasPracticeSessions, isTrue);
      final other = await container.read(dashboardChecklistProgressProvider('s2').future);
      expect(other.hasSubjects, isTrue);
      expect(other.hasPracticeSessions, isFalse);
      expect(fakeSourceRepo.used, isTrue);
      expect(fakeSubjectRepo.used, isTrue);
      expect(fakeSessionRepo.used, isTrue);
    });

    test(
        'dashboardLastFocusSessionProvider uses the injected focusSessionRepositoryProvider',
        () async {
      final fakeFocusRepo = _FakeFocusSessionRepo();
      final container = ProviderContainer(
        overrides: [
          dashboardInitProvider.overrideWith((ref) => Future.value()),
          focusSessionRepositoryProvider.overrideWith((ref) async => fakeFocusRepo),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardLastFocusSessionProvider('s1').future);
      expect(result, isNull);
      expect(fakeFocusRepo.used, isTrue);
      expect(container.read(focusSessionRepositoryProvider.future), isA<Future<FocusSessionRepository>>());
    });
  });

  group('dashboardDailyTrendProvider', () {
    test('returns list of DailyTrendEntry from tracker', () async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tracker = _FakeProgressTracker(dailyTrend: [
        {
          'date': today.toIso8601String(),
          'attempts': 5,
          'accuracy': 80,
          'focusSeconds': 300,
          'sessions': 2,
          'compositeScore': 0.75,
        },
        {
          'date': today.subtract(const Duration(days: 1)).toIso8601String(),
          'attempts': 0,
          'accuracy': 0,
          'focusSeconds': 0,
          'sessions': 0,
          'compositeScore': 0.0,
        },
      ]);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardDailyTrendProvider('s1').future);
      expect(result.length, 2);
      expect(result[0].attempts, 5);
      expect(result[0].accuracy, 80.0);
      expect(result[0].compositeScore, 0.75);
      expect(result[1].attempts, 0);
      expect(result[1].compositeScore, 0.0);
    });

    test('one malformed row does not wipe the trend (#1733)', () async {
      final container = _createContainer(
        tracker: _FakeProgressTracker(dailyTrend: [
          {'date': '2026-01-14T00:00:00.000', 'attempts': 5},
          {'date': 'not a date', 'attempts': 7},
          {'attempts': 9},
          {'date': '2026-01-15T00:00:00.000', 'attempts': 3},
        ]),
      );
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardDailyTrendProvider('s1').future);
      expect(result.map((e) => e.attempts), [5, 3]);
    });

    test('propagates tracker failure instead of an empty list', () async {
      final tracker = _FakeProgressTracker(throwOnGetDailyTrend: true);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      await expectLater(
        container.read(dashboardDailyTrendProvider('s1').future),
        throwsA(isA<Exception>()),
      );
    });
  });
}
