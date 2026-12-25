import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/r99/r99_minutes.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Opening screen of the dashboard in the 1999 interface, set over the room
/// that `StudyKingShell` paints.
///
/// Everything on it is real: today's date, the time on the tower outside, the
/// reviews that are due, the week so far and the student's own totals. It goes
/// on with the clock of the device for as long as it is open.
/// Figures that do not exist yet are left out instead of being shown as zero.
class ArchiveCover extends StatelessWidget {
  const ArchiveCover({
    super.key,
    required this.style,
    required this.stats,
    required this.dueReviews,
    required this.activeDays,
    required this.onPractice,
    required this.links,
    this.onMore,
    this.topInset = 0,
    this.clock = DateTime.now,
  });

  final R99Style style;
  final OverallStats? stats;
  final int dueReviews;

  /// Days on which the student did something.
  final Set<DateTime> activeDays;
  final VoidCallback onPractice;

  /// Entries that already exist on the dashboard, by the names used there.
  final List<(String, VoidCallback)> links;

  /// Goes on to what lies below the cover.
  final VoidCallback? onMore;

  /// Height of the app bar the cover lies under.
  final double topInset;

  /// The local time of the device.
  final DateTime Function() clock;

  /// How much of the next section shows below the cover, so it is clear that
  /// the page goes on.
  static const double _peek = 56;

  @override
  Widget build(BuildContext context) =>
      R99Minutes(clock: clock, builder: (context, _) => _cover(context));

  Widget _cover(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final wide = R99Room.fills(size) && width >= 820;
        return ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: width,
            minHeight: wide
                ? (size.height - _peek).clamp(560, 1040).toDouble()
                : 0,
          ),
          child: wide ? _wide(context, width) : _narrow(context, size, width),
        );
      },
    );
  }

  Widget _wide(BuildContext context, double width) {
    final inset = ResponsiveUtils.screenPadding(context).left;
    final titleSize = (width * 0.049).clamp(44.0, 84.0);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, topInset + 14, inset, 0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.36),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  R99Enter(order: 0, child: _date(context, titleSize * 1.12)),
                  const SizedBox(height: 20),
                  _title(context, titleSize),
                  const SizedBox(height: 11),
                  _links(),
                ],
              ),
            ),
          ),
          Column(
            children: [
              const SizedBox(height: 28),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: _figures(context)),
                  const SizedBox(width: 24),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(width * 0.4, 460),
                    ),
                    child: _ticket(context),
                  ),
                  const SizedBox(width: 18),
                ],
              ),
              const SizedBox(height: 26),
              _ruler(context),
              // The page goes on below. For a screen reader it just does.
              ExcludeSemantics(
                child: R99Enter(
                  order: 7,
                  child: InkWell(
                    onTap: onMore,
                    canRequestFocus: false,
                    child: SizedBox(
                      width: 96,
                      height: 34,
                      child: Center(
                        child: RotatedBox(
                          quarterTurns: 1,
                          child: R99Chevrons(color: style.sand, size: 13),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _narrow(BuildContext context, Size size, double width) {
    final inset = ResponsiveUtils.screenPadding(context).left + 4;
    final frame = R99Room.frameIn(size);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, topInset + 6, inset, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The room stays clear down to the foot of the plinth.
          SizedBox(height: math.max(24, frame.height * 0.77 - topInset)),
          R99Enter(order: 0, child: _date(context, 52)),
          const SizedBox(height: 10),
          _title(context, (width * 0.122).clamp(38.0, 68.0)),
          const SizedBox(height: 16),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _ticket(context),
            ),
          ),
          const SizedBox(height: 20),
          _links(),
          const SizedBox(height: 26),
          _figures(context),
          const SizedBox(height: 22),
          _ruler(context),
        ],
      ),
    );
  }

  Widget _title(BuildContext context, double size) => R99Enter(
    order: 1,
    child: Align(
      alignment: AlignmentDirectional.topStart,
      heightFactor: 1,
      child: ConstrainedBox(
        // Two or three short lines beside the lamplight, not one long line
        // through it.
        constraints: BoxConstraints(maxWidth: size * 6.2),
        child: R99PosterTitle(
          style: style,
          text: AppLocalizations.of(context)!.archiveCoverTitle,
          size: size,
        ),
      ),
    ),
  );

  Widget _links() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (index, (label, open)) in links.indexed)
        R99Enter(
          order: 2 + index,
          child: R99StarLink(style: style, label: label, onTap: open),
        ),
    ],
  );

  Widget _date(BuildContext context, double numberSize) {
    final locale = AppLocalizations.of(context)!.localeName;
    final now = clock();
    final kicker = R99Type.kicker(style.text, size: 12.5);
    return Semantics(
      label: DateFormat.yMMMMEEEEd(locale).format(now),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${now.day}',
            // Already display size: growing it would push the month out.
            textScaler: TextScaler.noScaling,
            style: R99Type.style(
              size: numberSize,
              color: style.text,
              height: 0.95,
              features: R99Type.tabular,
            ),
          ),
          const SizedBox(width: 12),
          R99StarMark(color: style.star, size: 17),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat.EEEE(locale).format(now).toUpperCase(),
                  style: kicker,
                ),
                Text(
                  DateFormat.yMMMM(locale).format(now).toUpperCase(),
                  style: kicker.copyWith(color: style.sand),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ticket(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final now = clock();
    final day = DateUtils.dateOnly(now).difference(DateTime(now.year));
    return R99Enter(
      order: 5,
      child: R99Ticket(
        style: style,
        label: l10n.startPractice,
        note: dueReviews > 0 ? l10n.reviewsDueCount(dueReviews) : null,
        // Rounded: a day is an hour short when the clocks change.
        number: '${(day.inHours / 24).round() + 1}'.padLeft(4, '0'),
        stamp: DateFormat('dd . MM . yy', 'en').format(now),
        onTap: onPractice,
      ),
    );
  }

  Widget _figures(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final stats = this.stats;
    if (stats == null || stats.isEmpty) return const SizedBox.shrink();
    final locale = l10n.localeName;
    final figures = [
      if (stats.totalAttempts > 0)
        (formatPercentWhole(stats.accuracy.toDouble(), locale), l10n.accuracy),
      if (stats.totalStudyTimeHours > 0)
        (
          '${formatDecimal(stats.totalStudyTimeHours.toDouble(), locale, minFractionDigits: 0, maxFractionDigits: 1)}${l10n.hoursUnit}',
          l10n.studyTime,
        ),
      if (stats.topicsStudied > 0)
        (formatCompactNumber(stats.topicsStudied, locale), l10n.topics),
    ];
    return R99Enter(
      order: 4,
      child: Wrap(
        spacing: 34,
        runSpacing: 14,
        children: [
          for (final (value, label) in figures)
            MergeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: R99Type.style(
                      size: 32,
                      color: style.text,
                      weight: FontWeight.w600,
                      height: 1.1,
                      features: R99Type.tabular,
                    ),
                  ),
                  Text(
                    label,
                    style: R99Type.body(
                      size: 13,
                      color: style.textMuted,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _ruler(BuildContext context) {
    final locale = AppLocalizations.of(context)!.localeName;
    final now = clock();
    final today = DateUtils.dateOnly(now);
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final since = (today.weekday % 7 - first) % 7;
    final weekday = DateFormat.E(locale);
    final active = {for (final day in activeDays) DateUtils.dateOnly(day)};
    return R99Enter(
      order: 6,
      child: R99WeekRuler(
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
      ),
    );
  }
}
