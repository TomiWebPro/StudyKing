import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider;
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/animated_bar_chart.dart';
import 'package:studyking/core/widgets/chart_legend.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class WeeklyChart extends ConsumerWidget {
  final List<WeeklyTrendEntry> weeklyTrend;

  /// Anchor for the fallback weekday-label computation; defaults
  /// to `DateTime.now()`. Injectable so tests can pin a date inside
  /// a DST-transition week (same seam as CalendarViewWidget).
  final DateTime? asOf;

  const WeeklyChart({super.key, required this.weeklyTrend, this.asOf});

  Map<String, int> _fallbackDayLabels(String localeName) {
    final now = asOf ?? DateTime.now();
    // Calendar-day arithmetic, not 24h Durations: across a DST
    // transition a local midnight is 23h/25h from the next one, so
    // `startOfWeek.add(Duration(days: i))` drifts off the calendar
    // day and the Sunday slot can render Monday's name (which also
    // collides in the label map, dropping Sunday entirely). Construct
    // each date directly (with normalization for month boundaries)
    // to keep every label on its own weekday in every timezone.
    final startOfWeek = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    return {
      for (var i = 0; i < 7; i++)
        DateFormat.E(localeName).format(
          DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day + i),
        ): 0,
    };
  }

  /// How many calendar weeks before the newest entry [item] is.
  ///
  /// Derived from the entry's week start (date-based), never from its
  /// list position, so a bar's label always matches its own week even
  /// if the producer's order changes. Falls back to the legacy
  /// index contract only when no dates are available.
  int _weeksAgo(
    WeeklyTrendEntry item,
    DateTime? newestWeekStart,
    int index,
  ) {
    final start = item.weekStart;
    if (start == null || newestWeekStart == null) {
      // Legacy entries without dates: the tracker's documented order is
      // most-recent-first, so position 0 is the newest week.
      return index;
    }
    // Whole calendar days, not elapsed time: across a DST transition two
    // week starts are 6d23h apart and truncate to 6 days.
    return (calendarDaysBetween(newestWeekStart, start) / 7).round();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final trend = weeklyTrend.take(7).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Icon(Icons.show_chart, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Semantics(
                headingLevel: 2,
                child: Text(
                  l10n.weeklyActivity,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
        if (trend.isEmpty)
          AnimatedBarChart(
            data: _fallbackDayLabels(l10n.localeName),
            accentColor: theme.colorScheme.primary,
            reduceMotion: ref.watch(settingsProvider).reduceMotion,
            semanticsLabelBuilder: (day, count) =>
                '$day: $count ${l10n.sessionsLabel}',
          )
        else
          _buildChart(trend, l10n, theme, ref),
      ],
    );
  }

  Widget _buildChart(
    List<WeeklyTrendEntry> trend,
    AppLocalizations l10n,
    ThemeData theme,
    WidgetRef ref,
  ) {
    // Keep the producer's most-recent-first order: the newest week is
    // the first bar (labelled "This Week") and no widget-side reversal
    // can disagree with the tracker's contract. Labels come from each
    // entry's own week start, not from its position in this list.
    // Newest week start = "now" anchor for the "N weeks ago" labels.
    DateTime? newestWeekStart;
    for (final entry in trend) {
      final start = entry.weekStart;
      if (start != null &&
          (newestWeekStart == null || start.isAfter(newestWeekStart))) {
        newestWeekStart = start;
      }
    }

    final chartData = <String, int>{};
    final gapWeeks = <String>{};
    for (var i = 0; i < trend.length; i++) {
      final item = trend[i];
      final weeksAgo = _weeksAgo(item, newestWeekStart, i);
      final weekLabel = weeksAgo == 0
          ? l10n.thisWeek
          : l10n.weekNumber(weeksAgo);
      chartData[weekLabel] = item.attempts;
      if (item.isGap) {
        gapWeeks.add(weekLabel);
      }
    }

    return Column(
      children: [
        AnimatedBarChart(
          data: chartData,
          accentColor: theme.colorScheme.primary,
          reduceMotion: ref.watch(settingsProvider).reduceMotion,
          gapWeeks: gapWeeks,
          semanticsLabelBuilder: (day, count) => gapWeeks.contains(day)
              ? l10n.noActivity
              : '$day: $count ${l10n.sessionsLabel}',
        ),
        if (gapWeeks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ChartLegendEntry(
                label: l10n.noActivity,
                color: theme.colorScheme.outlineVariant,
                outlined: true,
              ),
            ),
          ),
      ],
    );
  }
}
