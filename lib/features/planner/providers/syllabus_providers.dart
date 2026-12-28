import 'package:studyking/core/errors/result.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider, attemptRepositoryProvider;
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart' show topicRepositoryProvider;
import 'planner_providers.dart' show plannerServiceProvider, activePlanIdProvider;

final _logger = const Logger('SyllabusProviders');

class SyllabusProgressData {
  final int totalTopics;
  final int completedTopics;
  final double completionPercentage;
  final List<String> focusAreas;

  const SyllabusProgressData({
    this.totalTopics = 0,
    this.completedTopics = 0,
    this.completionPercentage = 0.0,
    this.focusAreas = const [],
  });
}

// Not a family: the planner service is bound to one student, so keying these
// by studentId only duplicated identical data per key and made
// `ref.invalidate(...)` with another key a no-op (#2557).
final syllabusProgressProvider =
    FutureProvider<SyllabusProgressData>((ref) async {
  ref.watch(activePlanIdProvider);
  final service = ref.watch(plannerServiceProvider);
  final attemptRepo = ref.watch(attemptRepositoryProvider);
  final questionRepo = ref.watch(questionRepositoryProvider);
  try {
    final planResult = await service.loadExistingPlan();
    final plan = planResult.data;
    if (plan == null) {
      return const SyllabusProgressData();
    }

    final totalTopics = plan.dailyPlans
        .expand((d) => d.priorityTopics)
        .map((t) => t.topicId)
        .toSet()
        .length;

    final adherenceResult = await service.getAdherenceRecords();
    final adherenceRecords =
        (adherenceResult.data ?? []).where((m) => m.countsTowardAdherence).toList();
    // Adherence records are written per finished session, so a day can hold
    // several records: aggregate to one mean score per calendar day (the
    // shared rule PlanAdherenceRepository.meanAdherenceByDay) before deciding
    // completion, so a single good record cannot mask several bad ones.
    final scoresByDay =
        PlanAdherenceRepository.meanAdherenceByDay(adherenceRecords);
    // A day-mean score cannot say which priority topic the questions belonged
    // to, so a topic only counts as completed when that day has an attempt on
    // one of its questions (#3480). Attempts keep a timestamp per attempt,
    // unlike MasteryState.lastAttempt which only preserves the latest day.
    final attemptedTopicsByDay = <DateTime, Set<String>>{};
    final attemptsResult = await attemptRepo.getByStudent(service.studentId);
    final attempts = attemptsResult.data;
    if (attemptsResult.isFailure) {
      // No per-topic evidence: count nothing rather than overcount.
      _logger.w(
          'Failed to load attempts for syllabus progress', attemptsResult.error);
    } else if (attempts != null) {
      final questionsResult = await questionRepo.getAll();
      final questions = questionsResult.data;
      if (questionsResult.isFailure) {
        _logger.w('Failed to load questions for syllabus progress',
            questionsResult.error);
      } else if (questions != null) {
        final topicByQuestionId = <String, String>{
          for (final q in questions)
            if (q.topicId.isNotEmpty) q.id: q.topicId,
        };
        for (final attempt in attempts) {
          final topicId = topicByQuestionId[attempt.questionId];
          // Deleted or untopiced questions are unattributable: skip them.
          if (topicId == null) continue;
          attemptedTopicsByDay
              .putIfAbsent(attempt.timestamp.dateOnly, () => <String>{})
              .add(topicId);
        }
      }
    }
    final completedTopicIds = <String>{};
    for (final day in plan.dailyPlans) {
      final dayScore = scoresByDay[day.date.dateOnly];
      if (PlanAdherenceRepository.isDayCompleted(dayScore)) {
        final attemptedThatDay =
            attemptedTopicsByDay[day.date.dateOnly] ?? const <String>{};
        completedTopicIds.addAll(day.priorityTopics
            .map((t) => t.topicId)
            .where(attemptedThatDay.contains));
      }
    }

    final focusAreas = plan.recommendations
        .where((r) => r.priority > 0.7)
        .take(3)
        .map((r) => r.topicId)
        .toList();

    return SyllabusProgressData(
      totalTopics: totalTopics,
      completedTopics: completedTopicIds.length,
      completionPercentage:
          totalTopics > 0 ? completedTopicIds.length / totalTopics : 0.0,
      focusAreas: focusAreas,
    );
  } catch (e) {
    _logger.w('Failed to load syllabus progress', e);
    return const SyllabusProgressData();
  }
});

class RoadmapListData {
  final List<RoadmapModel> roadmaps;
  final bool isLoading;

  const RoadmapListData({
    this.roadmaps = const [],
    this.isLoading = false,
  });
}

final roadmapListProvider =
    FutureProvider<RoadmapListData>((ref) async {
  final service = ref.watch(plannerServiceProvider);
  try {
    final result = await service.loadRoadmaps();
    return RoadmapListData(
      roadmaps: result.data ?? [],
      isLoading: false,
    );
  } catch (e) {
    _logger.w('Failed to load roadmaps', e);
    return const RoadmapListData(isLoading: false);
  }
});

/// Per-subject scoped data for `SyllabusProgressCard`, fetched once for ALL
/// syllabus goals instead of per-card. Eliminates the N×2 redundant
/// `getAllMasteryStates` + `getBySubject` round-trips when rendering 12 cards.
class SyllabusProgressScope {
  final List<MasteryState> masteryStates;
  final int totalTopics;

  const SyllabusProgressScope({
    required this.masteryStates,
    required this.totalTopics,
  });
}

/// Fetches all mastery states once and all topics once, then returns a
/// per-subject-map keyed by `subjectId`. Both the dashboard and planner's
/// `SubjectProgressTabs` consume this so that rendering N syllabus progress
/// cards triggers exactly **two** repository calls (one mastery, one topics),
/// not 2×N.
final syllabusProgressForCardsProvider =
    FutureProvider.family<Map<String, SyllabusProgressScope>, String>(
        (ref, studentId) async {
  ref.watch(activePlanIdProvider);
  try {
    final plannerService = ref.watch(plannerServiceProvider);
    final masteryService = ref.watch(masteryGraphServiceProvider);
    final topicRepo = ref.watch(topicRepositoryProvider);

    final planResult = await plannerService.loadExistingPlan();
    if (planResult.isFailure) {
      _logger.w(
        'Failed to load plan for syllabus progress for cards: '
        '${planResult.error ?? 'unknown error'}',
      );
      throw ResultReadError(planResult.error ?? 'Failed to load plan',
          errorKind: planResult.errorKind);
    }
    final plan = planResult.data;
    if (plan == null || plan.syllabusGoals.isEmpty) return {};

    final goals = plan.syllabusGoals;

    // One mastery fetch for all subjects. A failed read must surface
    // as AsyncError, not fabricated 0% progress for every subject.
    final masteryResult = await masteryService.getAllTopicMastery(studentId);
    if (masteryResult.isFailure) {
      _logger.w(
        'Failed to load mastery for syllabus progress for cards: '
        '${masteryResult.error ?? 'unknown error'}',
      );
      throw ResultReadError(masteryResult.error ?? 'Failed to load mastery',
          errorKind: masteryResult.errorKind);
    }
    final allMastery = masteryResult.data ?? <MasteryState>[];

    // One topics fetch for all subjects, then filter per subject.
    final topicsResult = await topicRepo.getAll();
    if (topicsResult.isFailure) {
      _logger.w(
        'Failed to load topics for syllabus progress for cards: '
        '${topicsResult.error ?? 'unknown error'}',
      );
      throw ResultReadError(topicsResult.error ?? 'Failed to load topics',
          errorKind: topicsResult.errorKind);
    }
    final allTopics = topicsResult.data ?? <Topic>[];

    final result = <String, SyllabusProgressScope>{};
    for (final goal in goals) {
      final subjectTopics =
          allTopics.where((t) => t.subjectId == goal.subjectId).toList();
      final topicIds = subjectTopics.map((t) => t.id).toSet();
      final scopedMastery =
          allMastery.where((m) => topicIds.contains(m.topicId)).toList();
      result[goal.subjectId] = SyllabusProgressScope(
        masteryStates: scopedMastery,
        totalTopics: subjectTopics.length,
      );
    }
    return result;
  } catch (e) {
    // Log and propagate so the provider exposes AsyncError (retry)
    // instead of an empty map indistinguishable from "no plan".
    _logger.w('Failed to load syllabus progress for cards', e);
    rethrow;
  }
});
