import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/chart_legend.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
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

  // One ink that gets stronger: the 1999 interface reads its legend from one
  // end to the other. The bar keeps the steps apart for those who cannot.
  static const _paperLevels = [
    Color(0xFFD9CFBE),
    Color(0xFFBE8D62),
    Color(0xFF935A33),
    Color(0xFF5E3319),
    Color(0xFF220F06),
  ];
  static const _nightLevels = [
    Color(0xFF2B2724),
    Color(0xFF70472B),
    Color(0xFFB26A3C),
    Color(0xFFE3A877),
    Color(0xFFFFF6E8),
  ];
  /// The colours from no activity to the highest band.
  @visibleForTesting
  static List<Color> levelsOf(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    return theme.extension<R99Style>() == null
        ? (dark ? _darkLevels : _lightLevels)
        : (dark ? _nightLevels : _paperLevels);
  }

  @override
  State<DailyActivityHeatmap> createState() => _DailyActivityHeatmapState();
}

class _DailyActivityHeatmapState extends State<DailyActivityHeatmap> {
  DateTime? _selectedDate;
  bool _hasFocus = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static const double _cellGap = 2.0;
  static const int _highestQuestionBand = 31;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _buildGrid(context, constraints.maxWidth),
  );

  Widget _buildGrid(BuildContext context, double width) {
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
      // Row 0 is Monday; the symbols start at Sunday (#257).
      for (var row = 0; row < 7; row++)
        row == 0 || row == 2 || row == 4 ? weekdays[row + 1] : '',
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

    final palette = DailyActivityHeatmap.levelsOf(theme);
    final labelStyle = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Axis labels keep the user's text scale; the cells grow with them and
    // the grid scrolls, leaving out months that have no room.
    final axisScaler = MediaQuery.textScalerOf(context);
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
    // Only every second row is named, so a tall label may reach into the
    // rows beside it instead of stretching the grid.
    final rowPitch = math.max(24.0, (lineHeight * .75).ceilToDouble());
    final cellSize = math.min(math.max(14.0, lineHeight), rowPitch - _cellGap);
    // Put endpoints on a separate baseline. A partial month may share
    // its only week with the first day of the next month.
    final monthHeight = lineHeight * 2 + 4;
    // Fit a full year on wider cards while keeping weeks whole on phones.
    final available = width - dayWidth - 4;
    final fit = available / columns.length;
    final weekPitch = fit >= 20 ? math.min(fit, rowPitch) : rowPitch;
    final gridWidth = fit >= 20
        ? math.min(available, columns.length * weekPitch)
        : columns.length * weekPitch;
    final stripWidth = available >= gridWidth
        ? gridWidth
        : math.max(1, (available / weekPitch).floor()) * weekPitch;

    void select(DailyTrendEntry entry) {
      setState(() => _selectedDate = entry.date);
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      // The reversed viewport measures offsets from the latest week.
      final week = _calendarDaysBetween(startDate, entry.date) ~/ 7;
      final near = (columns.length - 1 - week) * weekPitch;
      final far = near + weekPitch;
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
        (_scroll.position.viewportDimension / weekPitch).floor() - 1,
      );
      final position = _scroll.position;
      final offset = position.pixels - direction * visibleWeeks * weekPitch;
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
            final anchor = monthLabels[i].offset * weekPitch;
            if (anchor >= end) break;
            if (i + 1 < monthLabels.length &&
                monthLabels[i + 1].offset * weekPitch <= start &&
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

    Widget daySwatch(DailyTrendEntry entry) {
      final level = switch (entry.attempts) {
        <= 0 => 0,
        <= 5 => 1,
        <= 15 => 2,
        < _highestQuestionBand => 3,
        _ => 4,
      };
      return ChartRampSwatch(
        color: palette[level],
        size: cellSize,
        level: level,
        selected: entry.date == selected.date,
      );
    }

    Widget weeks() => Row(
      children: [
        for (final column in columns)
          Column(
            children: [
              for (final entry in column)
                SizedBox(
                  width: weekPitch,
                  height: rowPitch,
                  child: entry == null
                      ? null
                      : Tooltip(
                          excludeFromSemantics: true,
                          message: _semanticLabel(entry, l10n),
                          child: Center(
                            key: ValueKey(entry.date),
                            child: daySwatch(entry),
                          ),
                        ),
                ),
            ],
          ),
      ],
    );

    final rtl = Directionality.of(context) == TextDirection.rtl;
    void step(int delta) =>
        select(days[(index + delta).clamp(0, days.length - 1)]);

    Widget keyboardGrid(Widget child) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            step(rtl ? 1 : -1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            step(rtl ? -1 : 1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => page(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => page(1),
        const SingleActivator(LogicalKeyboardKey.home): () =>
            select(days.first),
        const SingleActivator(LogicalKeyboardKey.end): () => select(days.last),
        const SingleActivator(LogicalKeyboardKey.enter): () => select(selected),
        const SingleActivator(LogicalKeyboardKey.space): () => select(selected),
      },
      child: Focus(
        debugLabel: 'DailyActivityHeatmap',
        includeSemantics: false,
        onFocusChange: (focused) => setState(() => _hasFocus = focused),
        child: DecoratedBox(
          key: const ValueKey('heatmap-focus'),
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: _hasFocus
                ? Border.all(color: theme.colorScheme.onSurface, width: 2)
                : null,
          ),
          child: child,
        ),
      ),
    );

    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              icon: Icons.calendar_view_day,
              title: l10n.heatmapTitle,
            ),
            Semantics(
              container: true,
              excludeSemantics: true,
              focusable: true,
              focused: _hasFocus,
              label: l10n.heatmapDays(
                dateMap.values.where((entry) => entry.attempts > 0).length,
              ),
              value: _semanticLabel(selected, l10n),
              onScrollLeft: () => page(rtl ? -1 : 1),
              onScrollRight: () => page(rtl ? 1 : -1),
              increasedValue: index + 1 < days.length
                  ? _semanticLabel(days[index + 1], l10n)
                  : null,
              decreasedValue: index > 0
                  ? _semanticLabel(days[index - 1], l10n)
                  : null,
              onIncrease: index + 1 < days.length ? () => step(1) : null,
              onDecrease: index > 0 ? () => step(-1) : null,
              child: keyboardGrid(
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        SizedBox(height: monthHeight),
                        for (final label in dayLabels)
                          SizedBox(
                            height: rowPitch,
                            width: dayWidth,
                            child: OverflowBox(
                              maxHeight: rowPitch * 2,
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
                    SizedBox(
                      width: stripWidth,
                      child: ScrollbarTheme(
                        data: ScrollbarTheme.of(context).copyWith(
                          thumbColor: WidgetStatePropertyAll(
                            theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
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
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ChartLegendRamp(
                lowLabel: l10n.heatmapZeroQuestions,
                highLabel: l10n.heatmapQuestionsOrMore(_highestQuestionBand),
                colors: palette,
                cellSize: cellSize,
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: l10n.previous,
                  onPressed: index > 0 ? () => step(-1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text.rich(
                      _readout(selected, l10n),
                      // A date keeps its order in a mirrored layout (#4314).
                      textDirection: WidgetsLocalizations.of(
                        context,
                      ).textDirection,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.next,
                  onPressed: index + 1 < days.length ? () => step(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The selected day in words, with its date set apart from the figures.
  TextSpan _readout(DailyTrendEntry entry, AppLocalizations l10n) {
    final text = _semanticLabel(entry, l10n);
    final date = DateFormat.yMMMd(l10n.localeName).format(entry.date);
    if (!text.startsWith(date)) return TextSpan(text: text);
    return TextSpan(
      children: [
        TextSpan(
          text: date,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: text.substring(date.length)),
      ],
    );
  }

  String _tooltipText(DailyTrendEntry entry, AppLocalizations l10n) {
    final dateStr = DateFormat.yMMMd(l10n.localeName).format(entry.date);
    final focusMinutes = entry.focusSeconds ~/ 60;
    final focusStr = l10n.minutesShort(focusMinutes);
    return l10n.heatmapTooltip(
      dateStr,
      entry.attempts,
      formatPercentWhole(entry.accuracy, l10n.localeName),
      focusStr,
      entry.sessions,
    );
  }

  String _semanticLabel(DailyTrendEntry entry, AppLocalizations l10n) {
    if (entry.attempts == 0 && entry.focusSeconds == 0 && entry.sessions == 0) {
      final dateStr = DateFormat.yMMMd(l10n.localeName).format(entry.date);
      return '$dateStr: ${l10n.heatmapZeroQuestions}';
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
