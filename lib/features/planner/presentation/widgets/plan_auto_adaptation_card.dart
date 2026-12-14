import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/features/planner/providers/plan_auto_adaptation_providers.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/features/planner/services/plan_auto_adaptation_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Surfaces the "N lessons remaining to mastery" indicator next to the
/// missed-workload auto-proposal.
///
/// The proposal is staged behind [ConfirmationGate] (see
/// `planAutoProposalProvider`): Confirm consumes the single-use token and
/// then runs the matching `PlannerNotifier` primitive
/// (`redistributeWorkload` / `regenerateFromAdherence` / `extendPlan`).
/// Dismiss only hides the proposal for this session — it never mutates the
/// plan, per vision §4.1 (never silent commits).
class PlanAutoAdaptationCard extends ConsumerStatefulWidget {
  final String studentId;

  const PlanAutoAdaptationCard({super.key, required this.studentId});

  @override
  ConsumerState<PlanAutoAdaptationCard> createState() =>
      _PlanAutoAdaptationCardState();
}

class _PlanAutoAdaptationCardState
    extends ConsumerState<PlanAutoAdaptationCard> {
  static final Logger _logger = const Logger('PlanAutoAdaptationCard');
  bool _confirming = false;

  String _proposalLabel(
    AppLocalizations l10n,
    PlanAutoProposal proposal,
  ) {
    switch (proposal.kind) {
      case PlanAutoProposalKind.redistribute:
        return l10n.catchUpRedistribute;
      case PlanAutoProposalKind.regenerate:
        return l10n.regeneratePlan;
      case PlanAutoProposalKind.extend:
        return l10n.catchUpExtend(proposal.missedDays);
    }
  }

  Future<void> _confirm(
    BuildContext context,
    StagedAutoProposal staged,
  ) async {
    if (_confirming) return;
    setState(() => _confirming = true);
    try {
      final l10n = AppLocalizations.of(context)!;
      final service = ref.read(planAutoAdaptationServiceProvider);
      final confirmResult = await service.confirmProposal(
        staged.confirmationToken,
        staged.proposal,
      );
      if (confirmResult.isFailure || (confirmResult.data ?? false) == false) {
        _logger.w(
          'Auto-adaptation confirmation rejected: ${confirmResult.error}',
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.somethingWentWrong)),
          );
        }
        return;
      }
      final notifier = ref.read(plannerProvider.notifier);
      switch (staged.proposal.kind) {
        case PlanAutoProposalKind.redistribute:
          await notifier.redistributeWorkload(
            staged.proposal.missedMinutes,
            l10n,
            strategy: staged.proposal.strategy,
          );
        case PlanAutoProposalKind.regenerate:
          await notifier.regenerateFromAdherence(l10n);
        case PlanAutoProposalKind.extend:
          await notifier.extendPlan(staged.proposal.missedDays, l10n);
      }
      ref.read(dismissedAutoProposalProvider.notifier).state =
          staged.proposal.fingerprint;
      ref.invalidate(planAutoProposalProvider);
    } catch (e) {
      _logger.w('Failed to confirm auto-adaptation proposal', e);
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final localeName = l10n.localeName;
    final estimateAsync =
        ref.watch(plannerRemainingLessonsProvider(widget.studentId));
    final proposalAsync = ref.watch(planAutoProposalProvider);
    final estimate = estimateAsync.valueOrNull ??
        const RemainingLessonsEstimate(0, 0);
    final staged = proposalAsync.valueOrNull;

    final progressPercent = formatPercent(
      estimate.masteryProgress * 100,
      localeName,
    );

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              icon: Icons.flag_outlined,
              title: l10n.lessonsToMasteryTitle,
            ),
            const Divider(),
            const SizedBox(height: 8),
            Text(
              l10n.remainingLessonsToMastery(estimate.lessonsRemaining),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: estimate.masteryProgress.clamp(0.0, 1.0),
              minHeight: AppTheme.regularProgressHeight,
              borderRadius: AppTheme.progressRadius,
            ),
            const SizedBox(height: 6),
            Text(
              '${l10n.masteryProgress}: $progressPercent',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            if (staged != null) ...[
              const Divider(),
              const SizedBox(height: 8),
              Text(
                l10n.catchUpTitle,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                _proposalLabel(l10n, staged.proposal),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  ElevatedButton.icon(
                    onPressed: _confirming
                        ? null
                        : () => _confirm(context, staged),
                    icon: const Icon(Icons.check),
                    label: Text(l10n.confirm),
                  ),
                  TextButton(
                    onPressed: _confirming
                        ? null
                        : () {
                            ref
                                .read(
                                  dismissedAutoProposalProvider.notifier,
                                )
                                .state = staged.proposal.fingerprint;
                            ref.invalidate(planAutoProposalProvider);
                          },
                    child: Text(l10n.dismiss),
                  ),
                ],
              ),
            ],
            Semantics(
              value:
                  '${l10n.remainingLessonsToMastery(estimate.lessonsRemaining)}, '
                  '${l10n.masteryProgress}: $progressPercent',
              child: const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}
