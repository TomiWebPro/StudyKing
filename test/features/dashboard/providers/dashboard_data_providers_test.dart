import 'package:flutter/material.dart';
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
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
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
import 'package:studyking/core/services/remaining_workload_estimator.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart'
    show subjectRepositoryProvider;
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider;
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

class _FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState>? _allMastery;
  final Map<String, dynamic>? _snapshot;
  final bool _failAllMastery;
  final bool _failSnapshot;
  final bool _failInit;
  final bool _throwOnGetAllMastery;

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
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async => Result.success([]);
}

class _FakeProgressTracker extends StudyProgressTracker {
  final Map<String, dynamic>? _overallStats;
  final List<Map<String, dynamic>> _weeklyTrend;
  final List<Map<String, dynamic>> _dailyTrend;
  final List<Map<String, dynamic>> _badges;
  final bool failStats;
  final bool _failGetBadges;
  final bool _failWeeklyTrend;
  final bool _failDailyTrend;
  final bool _throwOnGetDailyTrend;

  _FakeProgressTracker({
    Map<String, dynamic>? overallStats,
    List<Map<String, dynamic>> weeklyTrend = const [],
    List<Map<String, dynamic>> dailyTrend = const [],
    List<Map<String, dynamic>> badges = const [],
    this.failStats = false,
    bool failGetBadges = false,
    bool failWeeklyTrend = false,
    bool failDailyTrend = false,
    bool throwOnGetDailyTrend = false,
  })  : _overallStats = overallStats,
        _weeklyTrend = weeklyTrend,
        _dailyTrend = dailyTrend,
        _badges = badges,
        _failGetBadges = failGetBadges,
        _failWeeklyTrend = failWeeklyTrend,
        _failDailyTrend = failDailyTrend,
        _throwOnGetDailyTrend = throwOnGetDailyTrend,
        super(attemptRepo: _FakeAttemptRepo(), l10n: lookupAppLocalizations(const Locale('en')));

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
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
    if (_failWeeklyTrend) return Result.failure('weekly trend unavailable');
    return Result.success(_weeklyTrend);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getDailyTrend(int days,
      {String? studentId, DateTime? now}) async {
    if (_throwOnGetDailyTrend) throw Exception('getDailyTrend error');
    if (_failDailyTrend) return Result.failure('daily trend unavailable');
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
  final bool _failGetAll;

  _FakeTopicRepo({List<Topic> topics = const [], bool failGetAll = false})
      : _topics = topics,
        _failGetAll = failGetAll;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async {
    if (_failGetAll) return Result.failure('topics unavailable');
    return Result.success(_topics);
  }

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(_topics.where((t) => t.subjectId == subjectId).toList());
}

class _FakePlanAdherenceRepo extends PlanAdherenceRepository {
  final double _avgAdherence;
  final List<PlanAdherenceModel> _weeklyRecords;

  _FakePlanAdherenceRepo({
    double avgAdherence = 0.0,
    List<PlanAdherenceModel> weeklyRecords = const [],
  })  : _avgAdherence = avgAdherence,
        _weeklyRecords = weeklyRecords;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async => Result.success(_avgAdherence);

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async =>
      Result.success(_weeklyRecords);
}

class _FakeSessionRepo extends SessionRepository {
  final List<Session> _sessions;
  final bool _throwOnGetByDate;
  final bool _failGetByDate;
  bool used = false;

  _FakeSessionRepo({
    List<Session> sessions = const [],
    bool throwOnGetByDate = false,
    bool failGetByDate = false,
  })  : _sessions = sessions,
        _throwOnGetByDate = throwOnGetByDate,
        _failGetByDate = failGetByDate;

  @override
  Future<Result<List<Session>>> getByDate(DateTime date) async {
    if (_throwOnGetByDate) throw Exception('getByDate error');
    if (_failGetByDate) return Result.failure('sessions unavailable');
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    return Result.success(_sessions.where((s) =>
        s.startTime.isAfter(start.subtract(const Duration(seconds: 1))) &&
        s.startTime.isBefore(end)).toList());
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    used = true;
    return Result.success(_sessions);
  }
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
      if (plannerServiceParam != null)
        plannerServiceProvider.overrideWithValue(plannerServiceParam),
      if (learningAnalytics != null)
        learningMethodAnalyticsServiceProvider
            .overrideWithValue(learningAnalytics),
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
  final bool _failDueCount;

  _FakeSpacedRepetitionService(this._dueCounts, {bool failDueCount = false})
      : _failDueCount = failDueCount,
        super(
          questionRepo: QuestionRepository(),
          attemptRepo: _FakeAttemptRepo(),
          srEngine: _FakeSpacedRepetitionEngine(),
        );

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    if (_failDueCount) return Result.failure('due count unavailable');
    return Result.success(_dueCounts[subjectId] ?? 0);
  }

  Future<Result<Map<String, int>>> getDueCountsBySubject() async {
    return Result.success(Map<String, int>.from(_dueCounts));
  }
}

class _FakeSubjectRepo extends SubjectRepository {
  final List<Subject> _subjects;
  final bool _throwOnGetAll;
  bool used = false;

  _FakeSubjectRepo({List<Subject> subjects = const [], bool throwOnGetAll = false})
      : _subjects = subjects,
        _throwOnGetAll = throwOnGetAll;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async {
    used = true;
    if (_throwOnGetAll) throw Exception('getAll error');
    return Result.success(_subjects);
  }
}

class _FakeSpacedRepetitionEngine extends SpacedRepetitionEngine {
  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
  }) {
    return SM2Result(
      nextReview: DateTime.now(),
      updatedData: currentData ?? const QuestionSRData(),
    );
  }
}

class _FakeSourceRepo extends SourceRepository {
  final bool _throwOnGetByStudent;
  bool used = false;

  _FakeSourceRepo({bool throwOnGetByStudent = false})
      : _throwOnGetByStudent = throwOnGetByStudent;

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    used = true;
    if (_throwOnGetByStudent) throw Exception('getByStudent error');
    return Result.success([]);
  }
}

class _FakeNudgeRepo extends EngagementNudgeRepository {
  @override
  Future<void> init() async => Future.value();
}

class _FakeFocusSessionRepo extends FocusSessionRepository {
  bool used = false;
  final bool failGetLatest;

  _FakeFocusSessionRepo({this.failGetLatest = false});

  @override
  Future<Result<FocusSession?>> getLatest(String studentId) async {
    used = true;
    if (failGetLatest) return Result.failure('focus session unavailable');
    return Result.success(null);
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions;
  final bool _failGetAll;

  _FakeQuestionRepository({List<Question> questions = const [], bool failGetAll = false})
      : _questions = questions,
        _failGetAll = failGetAll;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async {
    if (_failGetAll) return Result.failure('questions unavailable');
    return Result.success(_questions);
  }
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

    test('surfaces failure as async error when getAllTopicMastery fails', () async {
      final masteryService = _FakeMasteryGraphService(failAllMastery: true);
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final provider = dashboardAllMasteryProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });
  });

  group('dashboardMasterySnapshotProvider', () {
    test('returns MasterySnapshot on success', () async {
      final masteryService = _FakeMasteryGraphService(
        snapshot: {
          'totalTopics': 5,
          'masteredTopics': 2,
          'weakTopics': 1,
          'averageAccuracy': 0.8,
          'avgReadiness': 0.7,
        },
      );
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final result = await container.read(dashboardMasterySnapshotProvider('s1').future);
      expect(result, isA<MasterySnapshot>());
      expect(result!.totalTopics, 5);
      expect(result.masteredTopics, 2);
    });

    test('surfaces failure as async error when getMasterySnapshot fails', () async {
      final masteryService = _FakeMasteryGraphService(failSnapshot: true);
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final provider = dashboardMasterySnapshotProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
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

    test('surfaces failure as async error when insights cannot be read',
        () async {
      final analytics = _FakeLearningMethodAnalyticsService()
        ..failInsights = true;
      final container = _createContainer(learningAnalytics: analytics);
      addTearDown(container.dispose);

      final provider = dashboardLearningInsightsProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(analytics.initCalls, greaterThan(0));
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

    test('surfaces failure as async error instead of empty trend', () async {
      final container = _createContainer(
        tracker: _FakeProgressTracker(failWeeklyTrend: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardWeeklyTrendProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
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

    test('surfaces session repository throw as async error', () async {
      final sessionRepo = _FakeSessionRepo(throwOnGetByDate: true);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final provider = dashboardFocusStatsProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('surfaces failed getByDate as async error, not null stats', () async {
      final sessionRepo = _FakeSessionRepo(failGetByDate: true);
      final container = _createContainer(sessionRepo: sessionRepo);
      addTearDown(container.dispose);

      final provider = dashboardFocusStatsProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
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

  group('dashboardInitProvider', () {
    test('degrades gracefully when a service init fails', () async {
      final masteryService = _FakeMasteryGraphService(
        failInit: true,
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            accuracy: 0.8,
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
          ),
        ],
      );
      final container = _createContainer(
        masteryService: masteryService,
        nudgeRepo: _FakeNudgeRepo(),
        stubDashboardInit: false,
      );
      addTearDown(container.dispose);

      // The dashboard must not crash if one init step fails; the future
      // should complete and remain usable.
      await container.read(dashboardInitProvider.future);
      expect(container.read(dashboardInitProvider).hasError, isFalse);

      // Downstream providers still function using their injected services.
      final mastery =
          await container.read(dashboardAllMasteryProvider('s1').future);
      expect(mastery, isNotEmpty);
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

    test('weeklyAdherence is 0 when no weekly records', () async {
      final adherenceRepo = _FakePlanAdherenceRepo(
        avgAdherence: 0.5,
        weeklyRecords: [],
      );
      final container = _createContainer(adherenceRepo: adherenceRepo);
      addTearDown(container.dispose);

      final result = await container.read(dashboardAdherenceDataProvider('s1').future);
      expect(result.averageAdherence, 0.5);
      expect(result.weeklyAdherence, 0.0);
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

    test('surfaces topic repo failure as async error instead of empty map', () async {
      final container = _createContainer(
        masteryService: _FakeMasteryGraphService(allMastery: []),
        topicRepo: _FakeTopicRepo(failGetAll: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardTopicNamesProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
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

    test('surfaces tracker failure as async error instead of empty badges', () async {
      final tracker = _FakeProgressTracker(failGetBadges: true);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final provider = dashboardBadgesProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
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

    test('surfaces subject repo failure as async error', () async {
      final container = _createContainer(
        srService: _FakeSpacedRepetitionService({}),
        subjectRepo: _FakeSubjectRepo(throwOnGetAll: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardDueReviewsProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test('surfaces due-count failure as async error instead of zero', () async {
      final container = _createContainer(
        srService: _FakeSpacedRepetitionService({'subj-1': 5}, failDueCount: true),
        subjectRepo: _FakeSubjectRepo(subjects: [
          Subject(id: 'subj-1', name: 'Mathematics', code: 'MATH'),
        ]),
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

    test('surfaces mastery failure as async error instead of null', () async {
      final masteryService = _FakeMasteryGraphService(throwOnGetAllMastery: true);
      final container = _createContainer(masteryService: masteryService);
      addTearDown(container.dispose);

      final provider = dashboardWorkloadProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test('surfaces question repo failure as async error', () async {
      final container = _createContainer(
        masteryService: _FakeMasteryGraphService(allMastery: []),
        topicRepo: _FakeTopicRepo(topics: []),
        questionRepo: _FakeQuestionRepository(failGetAll: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardWorkloadProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test(
        'novice topic with 2/2 correct is not fully mastered (#1798)',
        () async {
      final now = DateTime.now();
      final masteryService = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            // Raw accuracy is 1.0 after two correct answers, but the
            // canonical mastery level is still novice.
            accuracy: 1.0,
            totalAttempts: 2,
            correctAttempts: 2,
            masteryLevel: MasteryLevel.novice,
            lastAttempt: now,
            lastUpdated: now,
          ),
        ],
      );
      final topicRepo = _FakeTopicRepo(topics: [
        Topic(id: 't1', subjectId: 'subj1', title: 'Topic 1', description: '', syllabusText: ''),
      ]);
      final questionRepo = _FakeQuestionRepository(
        questions: List.generate(
          100,
          (i) => Question(
            id: 'q$i',
            text: 'Q$i',
            type: QuestionType.singleChoice,
            subjectId: 'subj1',
            topicId: 't1',
            createdAt: now,
            updatedAt: now,
          ),
        ),
      );
      final container = _createContainer(
        masteryService: masteryService,
        topicRepo: topicRepo,
        questionRepo: questionRepo,
      );
      addTearDown(container.dispose);

      final result = await container.read(dashboardWorkloadProvider('s1').future);
      expect(result, isNotNull);
      final topic = result!.topicWorkloads.singleWhere((w) => w.topicId == 't1');
      // Novice maps to mastery level 0.0, so nothing counts as mastered
      // and the full 100 questions remain as lessons.
      expect(topic.masteredQuestions, 0);
      expect(topic.masteryLevel, 0.0);
      expect(topic.estimatedLessonsRemaining, greaterThan(0));
      expect(result.estimatedLessonsRemaining, greaterThan(0));
    });
  });

  group('dashboardSourceCountProvider', () {
    test('surfaces source failure as async error instead of zero count', () async {
      final sourceRepo = _FakeSourceRepo(throwOnGetByStudent: true);
      final container = _createContainer(sourceRepo: sourceRepo);
      addTearDown(container.dispose);

      final provider = dashboardSourceCountProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
      expect(sourceRepo.used, isTrue);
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

    test('surfaces planner failure as async error instead of empty list', () async {
      final plannerService = _FakePlannerService(loadExistingPlanThrows: true);
      final container = _createContainer(plannerServiceParam: plannerService);
      addTearDown(container.dispose);

      final provider = dashboardSyllabusProgressProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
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
            accuracy: 0.5,
            totalAttempts: 10,
            correctAttempts: 5,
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
      // Pooled attempt rate 95/110, not the unweighted mean (0.9+0.5)/2=0.7.
      expect(math.accuracy, closeTo(95 / 110, 0.001));
      expect(math.studyHours, closeTo(2.0, 0.001));
      expect(math.topicIds, containsAll(['t1', 't2']));
      expect(math.weakTopicIds, contains('t2'));

      final science = result.firstWhere((b) => b.subjectId == 'subj2');
      expect(science.totalTopics, 1);
      // t3 has accuracy 0.8 but zero attempts, so the pooled rate is 0.
      expect(science.accuracy, 0.0);
      expect(science.studyHours, closeTo(1.0, 0.001));
    });
  });

  group('dashboardChecklistProgressProvider', () {
    test('surfaces repository failure as async error instead of defaults', () async {
      final subjectRepo = _FakeSubjectRepo(throwOnGetAll: true);
      final sourceRepo = _FakeSourceRepo(throwOnGetByStudent: true);
      final sessionRepo = _FakeSessionRepo(throwOnGetByDate: true);
      final container = _createContainer(
        subjectRepo: subjectRepo,
        sourceRepo: sourceRepo,
        sessionRepo: sessionRepo,
      );
      addTearDown(container.dispose);

      final provider = dashboardChecklistProgressProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
    });

    test('completed scheduled lesson keeps step 4 checked (#1737)', () async {
      final now = DateTime.now();
      // The scheduled lesson was completed: getScheduledLessons (pending
      // only) is empty, but the completed tutoring session with a planned
      // duration remains in the session store.
      final sessionRepo = _FakeSessionRepo(sessions: [
        Session(
          id: 'lesson-1',
          studentId: 's1',
          type: SessionType.tutoring,
          startTime: now.subtract(const Duration(hours: 1)),
          actualDurationMs: 1800000,
          completed: true,
          plannedDurationMinutes: 30,
        ),
      ]);
      final container = _createContainer(
        subjectRepo: _FakeSubjectRepo(subjects: []),
        sourceRepo: _FakeSourceRepo(),
        sessionRepo: sessionRepo,
        plannerServiceParam: _FakePlannerService(scheduledLessons: []),
      );
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardChecklistProgressProvider('s1').future);
      expect(result.hasScheduledLessons, isTrue);
      expect(sessionRepo.used, isTrue);
    });

    test('new student without sessions has step 4 unchecked', () async {
      final container = _createContainer(
        subjectRepo: _FakeSubjectRepo(subjects: []),
        sourceRepo: _FakeSourceRepo(),
        sessionRepo: _FakeSessionRepo(sessions: []),
        plannerServiceParam: _FakePlannerService(scheduledLessons: []),
      );
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardChecklistProgressProvider('s1').future);
      expect(result.hasScheduledLessons, isFalse);
      expect(result.hasSubjects, isFalse);
      expect(result.isEmpty, isTrue);
    });

    test('pending scheduled lesson checks step 4', () async {
      final now = DateTime.now();
      final container = _createContainer(
        subjectRepo: _FakeSubjectRepo(subjects: []),
        sourceRepo: _FakeSourceRepo(),
        sessionRepo: _FakeSessionRepo(sessions: []),
        plannerServiceParam: _FakePlannerService(scheduledLessons: [
          Session(
            id: 'lesson-pending',
            studentId: 's1',
            type: SessionType.tutoring,
            startTime: now.add(const Duration(days: 1)),
            plannedDurationMinutes: 30,
          ),
        ]),
      );
      addTearDown(container.dispose);

      final result =
          await container.read(dashboardChecklistProgressProvider('s1').future);
      expect(result.hasScheduledLessons, isTrue);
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

    test('dashboardLastFocusSessionProvider surfaces repo failure as async error',
        () async {
      final fakeFocusRepo = _FakeFocusSessionRepo(failGetLatest: true);
      final container = ProviderContainer(
        overrides: [
          dashboardInitProvider.overrideWith((ref) => Future.value()),
          focusSessionRepositoryProvider.overrideWith((ref) async => fakeFocusRepo),
        ],
      );
      addTearDown(container.dispose);

      final provider = dashboardLastFocusSessionProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
      expect(fakeFocusRepo.used, isTrue);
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

    test('surfaces tracker throw as async error instead of empty trend', () async {
      final tracker = _FakeProgressTracker(throwOnGetDailyTrend: true);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final provider = dashboardDailyTrendProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test('surfaces failed daily trend read as async error', () async {
      final container = _createContainer(
        tracker: _FakeProgressTracker(failDailyTrend: true),
      );
      addTearDown(container.dispose);

      final provider = dashboardDailyTrendProvider('s1');
      await expectLater(container.read(provider.future), throwsStateError);
      expect(container.read(provider).hasError, isTrue);
    });

    test('one malformed record does not wipe the whole trend', () async {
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
        {'date': 'not-a-date', 'attempts': 9},
        {'attempts': 3},
        {'date': 42, 'attempts': 1},
        {
          'date': today.subtract(const Duration(days: 1)).toIso8601String(),
          'attempts': 'bad',
          'accuracy': null,
        },
      ]);
      final container = _createContainer(tracker: tracker);
      addTearDown(container.dispose);

      final result = await container.read(dashboardDailyTrendProvider('s1').future);
      expect(result.length, 2);
      expect(result[0].attempts, 5);
      // Non-numeric fields degrade to 0 on the surviving row.
      expect(result[1].attempts, 0);
      expect(result[1].accuracy, 0.0);
    });
  });
}
