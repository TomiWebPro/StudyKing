import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/services/plan_auto_adaptation_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';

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

// NOTE: `plannerRemainingLessonsProvider` lives in `syllabus_providers.dart`
// (re-exported by `planner_providers.dart`): that file is the planner's
// allowlisted cross-feature wiring point for the practice/subjects
// providers the estimate reads. Keeping the import here would violate the
// feature→feature architecture constraint.
