import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/features/planner/services/plan_auto_adaptation_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

final _logger = const Logger('PlanAutoAdaptationProviders');

final planAutoAdaptationServiceProvider =
    Provider<PlanAutoAdaptationService>((ref) {
  return PlanAutoAdaptationService();
});

/// Fingerprint of the auto-proposal the student dismissed this session.
/// Dismissal only hides the proposal — it never mutates the plan.
final dismissedAutoProposalProvider = StateProvider<String?>((ref) => null);

/// A proposal staged behind the [ConfirmationGate]: the exact arguments the
/// student must confirm plus the single-use token that authorizes the commit.
class StagedAutoProposal {
  final PlanAutoProposal proposal;
  final String confirmationToken;

  const StagedAutoProposal({
    required this.proposal,
    required this.confirmationToken,
  });
}

/// Current missed-workload auto-proposal (if any), staged for confirmation.
///
/// Derives from the live planner state (`adherenceDeviation`, missed lessons,
/// plan pace) and stages the proposal through
/// [PlanAutoAdaptationService.stageProposal] so the widget's Confirm button
/// can consume the token before executing the matching `PlannerNotifier`
/// primitive (`redistributeWorkload` / `regenerateFromAdherence` /
/// `catchUpWithStrategy`). Returns `null` when there is no actionable drift
/// or the student dismissed the current proposal.
final planAutoProposalProvider =
    FutureProvider<StagedAutoProposal?>((ref) async {
  final service = ref.watch(planAutoAdaptationServiceProvider);
  final plannerState = ref.watch(plannerProvider);
  final dismissed = ref.watch(dismissedAutoProposalProvider);

  final AdherenceDeviation? deviation = plannerState.adherenceDeviation;
  final missedCount = plannerState.missedLessons.length;
  final targetMinutes =
      plannerState.plan?.targetMinutesPerDay.toInt() ?? 60;
  final missedMinutes =
      missedCount > 0 ? targetMinutes * missedCount : targetMinutes;

  final proposalResult = await service.buildProposal(
    deviation: deviation,
    missedMinutes: missedMinutes,
    missedLessonsCount: missedCount,
  );
  if (proposalResult.isFailure) {
    _logger.w(
      'Failed to build auto-adaptation proposal: ${proposalResult.error}',
    );
    return null;
  }
  final proposal = proposalResult.data;
  if (proposal == null) return null;
  if (dismissed != null && dismissed == proposal.fingerprint) return null;

  final tokenResult = await service.stageProposal(proposal);
  if (tokenResult.isFailure) {
    _logger.w(
      'Failed to stage auto-adaptation proposal: ${tokenResult.error}',
    );
    return null;
  }
  return StagedAutoProposal(
    proposal: proposal,
    confirmationToken: tokenResult.data!,
  );
});

/// Planner-scoped "lessons remaining to mastery" estimate.
///
/// Mirrors `dashboardMasteryRemainingLessonsProvider` so the planner surfaces
/// the same `N lessons remaining to mastery` indicator next to adaptation
/// proposals. Returns a zero estimate (never an error) when signals are
/// unavailable, matching the dashboard fallback.
final plannerRemainingLessonsProvider =
    FutureProvider.family<RemainingLessonsEstimate, String>(
        (ref, studentId) async {
  try {
    final masteryService = ref.watch(masteryGraphServiceProvider);
    final srService = ref.watch(spacedRepetitionServiceProvider);
    final topicRepo = ref.watch(topicRepositoryProvider);

    final masteryResult = await masteryService.getAllTopicMastery(studentId);
    final states =
        masteryResult.isSuccess ? (masteryResult.data ?? []) : <MasteryState>[];

    final dueResult = await srService.getQuestionsDueForReview();
    final dueQuestions =
        dueResult.isSuccess ? (dueResult.data ?? []) : <Question>[];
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
      totalTopics = allTopics.data?.length ?? 0;
    } catch (e) {
      _logger.w('Failed to load topic count for planner coverage', e);
    }

    final estimateResult =
        MasteryRemainingLessonsEstimator.estimateForSubject(
      inputs,
      syllabusTopicCount: totalTopics,
    );
    if (estimateResult.isFailure) {
      _logger.w(
        'Failed to estimate planner remaining lessons: ${estimateResult.error}',
      );
      return const RemainingLessonsEstimate(0, 0);
    }
    return estimateResult.data!;
  } catch (e) {
    _logger.w('Failed to compute planner remaining lessons', e);
    return const RemainingLessonsEstimate(0, 0);
  }
});
