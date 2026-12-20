import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider;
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

final syllabusProgressProvider =
    FutureProvider.family<SyllabusProgressData, String>((ref, studentId) async {
  ref.watch(activePlanIdProvider);
  final service = ref.watch(plannerServiceProvider);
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
    final adherenceRecords = adherenceResult.data ?? [];
    // Adherence records are written per finished session, so a day can hold
    // several records: aggregate to one mean score per calendar day (as in
    // plan_providers.dart and adherence_providers.dart) before deciding
    // completion, so a single good record cannot mask several bad ones.
    final recordsByDay = <DateTime, List<double>>{};
    for (final r in adherenceRecords) {
      recordsByDay.putIfAbsent(r.date.dateOnly, () => []).add(r.adherenceScore);
    }
    final scoresByDay = <DateTime, double>{
      for (final entry in recordsByDay.entries)
        entry.key: entry.value.fold<double>(0, (sum, s) => sum + s) /
            entry.value.length,
    };
    final completedTopicIds = <String>{};
    for (final day in plan.dailyPlans) {
      final dayScore = scoresByDay[day.date.dateOnly];
      if (dayScore != null && dayScore >= 0.5) {
        completedTopicIds.addAll(day.priorityTopics.map((t) => t.topicId));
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
    FutureProvider.family<RoadmapListData, String>((ref, studentId) async {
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
      throw StateError(planResult.error ?? 'Failed to load plan');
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
      throw StateError(masteryResult.error ?? 'Failed to load mastery');
    }
    final allMastery = masteryResult.data ?? <MasteryState>[];

    // One topics fetch for all subjects, then filter per subject.
    final topicsResult = await topicRepo.getAll();
    if (topicsResult.isFailure) {
      _logger.w(
        'Failed to load topics for syllabus progress for cards: '
        '${topicsResult.error ?? 'unknown error'}',
      );
      throw StateError(topicsResult.error ?? 'Failed to load topics');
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
