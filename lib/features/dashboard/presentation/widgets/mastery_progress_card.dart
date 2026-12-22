import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Calendar-day difference `a - b` in whole days. Both
/// arguments are local timestamps; the computation is done
/// on UTC-normalized dates so a DST transition (a 23h or
/// 25h calendar day) cannot shift the result the way
/// elapsed-time `difference().inDays` does.
int _calendarDayDiff(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcA.difference(utcB).inDays;
}

class MasteryProgressCard extends StatelessWidget {
  final MasterySnapshot? snapshot;

  /// Anchor for the days-since-update computation; defaults
  /// to `DateTime.now()`. Injectable so tests can pin a date
  /// across a DST transition (same seam as WeeklyChart).
  final DateTime? asOf;

  /// When provided, the card scopes its stats to this per-syllabus mastery
  /// (multi-syllabus support) instead of the overall snapshot. The
  /// [subjectTitle] is shown as a subtitle to make the active scope clear.
  final List<MasteryState>? syllabusMastery;

  /// Total number of topics in the selected syllabus. Mastery records only
  /// exist for attempted topics, so without this the filtered card would use
  /// the attempted count as denominator and inflate the mastery percentage.
  final int? syllabusTotalTopics;
  final String? subjectTitle;

  const MasteryProgressCard({
    super.key,
    this.snapshot,
    this.asOf,
    this.syllabusMastery,
    this.syllabusTotalTopics,
    this.subjectTitle,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final data = snapshot ?? const MasterySnapshot();
    final filtered = syllabusMastery != null;
    final masteryStates = syllabusMastery ?? const <MasteryState>[];

    bool isMastered(MasteryState m) =>
        m.masteryLevel.index >= MasteryLevel.proficient.index;
    bool isWeak(MasteryState m) => m.accuracy < 0.6;
    final masteredTopics = filtered
        ? masteryStates.where(isMastered).length
        : data.masteredTopics;
    // The syllabus topic count is the true denominator; the tracked states
    // only cover topics that already have a saved MasteryState. Never let the
    // denominator fall below the mastered count (e.g. a deleted topic keeps
    // its state) so the progress bar stays within 0..1.
    final syllabusTopics = syllabusTotalTopics ?? masteryStates.length;
    final totalTopics = filtered
        ? (syllabusTopics > masteredTopics ? syllabusTopics : masteredTopics)
        : data.totalTopics;
    final weakTopics = filtered
        ? masteryStates.where(isWeak).length
        : data.weakTopics;
    // A topic can be both mastered and weak, so count it once: subtracting
    // the two tiles could go below zero. A syllabus total also includes
    // never-attempted topics, hence "Remaining" rather than "In Progress".
    final otherTopics = math.max(
      0,
      filtered
          ? totalTopics -
              masteryStates.where((m) => isMastered(m) || isWeak(m)).length
          : data.totalTopics - masteredTopics - weakTopics,
    );
    final avgAccuracy = filtered
        ? (masteryStates.isNotEmpty
              ? masteryStates.fold<double>(0, (s, m) => s + m.accuracy) /
                    masteryStates.length
              : 0.0)
        : data.averageAccuracy;
    final avgReadiness = filtered
        ? (masteryStates.isNotEmpty
              ? masteryStates.fold<double>(0, (s, m) => s + m.readinessScore) /
                    masteryStates.length
              : 0.0)
        : data.avgReadiness;
    final masteryPercent = totalTopics > 0 ? masteredTopics / totalTopics : 0.0;

    final lastUpdated = data.lastUpdated;
    // Calendar-day arithmetic, not elapsed 24h periods:
    // across a DST transition a calendar day is 23h/25h, so
    // `difference().inDays` truncates the count (a 3-calendar-day
    // gap computes as 2) and the staleness badge and the
    // "N days ago" label fire a day late.
    final daysSinceUpdate = lastUpdated != null
        ? _calendarDayDiff(asOf ?? DateTime.now(), lastUpdated)
        : -1;

    // Only show the empty state when the syllabus itself has no topics.
    // With a known topic count, zero mastery records is 0% of N - not
    // "no data" - and must match the syllabus progress card.
    if (filtered && masteryStates.isEmpty && totalTopics == 0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context, l10n),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                l10n.noMasteryDataForSyllabus,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      );
    }

    final showSubjectTitle = filtered && subjectTitle != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, l10n),
        if (showSubjectTitle)
          Text(
            subjectTitle!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: AppWeight.title,
            ),
          ),
        if (daysSinceUpdate >= 3)
          Padding(
            padding: EdgeInsets.only(top: showSubjectTitle ? 8 : 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: daysSinceUpdate >= 7
                    ? Theme.of(context).colorScheme.errorContainer
                    : Theme.of(context).colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    daysSinceUpdate >= 7
                        ? Icons.warning_amber_rounded
                        : Icons.info_outline,
                    size: AppIconSize.small,
                    color: daysSinceUpdate >= 7
                        ? Theme.of(context).colorScheme.onErrorContainer
                        : Theme.of(context).colorScheme.tertiary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    l10n.mentorDaysAgo(daysSinceUpdate),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: daysSinceUpdate >= 7
                          ? Theme.of(context).colorScheme.onErrorContainer
                          : Theme.of(context).colorScheme.tertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (showSubjectTitle || daysSinceUpdate >= 3)
          const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _statColumn(
                context,
                '$totalTopics',
                l10n.totalTopics,
                Theme.of(context).colorScheme.primary,
              ),
            ),
            Expanded(
              child: _statColumn(
                context,
                '$masteredTopics',
                l10n.mastered,
                Theme.of(context).colorScheme.primary,
              ),
            ),
            Expanded(
              child: _statColumn(
                context,
                '$otherTopics',
                filtered ? l10n.remainingTopics : l10n.inProgress,
                Theme.of(context).colorScheme.tertiary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.xs),
          child: LinearProgressIndicator(
            value: masteryPercent,
            minHeight: AppTheme.regularProgressHeight,
            borderRadius: AppTheme.progressRadius,
            backgroundColor: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(
              _getProgressColor(context, masteryPercent),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12, runSpacing: 8, alignment: WrapAlignment.spaceBetween,
          children: [
            _miniStat(
              context,
              l10n.accuracy,
              formatPercent(
                avgAccuracy * 100,
                l10n.localeName,
                minFractionDigits: 0,
                maxFractionDigits: 0,
              ),
              AppTheme.progressColor(avgAccuracy, context),
            ),
            _miniStat(
              context,
              l10n.readiness,
              formatPercent(
                avgReadiness * 100,
                l10n.localeName,
                minFractionDigits: 0,
                maxFractionDigits: 0,
              ),
              Theme.of(context).colorScheme.tertiary,
            ),
            _miniStat(
              context,
              l10n.weakAreas,
              '$weakTopics',
              Theme.of(context).colorScheme.error,
            ),
          ],
        ),
      ],
    );
  }

  Widget _statColumn(
    BuildContext context,
    String value,
    String label,
    Color color,
  ) {
    return Column(
      children: [
        Text(value, style: AppTheme.kpiStyle(context, color: color)),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _miniStat(
    BuildContext context,
    String label,
    String value,
    Color color,
  ) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontWeight: AppWeight.emphasis,
            color: color,
            fontSize: Theme.of(context).textTheme.bodyLarge?.fontSize,
          ),
        ),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: Theme.of(context).textTheme.labelSmall?.fontSize,
          ),
        ),
      ],
    );
  }

  Color _getProgressColor(BuildContext context, double value) {
    return AppTheme.progressColor(value, context);
  }

  Widget _header(BuildContext context, AppLocalizations l10n) {
    return SectionHeader(icon: Icons.analytics, title: l10n.masteryOverview);
  }
}
