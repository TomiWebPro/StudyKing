import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SessionAnalyticsWidget extends StatelessWidget {
  final List<Session> sessions;
  final int currentStreak;
  final int daysToShow;
  final DateTime? asOf;
  final bool reduceMotion;

  /// Display names for subject ids (id → name). Ids missing from the map
  /// fall back to the raw id, so the per-subject section still renders
  /// while subjects are loading or after a subject was deleted.
  final Map<String, String> subjectNames;

  const SessionAnalyticsWidget({
    super.key,
    required this.sessions,
    required this.currentStreak,
    this.daysToShow = 7,
    this.asOf,
    this.reduceMotion = false,
    this.subjectNames = const {},
  });

  /// A session that counts as study for the analytics: it actually
  /// happened (the canonical predicate, see
  /// [SessionRepository.sessionActuallyHappened]) and recorded positive
  /// time. Booked lessons and in-progress rows with no elapsed time must
  /// not drag the average down or inflate the day-of-week chart (#1661).
  static bool _isStudiedSession(Session s) =>
      SessionRepository.sessionActuallyHappened(s) && s.actualDurationMs > 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final now = asOf ?? DateTime.now();
    final studiedSessions = sessions.where(_isStudiedSession).toList();
    final totalStudyTime = _totalStudyTime(studiedSessions);
    final dayOfWeekCounts =
        _getSessionCountByDayOfWeek(now, l10n.localeName, studiedSessions);
    final avgTimePerSession = studiedSessions.isNotEmpty
        ? totalStudyTime ~/ studiedSessions.length
        : Duration.zero;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(l10n.sessionsByDayOfWeek, Icons.calendar_month, theme),
        const SizedBox(height: 12),
        AnimatedBarChart(
          data: dayOfWeekCounts,
          accentColor: theme.primaryColor,
          reduceMotion: reduceMotion,
        ),
        const SizedBox(height: 24),
        _buildSectionHeader(l10n.performanceMetrics, Icons.show_chart, theme),
        const SizedBox(height: 12),
        _buildMetricCards(
          context,
          l10n,
          avgTimePerSession,
          totalStudyTime,
          studiedSessions.length,
        ),
        const SizedBox(height: 24),
        _buildSubjectStudyTime(context, l10n, studiedSessions),
      ],
    );
  }

  Duration _totalStudyTime(List<Session> studiedSessions) => studiedSessions.fold(
    Duration.zero,
    (sum, s) => sum + s.actualDuration,
  );

  Map<String, int> _getSessionCountByDayOfWeek(
    DateTime now,
    String localeName,
    List<Session> studiedSessions,
  ) {
    final counts = <String, int>{};

    for (var i = 0; i < daysToShow; i++) {
      // Calendar-day arithmetic, not a 24h×i Duration: across a DST
      // transition a local midnight is 23h/25h from the next one, so
      // `now.subtract(Duration(days: i))` keeps the time-of-day and
      // lands on the previous calendar day whenever `now` sits within
      // an hour of midnight — the transition day would get no bucket
      // (its sessions silently dropped) and every weekday label
      // would shift. Constructing the date directly keeps every
      // bucket on its calendar day in every timezone.
      final date = DateTime(now.year, now.month, now.day - i);
      final dayName = DateFormat.E(localeName).format(date);

      counts[dayName] =
          (counts[dayName] ?? 0) +
          studiedSessions.where((s) => s.startTime.isSameDay(date)).length;
    }

    return counts;
  }

  /// Per-subject study time from the sessions that actually happened,
  /// sorted by time spent (Vision Next-Term §3.1: track study hours by
  /// subject). Sessions without a subject id are omitted.
  Map<String, Duration> _studyTimeBySubject(List<Session> studiedSessions) {
    final bySubject = <String, Duration>{};
    for (final s in studiedSessions) {
      final subjects =
          s.allSubjectIds.where((id) => id.isNotEmpty).toList();
      if (subjects.isEmpty) continue;
      // Split the time of a multi-subject session instead of counting it
      // twice, so per-subject totals still add up to the study total.
      final shareMs = s.actualDuration.inMilliseconds ~/ subjects.length;
      for (var i = 0; i < subjects.length; i++) {
        final subjectId = subjects[i];
        final ms = i == 0
            ? s.actualDuration.inMilliseconds -
                shareMs * (subjects.length - 1)
            : shareMs;
        bySubject[subjectId] =
            (bySubject[subjectId] ?? Duration.zero) + Duration(milliseconds: ms);
      }
    }
    return bySubject;
  }

  Widget _buildSubjectStudyTime(
    BuildContext context,
    AppLocalizations l10n,
    List<Session> studiedSessions,
  ) {
    final theme = Theme.of(context);
    final bySubject = _studyTimeBySubject(studiedSessions);
    final entries = bySubject.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(l10n.studyTimeBySubject, Icons.menu_book, theme),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          Text(
            l10n.noStudyTimeRecorded,
            style: theme.textTheme.bodySmall?.copyWith(
              color: _bodySmallColor(theme),
            ),
          )
        else
          for (final entry in entries)
            MergeSemantics(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  Icons.subject,
                  size: 20,
                  color: _bodySmallColor(theme),
                ),
                title: Text(
                  subjectNames[entry.key] ?? entry.key,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  formatDurationFromContext(context, entry.value),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: AppWeight.emphasis,
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Color _bodySmallColor(ThemeData theme) =>
      theme.textTheme.bodySmall?.color ?? theme.colorScheme.onSurfaceVariant;

  Widget _buildSectionHeader(String title, IconData icon, ThemeData theme) {
    return MergeSemantics(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, size: 20, color: _bodySmallColor(theme)),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: AppWeight.emphasis,
            color: theme.textTheme.bodyLarge?.color,
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCards(
    BuildContext context,
    AppLocalizations l10n,
    Duration avgTimePerSession,
    Duration totalStudyTime,
    int studiedSessionCount,
  ) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      label: l10n.performanceMetrics,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: MetricCard(
                  label: l10n.avgSession,
                  value: avgTimePerSession > Duration.zero
                      ? formatDurationFromContext(context, avgTimePerSession)
                      : '\u2014',
                  icon: Icons.timer,
                  accent: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MetricCard(
                  label: l10n.totalSessionsLabel,
                  value: formatDecimal(studiedSessionCount.toDouble(), l10n.localeName, minFractionDigits: 0),
                  icon: Icons.history,
                  accent: scheme.secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: MetricCard(
                  label: l10n.currentStreakLabel,
                  value: l10n.daysCount(currentStreak),
                  icon: Icons.emoji_events,
                  accent: scheme.tertiary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MetricCard(
                  label: l10n.totalTime,
                  value: formatDurationFromContext(context, totalStudyTime),
                  icon: Icons.access_time,
                  accent: scheme.error,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
