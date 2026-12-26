import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import '../../../../l10n/generated/app_localizations.dart';

class CalendarViewWidget extends StatefulWidget {
  final PersonalLearningPlan plan;
  final List<RoadmapModel> roadmaps;
  final void Function(String topicId, String topicTitle, String subjectId)?
  onDayTap;

  /// Anchor for the weekday-header computation; defaults to
  /// `SystemClock().now()`. Injectable so tests can pin a date inside a
  /// DST-transition week (same seam as SessionAnalyticsWidget).
  final DateTime? asOf;

  const CalendarViewWidget({
    super.key,
    required this.plan,
    this.roadmaps = const [],
    this.onDayTap,
    this.asOf,
  });

  @override
  State<CalendarViewWidget> createState() => _CalendarViewWidgetState();
}

class _CalendarViewWidgetState extends State<CalendarViewWidget>
    with AutomaticKeepAliveClientMixin {
  late DateTime _currentMonth;

  @override
  void initState() {
    super.initState();
    final now = widget.asOf ?? SystemClock().now();
    _currentMonth = DateTime(now.year, now.month);
  }

  /// `_currentMonth` is seeded once in initState; without keep-alive the
  /// offscreen TabBarView page is disposed and the browsed month resets.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    final firstDay = DateTime(_currentMonth.year, _currentMonth.month, 1);
    final lastDay = DateTime(_currentMonth.year, _currentMonth.month + 1, 0);
    // Headers are Monday-first (see _buildDayHeaders), so the leading-empty-cell
    // offset must use the Monday-first encoding: Mon=0 ... Sun=6.
    final startWeekday = firstDay.weekday - 1;

    final rows = (startWeekday + lastDay.day + 6) ~/ 7;
    // Both date-keyed collections are identical for every day cell and only
    // change when the plan/roadmaps change, so they are built once here
    // instead of once per rendered cell (up to 31x per build).
    final milestoneDates = _getMilestoneDates();
    final dailyPlansByDate = _dailyPlansByDate();
    return Center(
      // The calendar is the only planner surface without the screen gutter
      // (#233). Applied around the 840dp column so desktop stays exactly on
      // the form column (x=180..1020 at 1200px, 120dp cells) while phones
      // pull in to the 12dp gutter (50.1dp cells at 375px). Horizontal only:
      // the grid's height contract (mainAxisExtent from bounds.maxHeight)
      // is unchanged.
      child: Padding(
        padding: ResponsiveUtils.screenPadding(context)
            .copyWith(top: 0, bottom: 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: ResponsiveUtils.formMaxWidth,
          ),
          child: Column(
            children: [
              _buildMonthHeader(theme, l10n),
              const SizedBox(height: 8),
              _buildDayHeaders(theme, l10n),
              const SizedBox(height: 4),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    // Seven columns cannot each be 48dp wide below 336dp: on
                    // the narrowest phones the whole cell is the tap target,
                    // a knowing exception to the 48dp minimum (#4039).
                    final cellWidth = bounds.maxWidth / 7;
                    final preferred = ResponsiveUtils.breakpointOf(context).isXs
                        ? cellWidth / .85
                        : math.min(cellWidth, bounds.maxHeight / rows);
                    final minimum =
                        MediaQuery.textScalerOf(context).scale(32) + 16;
                    return GridView.builder(
                      padding: EdgeInsets.zero,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisExtent: math.max(preferred, minimum),
                      ),
                      itemCount: startWeekday + lastDay.day,
                      itemBuilder: (context, index) {
                        if (index < startWeekday) {
                          return const SizedBox.shrink();
                        }
                        final day = index - startWeekday + 1;
                        final date = DateTime(
                          _currentMonth.year,
                          _currentMonth.month,
                          day,
                        );
                        return _buildDayCell(
                          context,
                          theme,
                          l10n,
                          date,
                          day,
                          milestoneDates,
                          dailyPlansByDate,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMonthHeader(ThemeData theme, AppLocalizations l10n) {
    final monthLabel = DateFormat.yMMM(l10n.localeName).format(_currentMonth);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Semantics(
          button: true,
          label: l10n.previous,
          child: IconButton(
            icon: Icon(Icons.chevron_left),
            tooltip: l10n.previous,
            onPressed: () {
              setState(() {
                _currentMonth = DateTime(
                  _currentMonth.year,
                  _currentMonth.month - 1,
                );
              });
            },
          ),
        ),
        // The gutter (#233) narrows the header on phones; at large text
        // scales the label must shrink instead of overflowing the row.
        Flexible(
          child: Semantics(
            header: true,
            label: monthLabel,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(monthLabel, style: theme.textTheme.titleMedium),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: l10n.next,
          child: IconButton(
            icon: Icon(Icons.chevron_right),
            tooltip: l10n.next,
            onPressed: () {
              setState(() {
                _currentMonth = DateTime(
                  _currentMonth.year,
                  _currentMonth.month + 1,
                );
              });
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDayHeaders(ThemeData theme, AppLocalizations l10n) {
    final now = widget.asOf ?? SystemClock().now();
    // Calendar-day arithmetic, not 24h Durations: across a DST
    // transition a local midnight is 23h/25h from the next one, so
    // `weekStart.add(Duration(days: i))` drifts off the calendar day
    // and the Sunday slot can render Monday's name. Constructing
    // each date directly (with normalization for month boundaries)
    // keeps every header on its own weekday in every timezone.
    final weekStart = DateTime(
      now.year,
      now.month,
      now.day - (now.weekday - 1),
    );
    final full = DateFormat.EEEE(l10n.localeName);
    final short = DateFormat.E(l10n.localeName);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth / 7 <
            MediaQuery.textScalerOf(context).scale(90);
        return Row(
          children: List.generate(7, (i) {
            final day = DateTime(
              weekStart.year,
              weekStart.month,
              weekStart.day + i,
            );
            final name = full.format(day);
            return Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    compact ? short.format(day) : name,
                    semanticsLabel: name,
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: AppWeight.title,
                    ),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }

  Set<DateTime> _getMilestoneDates() {
    final dates = <DateTime>{};
    for (final r in widget.roadmaps) {
      for (final m in r.milestones) {
        dates.add(m.deadline.dateOnly);
      }
    }
    return dates;
  }

  /// Keyed by calendar day: `DailyPlan.date` may carry a time of day, and
  /// the first plan for a day wins (same as the previous per-cell
  /// `where(...).firstOrNull` scan).
  Map<DateTime, DailyPlan> _dailyPlansByDate() {
    final byDate = <DateTime, DailyPlan>{};
    for (final p in widget.plan.dailyPlans) {
      byDate.putIfAbsent(p.date.dateOnly, () => p);
    }
    return byDate;
  }

  Widget _buildDayCell(
    BuildContext context,
    ThemeData theme,
    AppLocalizations l10n,
    DateTime date,
    int day,
    Set<DateTime> milestoneDates,
    Map<DateTime, DailyPlan> dailyPlansByDate,
  ) {
    final now = widget.asOf ?? SystemClock().now();
    final today = now.dateOnly;
    final isToday = date == today;
    final hasMilestone = milestoneDates.contains(date);

    final dailyPlan = dailyPlansByDate[date];

    final isRestDay = dailyPlan?.isRestDay ?? false;
    final hasTopics = (dailyPlan?.priorityTopics.length ?? 0) > 0;
    final isTappable =
        dailyPlan != null &&
        dailyPlan.priorityTopics.isNotEmpty &&
        widget.onDayTap != null;
    // Carry the state the pixels carry (today, rest day, milestone deadline)
    // into the semantics label so screen readers announce it (#3536).
    final dayLabel = <String>[
      DateFormat.MMMMd(l10n.localeName).format(date),
      if (isToday) l10n.today,
      if (isRestDay) l10n.calendarRestDay,
      if (hasMilestone) l10n.calendarMilestoneDeadline,
    ].join(', ');

    return Semantics(
      button: isTappable,
      label: dayLabel,
      child: InkWell(
        onTap: isTappable
            ? () {
                final first = dailyPlan.priorityTopics.first;
                widget.onDayTap!(
                  first.topicId,
                  first.topicTitle,
                  first.subjectId,
                );
              }
            : null,
        borderRadius: AppRadius.circularSm,
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: isToday
                ? theme.colorScheme.primaryContainer
                : isRestDay
                ? theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.3,
                  )
                : hasTopics
                ? theme.colorScheme.primary.withValues(alpha: 0.08)
                : null,
            borderRadius: AppRadius.circularSm,
            border: isToday
                ? Border.all(color: theme.colorScheme.primary, width: 2)
                : null,
          ),
          // Reserve the same inset as today's border in every cell.
          padding: isToday ? EdgeInsets.zero : const EdgeInsets.all(2),
          child: Column(
            children: [
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(16),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: Text(
                    '$day',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: isToday
                          ? AppWeight.emphasis
                          : AppWeight.regular,
                      color: isRestDay
                          ? theme.colorScheme.onSurfaceVariant
                          : null,
                    ),
                  ),
                ),
              ),
              if (dailyPlan != null && !dailyPlan.isRestDay)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      l10n.minutesCountMetric(dailyPlan.targetMinutes),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              if (hasMilestone)
                // Decorative dot: the milestone state is in the day label.
                ExcludeSemantics(
                  child: Container(
                    margin: const EdgeInsets.only(top: 2),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.tertiary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
