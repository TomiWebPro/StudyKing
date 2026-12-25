import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_carry.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/n77/n77_pointers.dart';
import 'package:studyking/core/widgets/n77/n77_week.dart';
import 'package:studyking/core/widgets/r99/r99_minutes.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Opening screen of the dashboard in the 2077 interface.
///
/// One number stands on the wall, the reviews that are due, and one button
/// under it. The student's own totals point at the thing on the projector, and
/// the week runs along the foot of the page. Everything on it is real, and
/// what does not exist yet is left out.
class CityCover extends StatelessWidget {
  const CityCover({
    super.key,
    required this.style,
    required this.stats,
    required this.dueReviews,
    required this.activeDays,
    required this.onPractice,
    required this.links,
    this.topInset = 0,
    this.clock = DateTime.now,
  });

  final N77Style style;
  final OverallStats? stats;
  final int dueReviews;

  /// Days on which the student did something.
  final Set<DateTime> activeDays;
  final VoidCallback onPractice;

  /// Entries that already exist on the dashboard, by the names used there.
  final List<(IconData, String, VoidCallback)> links;

  /// Height of the app bar the cover lies under.
  final double topInset;

  /// The local time of the device.
  final DateTime Function() clock;

  /// How much of the next section shows below the cover.
  static const double _peek = 64;

  /// Where the window begins, as a share of the picture. What is written stands
  /// on the wall before it.
  static const double _window = 0.345;

  @override
  Widget build(BuildContext context) =>
      R99Minutes(clock: clock, builder: _cover);

  Widget _cover(BuildContext context, DateTime now) {
    final size = MediaQuery.sizeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final rail = R99Plan.maybeOf(context)?.rail ?? 0;
        final whole = Size(size.width + rail, size.height);
        final wide = R99Room.fills(whole) && width >= 820;
        if (!wide) return _narrow(context, now, size, width);
        final frame = R99Room.frameIn(whole).translate(-rail, 0);
        return SizedBox(
          width: width,
          height: (size.height - _peek).clamp(620, 1100).toDouble(),
          child: _wide(context, now, frame),
        );
      },
    );
  }

  Widget _wide(BuildContext context, DateTime now, Rect frame) {
    final inset = ResponsiveUtils.screenPadding(context).left;
    final wall = (frame.left + frame.width * _window - inset - 20).clamp(
      250.0,
      560.0,
    );
    final pointers = _pointers(context, frame);
    return Stack(
      children: [
        if (pointers.isNotEmpty)
          Positioned.fill(
            child: N77Pointers(style: style, frame: frame, pointers: pointers),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, topInset + 10, inset, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: SizedBox(
                    width: wall,
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _date(context, now),
                          SizedBox(height: frame.height * 0.02),
                          ..._due(
                            context,
                            wall,
                            math.min(wall * 0.72, frame.height * 0.26),
                          ),
                          const SizedBox(height: 24),
                          _start(context, width: math.min(wall, 300)),
                          const SizedBox(height: 14),
                          ..._links(context),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _week(context, now),
            ],
          ),
        ),
      ],
    );
  }

  Widget _narrow(BuildContext context, DateTime now, Size size, double width) {
    final inset = ResponsiveUtils.screenPadding(context).left + 4;
    final frame = R99Room.frameIn(size);
    final pointers = _pointers(context, frame, small: true);
    final cover = Padding(
      padding: EdgeInsets.fromLTRB(inset, topInset + 6, inset, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The room stays clear down to the foot of the projector.
          SizedBox(height: math.max(24, frame.height * 0.755 - topInset)),
          _date(context, now),
          const SizedBox(height: 6),
          ..._due(
            context,
            width - inset * 2,
            (width * 0.34).clamp(96, 168),
            line: true,
          ),
          const SizedBox(height: 18),
          _start(context, width: double.infinity),
          const SizedBox(height: 10),
          _keys(context),
          const SizedBox(height: 16),
          _week(context, now),
        ],
      ),
    );
    if (pointers.isEmpty) return cover;
    return Stack(
      children: [
        Positioned.fill(
          child: N77Pointers(
            style: style,
            frame: frame,
            pointers: pointers,
            small: true,
          ),
        ),
        cover,
      ],
    );
  }

  /// The same entries as keys beside each other.
  Widget _keys(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final (icon, label, open) in links)
          Expanded(
            child: N77Panel(
              style: style,
              child: InkWell(
                onTap: open,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 5,
                    children: [
                      Icon(icon, size: 20, color: style.signalText),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: Theme.of(
                          context,
                        ).textTheme.labelMedium?.copyWith(color: style.text),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _date(BuildContext context, DateTime now) => Text(
    DateFormat.MMMMEEEEd(AppLocalizations.of(context)!.localeName).format(now),
    style: Theme.of(context).textTheme.titleSmall?.copyWith(
      color: style.textSoft,
      fontWeight: FontWeight.w500,
    ),
  );

  /// The number on the wall, or the good news that there is none.
  List<Widget> _due(
    BuildContext context,
    double width,
    double size, {
    bool line = false,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final words = Theme.of(
      context,
    ).textTheme.headlineMedium?.copyWith(color: style.text);
    if (dueReviews <= 0) {
      // Chinese has no blanks, so its words say where they turn the line.
      final clear = line
          ? l10n.cityCoverClear.replaceAll('\n', '')
          : l10n.cityCoverClear;
      return [
        Text(
          clear,
          textScaler: TextScaler.noScaling,
          style: N77Type.style(
            size: _fit(
              clear,
              width,
              math.min(size * 0.42, 76),
              line: line,
            ),
            color: style.text,
            height: 1.02,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.cityCoverClearNote,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(
            // Pipes run along the wall behind it.
            color: line ? style.textSoft : style.text,
          ),
        ),
      ];
    }
    return [
      N77Token(
        tag: 'due',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  formatDecimal(
                    dueReviews.toDouble(),
                    l10n.localeName,
                    minFractionDigits: 0,
                    maxFractionDigits: 0,
                  ),
                  textScaler: TextScaler.noScaling,
                  style: N77Type.style(
                    size: size,
                    color: style.text,
                    height: 0.98,
                    spacing: -size * 0.03,
                  ),
                ),
              ),
            ),
            Text(l10n.cityCoverDue(dueReviews), style: words),
          ],
        ),
      ),
    ];
  }

  /// The largest size, up to [most], at which no word of [text] is broken, or
  /// if it can be, at which it is one [line].
  static double _fit(
    String text,
    double width,
    double most, {
    bool line = false,
  }) {
    final painter = TextPainter(textDirection: TextDirection.ltr);
    var widest = 0.0;
    for (final word
        in line && text.length <= 20 ? [text] : text.split(RegExp(r'\s'))) {
      painter
        ..text = TextSpan(
          text: word,
          style: N77Type.style(size: 100, color: const Color(0xFF000000)),
        )
        ..layout();
      // A Han character is as wide as it is high. On the web its print may
      // still be on the way, and what stands in for it is narrower.
      final han = word.runes.where((rune) => rune >= 0x4E00 && rune <= 0x9FFF);
      widest = math.max(widest, math.max(painter.width, han.length * 100));
    }
    painter.dispose();
    return widest == 0 ? most : math.min(most, width / widest * 99);
  }

  Widget _start(BuildContext context, {double? width}) => SizedBox(
    width: width,
    child: N77Token(
      tag: 'act',
      child: FilledButton.icon(
        onPressed: onPractice,
        style: const ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(0, 56)),
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          ),
        ),
        icon: const Icon(Icons.arrow_forward),
        iconAlignment: IconAlignment.end,
        label: Text(
          AppLocalizations.of(context)!.startPractice,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(color: style.onAct),
        ),
      ),
    ),
  );

  List<Widget> _links(BuildContext context) => [
    for (final (icon, label, open) in links)
      // The icon stands below the first letter of the words above it.
      Transform.translate(
        offset: Offset(
          Directionality.of(context) == TextDirection.rtl ? 10 : -10,
          0,
        ),
        child: TextButton.icon(
          onPressed: open,
          style: ButtonStyle(
            foregroundColor: WidgetStatePropertyAll(style.text),
            iconColor: WidgetStatePropertyAll(style.signalText),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            ),
          ),
          icon: Icon(icon, size: 20),
          label: Text(label),
        ),
      ),
  ];

  List<(String, String, Object)> _figures(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final stats = this.stats, locale = l10n.localeName;
    if (stats == null || stats.isEmpty) return const [];
    return [
      if (stats.totalStudyTimeHours > 0)
        (
          '${formatDecimal(stats.totalStudyTimeHours.toDouble(), locale, minFractionDigits: 0, maxFractionDigits: 1)}${l10n.hoursUnit}',
          l10n.studyTime,
          'time',
        ),
      if (stats.totalAttempts > 0)
        (
          formatPercentWhole(stats.accuracy.toDouble(), locale),
          l10n.accuracy,
          'accuracy',
        ),
      if (stats.topicsStudied > 0)
        (
          formatCompactNumber(stats.topicsStudied, locale),
          l10n.topics,
          'topics',
        ),
    ];
  }

  /// The same on a phone, where the labels stand below the edge of the
  /// projector and leave the window clear. There are two of them, and they mean
  /// the same parts as in a wide window. As shares of the width of the screen
  /// and of the height of the picture.
  static const Map<Object, Offset> _low = {
    'accuracy': Offset(0.55, 0.598),
    'topics': Offset(0.55, 0.688),
  };

  /// The chimney, the frame of the lit window and the lowest book, from the top down.
  static const Map<Object, ((double, double, double), Offset)> _parts = {
    'time': ((0.27, 0.92, -0.08), Offset(0.655, 0.255)),
    'accuracy': ((0.225, 0.34, 0.285), Offset(0.70, 0.40)),
    'topics': ((0.42, 0.05, 0.24), Offset(0.64, 0.545)),
  };

  List<N77Pointer> _pointers(
    BuildContext context,
    Rect frame, {
    bool small = false,
  }) => [
    for (final (value, name, tag) in _figures(context))
      if (small ? _low[tag] : _parts[tag]!.$2 case final place?)
        (
          at: _parts[tag]!.$1,
          label: small
              ? Offset(
                  (place.dx * MediaQuery.sizeOf(context).width - frame.left) /
                      frame.width,
                  place.dy,
                )
              : place,
          value: value,
          name: name,
          tag: tag,
        ),
  ];

  Widget _week(BuildContext context, DateTime now) {
    final locale = AppLocalizations.of(context)!.localeName;
    final today = DateUtils.dateOnly(now);
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final since = (today.weekday % 7 - first) % 7;
    final weekday = DateFormat.E(locale);
    final active = {for (final day in activeDays) DateUtils.dateOnly(day)};
    return N77Week(
      style: style,
      today: since,
      passed: R99WeekRuler.passedAt(now),
      days: [
        for (var i = 0; i < 7; i++)
          if (DateUtils.addDaysToDate(today, i - since) case final day)
            R99RulerDay(
              label: weekday.format(day),
              number: '${day.day}',
              active: active.contains(day),
            ),
      ],
    );
  }
}
