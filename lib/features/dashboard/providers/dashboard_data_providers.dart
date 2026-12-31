import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/services/lesson_pace_estimator.dart';
import 'package:studyking/core/services/remaining_workload_estimator.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart'
    show focusSessionRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show attemptRepositoryProvider, masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart' show SyllabusGoal;
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider, activePlanIdProvider, clockProvider;
import 'package:studyking/features/planner/providers/day_boundary_providers.dart' show dayBoundaryProvider;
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
    throw ResultReadError(result.error ?? context,
        errorKind: result.errorKind);
  }
  return result.data as T;
}

/// Root of every dashboard read: the cards await it, so refreshing it
/// refreshes them. It follows the calendar day as well, or "today", "this
/// week" and what is due would stay at the day the dashboard was opened (#2294).
final dashboardInitProvider = FutureProvider<void>((ref) async {
  ref.watch(dayBoundaryProvider);

  Future<void> runResultStep(
    String name,
    Future<Result<void>> Function() step,
  ) async {
    final result = await step();
    if (result.isFailure) {
      throw ResultReadError(
        'Dashboard init step $name failed: ${result.error}',
        errorKind: result.errorKind,
      );
    }
  }

  try {
    await runResultStep(
      'masteryGraphService',
      () => ref.watch(masteryGraphServiceProvider).init(),
    );
    await ref.watch(dashboardInstrumentationServiceProvider).init();
    await runResultStep(
      'topicRepository',
      () => ref.watch(topicRepositoryProvider).init(),
    );
    await runResultStep(
      'engagementAdherenceRepo',
      () => ref.watch(engagementAdherenceRepoProvider).init(),
    );
    // The nudge box is optional for the dashboard: log and continue instead
    // of taking the whole init down (regression-covered).
    final nudgeResult = await ref.watch(engagementNudgeRepoProvider).init();
    if (nudgeResult.isFailure) {
      _dashboardLogger.w(
        'Dashboard init step failed; continuing',
        nudgeResult.error,
      );
    }
  } catch (e, st) {
    _dashboardLogger.w('Dashboard init failed; surfacing error state', e, st);
    rethrow;
  }
});

final dashboardAllMasteryProvider =
    FutureProvider.family<List<MasteryState>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final result = await masteryService.getAllTopicMastery(studentId);
  return result.requireData(
    logger: _dashboardLogger,
    context: 'Failed to load dashboard mastery data',
  );
});

/// Derives the mastery snapshot from [dashboardAllMasteryProvider] so every
/// dashboard consumer shares one mastery-box scan (#2306). The aggregation
/// mirrors `MasteryStateRepository.getMasterySnapshot` (shared weak-topic
/// predicate, mastered-level cutoff, last-activity derivation) but reads the
/// already-cached states instead of walking the box again, and pools the
/// accuracy so it agrees with the summary card (#1739).
final dashboardMasterySnapshotProvider =
    FutureProvider.family<MasterySnapshot, String>((ref, studentId) async {
  final states =
      await ref.watch(dashboardAllMasteryProvider(studentId).future);
  return snapshotFromMasteryStates(states);
});

/// Aggregates [states] into a [MasterySnapshot]. Empty input yields an empty
/// snapshot (not null), matching the pre-#2306 behavior where a successful
/// read always produced a snapshot.
MasterySnapshot snapshotFromMasteryStates(List<MasteryState> states) {
  if (states.isEmpty) return const MasterySnapshot();
  var readinessSum = 0.0;
  var urgencySum = 0.0;
  var totalAttempts = 0;
  var masteredTopics = 0;
  var weakTopics = 0;
  DateTime? lastUpdated;
  for (final state in states) {
    readinessSum += state.readinessScore;
    urgencySum += state.reviewUrgency;
    totalAttempts += state.totalAttempts;
    if (state.masteryLevel.index >= MasteryLevel.proficient.index) {
      masteredTopics++;
    }
    if (MasteryStateRepository.isWeakTopic(state)) {
      weakTopics++;
    }
    final stateUpdate =
        state.lastUpdated.isAfter(state.lastAttempt)
            ? state.lastUpdated
            : state.lastAttempt;
    if (lastUpdated == null || stateUpdate.isAfter(lastUpdated)) {
      lastUpdated = stateUpdate;
    }
  }
  final count = states.length;
  return MasterySnapshot(
    totalTopics: count,
    masteredTopics: masteredTopics,
    weakTopics: weakTopics,
    averageAccuracy: MasteryState.pooledAccuracy(states),
    totalAttempts: totalAttempts,
    avgReadiness: readinessSum / count,
    avgReviewUrgency: urgencySum / count,
    lastUpdated: lastUpdated,
  );
}

final dashboardOverallStatsProvider =
    FutureProvider.family<OverallStats?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
  final result = await tracker.getOverallStats(studentId);
  return result.fold<Future<OverallStats?>>(
    (stats) => Future.value(OverallStats.fromMap(stats)),
    (error) => Future.error(
        ResultReadError(error, errorKind: result.errorKind)),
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
  final entries = <DailyTrendEntry>[];
  for (final m in trend) {
    // One unreadable day must not take the other 364 with it (#1733).
    final rawDate = m['date'];
    final date = rawDate is String ? DateTime.tryParse(rawDate) : null;
    if (date == null) {
      _dashboardLogger.w('Skipping daily trend row with an unreadable date');
      continue;
    }
    entries.add(DailyTrendEntry(
      date: date,
      attempts: m['attempts'] as int? ?? 0,
      accuracy: (m['accuracy'] as num?)?.toDouble() ?? 0.0,
      focusSeconds: m['focusSeconds'] as int? ?? 0,
      sessions: m['sessions'] as int? ?? 0,
      compositeScore: (m['compositeScore'] as num?)?.toDouble() ?? 0.0,
    ));
  }
  return entries;
});

final dashboardFocusStatsProvider =
    FutureProvider.family<FocusTodayStats?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final sessionRepo = ref.watch(sessionRepositoryProvider);
  // "Today" must come from the injected clock, and the query must be scoped
  // to this student: the family key is the student identity, never ambient
  // state, or a restored backup/fixed test id leaks focus time across cards.
  final clock = ref.watch(clockProvider);
  final todayResult = await sessionRepo.getByDate(studentId, clock.now());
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

/// Weekly focus time for the dashboard "This week" tile (#375).
///
/// Deliberately separate from [dashboardFocusStatsProvider]: the today card
/// is null when no focus session happened today, but the week tile must still
/// show time from earlier this week. Delegates to the repository so the tile
/// shares the canonical calendar week (Monday to Monday) with the digest,
/// adherence and focus-screen summaries instead of a rolling 7x24h window.
final dashboardWeeklyFocusMsProvider =
    FutureProvider.family<int, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final sessionRepo = ref.watch(sessionRepositoryProvider);
    final result = await sessionRepo.getWeeklyDurationMs(
      studentId: studentId,
      type: SessionType.focus,
    );
    return result.fold<int>(
      (ms) => ms,
      (error) {
        _dashboardLogger.w('Failed to get weekly focus duration', error);
        return 0;
      },
    );
  } catch (e, st) {
    _dashboardLogger.w('Failed to get weekly focus duration', e, st);
    return 0;
  }
});

final dashboardAdherenceDataProvider =
    FutureProvider.family<AdherenceData, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  // Recompute when the active plan switches so the card never blends
  // an abandoned plan's adherence into the active plan's (#1800).
  final activePlanId = ref.watch(activePlanIdProvider);
  try {
    final adherenceRepo = ref.watch(engagementAdherenceRepoProvider);
    // Resolve the persisted active plan when no switch has been
    // published to activePlanIdProvider yet (cold start on dashboard).
    String? planId = activePlanId;
    if (planId == null || planId.isEmpty) {
      try {
        final plannerService = ref.watch(plannerServiceProvider);
        final planResult = await plannerService.loadExistingPlan();
        final loadedId = planResult.data?.planId;
        if (loadedId != null && loadedId.isNotEmpty) planId = loadedId;
      } catch (e) {
        _dashboardLogger.w(
          'Failed to resolve active plan for dashboard adherence',
          e,
        );
      }
    }
    final avgResult = planId != null
        ? await adherenceRepo.getAverageAdherenceForPlan(studentId, planId)
        : await adherenceRepo.getAverageAdherence(studentId);
    if (avgResult.isFailure) {
      throw ResultReadError(
        'Failed to load average adherence: ${avgResult.error}',
        errorKind: avgResult.errorKind,
      );
    }
    final averageAdherence = avgResult.data ?? 0.0;
    final weeklyResult = planId != null
        ? await adherenceRepo.getWeeklyForPlan(studentId, planId)
        : await adherenceRepo.getWeekly(studentId);
    if (weeklyResult.isFailure) {
      throw ResultReadError(
        'Failed to load weekly adherence: ${weeklyResult.error}',
        errorKind: weeklyResult.errorKind,
      );
    }
    // Weight each calendar day once (shared rule
    // PlanAdherenceRepository.meanAdherenceByDay) instead of weighting a day
    // by how many sessions it happened to record.
    final weeklyDayScores =
        PlanAdherenceRepository.meanAdherenceByDay((weeklyResult.data ?? []).where((m) => m.countsTowardAdherence));
    final weeklyAdherence = weeklyDayScores.isEmpty
        ? 0.0
        : weeklyDayScores.values.fold<double>(0.0, (sum, s) => sum + s) /
            weeklyDayScores.length;
    return AdherenceData(
      averageAdherence: averageAdherence,
      weeklyAdherence: weeklyAdherence,
    );
  } catch (e, st) {
    _dashboardLogger.w('Failed to get adherence data', e, st);
    rethrow;
  }
});

final dashboardTopicNamesProvider =
    FutureProvider.family<Map<String, String>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final topicRepo = ref.watch(topicRepositoryProvider);
  final allMastery = await ref.watch(dashboardAllMasteryProvider(studentId).future);
  final allTopics = (await topicRepo.getAll()).requireData(
    logger: _dashboardLogger,
    context: 'Failed to load topic names',
  );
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

  final allQuestions = (await questionRepo.getAll()).requireData(
    logger: _dashboardLogger,
    context: 'Failed to load questions for workload',
  );
  final questionsPerTopic = <String, int>{};
  for (final q in allQuestions) {
    questionsPerTopic[q.topicId] =
        (questionsPerTopic[q.topicId] ?? 0) + 1;
  }

  final topicMasteryLevels = <String, double>{};
  for (final state in allMastery) {
    // The mastery level, not the raw accuracy: two correct answers out of two
    // are not a mastered topic (#1798). Same scale as the estimate of
    // [MasteryRemainingLessonsEstimator] next to it: only expert is finished.
    topicMasteryLevels[state.topicId] = state.masteryLevel.index /
        MasteryRemainingLessonsEstimator.maxMasteryIndex;
  }

  final paces = await ref.watch(dashboardQuestionPaceProvider(studentId).future);
  final estimator = RemainingWorkloadEstimator(
    pace: paces[LessonPaceEstimator.allSubjectsKey] ??
        const QuestionPace.fallback(),
    lessonDurationMinutes: ref.watch(dashboardLessonDurationProvider),
  );
  return estimator.estimateSubjectWorkload(
    subjectId: 'all',
    subjectTitle: 'all',
    topicTitles: topicNames,
    questionsPerTopic: questionsPerTopic,
    topicMasteryLevels: topicMasteryLevels,
  );
});

/// Lesson duration the student asked for (Settings > Session Duration).
final dashboardLessonDurationProvider =
    Provider<int>((ref) => SettingsService.getScheduleDurationMinutes());

/// Observed per-question pace per subject (plus the aggregate under
/// [LessonPaceEstimator.allSubjectsKey]) from the student's real attempts.
/// Read failures fall back to the documented assumption and are logged.
final dashboardQuestionPaceProvider =
    FutureProvider.family<Map<String, QuestionPace>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final attemptRepo = ref.watch(attemptRepositoryProvider);
  final attemptsResult = await attemptRepo.getByStudent(studentId);
  if (attemptsResult.isFailure) {
    _dashboardLogger
        .w('Failed to load attempts for pace estimate: ${attemptsResult.error}');
    return const LessonPaceEstimator().estimatePaces(const []);
  }
  return const LessonPaceEstimator().estimatePaces(attemptsResult.data ?? const []);
});

final dashboardDueReviewsProvider =
    FutureProvider.family<DueReviewsData?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final subjectRepo = ref.watch(subjectRepositoryProvider);
    final srService = ref.watch(spacedRepetitionServiceProvider);
    final subjectsResult = await subjectRepo.getAll();
    if (subjectsResult.isFailure) {
      throw ResultReadError(
        'Failed to load subjects for due reviews: ${subjectsResult.error}',
        errorKind: subjectsResult.errorKind,
      );
    }
    final subjects = subjectsResult.data ?? [];

    int totalDue = 0;
    final breakdown = <SubjectDueCount>[];
    // One pass over the question box for all subjects (#2297).
    final dueCounts = _requireData(
      await srService.getPracticeCountsBySubject([
        for (final subject in subjects) subject.id,
      ]),
      'Failed to load due counts',
    );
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
  } catch (e, st) {
    _dashboardLogger.w('Failed to load due reviews', e, st);
    rethrow;
  }
});

final dashboardSourceCountProvider = FutureProvider.family<int, String>((ref, studentId) async {
  // Pull-to-refresh invalidates dashboardInitProvider; awaiting it here makes
  // the sources card recompute with the refresh instead of keeping the value
  // it loaded first for the life of the kept-alive dashboard tab.
  await ref.watch(dashboardInitProvider.future);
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

/// Whether there is a question at all. What cannot be read is not reported as
/// missing.
Future<bool> _hasQuestions(Ref ref) async {
  try {
    final result = await ref.watch(questionRepositoryProvider).getAll();
    return result.isFailure || (result.data?.isNotEmpty ?? true);
  } catch (e) {
    _dashboardLogger.w('Failed to look for questions', e);
    return true;
  }
}

final dashboardChecklistProgressProvider = FutureProvider.family<ChecklistProgress, String>((ref, studentId) async {
  // Same refresh contract as the sources card: the onboarding checklist must
  // re-read after pull-to-refresh, not stay stale until an app restart.
  await ref.watch(dashboardInitProvider.future);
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
  // Both repositories can contain several students after a restore (#535).
  final hasPracticeSessions = sessions.any(
    (s) => s.studentId == studentId && s.type == SessionType.practice,
  );

  final plannerService = ref.watch(plannerServiceProvider);
  final lessonsResult = await plannerService.getScheduledLessons();
  final lessons =
      _requireData(lessonsResult, 'Failed to get checklist progress');
  final hasScheduledLessons = lessons.any((s) => s.studentId == studentId);

  return ChecklistProgress(
    hasSubjects: hasSubjects,
    hasSources: hasSources,
    hasQuestions: hasSources && await _hasQuestions(ref),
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
    throw ResultReadError(result.error ?? 'Failed to load last focus session',
        errorKind: result.errorKind);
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
    throw ResultReadError(result.error ?? 'Failed to get learning insights',
        errorKind: result.errorKind);
  }
  return result.data;
});

final dashboardMasteryRemainingLessonsProvider =
    FutureProvider.family<RemainingLessonsEstimate, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final srService = ref.watch(spacedRepetitionServiceProvider);

  // Single shared mastery scan (#2306) instead of a second box walk.
  final states =
      await ref.watch(dashboardAllMasteryProvider(studentId).future);

  final dueResult = await srService.getQuestionsDueForReview();
  final dueQuestions = dueResult.requireData(
    logger: _dashboardLogger,
    context: 'Failed to load due questions for remaining lessons',
  );
  final duePerTopic = <String, int>{};
  for (final question in dueQuestions) {
    duePerTopic[question.topicId] =
        (duePerTopic[question.topicId] ?? 0) + 1;
  }

  // Scope syllabus coverage to the student's own plan goals (#2550):
  // counting every topic in the box inflated remaining lessons with
  // unrelated subjects, child/orphan topics and other students' imports.
  // The breakdown provider is the dashboard's single plan-scoped view.
  final breakdown = await ref.watch(
    dashboardSyllabusBreakdownProvider(studentId).future,
  );
  final syllabusTopicIds = <String>{
    for (final syllabus in breakdown) ...syllabus.topicIds,
  };

  final inputs = states
      .where((s) => syllabusTopicIds.contains(s.topicId))
      .map((s) => RemainingLessonsTopicInput.fromMasteryState(
            s,
            dueQuestionCount: duePerTopic[s.topicId] ?? 0,
          ))
      .toList();

  final paces = await ref.watch(dashboardQuestionPaceProvider(studentId).future);
  final estimateResult = MasteryRemainingLessonsEstimator.estimateForSubject(
    inputs,
    syllabusTopicCount: syllabusTopicIds.length,
    lessonDurationMinutes: ref.watch(dashboardLessonDurationProvider),
    pace: paces[LessonPaceEstimator.allSubjectsKey] ??
        const QuestionPace.fallback(),
  );
  return estimateResult.requireData(
    logger: _dashboardLogger,
    context: 'Failed to estimate remaining lessons to mastery',
  );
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

    final topicRepo = ref.watch(topicRepositoryProvider);
    final sessionRepo = ref.watch(sessionRepositoryProvider);

  // Single shared mastery scan (#2306) instead of a third box walk. A failed
  // scan propagates as this provider's error rather than an empty breakdown.
  final allMastery =
      await ref.watch(dashboardAllMasteryProvider(studentId).future);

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
      final accuracy = MasteryState.pooledAccuracy(syllabusMastery);
      final completionPercent = totalTopics > 0 ? masteredTopics / totalTopics : 0.0;
      final studyMs = allSessions
          .where((s) => s.studentId == studentId && s.subjectId == goal.subjectId)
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

