import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:intl/intl.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// The week of [now] as the covers show it, from the first day of the week in
/// the student's language on. [summary] tells in words which days are marked:
/// nothing else on a cover does (#4242).
({List<R99RulerDay> days, int today, String summary}) studyWeek(
  BuildContext context, {
  required DateTime now,
  required Set<DateTime> activeDays,
}) {
  final l10n = AppLocalizations.of(context)!;
  final today = DateUtils.dateOnly(now);
  final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
  final since = (today.weekday % 7 - first) % 7;
  final active = {for (final day in activeDays) DateUtils.dateOnly(day)};
  final week = [
    for (var i = 0; i < 7; i++) DateUtils.addDaysToDate(today, i - since),
  ];
  final studied = week
      .where(active.contains)
      .map(DateFormat.EEEE(l10n.localeName).format);
  return (
    days: [
      for (final day in week)
        R99RulerDay(
          label: DateFormat.E(l10n.localeName).format(day),
          initial: DateFormat.EEEEE(l10n.localeName).format(day),
          number: '${day.day}',
          active: active.contains(day),
        ),
    ],
    today: since,
    summary: studied.isEmpty
        ? l10n.studyWeekEmpty
        : l10n.studyWeekDays(studied.join(', ')),
  );
}
