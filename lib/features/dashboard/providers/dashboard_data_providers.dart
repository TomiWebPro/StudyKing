import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/services/remaining_workload_estimator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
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
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/providers/service_providers.dart' show learningMethodAnalyticsServiceProvider;

final _dashboardLogger = const Logger('DashboardDataProviders');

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
  if (result.isFailure) {
    _dashboardLogger.w('Failed to load dashboard mastery data: ${result.error}');
    throw StateError(result.error ?? 'Failed to load dashboard mastery data');
  }
  return result.data ?? [];
});

final dashboardMasterySnapshotProvider =
    FutureProvider.family<MasterySnapshot?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final result = await masteryService.getMasterySnapshot(studentId);
  if (result.isFailure) {
    _dashboardLogger.w('Failed to load mastery snapshot: ${result.error}');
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
  try {
    final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
    final trendResult = await tracker.getWeeklyTrend(8, studentId: studentId);
    if (trendResult.isFailure) {
      _dashboardLogger.w('Failed to get weekly trend: ${trendResult.error}');
      throw StateError(trendResult.error ?? 'Failed to get weekly trend');
    }
    final trend = trendResult.data ?? [];
    return trend.map((m) => WeeklyTrendEntry.fromMap(m)).toList();
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get weekly trend', e, st);
    throw StateError('Failed to get weekly trend: $e');
  }
});

final dashboardDailyTrendProvider =
    FutureProvider.family<List<DailyTrendEntry>, String>(
        (ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
    final result = await tracker.getDailyTrend(365, studentId: studentId);
    if (result.isFailure) {
      _dashboardLogger.w('Failed to get daily trend: ${result.error}');
      throw StateError(result.error ?? 'Failed to get daily trend');
    }
    final trend = result.data ?? [];
    int asInt(Object? value) => value is num ? value.toInt() : 0;
    double asDouble(Object? value) => value is num ? value.toDouble() : 0.0;
    final entries = <DailyTrendEntry>[];
    var skipped = 0;
    for (final m in trend) {
      final rawDate = m['date'];
      final date = rawDate is String ? DateTime.tryParse(rawDate) : null;
      if (date == null) {
        // Skip a single malformed row instead of wiping the whole trend.
        skipped++;
        continue;
      }
      entries.add(DailyTrendEntry(
        date: date,
        attempts: asInt(m['attempts']),
        accuracy: asDouble(m['accuracy']),
        focusSeconds: asInt(m['focusSeconds']),
        sessions: asInt(m['sessions']),
        compositeScore: asDouble(m['compositeScore']),
      ));
    }
    if (skipped > 0) {
      _dashboardLogger.w('Skipped $skipped malformed daily trend record(s)');
    }
    return entries;
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get daily trend', e, st);
    throw StateError('Failed to get daily trend: $e');
  }
});

final dashboardFocusStatsProvider =
    FutureProvider.family<FocusTodayStats?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final sessionRepo = ref.watch(sessionRepositoryProvider);
    final todayResult = await sessionRepo.getByDate(DateTime.now());
    if (todayResult.isFailure) {
      _dashboardLogger.w('Failed to get focus stats: ${todayResult.error}');
      throw StateError(todayResult.error ?? 'Failed to get focus stats');
    }
    final todaySessions = todayResult.data ?? [];
    final focusToday = todaySessions.where((s) => s.type == SessionType.focus).toList();
    if (focusToday.isEmpty) return null;
    final totalSeconds = focusToday.fold<int>(0, (sum, s) => sum + s.actualDurationMs) ~/ msPerSecond;
    return FocusTodayStats.fromMap({
      'totalSeconds': totalSeconds,
      'completedSessions': focusToday.where((s) => s.completed).length,
      'totalSessions': focusToday.length,
      'plannedMinutes': focusToday.fold<int>(0, (sum, s) => sum + (s.plannedDurationMinutes ?? 0)),
    });
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get focus stats', e, st);
    throw StateError('Failed to get focus stats: $e');
  }
});

final dashboardAdherenceDataProvider =
    FutureProvider.family<AdherenceData, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final adherenceRepo = ref.watch(engagementAdherenceRepoProvider);
    final avgResult = await adherenceRepo.getAverageAdherence(studentId);
    final averageAdherence = avgResult.data ?? 0.0;
    final weeklyResult = await adherenceRepo.getWeekly(studentId);
    final weeklyRecords = weeklyResult.data ?? [];
    final weeklyAdherence = weeklyRecords.isEmpty
        ? 0.0
        : weeklyRecords.fold<double>(0.0, (sum, r) => sum + r.adherenceScore) /
            weeklyRecords.length;
    return AdherenceData(
      averageAdherence: averageAdherence,
      weeklyAdherence: weeklyAdherence,
    );
  } catch (e) {
    _dashboardLogger.w('Failed to get adherence data', e);
    return AdherenceData(averageAdherence: 0.0, weeklyAdherence: 0.0);
  }
});

final dashboardTopicNamesProvider =
    FutureProvider.family<Map<String, String>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final topicRepo = ref.watch(topicRepositoryProvider);
    final allMastery = await ref.watch(dashboardAllMasteryProvider(studentId).future);
    final allTopicsResult = await topicRepo.getAll();
    if (allTopicsResult.isFailure) {
      _dashboardLogger.w('Failed to get topic names: ${allTopicsResult.error}');
      throw StateError(allTopicsResult.error ?? 'Failed to get topic names');
    }
    final allTopics = allTopicsResult.data ?? [];
    final topicMap = <String, String>{};
    for (final topic in allTopics) {
      topicMap[topic.id] = topic.title;
    }
    for (final state in allMastery) {
      topicMap.putIfAbsent(state.topicId, () => state.topicId);
    }
    return topicMap;
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get topic names', e, st);
    throw StateError('Failed to get topic names: $e');
  }
});

final dashboardBadgesProvider =
    FutureProvider.family<List<BadgeDisplay>, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
  try {
    final badgesResult = await tracker.getBadges(studentId);
    if (badgesResult.isFailure) {
      _dashboardLogger.w('Failed to get badges: ${badgesResult.error}');
      throw StateError(badgesResult.error ?? 'Failed to get badges');
    }
    final badges = badgesResult.data ?? [];
    return badges.map((b) {
      return BadgeDisplay(
          id: b['id'] as String?,
        name: (b['name'] as String?) ?? '',
        description: (b['description'] as String?) ?? '',
        category: (b['category'] as String?) ?? 'general',
      );
    }).toList();
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get badges', e, st);
    throw StateError('Failed to get badges: $e');
  }
});

final dashboardWorkloadProvider =
    FutureProvider.family<SubjectWorkload?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final allMastery =
        await ref.watch(dashboardAllMasteryProvider(studentId).future);
    final topicNames =
        await ref.watch(dashboardTopicNamesProvider(studentId).future);
    final questionRepo = ref.watch(questionRepositoryProvider);

    final allQuestionsResult = await questionRepo.getAll();
    if (allQuestionsResult.isFailure) {
      _dashboardLogger.w('Failed to estimate workload: ${allQuestionsResult.error}');
      throw StateError(allQuestionsResult.error ?? 'Failed to estimate workload');
    }
    final allQuestions = allQuestionsResult.data ?? [];
    final questionsPerTopic = <String, int>{};
    for (final q in allQuestions) {
      questionsPerTopic[q.topicId] =
          (questionsPerTopic[q.topicId] ?? 0) + 1;
    }

    final topicMasteryLevels = <String, double>{};
    for (final state in allMastery) {
      // Feed the estimator the real mastery level, not raw accuracy:
      // accuracy is a short-window ratio (1.0 after two correct answers on
      // a 100-question topic), so treating it as mastery reported the
      // topic fully mastered with 0 lessons remaining.
      topicMasteryLevels[state.topicId] =
          state.masteryLevel.index / (MasteryLevel.values.length - 1);
    }

    final estimator = RemainingWorkloadEstimator();
    return estimator.estimateSubjectWorkload(
      subjectId: 'all',
      subjectTitle: 'all',
      topicTitles: topicNames,
      questionsPerTopic: questionsPerTopic,
      topicMasteryLevels: topicMasteryLevels,
    );
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to estimate workload', e, st);
    throw StateError('Failed to estimate workload: $e');
  }
});

final dashboardDueReviewsProvider =
    FutureProvider.family<DueReviewsData?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final subjectRepo = ref.watch(subjectRepositoryProvider);
    final srService = ref.watch(spacedRepetitionServiceProvider);
    final subjectsResult = await subjectRepo.getAll();
    if (subjectsResult.isFailure) {
      _dashboardLogger.w('Failed to load due reviews: ${subjectsResult.error}');
      throw StateError(subjectsResult.error ?? 'Failed to load due reviews');
    }
    final subjects = subjectsResult.data ?? [];

    int totalDue = 0;
    final breakdown = <SubjectDueCount>[];
    final dueCounts = <String, int>{};
    for (final subject in subjects) {
      final result = await srService.getSubjectDueCount(subject.id);
      if (result.isFailure) {
        _dashboardLogger.w(
          'Failed to load due count for subject ${subject.id}: ${result.error}',
        );
        throw StateError(result.error ?? 'Failed to load due reviews');
      }
      dueCounts[subject.id] = result.data ?? 0;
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
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to load due reviews', e, st);
    throw StateError('Failed to load due reviews: $e');
  }
});

final dashboardSourceCountProvider = FutureProvider.family<int, String>((ref, studentId) async {
  try {
    final repo = ref.watch(sourceRepositoryProvider);
    final sourcesResult = await repo.getByStudent(studentId);
    if (sourcesResult.isFailure) {
      _dashboardLogger.w('Failed to get source count: ${sourcesResult.error}');
      throw StateError(sourcesResult.error ?? 'Failed to get source count');
    }
    return sourcesResult.data?.length ?? 0;
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get source count', e, st);
    throw StateError('Failed to get source count: $e');
  }
});

final dashboardSyllabusProgressProvider =
    FutureProvider.family<List<SyllabusGoal>, String>((ref, studentId) async {
  try {
    ref.watch(activePlanIdProvider);
    final plannerService = ref.watch(plannerServiceProvider);
    final planResult = await plannerService.loadExistingPlan();
    if (planResult.isFailure) {
      _dashboardLogger.w('Failed to load syllabus progress: ${planResult.error}');
      throw StateError(planResult.error ?? 'Failed to load syllabus progress');
    }
    final plan = planResult.data;
    if (plan == null) return [];
    return plan.syllabusGoals;
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to load syllabus progress', e, st);
    throw StateError('Failed to load syllabus progress: $e');
  }
});

final dashboardChecklistProgressProvider = FutureProvider.family<ChecklistProgress, String>((ref, studentId) async {
  try {
    final subjectRepo = ref.watch(subjectRepositoryProvider);
    final subjectsResult = await subjectRepo.getAll();
    if (subjectsResult.isFailure) {
      _dashboardLogger.w('Failed to get checklist progress: ${subjectsResult.error}');
      throw StateError(subjectsResult.error ?? 'Failed to get checklist progress');
    }
    final hasSubjects = (subjectsResult.data ?? []).isNotEmpty;

    final sourceRepo = ref.watch(sourceRepositoryProvider);
    final sourcesResult = await sourceRepo.getByStudent(studentId);
    if (sourcesResult.isFailure) {
      _dashboardLogger.w('Failed to get checklist progress: ${sourcesResult.error}');
      throw StateError(sourcesResult.error ?? 'Failed to get checklist progress');
    }
    final hasSources = (sourcesResult.data ?? []).isNotEmpty;

    final sessionRepo = ref.watch(sessionRepositoryProvider);
    final allSessionsResult = await sessionRepo.getAll();
    if (allSessionsResult.isFailure) {
      _dashboardLogger.w('Failed to get checklist progress: ${allSessionsResult.error}');
      throw StateError(allSessionsResult.error ?? 'Failed to get checklist progress');
    }
    final sessions = allSessionsResult.data ?? [];
    final hasPracticeSessions = sessions.any((s) => s.type == SessionType.practice);

    final plannerService = ref.watch(plannerServiceProvider);
    final lessonsResult = await plannerService.getScheduledLessons();
    if (lessonsResult.isFailure) {
      _dashboardLogger.w('Failed to get checklist progress: ${lessonsResult.error}');
      throw StateError(lessonsResult.error ?? 'Failed to get checklist progress');
    }
    final lessons = lessonsResult.data ?? [];
    // `getScheduledLessons` only returns pending future lessons, so the
    // step unchecked itself once the scheduled lesson was completed.
    // A completed scheduled lesson remains in the session store as a
    // tutoring session with a planned duration; keep the step checked.
    final hasScheduledLessons = lessons.isNotEmpty ||
        sessions.any((s) =>
            s.type == SessionType.tutoring && s.plannedDurationMinutes != null);

    return ChecklistProgress(
      hasSubjects: hasSubjects,
      hasSources: hasSources,
      hasPracticeSessions: hasPracticeSessions,
      hasScheduledLessons: hasScheduledLessons,
    );
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get checklist progress', e, st);
    throw StateError('Failed to get checklist progress: $e');
  }
});

final dashboardLastFocusSessionProvider =
    FutureProvider.family<FocusSession?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final repo = await ref.watch(focusSessionRepositoryProvider.future);
    final result = await repo.getLatest(studentId);
    if (result.isFailure) {
      _dashboardLogger.w('Failed to load last focus session: ${result.error}');
      throw StateError(result.error ?? 'Failed to load last focus session');
    }
    return result.data;
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to load last focus session', e, st);
    throw StateError('Failed to load last focus session: $e');
  }
});

final dashboardLearningInsightsProvider =
    FutureProvider.family<Map<String, dynamic>?, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final analyticsService = ref.watch(learningMethodAnalyticsServiceProvider);
    // `init()` is idempotent, but the provider kicks it off without awaiting;
    // opening the Hive box must finish before the first read or the card
    // silently stays hidden on the first dashboard load after a lesson.
    await analyticsService.init();
    final result = await analyticsService.getLearningInsights(studentId);
    if (result.isFailure) {
      _dashboardLogger.w('Failed to get learning insights: ${result.error}');
      throw StateError(result.error ?? 'Failed to get learning insights');
    }
    return result.data;
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to get learning insights', e, st);
    throw StateError('Failed to get learning insights: $e');
  }
});

final dashboardMasteryRemainingLessonsProvider =
    FutureProvider.family<RemainingLessonsEstimate, String>((ref, studentId) async {
  await ref.watch(dashboardInitProvider.future);
  try {
    final masteryService = ref.watch(masteryGraphServiceProvider);
    final srService = ref.watch(spacedRepetitionServiceProvider);
    final topicRepo = ref.watch(topicRepositoryProvider);

    final masteryResult = await masteryService.getAllTopicMastery(studentId);
    if (masteryResult.isFailure) {
      _dashboardLogger.w(
        'Failed to compute remaining lessons to mastery: ${masteryResult.error}',
      );
      throw StateError(
        masteryResult.error ?? 'Failed to compute remaining lessons to mastery',
      );
    }
    final states = masteryResult.data ?? <MasteryState>[];

    final dueResult = await srService.getQuestionsDueForReview();
    if (dueResult.isFailure) {
      _dashboardLogger.w(
        'Failed to compute remaining lessons to mastery: ${dueResult.error}',
      );
      throw StateError(
        dueResult.error ?? 'Failed to compute remaining lessons to mastery',
      );
    }
    final dueQuestions = dueResult.data ?? <Question>[];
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

    int totalTopics = 0;
    try {
      await topicRepo.init();
      final allTopics = await topicRepo.getAll();
      if (allTopics.isFailure) {
        throw StateError(
          allTopics.error ?? 'Failed to load topic count for coverage',
        );
      }
      totalTopics = allTopics.data?.length ?? 0;
    } on StateError {
      rethrow;
    } catch (e, st) {
      _dashboardLogger.w('Failed to load topic count for coverage', e, st);
      throw StateError('Failed to load topic count for coverage: $e');
    }

    final estimateResult = MasteryRemainingLessonsEstimator.estimateForSubject(
      inputs,
      syllabusTopicCount: totalTopics,
    );
    if (estimateResult.isFailure) {
      _dashboardLogger.w(
        'Failed to estimate remaining lessons to mastery: ${estimateResult.error}',
      );
      throw StateError(
        estimateResult.error ?? 'Failed to estimate remaining lessons to mastery',
      );
    }
    return estimateResult.data!;
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to compute remaining lessons to mastery', e, st);
    throw StateError('Failed to compute remaining lessons to mastery: $e');
  }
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
  try {
    ref.watch(activePlanIdProvider);
    final plannerService = ref.watch(plannerServiceProvider);
    final planResult = await plannerService.loadExistingPlan();
    if (planResult.isFailure) {
      _dashboardLogger.w('Failed to load syllabus breakdown: ${planResult.error}');
      throw StateError(planResult.error ?? 'Failed to load syllabus breakdown');
    }
    final plan = planResult.data;
    if (plan == null) return [];
    final goals = plan.syllabusGoals;
    if (goals.isEmpty) return [];

    final masteryService = ref.watch(masteryGraphServiceProvider);
    final topicRepo = ref.watch(topicRepositoryProvider);
    final sessionRepo = ref.watch(sessionRepositoryProvider);

    final masteryResult = await masteryService.getAllTopicMastery(studentId);
    if (masteryResult.isFailure) {
      _dashboardLogger.w('Failed to load syllabus breakdown: ${masteryResult.error}');
      throw StateError(masteryResult.error ?? 'Failed to load syllabus breakdown');
    }
    final allMastery = masteryResult.data ?? <MasteryState>[];

    final sessionsResult = await sessionRepo.getAll();
    if (sessionsResult.isFailure) {
      _dashboardLogger.w('Failed to load syllabus breakdown: ${sessionsResult.error}');
      throw StateError(sessionsResult.error ?? 'Failed to load syllabus breakdown');
    }
    final allSessions = sessionsResult.data ?? <Session>[];

    final breakdowns = <SyllabusBreakdown>[];
    for (final goal in goals) {
      List<Topic> topics = [];
      try {
        final topicsResult = await topicRepo.getBySubject(goal.subjectId);
        if (topicsResult.isFailure) {
          throw StateError(
            topicsResult.error ?? 'Failed to load topics for syllabus ${goal.subjectId}',
          );
        }
        topics = topicsResult.data ?? [];
      } on StateError {
        rethrow;
      } catch (e, st) {
        _dashboardLogger.w('Failed to load topics for syllabus ${goal.subjectId}', e, st);
        throw StateError('Failed to load topics for syllabus ${goal.subjectId}: $e');
      }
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
      // Pooled attempt rate, not the unweighted mean of per-topic rates:
      // one attempt must not weigh as much as a hundred.
      final pooledTotalAttempts =
          syllabusMastery.fold<int>(0, (sum, m) => sum + m.totalAttempts);
      final pooledCorrectAttempts =
          syllabusMastery.fold<int>(0, (sum, m) => sum + m.correctAttempts);
      final accuracy = pooledTotalAttempts > 0
          ? pooledCorrectAttempts / pooledTotalAttempts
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
  } on StateError {
    rethrow;
  } catch (e, st) {
    _dashboardLogger.w('Failed to load syllabus breakdown', e, st);
    throw StateError('Failed to load syllabus breakdown: $e');
  }
});

