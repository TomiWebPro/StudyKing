import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/widgets/practice_performance_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SessionSummaryCard extends StatelessWidget {
  final Map<String, dynamic>? todayStats;
  final int weeklyMs;
  final List<Session> recentSessions;
  final FocusSession? lastPracticeSession;

  /// Topic id -> display title for the mastery-delta list.
  final Map<String, String> topicTitles;

  const SessionSummaryCard({
    super.key,
    this.todayStats,
    this.weeklyMs = 0,
    this.recentSessions = const [],
    this.lastPracticeSession,
    this.topicTitles = const {},
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final stats = todayStats ?? {};
    final completed = stats['completedSessions'] as int? ?? 0;
    final total = stats['totalSessions'] as int? ?? 0;
    final todayMs = stats['totalMs'] as int? ?? (stats['totalSeconds'] as int? ?? 0) * msPerSecond;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(icon: Icons.timer, title: l10n.focusTime),
            LayoutBuilder(
              builder: (context, constraints) {
                // Figures without a frame fit side by side on a phone too.
                final archive = R99Style.maybeOf(context);
                final narrow =
                    constraints.maxWidth < 400 &&
                    (archive == null ||
                        MediaQuery.textScalerOf(context).scale(16) >= 21);
                final today = formatDurationFromContext(context, Duration(milliseconds: todayMs));
                final week = formatDurationFromContext(context, Duration(milliseconds: weeklyMs));
                // A long time makes all three figures smaller, so that they
                // stay on one line.
                final scale = archive == null || narrow
                    ? null
                    : R99Figure.scaleToFit(
                        context,
                        archive,
                        [today, week],
                        (constraints.maxWidth - 24) / 3,
                      );
                final cards = <Widget>[
                  MetricCard(
                    icon: Icons.access_time,
                    valueScale: scale,
                    value: today,
                    label: l10n.today,
                    accent: cs.primary,
                  ),
                  MetricCard(
                    icon: Icons.date_range,
                    valueScale: scale,
                    value: week,
                    label: l10n.thisWeek,
                    accent: cs.tertiary,
                  ),
                  MetricCard(
                    icon: Icons.check_circle,
                    valueScale: scale,
                    // Beside the time that was saved, "0/11" would read as if
                    // nothing had counted.
                    value: hasRoomBehind(context)
                        ? formatDecimal(total.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)
                        : '${formatDecimal(completed.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}/${formatDecimal(total.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}',
                    label: l10n.sessionsLabel,
                    accent: cs.primary,
                  ),
                ];
                if (narrow) {
                  return Column(
                    children: [
                      Row(children: [
                        Expanded(child: cards[0]),
                        const SizedBox(width: 12),
                        Expanded(child: cards[1]),
                      ]),
                      const SizedBox(height: 12),
                      SizedBox(width: double.infinity, child: cards[2]),
                    ],
                  );
                }
                // Equal-width tiles: a Wrap lets each tile shrink to its
                // content, which made the row look ragged.
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 12),
                    Expanded(child: cards[1]),
                    const SizedBox(width: 12),
                    Expanded(child: cards[2]),
                  ],
                );
              },
            ),
            if (lastPracticeSession != null && lastPracticeSession!.questionsAnswered > 0) ...[
              const SizedBox(height: 16),
              _buildPracticePerformance(context, theme, cs, l10n),
            ],
            if (recentSessions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                l10n.recentSessions,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              ...recentSessions.take(3).map((s) {
                final durStr = formatDurationFromContext(context, Duration(milliseconds: s.actualDurationMs));
                final plannedStr = formatDurationFromContext(context, Duration(minutes: s.plannedDurationMinutes ?? 0));
                // getRecentSessions returns every status, so the completed
                // boolean alone would render running and upcoming sessions as
                // cancelled rows. `completed` still wins for legacy rows whose
                // status was never persisted.
                final status = s.completed ? SessionStatus.completed : s.status;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: MergeSemantics(
                    // The status is otherwise conveyed by icon and colour only.
                    child: Semantics(
                      label: _statusLabel(status, l10n),
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              _statusIcon(status),
                              size: 16,
                              color: _statusColor(status, cs),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '$durStr / $plannedStr',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          Text(
                            DateFormat.jm(l10n.localeName).format(s.startTime),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPracticePerformance(BuildContext context, ThemeData theme, ColorScheme cs, AppLocalizations l10n) {
    return PracticePerformanceCard(
      session: lastPracticeSession!,
      topicTitles: topicTitles,
    );
  }

  static String _statusLabel(SessionStatus status, AppLocalizations l10n) =>
      switch (status) {
        SessionStatus.completed => l10n.completed,
        SessionStatus.inProgress => l10n.inProgress,
        SessionStatus.planned => l10n.planned,
        SessionStatus.cancelled => l10n.llmStatusCancelled,
      };

  static IconData _statusIcon(SessionStatus status) => switch (status) {
        SessionStatus.completed => Icons.check_circle,
        // Ended early is still time spent, not a failure.
        SessionStatus.cancelled => Icons.stop_circle_outlined,
        SessionStatus.inProgress => Icons.timelapse,
        SessionStatus.planned => Icons.schedule,
      };

  static Color _statusColor(SessionStatus status, ColorScheme cs) => switch (status) {
        SessionStatus.completed => cs.primary,
        SessionStatus.cancelled => cs.onSurfaceVariant,
        SessionStatus.inProgress => cs.primary,
        SessionStatus.planned => cs.onSurfaceVariant,
      };
}
