import 'package:flutter/material.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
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

    // Actual minutes missed over the low-adherence window, computed by
    // checkAdherence from each affected day's planned-vs-actual minutes —
    // never the plan's full daily target.
    final missedMinutes = deviation.missedMinutes;
    final isAbsence = deviation is AbsenceDeviation;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = deviation.requiresEscalation
        ? colors.onErrorContainer
        : colors.onTertiaryContainer;
    final actionStyle = TextButton.styleFrom(foregroundColor: foreground);

    return FocusTraversalGroup(
      child: Container(
        padding: ResponsiveUtils.cardPadding(context),
        decoration: BoxDecoration(
          color: deviation.requiresEscalation
              ? colors.errorContainer
              : colors.tertiaryContainer,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Icon(
              deviation.requiresEscalation
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline,
              color: foreground,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    deviation.message,
                    style: theme.textTheme.bodySmall?.copyWith(color: foreground),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (isAbsence) ...[
                        TextButton.icon(
                          style: actionStyle,
                          onPressed: () => showCatchUpSheet(context, ref),
                          icon: const Icon(
                            Icons.play_arrow,
                            size: AppIconSize.small,
                          ),
                          label: Text(l10n.catchUp),
                        ),
                      ] else ...[
                        TextButton.icon(
                          style: actionStyle,
                          // Same confirmation gate as the planner app-bar
                          // commands: redistribute overwrites the schedule.
                          onPressed: () async {
                            final confirmed = await showConfirmationDialog(
                              context,
                              title: l10n.redistribute,
                              message: l10n.redistributeConfirm,
                              confirmLabel: l10n.redistribute,
                              destructive: false,
                            );
                            if (confirmed && context.mounted) {
                              await ref
                                  .read(plannerProvider.notifier)
                                  .redistributeWorkload(missedMinutes, l10n);
                            }
                          },
                          icon: const Icon(
                            Icons.refresh,
                            size: AppIconSize.small,
                          ),
                          label: Text(l10n.redistribute),
                        ),
                        if (deviation.requiresRegeneration)
                          TextButton.icon(
                            onPressed: () async {
                              final confirmed = await showConfirmationDialog(
                                context,
                                title: l10n.regeneratePlan,
                                message: l10n.regeneratePlanConfirm,
                                confirmLabel: l10n.regeneratePlan,
                                destructive: true,
                              );
                              if (confirmed && context.mounted) {
                                await ref
                                    .read(plannerProvider.notifier)
                                    .regenerateFromAdherence(l10n);
                              }
                            },
                            icon: const Icon(
                              Icons.restart_alt,
                              size: AppIconSize.small,
                            ),
                            style: actionStyle,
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
