import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SummaryRow extends StatelessWidget {
  final OverallStats? overallStats;

  const SummaryRow({super.key, this.overallStats});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final stats = overallStats ?? const OverallStats();
    final accuracy = stats.accuracy;
    final totalHours = stats.totalStudyTimeHours.toDouble();
    final dailyActivity = stats.dailyActivity;
    final topicsStudied = stats.topicsStudied;
    final bp = ResponsiveUtils.breakpointOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: SectionHeader(icon: Icons.summarize, title: l10n.summary),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = bp.isLg ? 5 : 2;
            final gap = ResponsiveUtils.verticalSpacing(context);
            final width =
                (constraints.maxWidth - (columns - 1) * gap) / columns;
            // Account for the one-pixel gradient border on either side.
            final available =
                width - ResponsiveUtils.cardPadding(context).horizontal - 2;
            final painter = TextPainter(
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.localeOf(context),
            );
            var labelHeight = 0.0;
            for (final label in [
              l10n.accuracy,
              l10n.studyTime,
              l10n.dailyActivity,
              l10n.topics,
              l10n.totalQuestions,
            ]) {
              painter.text = TextSpan(
                text: label,
                style: Theme.of(context).textTheme.bodySmall,
              );
              painter.layout(maxWidth: available.clamp(1.0, double.infinity));
              if (painter.height > labelHeight) labelHeight = painter.height;
            }
            painter.dispose();
            return ResponsiveUtils.cardRows(
              [
                MetricCard(
                  minLabelHeight: labelHeight,
                  icon: Icons.check_circle,
                  value: formatPercent(accuracy.toDouble(), l10n.localeName),
                  label: l10n.accuracy,
                  accent: AppTheme.progressColor(accuracy / 100.0, context),
                  valueColor: AppTheme.progressColor(accuracy / 100.0, context),
                ),
                MetricCard(
                  minLabelHeight: labelHeight,
                  icon: Icons.timer,
                  value: l10n.hoursAbbreviation(
                    formatDecimal(
                      totalHours,
                      l10n.localeName,
                      minFractionDigits: 1,
                      maxFractionDigits: 1,
                    ),
                  ),
                  label: l10n.studyTime,
                  accent: Theme.of(context).colorScheme.primary,
                ),
                MetricCard(
                  minLabelHeight: labelHeight,
                  icon: Icons.trending_up,
                  value: formatCompactNumber(dailyActivity, l10n.localeName),
                  label: l10n.dailyActivity,
                  accent: Theme.of(context).colorScheme.tertiary,
                ),
                MetricCard(
                  minLabelHeight: labelHeight,
                  icon: Icons.book,
                  value: formatCompactNumber(topicsStudied, l10n.localeName),
                  label: l10n.topics,
                  accent: Theme.of(context).colorScheme.secondary,
                ),
                MetricCard(
                  minLabelHeight: labelHeight,
                  icon: Icons.quiz_outlined,
                  value: formatCompactNumber(
                    stats.totalAttempts,
                    l10n.localeName,
                  ),
                  label: l10n.totalQuestions,
                  accent: Theme.of(context).colorScheme.tertiary,
                ),
              ],
              columns: columns,
              gap: gap,
            );
          },
        ),
      ],
    );
  }
}
