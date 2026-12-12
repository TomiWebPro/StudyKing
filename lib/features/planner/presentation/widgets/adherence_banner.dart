import 'package:flutter/material.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class AdherenceBanner extends ConsumerWidget {
  const AdherenceBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);
    final deviation = state.adherenceDeviation;
    if (deviation == null) return const SizedBox.shrink();

    final missedMinutes = state.plan?.targetMinutesPerDay.toInt() ?? 60;
    final isAbsence = deviation is AbsenceDeviation;

    return FocusTraversalGroup(
      child: Container(
        padding: ResponsiveUtils.cardPadding(context),
        decoration: BoxDecoration(
          color: deviation.requiresEscalation
              ? Theme.of(context).colorScheme.errorContainer
              : Theme.of(context).colorScheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Icon(
              deviation.requiresEscalation
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline,
              color: deviation.requiresEscalation
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.tertiary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    deviation.message,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (isAbsence) ...[
                        TextButton.icon(
                          onPressed: () => showCatchUpSheet(context, ref),
                          icon: const Icon(
                            Icons.play_arrow,
                            size: AppIconSize.small,
                          ),
                          label: Text(l10n.catchUp),
                        ),
                      ] else ...[
                        TextButton.icon(
                          onPressed: () => ref
                              .read(plannerProvider.notifier)
                              .redistributeWorkload(missedMinutes, l10n),
                          icon: const Icon(
                            Icons.refresh,
                            size: AppIconSize.small,
                          ),
                          label: Text(l10n.redistribute),
                        ),
                        if (deviation.requiresRegeneration)
                          TextButton.icon(
                            onPressed: () => ref
                                .read(plannerProvider.notifier)
                                .regenerateFromAdherence(l10n),
                            icon: const Icon(
                              Icons.restart_alt,
                              size: AppIconSize.small,
                            ),
                            style: TextButton.styleFrom(
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.error,
                            ),
                            label: Text(l10n.regeneratePlan),
                          ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
