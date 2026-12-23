import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SummaryRow extends StatelessWidget {
  final OverallStats? overallStats;
  final bool _isLoading;

  const SummaryRow({super.key, this.overallStats}) : _isLoading = false;

  const SummaryRow.loading({super.key})
    : overallStats = null,
      _isLoading = true;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final stats = overallStats ?? const OverallStats();
    final accuracy = stats.accuracy;
    final hasAttempts = stats.totalAttempts > 0;
    final accuracyColor = hasAttempts
        ? AppTheme.progressColor(accuracy / 100.0, context)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final totalHours = stats.totalStudyTimeHours.toDouble();
    final dailyActivity = stats.dailyActivity;
    final topicsStudied = stats.topicsStudied;
    // The plain word reads as if there were none.
    final topicsLabel = R99Style.maybeOf(context) == null
        ? l10n.topics
        : l10n.topicsStudied;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(icon: Icons.summarize, title: l10n.summary),
        LayoutBuilder(
          builder: (context, constraints) {
            // Budget for the largest gap so identical card widths always
            // use the same columns, even across window breakpoints.
            const minTileWidth = 160.0;
            const maxGap = 20.0;
            bool fits(int count) =>
                constraints.maxWidth >=
                count * minTileWidth + (count - 1) * maxGap;
            final columns = fits(5)
                ? 5
                : fits(3)
                ? 3
                : 2;
            final gap = ResponsiveUtils.verticalSpacing(context);
            const tilePadding = EdgeInsets.all(8);
            final painter = TextPainter(
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.localeOf(context),
            );
            final labels = [
              l10n.accuracy,
              l10n.studyTime,
              l10n.attemptsToday,
              topicsLabel,
              l10n.totalAttempts,
            ];
            final heights = <double>[];
            for (final (index, label) in labels.indexed) {
              final row = index ~/ columns;
              if (row == heights.length) heights.add(0);
              // The last row shares the available width among its tiles.
              final count = (labels.length - row * columns).clamp(1, columns);
              final width = (constraints.maxWidth - (count - 1) * gap) / count;
              final space =
                  width - tilePadding.horizontal - 2; // Gradient border.
              painter.text = TextSpan(
                text: label,
                style: Theme.of(context).textTheme.bodySmall,
              );
              painter.layout(maxWidth: space.clamp(1.0, double.infinity));
              if (painter.height > heights[row]) heights[row] = painter.height;
            }
            painter.dispose();
            final metrics = [
              MetricCard(
                borderRadius: AppRadius.sm,
                padding: tilePadding,
                minLabelHeight: heights[0 ~/ columns],
                icon: Icons.check_circle,
                value: hasAttempts
                    ? formatPercentWhole(accuracy.toDouble(), l10n.localeName)
                    : l10n.accuracyNotAvailable,
                label: l10n.accuracy,
                accent: accuracyColor,
                valueColor: accuracyColor,
              ),
              MetricCard(
                borderRadius: AppRadius.sm,
                padding: tilePadding,
                minLabelHeight: heights[1 ~/ columns],
                icon: Icons.timer,
                value: formatDecimal(
                  totalHours,
                  l10n.localeName,
                  minFractionDigits: 1,
                  maxFractionDigits: 1,
                ),
                unit: l10n.hoursUnit,
                label: l10n.studyTime,
                accent: Theme.of(context).colorScheme.primary,
              ),
              MetricCard(
                borderRadius: AppRadius.sm,
                padding: tilePadding,
                minLabelHeight: heights[2 ~/ columns],
                icon: Icons.trending_up,
                value: formatCompactNumber(dailyActivity, l10n.localeName),
                label: l10n.attemptsToday,
                accent: Theme.of(context).colorScheme.tertiary,
              ),
              MetricCard(
                borderRadius: AppRadius.sm,
                padding: tilePadding,
                minLabelHeight: heights[3 ~/ columns],
                icon: Icons.book,
                value: formatCompactNumber(topicsStudied, l10n.localeName),
                label: topicsLabel,
                accent: Theme.of(context).colorScheme.secondary,
              ),
              MetricCard(
                borderRadius: AppRadius.sm,
                padding: tilePadding,
                minLabelHeight: heights[4 ~/ columns],
                icon: Icons.quiz_outlined,
                value: formatCompactNumber(
                  stats.totalAttempts,
                  l10n.localeName,
                ),
                label: l10n.totalAttempts,
                accent: Theme.of(context).colorScheme.tertiary,
              ),
            ];
            final rows = ResponsiveUtils.cardRows(
              _isLoading
                  ? [
                      // Use the tile layout to reserve space for localized labels.
                      for (final metric in metrics)
                        Stack(
                          children: [
                            Opacity(opacity: 0, child: metric),
                            const Positioned.fill(
                              child: ShimmerWidget(
                                width: double.infinity,
                                height: double.infinity,
                              ),
                            ),
                          ],
                        ),
                    ]
                  : metrics,
              columns: columns,
              gap: gap,
            );
            return _isLoading
                ? Semantics(
                    label: l10n.loading,
                    liveRegion: true,
                    excludeSemantics: true,
                    child: rows,
                  )
                : rows;
          },
        ),
      ],
    );
  }
}
