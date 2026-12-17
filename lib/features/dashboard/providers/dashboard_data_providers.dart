import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/services/remaining_workload_estimator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart'
    show focusSessionRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart' show SyllabusGoal;
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider, activePlanIdProvider;
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/core/providers/service_providers.dart' show learningMethodAnalyticsServiceProvider;

final _dashboardLogger = const Logger('DashboardDataProviders');

/// Unwraps a [Result] for a dashboard provider.
///
/// A failed read must surface as an [AsyncError] (the dashboard renders an
/// error state with retry), never as a healthy empty list: `[]`, `0` or `null`
/// is indistinguishable from "there is no data" (#567).
T _requireData<T>(Result<T> result, String context) {
  if (result.isFailure) {
    _dashboardLogger.w(context, result.error);
    throw StateError(result.error ?? context);
  }
  return result.data as T;
}

final dashboardInitProvider = FutureProvider<void>((ref) async {
  final initSteps = [
    () => ref.watch(masteryGraphServiceProvider).init(),
    () => ref.watch(dashboardInstrumentationServiceProvider).init(),
    () => ref.watch(topicRepositoryProvider).init(),
    () => ref.watch(engagementAdherenceRepoProvider).init(),
    () => ref.watch(engagementNudgeRepoProvider).init(),
  ];
  for (final step in initSteps) {
    try {
      await step().then<void>((_) {}, onError: (e, st) {
        _dashboardLogger.w('Dashboard init step failed; continuing', e, st);
      });
    } catch (e, st) {
      _dashboardLogger.w('Dashboard init step failed; continuing', e, st);
    }
  }
});

final dashboardAllMasteryProvider =
    FutureProvider.family<List<MasteryState>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final result = await masteryService.getAllTopicMastery(studentId);
  return _requireData(result, 'Failed to load dashboard mastery data');
});

final dashboardMasterySnapshotProvider =
    FutureProvider.family<MasterySnapshot?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final result = await masteryService.getMasterySnapshot(studentId);
  if (result.isFailure) {
    _dashboardLogger.w('Failed to load mastery snapshot', result.error);
    throw StateError(result.error ?? 'Failed to load mastery snapshot');
  }
  final snapshot = result.data;
  return snapshot != null ? MasterySnapshot.fromMap(snapshot) : null;
});

final dashboardOverallStatsProvider =
    FutureProvider.family<OverallStats?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
  final result = await tracker.getOverallStats(studentId);
  return result.fold<Future<OverallStats?>>(
    (stats) => Future.value(OverallStats.fromMap(stats)),
    (error) => Future.error(StateError(error)),
  );
});

final dashboardWeeklyTrendProvider =
    FutureProvider.family<List<WeeklyTrendEntry>, String>(
        (ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
  final trendResult = await tracker.getWeeklyTrend(8, studentId: studentId);
  final trend = _requireData(trendResult, 'Failed to get weekly trend');
  return trend.map((m) => WeeklyTrendEntry.fromMap(m)).toList();
});

final dashboardDailyTrendProvider =
    FutureProvider.family<List<DailyTrendEntry>, String>(
        (ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
  final result = await tracker.getDailyTrend(365, studentId: studentId);
  final trend = _requireData(result, 'Failed to get daily trend');
  return trend.map((m) => DailyTrendEntry(
    date: DateTime.parse(m['date'] as String),
    attempts: m['attempts'] as int? ?? 0,
    accuracy: (m['accuracy'] as num?)?.toDouble() ?? 0.0,
    focusSeconds: m['focusSeconds'] as int? ?? 0,
    sessions: m['sessions'] as int? ?? 0,
    compositeScore: (m['compositeScore'] as num?)?.toDouble() ?? 0.0,
  )).toList();
});

final dashboardFocusStatsProvider =
    FutureProvider.family<FocusTodayStats?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final sessionRepo = ref.watch(sessionRepositoryProvider);
  final todayResult = await sessionRepo.getByDate(studentId, DateTime.now());
  final todaySessions = _requireData(todayResult, 'Failed to get focus stats');
  final focusToday = todaySessions.where((s) => s.type == SessionType.focus).toList();
  if (focusToday.isEmpty) return null;
  final totalSeconds = focusToday.fold<int>(0, (sum, s) => sum + s.actualDurationMs) ~/ msPerSecond;
  return FocusTodayStats.fromMap({
    'totalSeconds': totalSeconds,
    'completedSessions': focusToday.where((s) => s.completed).length,
    'totalSessions': focusToday.length,
    'plannedMinutes': focusToday.fold<int>(0, (sum, s) => sum + (s.plannedDurationMinutes ?? 0)),
  });
});

final dashboardAdherenceDataProvider =
    FutureProvider.family<AdherenceData, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final adherenceRepo = ref.watch(engagementAdherenceRepoProvider);
  final avgResult = await adherenceRepo.getAverageAdherence(studentId);
  final averageAdherence =
      _requireData(avgResult, 'Failed to get average adherence');
  final weeklyResult = await adherenceRepo.getWeekly(studentId);
  final weeklyRecords =
      _requireData(weeklyResult, 'Failed to get weekly adherence');
  final weeklyAdherence = weeklyRecords.isEmpty
      ? 0.0
      : weeklyRecords.fold<double>(0.0, (sum, r) => sum + r.adherenceScore) /
          weeklyRecords.length;
  return AdherenceData(
    averageAdherence: averageAdherence,
    weeklyAdherence: weeklyAdherence,
  );
});

final dashboardTopicNamesProvider =
    FutureProvider.family<Map<String, String>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final topicRepo = ref.watch(topicRepositoryProvider);
  final allMastery = await ref.watch(dashboardAllMasteryProvider(studentId).future);
  final allTopicsResult = await topicRepo.getAll();
  final allTopics = _requireData(allTopicsResult, 'Failed to get topic names');
  final topicMap = <String, String>{};
  for (final topic in allTopics) {
    topicMap[topic.id] = topic.title;
  }
  for (final state in allMastery) {
    topicMap.putIfAbsent(state.topicId, () => state.topicId);
  }
  return topicMap;
});

final dashboardBadgesProvider =
    FutureProvider.family<List<BadgeDisplay>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
  final badgesResult = await tracker.getBadges(studentId);
  final badges = _requireData(badgesResult, 'Failed to get badges');
  return badges.map((b) {
    return BadgeDisplay(
        id: b['id'] as String?,
      name: (b['name'] as String?) ?? '',
      description: (b['description'] as String?) ?? '',
      category: (b['category'] as String?) ?? 'general',
    );
  }).toList();
});

final dashboardWorkloadProvider =
    FutureProvider.family<SubjectWorkload?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final allMastery =
      await ref.watch(dashboardAllMasteryProvider(studentId).future);
  final topicNames =
      await ref.watch(dashboardTopicNamesProvider(studentId).future);
  final questionRepo = ref.watch(questionRepositoryProvider);

  final allQuestionsResult = await questionRepo.getAll();
  final allQuestions =
      _requireData(allQuestionsResult, 'Failed to estimate workload');
  final questionsPerTopic = <String, int>{};
  for (final q in allQuestions) {
    questionsPerTopic[q.topicId] =
        (questionsPerTopic[q.topicId] ?? 0) + 1;
  }

  final topicMasteryLevels = <String, double>{};
  for (final state in allMastery) {
    topicMasteryLevels[state.topicId] = state.accuracy;
  }

  final estimator = RemainingWorkloadEstimator();
  return estimator.estimateSubjectWorkload(
    subjectId: 'all',
    subjectTitle: 'all',
    topicTitles: topicNames,
    questionsPerTopic: questionsPerTopic,
    topicMasteryLevels: topicMasteryLevels,
  );
});

final dashboardDueReviewsProvider =
    FutureProvider.family<DueReviewsData?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final subjectRepo = ref.watch(subjectRepositoryProvider);
  final srService = ref.watch(spacedRepetitionServiceProvider);
  final subjectsResult = await subjectRepo.getAll();
  final subjects = _requireData(subjectsResult, 'Failed to load due reviews');

  int totalDue = 0;
  final breakdown = <SubjectDueCount>[];
  final dueCounts = <String, int>{};
  for (final subject in subjects) {
    final result = await srService.getSubjectDueCount(subject.id);
    dueCounts[subject.id] =
        _requireData(result, 'Failed to load due reviews');
  }
  for (final subject in subjects) {
    final count = dueCounts[subject.id] ?? 0;
    totalDue += count;
    breakdown.add(SubjectDueCount(
      subjectId: subject.id,
      subjectName: subject.name,
      dueCount: count,
    ));
  }

  return DueReviewsData(totalDue: totalDue, subjectBreakdown: breakdown);
});

final dashboardSourceCountProvider = FutureProvider.family<int, String>((ref, studentId) async {
  final repo = ref.watch(sourceRepositoryProvider);
  final sourcesResult = await repo.getByStudent(studentId);
  final sources = _requireData(sourcesResult, 'Failed to get source count');
  return sources.length;
});

final dashboardSyllabusProgressProvider =
    FutureProvider.family<List<SyllabusGoal>, String>((ref, studentId) async {
  ref.watch(activePlanIdProvider);
  final plannerService = ref.watch(plannerServiceProvider);
  final planResult = await plannerService.loadExistingPlan();
  final plan = _requireData(planResult, 'Failed to load syllabus progress');
  if (plan == null) return [];
  return plan.syllabusGoals;
});

final dashboardChecklistProgressProvider = FutureProvider.family<ChecklistProgress, String>((ref, studentId) async {
  final subjectRepo = ref.watch(subjectRepositoryProvider);
  final subjectsResult = await subjectRepo.getAll();
  final hasSubjects =
      _requireData(subjectsResult, 'Failed to get checklist progress').isNotEmpty;

  final sourceRepo = ref.watch(sourceRepositoryProvider);
  final sourcesResult = await sourceRepo.getByStudent(studentId);
  final hasSources =
      _requireData(sourcesResult, 'Failed to get checklist progress').isNotEmpty;

  final sessionRepo = ref.watch(sessionRepositoryProvider);
  final allSessionsResult = await sessionRepo.getAll();
  final sessions =
      _requireData(allSessionsResult, 'Failed to get checklist progress');
  final hasPracticeSessions = sessions.any((s) => s.type == SessionType.practice);

  final plannerService = ref.watch(plannerServiceProvider);
  final lessonsResult = await plannerService.getScheduledLessons();
  final lessons =
      _requireData(lessonsResult, 'Failed to get checklist progress');
  final hasScheduledLessons = lessons.isNotEmpty;

  return ChecklistProgress(
    hasSubjects: hasSubjects,
    hasSources: hasSources,
    hasPracticeSessions: hasPracticeSessions,
    hasScheduledLessons: hasScheduledLessons,
  );
});

final dashboardLastFocusSessionProvider =
    FutureProvider.family<FocusSession?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final repo = await ref.watch(focusSessionRepositoryProvider.future);
  final result = await repo.getLatest(studentId);
  if (result.isFailure) {
    _dashboardLogger.w('Failed to load last focus session', result.error);
    throw StateError(result.error ?? 'Failed to load last focus session');
  }
  final latest = result.data!;
  if (latest.isPartial) {
    // The latest session may be among the undecoded records (#2622).
    _dashboardLogger.w(
      'Some focus sessions could not be decoded; the latest focus session '
      'may be missing: ${latest.failedKeys.join(', ')}',
    );
  }
  return latest.data;
});

final dashboardLearningInsightsProvider =
    FutureProvider.family<Map<String, dynamic>?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final analyticsService = ref.watch(learningMethodAnalyticsServiceProvider);
  // `init()` is idempotent, but the provider kicks it off without awaiting;
  // opening the Hive box must finish before the first read or the card
  // silently stays hidden on the first dashboard load after a lesson.
  await analyticsService.init();
  final result = await analyticsService.getLearningInsights(studentId);
  if (result.isFailure) {
    _dashboardLogger.w('Failed to get learning insights', result.error);
    throw StateError(result.error ?? 'Failed to get learning insights');
  }
  return result.data;
});

final dashboardMasteryRemainingLessonsProvider =
    FutureProvider.family<RemainingLessonsEstimate, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final srService = ref.watch(spacedRepetitionServiceProvider);
  final topicRepo = ref.watch(topicRepositoryProvider);

  final masteryResult = await masteryService.getAllTopicMastery(studentId);
  final states = _requireData(
      masteryResult, 'Failed to compute remaining lessons to mastery');

  final dueResult = await srService.getQuestionsDueForReview();
  final dueQuestions = _requireData(
      dueResult, 'Failed to compute remaining lessons to mastery');
  final duePerTopic = <String, int>{};
  for (final question in dueQuestions) {
    duePerTopic[question.topicId] =
        (duePerTopic[question.topicId] ?? 0) + 1;
  }

  final inputs = states
      .map((s) => RemainingLessonsTopicInput.fromMasteryState(
            s,
            dueQuestionCount: duePerTopic[s.topicId] ?? 0,
          ))
      .toList();

  await topicRepo.init();
  final allTopics = await topicRepo.getAll();
  final totalTopics = _requireData(
      allTopics, 'Failed to compute remaining lessons to mastery')
      .length;

  final estimateResult = MasteryRemainingLessonsEstimator.estimateForSubject(
    inputs,
    syllabusTopicCount: totalTopics,
  );
  return _requireData(
      estimateResult, 'Failed to compute remaining lessons to mastery');
});

/// Holds the currently selected syllabus (subject id) used to scope the
/// dashboard. `null` means "all syllabi" (aggregate view).
final dashboardSelectedSyllabusProvider = StateProvider<String?>((ref) => null);

/// Returns per-syllabus progress/stats derived from the active learning plan's
/// `SyllabusGoal[]`. For each goal it computes completion %, accuracy, weak
/// topics, and study time scoped to that syllabus' subject.
final dashboardSyllabusBreakdownProvider =
    FutureProvider.family<List<SyllabusBreakdown>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  ref.watch(activePlanIdProvider);
  final plannerService = ref.watch(plannerServiceProvider);
  final planResult = await plannerService.loadExistingPlan();
  final plan = _requireData(planResult, 'Failed to load syllabus breakdown');
  if (plan == null) return [];
  final goals = plan.syllabusGoals;
  if (goals.isEmpty) return [];

  final masteryService = ref.watch(masteryGraphServiceProvider);
  final topicRepo = ref.watch(topicRepositoryProvider);
  final sessionRepo = ref.watch(sessionRepositoryProvider);

  final masteryResult = await masteryService.getAllTopicMastery(studentId);
  final allMastery = _requireData(masteryResult, 'Failed to load syllabus breakdown');

  final sessionsResult = await sessionRepo.getAll();
  final allSessions = _requireData(sessionsResult, 'Failed to load syllabus breakdown');

  final breakdowns = <SyllabusBreakdown>[];
  for (final goal in goals) {
    final topicsResult = await topicRepo.getBySubject(goal.subjectId);
    final topics = _requireData(topicsResult, 'Failed to load syllabus breakdown');
    final topicIds = topics.map((t) => t.id).toSet();
    final syllabusMastery =
        allMastery.where((m) => topicIds.contains(m.topicId)).toList();

    final totalTopics = topicIds.length;
    final masteredTopics = syllabusMastery
        .where((m) => m.masteryLevel.index >= MasteryLevel.proficient.index)
        .length;
    final weakMastery = syllabusMastery.where((m) => m.accuracy < 0.6).toList();
    final weakTopics = weakMastery.length;
    final weakTopicIds = weakMastery.map((m) => m.topicId).toList();
    final accuracy = syllabusMastery.isNotEmpty
        ? syllabusMastery.fold<double>(0.0, (sum, m) => sum + m.accuracy) /
            syllabusMastery.length
        : 0.0;
    final completionPercent = totalTopics > 0 ? masteredTopics / totalTopics : 0.0;
    final studyMs = allSessions
        .where((s) => s.subjectId == goal.subjectId)
        .fold<int>(0, (sum, s) => sum + s.actualDurationMs);

    breakdowns.add(SyllabusBreakdown(
      subjectId: goal.subjectId,
      subjectTitle: goal.subjectTitle,
      completionPercent: completionPercent,
      accuracy: accuracy,
      totalTopics: totalTopics,
      masteredTopics: masteredTopics,
      weakTopics: weakTopics,
      studyHours: studyMs / 3600000,
      topicIds: topicIds.toList(),
      weakTopicIds: weakTopicIds,
    ));
  }
  return breakdowns;
});

