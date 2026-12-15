import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class PlanAdherenceCard extends StatelessWidget {
  final double averageAdherence;
  final double weeklyAdherence;
  final int daysSinceLastActivity;

  /// Adherence-summary extras (#1801), all optional so existing
  /// callers/tests that only pass the two headline percentages keep
  /// rendering unchanged. The summary section is shown when any of
  /// these is supplied (a non-empty [weeklyTrend] counts, even when
  /// every day scored 0).
  final int currentStreak;
  final int bestStreak;
  final int lowAdherenceDays;

  /// Mean adherence per day for the last 7 days, oldest first.
  final List<double> weeklyTrend;

  const PlanAdherenceCard({
    super.key,
    required this.averageAdherence,
    required this.weeklyAdherence,
    this.daysSinceLastActivity = 0,
    this.currentStreak = 0,
    this.bestStreak = 0,
    this.lowAdherenceDays = 0,
    this.weeklyTrend = const [],
  });

  bool get _showSummary =>
      weeklyTrend.isNotEmpty ||
      currentStreak > 0 ||
      bestStreak > 0 ||
      lowAdherenceDays > 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(icon: Icons.event_note, title: l10n.planAdherence),
        if (daysSinceLastActivity >= 1) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.info_outline,
                  size: AppIconSize.small,
                  color: Theme.of(context).colorScheme.tertiary,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.welcomeBackDays(daysSinceLastActivity),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: _buildAdherenceMetric(
                context,
                l10n.overall,
                formatPercent(
                  averageAdherence * 100,
                  l10n.localeName,
                  minFractionDigits: 0,
                  maxFractionDigits: 0,
                ),
                averageAdherence,
              ),
            ),
            Expanded(
              child: _buildAdherenceMetric(
                context,
                l10n.thisWeek,
                formatPercent(
                  weeklyAdherence * 100,
                  l10n.localeName,
                  minFractionDigits: 0,
                  maxFractionDigits: 0,
                ),
                weeklyAdherence,
              ),
            ),
          ],
        ),
        if (_showSummary) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildCountMetric(
                  context,
                  l10n.currentStreakLabel,
                  currentStreak,
                ),
              ),
              Expanded(
                child: _buildCountMetric(
                  context,
                  l10n.bestStreak,
                  bestStreak,
                ),
              ),
              Expanded(
                child: _buildCountMetric(
                  context,
                  l10n.lowAdherenceDays,
                  lowAdherenceDays,
                ),
              ),
            ],
          ),
          if (weeklyTrend.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              l10n.adherenceWeeklyTrend,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            _buildTrendBars(context, l10n),
          ],
        ],
      ],
    );
  }

  Widget _buildCountMetric(BuildContext context, String label, int value) {
    return Column(
      children: [
        Text(value.toString(), style: AppTheme.kpiStyle(context)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _buildTrendBars(BuildContext context, AppLocalizations l10n) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final score in weeklyTrend)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 6 + 42 * score.clamp(0.0, 1.0),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: score >= 0.5
                        ? colorScheme.primary
                        : colorScheme.error,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  formatPercent(
                    score * 100,
                    l10n.localeName,
                    minFractionDigits: 0,
                    maxFractionDigits: 0,
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildAdherenceMetric(
    BuildContext context,
    String label,
    String value,
    double score,
  ) {
    final color = score >= 0.7
        ? Theme.of(context).colorScheme.primary
        : score >= 0.4
        ? Theme.of(context).colorScheme.tertiary
        : Theme.of(context).colorScheme.error;
    return Column(
      children: [
        Text(value, style: AppTheme.kpiStyle(context, color: color)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
