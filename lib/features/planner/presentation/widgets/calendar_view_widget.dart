import 'dart:math' as math;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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

  /// The day shown under the grid when cells are too small for durations.
  DateTime? _selectedDay;

  /// Tallest week row on a wide layout: the number, the duration and the
  /// milestone dot need no more (#4308).
  static const double _wideRowExtent = 72;

  /// Whether enlarged text no longer fits a duration inside one column.
  bool _detailBelow(BuildContext context, double cellWidth) {
    final scaled = MediaQuery.textScalerOf(context).scale(11);
    return scaled > 14 && cellWidth < scaled * 5;
  }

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
        padding: ResponsiveUtils.screenPadding(
          context,
        ).copyWith(top: 0, bottom: 0),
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
                        : math.min(
                            math.min(cellWidth, bounds.maxHeight / rows),
                            _wideRowExtent,
                          );
                    final minimum =
                        MediaQuery.textScalerOf(context).scale(32) + 16;
                    final detailBelow = _detailBelow(context, cellWidth);
                    final grid = GridView.builder(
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
                          detailBelow,
                        );
                      },
                    );
                    if (!detailBelow) return grid;
                    final today = (widget.asOf ?? SystemClock().now()).dateOnly;
                    final selected = _selectedDay ?? today;
                    final shown =
                        selected.year == _currentMonth.year &&
                        selected.month == _currentMonth.month;
                    if (!shown) return grid;
                    return Column(
                      children: [
                        Expanded(child: grid),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: bounds.maxHeight / 2,
                          ),
                          child: SingleChildScrollView(
                            child: _buildDayDetail(
                              theme,
                              l10n,
                              selected,
                              dailyPlansByDate[selected],
                            ),
                          ),
                        ),
                      ],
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
    final initial = DateFormat('EEEEE', l10n.localeName);
    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = constraints.maxWidth / 7;
        final scaler = MediaQuery.textScalerOf(context);
        final compact = slot < scaler.scale(90);
        // "Mon Tue Wed" run together at large text: single letters keep the
        // columns apart (#4286).
        final narrow = slot < scaler.scale(34);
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
                    narrow
                        ? initial.format(day)
                        : compact
                        ? short.format(day)
                        : name,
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
    bool detailBelow,
  ) {
    final now = widget.asOf ?? SystemClock().now();
    final today = now.dateOnly;
    final isToday = date == today;
    final hasMilestone = milestoneDates.contains(date);

    final dailyPlan = dailyPlansByDate[date];

    final isRestDay = dailyPlan?.isRestDay ?? false;
    final hasTopics = (dailyPlan?.priorityTopics.length ?? 0) > 0;
    final startsTutoring =
        dailyPlan != null &&
        dailyPlan.priorityTopics.isNotEmpty &&
        widget.onDayTap != null;
    // With the detail row a tap selects the day, and the row starts it.
    final isTappable = detailBelow || startsTutoring;
    final isSelected = detailBelow && date == (_selectedDay ?? today);
    final hasStudy = dailyPlan != null && !dailyPlan.isRestDay;
    // Carry the state the pixels carry (today, rest day, milestone deadline)
    // into the semantics label so screen readers announce it (#3536).
    final dayLabel = <String>[
      DateFormat.MMMMd(l10n.localeName).format(date),
      if (isToday) l10n.today,
      if (isRestDay) l10n.calendarRestDay,
      if (hasStudy) l10n.minutesCountMetric(dailyPlan.targetMinutes),
      if (hasMilestone) l10n.calendarMilestoneDeadline,
    ].join(', ');

    return Semantics(
      button: isTappable,
      selected: detailBelow ? isSelected : null,
      label: dayLabel,
      child: InkWell(
        onTap: detailBelow
            ? () => setState(() => _selectedDay = date)
            : startsTutoring
            ? () => _startDay(dailyPlan)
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
                : isSelected
                ? Border.all(color: theme.colorScheme.onSurface, width: 2)
                : null,
          ),
          // Reserve the same inset as today's border in every cell.
          padding: isToday || isSelected
              ? EdgeInsets.zero
              : const EdgeInsets.all(2),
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
              if (hasStudy && detailBelow)
                // The full duration is in the row below (#4276).
                ExcludeSemantics(
                  child: Container(
                    margin: const EdgeInsets.only(top: 4),
                    width: 16,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(AppRadius.mark),
                    ),
                  ),
                )
              else if (hasStudy)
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

  void _startDay(DailyPlan plan) {
    final first = plan.priorityTopics.first;
    widget.onDayTap!(first.topicId, first.topicTitle, first.subjectId);
  }

  Widget _buildDayDetail(
    ThemeData theme,
    AppLocalizations l10n,
    DateTime date,
    DailyPlan? plan,
  ) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Wrap(
          spacing: 16,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              [
                DateFormat.MMMd(l10n.localeName).format(date),
                if (plan != null && plan.isRestDay) l10n.calendarRestDay,
                if (plan != null && !plan.isRestDay)
                  l10n.minutesCountMetric(plan.targetMinutes),
              ].join(' · '),
              style: theme.textTheme.titleSmall,
            ),
            if (plan != null &&
                plan.priorityTopics.isNotEmpty &&
                widget.onDayTap != null)
              TextButton.icon(
                onPressed: () => _startDay(plan),
                icon: const Icon(Icons.smart_toy_outlined),
                label: Text(l10n.startTutoring),
              ),
          ],
        ),
      ),
    );
  }
}
