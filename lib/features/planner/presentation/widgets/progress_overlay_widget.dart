import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/utils/responsive.dart';

import '../../../../core/utils/number_format_utils.dart';
import '../../providers/planner_providers.dart';
import '../../../../l10n/generated/app_localizations.dart';

class ProgressOverlayWidget extends StatelessWidget {
  final PlanProgressData data;

  const ProgressOverlayWidget({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.bar_chart,
                  color: theme.colorScheme.primary,
                  size: AppIconSize.inline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.progressOverview,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
            _buildTodayProgress(context, theme, l10n),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
            _buildWeeklyChart(context, theme, l10n),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
            _buildCumulativeProgress(theme, l10n),
          ],
        ),
      ),
    );
  }

  Widget _buildTodayProgress(
    BuildContext context,
    ThemeData theme,
    AppLocalizations l10n,
  ) {
    // The bar can only represent 0–100%, so the badge shows the same capped
    // value as the bar instead of the raw (up to 150%) over-achievement.
    final todayProgress = data.todayProgress.clamp(0.0, 1.0);
    final progressColor = AppTheme.progressColor(todayProgress, context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.todaysProgress, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${l10n.planned}: ${l10n.minutesValue(data.plannedMinutesToday)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    '${l10n.actual}: ${l10n.minutesValue(data.actualMinutesToday)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            StatusBadge(
              label: formatPercentWhole(
                todayProgress * 100,
                l10n.localeName,
              ),
              emphasis: true,
              background: progressColor.withValues(alpha: 0.15),
              foreground: progressColor,
            ),
          ],
        ),
        const SizedBox(height: 8),
        // The pale track needs an edge to be seen at 0% (#248).
        DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outline),
            borderRadius: AppTheme.progressRadius,
          ),
          child: ClipRRect(
            borderRadius: AppRadius.circularXs,
            child: LinearProgressIndicator(
              value: todayProgress,
              minHeight: AppTheme.regularProgressHeight,
              borderRadius: AppTheme.progressRadius,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation(progressColor),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWeeklyChart(
    BuildContext context,
    ThemeData theme,
    AppLocalizations l10n,
  ) {
    if (data.weeklyProgress.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          l10n.noDataUploaded,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    // Compare planned and actual minutes from the same baseline. Let the
    // weekday labels take their natural height below the plot.
    final peak = data.weeklyProgress.fold<int>(
      1,
      (maximum, day) =>
          math.max(maximum, math.max(day.plannedMinutes, day.actualMinutes)),
    );
    final weekday = DateFormat.E(l10n.localeName);
    final fullWeekday = DateFormat.EEEE(l10n.localeName);

    // The pale "planned" fill is told apart by its outline (#248).
    Widget bar(int minutes, Color color) => Flexible(
      child: Container(
        width: 12,
        height: 60 * minutes.clamp(0, peak) / peak,
        decoration: BoxDecoration(
          color: color,
          border: minutes > 0
              ? Border.all(color: theme.colorScheme.primary)
              : null,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.mark),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.weekly, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final day in data.weeklyProgress)
              Expanded(
                child: Semantics(
                  container: true,
                  excludeSemantics: true,
                  label:
                      '${fullWeekday.format(day.date)}, '
                      '${l10n.actual} ${l10n.minutesValue(day.actualMinutes)}, '
                      '${l10n.planned} ${l10n.minutesValue(day.plannedMinutes)}',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 60,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            bar(day.actualMinutes, theme.colorScheme.primary),
                            const SizedBox(width: 2),
                            bar(
                              day.plannedMinutes,
                              theme.colorScheme.primaryContainer,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            weekday.format(day.date),
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final (label, color) in [
                (l10n.actual, theme.colorScheme.primary),
                (l10n.planned, theme.colorScheme.primaryContainer),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        border: Border.all(color: theme.colorScheme.primary),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(label, style: theme.textTheme.labelSmall),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCumulativeProgress(ThemeData theme, AppLocalizations l10n) {
    return Row(
      children: [
        Icon(
          Icons.trending_up,
          size: AppIconSize.inline,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${data.completedDays}/${data.totalPlanDays} ${l10n.days} — ${formatPercent(data.cumulativeProgress * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
