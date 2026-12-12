import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Whole calendar days from [a] to [b] (`b - a`). Both arguments
/// are local calendar midnights; the computation is done on
/// UTC-normalized dates so a DST transition (a 23h or 25h
/// calendar day) cannot shift the result the way elapsed-time
/// `difference().inDays` does.
int _calendarDaysBetween(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcB.difference(utcA).inDays;
}

class DailyActivityHeatmap extends StatefulWidget {
  final List<DailyTrendEntry> dailyTrend;

  /// Current time; overridable in tests. Defaults to [DateTime.now].
  final DateTime? now;

  const DailyActivityHeatmap({super.key, required this.dailyTrend, this.now});

  @override
  State<DailyActivityHeatmap> createState() => _DailyActivityHeatmapState();
}

class _DailyActivityHeatmapState extends State<DailyActivityHeatmap> {
  DateTime? _selectedDate;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static const double _cellGap = 2.0;

  // Alternating luminance gives adjacent steps 3:1 contrast. The inset
  // bar grows with activity so the ordering also works without color.
  static const _lightLevels = [
    Color(0xFFCDCDCD),
    Color(0xFF388051),
    Color(0xFF062015),
    Color(0xFF24836F),
    Color(0xFF00192B),
  ];
  static const _darkLevels = [
    Color(0xFF2C2C2C),
    Color(0xFF389259),
    Color(0xFFE0FFEB),
    Color(0xFF258F91),
    Color(0xFFF0FDFF),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    final sorted = List<DailyTrendEntry>.from(widget.dailyTrend)
      ..sort((a, b) => a.date.compareTo(b.date));

    final dateMap = <DateTime, DailyTrendEntry>{};
    for (final entry in sorted) {
      dateMap[entry.date.dateOnly] = entry;
    }

    final today = (widget.now ?? DateTime.now()).dateOnly;
    final endDate = today;
    // GitHub-style grid: always span at least the trailing year, aligned
    // to the start of the week (Monday) so the fixed row labels
    // (row 0 = Monday) match the actual weekday of every row. Days with
    // no recorded activity still render as grey cells instead of
    // leaving gaps.
    final daysSinceMonday = today.weekday - DateTime.monday;
    final yearStart = DateTime(
      today.year,
      today.month,
      today.day - daysSinceMonday - 52 * 7,
    );
    final firstActivity = sorted.firstOrNull?.date.dateOnly ?? today;
    final startDate = firstActivity.isBefore(yearStart)
        ? DateTime(
            firstActivity.year,
            firstActivity.month,
            firstActivity.day - (firstActivity.weekday - DateTime.monday),
          )
        : yearStart;

    final totalDays = _calendarDaysBetween(startDate, endDate) + 1;
    final weeksCount = (totalDays / 7).ceil();

    final columns = <List<DailyTrendEntry?>>[];
    for (var w = 0; w < weeksCount; w++) {
      final column = <DailyTrendEntry?>[];
      for (var d = 0; d < 7; d++) {
        final dayOffset = w * 7 + d;
        final date = DateTime(
          startDate.year,
          startDate.month,
          startDate.day + dayOffset,
        );
        if (date.isAfter(endDate)) {
          column.add(null);
        } else {
          // In-range day without activity: a zero entry renders the grey
          // "no activity" cell (and its semantics label) like GitHub.
          column.add(
            dateMap[date.dateOnly] ?? DailyTrendEntry(date: date, attempts: 0),
          );
        }
      }
      columns.add(column);
    }

    final weekdays = DateFormat.EEEE(
      l10n.localeName,
    ).dateSymbols.NARROWWEEKDAYS;
    final dayLabels = [
      for (var i = 1; i <= 7; i++)
        i == 1 || i == 3 || i == 5 ? weekdays[i] : '',
    ];
    final days = columns
        .expand((week) => week)
        .whereType<DailyTrendEntry>()
        .toList();
    final selected = _selectedDate == null
        ? days.last
        : days.firstWhere(
            (day) => day.date == _selectedDate,
            orElse: () => days.last,
          );
    final index = _calendarDaysBetween(startDate, selected.date);

    final monthLabels = _computeMonthLabels(columns, startDate, l10n);

    final palette = theme.brightness == Brightness.dark
        ? _darkLevels
        : _lightLevels;
    final labelStyle = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Keep seven rows compact at large scales. Only the short axis labels
    // are capped. Full dates, day details and the legend keep the user's scale.
    final axisScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.4);
    final labelPainter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: axisScaler,
    );
    Size labelSize(String text) {
      labelPainter.text = TextSpan(text: text, style: labelStyle);
      labelPainter.layout();
      return labelPainter.size;
    }

    final lineHeight = labelSize('M').height.ceilToDouble();
    final dayWidth = dayLabels
        .map((label) => labelSize(label).width)
        .reduce(math.max)
        .ceilToDouble();
    final monthWidths = monthLabels
        .map((label) => labelSize(label.text).width.ceilToDouble())
        .toList();
    labelPainter.dispose();
    final cellSize = math.max(14.0, lineHeight);
    final rowPitch = math.max(24.0, cellSize + _cellGap);
    // Put endpoints on a separate baseline. A partial month may share
    // its only week with the first day of the next month.
    final monthHeight = lineHeight * 2 + 4;
    final gridWidth = columns.length * rowPitch;

    void select(DailyTrendEntry entry) {
      setState(() => _selectedDate = entry.date);
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      // The reversed viewport measures offsets from the latest week.
      final week = _calendarDaysBetween(startDate, entry.date) ~/ 7;
      final near = (columns.length - 1 - week) * rowPitch;
      final far = near + rowPitch;
      final viewportEnd = position.pixels + position.viewportDimension;
      if (near < position.pixels) {
        _scroll.jumpTo(near.clamp(0, position.maxScrollExtent));
      } else if (far > viewportEnd) {
        _scroll.jumpTo(
          (far - position.viewportDimension).clamp(0, position.maxScrollExtent),
        );
      }
    }

    void page(int direction) {
      if (!_scroll.hasClients) return;
      final visibleWeeks = math.max(
        1,
        (_scroll.position.viewportDimension / rowPitch).floor() - 1,
      );
      final position = _scroll.position;
      final offset = position.pixels - direction * visibleWeeks * rowPitch;
      _scroll.jumpTo(offset.clamp(0, position.maxScrollExtent));
      final newIndex = (index + direction * visibleWeeks * 7).clamp(
        0,
        days.length - 1,
      );
      select(days[newIndex]);
    }

    Widget monthBand(double stripWidth) => SizedBox(
      height: monthHeight,
      child: AnimatedBuilder(
        animation: _scroll,
        builder: (context, child) {
          final offset = _scroll.hasClients ? _scroll.offset : 0.0;
          final start = gridWidth - stripWidth - offset;
          final end = gridWidth - offset;
          final labels = <Widget>[];
          var left = start;
          var yearLeft = start;
          for (var i = 0; i < monthLabels.length; i++) {
            final anchor = monthLabels[i].offset * rowPitch;
            if (anchor >= end) break;
            if (i + 1 < monthLabels.length &&
                monthLabels[i + 1].offset * rowPitch <= start &&
                !(i == 0 && start <= 0)) {
              continue;
            }
            final width = monthWidths[i];
            final endpoint = i == 0 || i == monthLabels.length - 1;
            final x = math.max(
              endpoint ? yearLeft : left,
              math.min(anchor, end - width),
            );
            if (x + width > end) continue;
            labels.add(
              PositionedDirectional(
                start: x,
                top: endpoint ? 0 : lineHeight,
                child: Text(
                  monthLabels[i].text,
                  textScaler: axisScaler,
                  style: labelStyle,
                ),
              ),
            );
            if (endpoint) {
              yearLeft = x + width + 4;
            } else {
              left = x + width + 4;
            }
          }
          return Stack(children: labels);
        },
      ),
    );

    Widget weeks() => Row(
      children: [
        for (final column in columns)
          Column(
            children: [
              for (final entry in column)
                SizedBox.square(
                  dimension: rowPitch,
                  child: entry == null
                      ? null
                      : Tooltip(
                          excludeFromSemantics: true,
                          message: _semanticLabel(entry, l10n),
                          child: GestureDetector(
                            key: ValueKey(entry.date),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => select(entry),
                            child: Center(
                              child: _swatch(
                                entry.compositeScore <= 0
                                    ? 0
                                    : (entry.compositeScore * 4).ceil().clamp(
                                        1,
                                        4,
                                      ),
                                palette,
                                cellSize,
                                selected: entry.date == _selectedDate,
                              ),
                            ),
                          ),
                        ),
                ),
            ],
          ),
      ],
    );

    final rtl = Directionality.of(context) == TextDirection.rtl;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Fit whole weeks at both ends of the reversed viewport and keep
        // the legend aligned with the last column on wider screens.
        final available = constraints.maxWidth - dayWidth - 4;
        final stripWidth = available >= gridWidth
            ? gridWidth
            : math.max(1, (available / rowPitch).floor()) * rowPitch;

        return Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: SizedBox(
            width: stripWidth + dayWidth + 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  icon: Icons.calendar_view_day,
                  title: l10n.heatmapTitle,
                ),
                const SizedBox(height: 12),
                Semantics(
                  container: true,
                  excludeSemantics: true,
                  label: l10n.heatmapDays(
                    dateMap.values.where((entry) => entry.attempts > 0).length,
                  ),
                  value: _semanticLabel(selected, l10n),
                  onTap: () => select(selected),
                  onScrollLeft: () => page(rtl ? -1 : 1),
                  onScrollRight: () => page(rtl ? 1 : -1),
                  increasedValue: index + 1 < days.length
                      ? _semanticLabel(days[index + 1], l10n)
                      : null,
                  decreasedValue: index > 0
                      ? _semanticLabel(days[index - 1], l10n)
                      : null,
                  onIncrease: index + 1 < days.length
                      ? () => select(days[index + 1])
                      : null,
                  onDecrease: index > 0 ? () => select(days[index - 1]) : null,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        children: [
                          SizedBox(height: monthHeight),
                          for (final label in dayLabels)
                            SizedBox(
                              height: rowPitch,
                              width: dayWidth,
                              child: Center(
                                child: Text(
                                  label,
                                  style: labelStyle,
                                  textScaler: axisScaler,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Scrollbar(
                            controller: _scroll,
                            thumbVisibility: stripWidth < gridWidth,
                            child: SingleChildScrollView(
                              padding: EdgeInsets.only(
                                bottom: stripWidth < gridWidth ? 12 : 0,
                              ),
                              scrollDirection: Axis.horizontal,
                              controller: _scroll,
                              reverse: true,
                              child: SizedBox(
                                width: gridWidth,
                                child: Column(
                                  children: [monthBand(stripWidth), weeks()],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                _buildLegend(l10n, labelStyle, palette, cellSize),
                if (_selectedDate != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _semanticLabel(selected, l10n),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _swatch(
    int level,
    List<Color> palette,
    double size, {
    bool selected = false,
  }) {
    final color = palette[level];
    final ink = color.computeLuminance() > 0.4 ? Colors.black : Colors.white;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.bottomCenter,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppRadius.mark),
        // Retain the ramp contrast inside the cell. The outline also
        // distinguishes an empty day from either a card or a bare scaffold.
        border: selected
            ? Border.all(color: ink, width: 2)
            : level == 0
            ? Border.all(color: ink.withValues(alpha: .28))
            : null,
      ),
      child: level == 0
          ? null
          : Container(
              width: size * 0.35,
              height: size * level / 5,
              margin: const EdgeInsets.only(bottom: 1),
              color: ink,
            ),
    );
  }

  Widget _buildLegend(
    AppLocalizations l10n,
    TextStyle labelStyle,
    List<Color> palette,
    double size,
  ) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(l10n.heatLess, style: labelStyle),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: _cellGap,
            children: [
              for (var level = 0; level < palette.length; level++)
                _swatch(level, palette, size),
            ],
          ),
          Text(l10n.heatMore, style: labelStyle),
        ],
      ),
    );
  }

  String _tooltipText(DailyTrendEntry entry, AppLocalizations l10n) {
    final dateStr = DateFormat.yMMMd(l10n.localeName).format(entry.date);
    final focusMinutes = entry.focusSeconds ~/ 60;
    final focusStr = l10n.minutesShort(focusMinutes);
    return l10n.heatmapTooltip(
      dateStr,
      entry.attempts,
      entry.accuracy.round(),
      focusStr,
      entry.sessions,
    );
  }

  String _semanticLabel(DailyTrendEntry entry, AppLocalizations l10n) {
    final dateStr = DateFormat.yMMMd(l10n.localeName).format(entry.date);
    if (entry.attempts == 0) {
      return '$dateStr: ${l10n.heatmapNoActivity}';
    }
    return _tooltipText(entry, l10n);
  }

  List<_MonthLabel> _computeMonthLabels(
    List<List<DailyTrendEntry?>> columns,
    DateTime startDate,
    AppLocalizations l10n,
  ) {
    final labels = <_MonthLabel>[];
    final monthFormat = DateFormat.MMM(l10n.localeName);
    final lastDay = columns.last.whereType<DailyTrendEntry>().last.date;
    labels.add(_MonthLabel(text: monthFormat.format(startDate), offset: 0));
    for (
      var month = DateTime(startDate.year, startDate.month + 1);
      !month.isAfter(lastDay);
      month = DateTime(month.year, month.month + 1)
    ) {
      labels.add(
        _MonthLabel(
          text: monthFormat.format(month),
          offset: _calendarDaysBetween(startDate, month) ~/ 7,
        ),
      );
    }
    final withYear = DateFormat.yMMM(l10n.localeName);
    // Name both endpoints, including years where the first and last
    // month are the same. Keep the final date accurate in a partial week.
    labels[0] = _MonthLabel(text: withYear.format(startDate), offset: 0);
    labels.last = _MonthLabel(
      text: withYear.format(
        columns.last.whereType<DailyTrendEntry>().last.date,
      ),
      offset: labels.last.offset,
    );
    return labels;
  }
}

class _MonthLabel {
  final String text;
  final int offset;

  const _MonthLabel({required this.text, required this.offset});
}
