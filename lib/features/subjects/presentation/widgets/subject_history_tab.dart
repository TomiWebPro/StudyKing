import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SubjectHistoryTab extends StatefulWidget {
  final String subjectId;
  final void Function(Session session) onSessionTap;
  final SessionRepository? sessionRepository;
  final StudentIdService? studentIdService;

  /// Test/preview override for the current student id; when set (and
  /// non-empty) it wins over [studentIdService] / the shared singleton,
  /// avoiding Hive I/O in widget tests (AGENTS.md).
  final String? fixedStudentId;

  const SubjectHistoryTab({
    super.key,
    required this.subjectId,
    required this.onSessionTap,
    this.sessionRepository,
    this.studentIdService,
    this.fixedStudentId,
  });

  @override
  State<SubjectHistoryTab> createState() => _SubjectHistoryTabState();
}

class _SubjectHistoryTabState extends State<SubjectHistoryTab> {
  static final Logger _logger = const Logger('SubjectHistoryTab');

  late Future<List<Session>> _sessionsFuture;

  @override
  void initState() {
    super.initState();
    _sessionsFuture = _loadSessions();
  }

  @override
  void didUpdateWidget(covariant SubjectHistoryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subjectId != widget.subjectId ||
        oldWidget.sessionRepository != widget.sessionRepository ||
        oldWidget.studentIdService != widget.studentIdService ||
        oldWidget.fixedStudentId != widget.fixedStudentId) {
      _sessionsFuture = _loadSessions();
    }
  }

  Future<String> _resolveStudentId() async {
    final fixed = widget.fixedStudentId;
    if (fixed != null && fixed.isNotEmpty) return fixed;
    final studentIdService =
        widget.studentIdService ?? StudentIdService.shared;
    if (widget.studentIdService == null) {
      await studentIdService.init();
    }
    final result = studentIdService.getStudentId();
    final studentId = result.data ?? '';
    if (result.isFailure || studentId.isEmpty) {
      throw Exception(result.error ?? 'Student id unavailable');
    }
    return studentId;
  }

  Future<List<Session>> _loadSessions() async {
    try {
      // Sessions are stored in a global box keyed by nothing student-
      // specific, so scope by the current student as well as the subject
      // (#1774); another student's sessions must never be listed here.
      final studentId = await _resolveStudentId();
      final sessionRepo = widget.sessionRepository ?? SessionRepository();
      final result = await sessionRepo.getAll();
      if (result.isFailure) {
        throw Exception(result.error ?? 'Failed to load sessions');
      }
      final sessions = result.data ?? [];
      // Booked and cancelled sessions were never studied (#3970).
      return sessions
          .where((s) =>
              s.subjectId == widget.subjectId &&
              s.studentId == studentId &&
              SessionRepository.sessionActuallyHappened(s))
          .toList()
        ..sort((a, b) => b.startTime.compareTo(a.startTime));
    } catch (e) {
      _logger.w('Failed to load subject sessions', e);
      rethrow;
    }
  }

  void _retry() {
    setState(() {
      _sessionsFuture = _loadSessions();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return FutureBuilder<List<Session>>(
      future: _sessionsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingIndicator();
        }
        if (snapshot.hasError) {
          return Semantics(
            label: l10n.errorOccurred,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
                    const SizedBox(height: 12),
                    Text(l10n.errorOccurred, style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      style: AppTheme.tonalButtonStyle(context),
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.retry),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final subjectSessions = snapshot.data ?? [];

        if (subjectSessions.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.history,
                  size: 64,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.noSessionsYet,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.startStudyingToTrack,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          itemCount: subjectSessions.length,
          itemBuilder: (context, index) {
            final session = subjectSessions[index];
            // A session without answered questions (focus, manual, ...) has
            // no accuracy - it must not read as a failed 0% quiz (#4093).
            final hasAnswers = session.questionsAnswered > 0;
            final score = hasAnswers
                ? (session.correctAnswers / session.questionsAnswered) * 100
                : 0.0;
            final icon = _sessionIcon(session.type);
            final color = _sessionColor(session.type, context);
            final cs = Theme.of(context).colorScheme;
            final scoreColor =
                hasAnswers ? _scoreColor(context, score) : cs.onSurfaceVariant;

            return Card(
              margin: EdgeInsets.only(
                bottom: ResponsiveUtils.verticalSpacing(context) * 0.75,
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: hasAnswers
                      ? scoreColor.withValues(alpha: 0.2)
                      : cs.onSurfaceVariant.withValues(alpha: 0.12),
                  child: Icon(icon, color: color),
                ),
                title: Row(
                  children: [
                    Text(l10n.sessionNumber(index + 1)),
                    const SizedBox(width: 8),
                    Icon(icon, size: 14, color: color),
                  ],
                ),
                subtitle: Text(
                  '${formatDateFromContext(context, session.startTime)} \u2022 ${formatDurationFromContext(context, session.actualDuration)}',
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      hasAnswers
                          ? formatPercent(
                              score,
                              l10n.localeName,
                              minFractionDigits: 0,
                              maxFractionDigits: 0,
                            )
                          : '\u2014',
                      style: TextStyle(
                        fontWeight: AppWeight.emphasis,
                        color: scoreColor,
                      ),
                    ),
                    if (hasAnswers)
                      Text(
                        '${formatDecimal(session.correctAnswers.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}/${formatDecimal(session.questionsAnswered.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
                onTap: () => widget.onSessionTap(session),
              ),
            );
          },
        );
      },
    );
  }

  IconData _sessionIcon(SessionType type) {
    switch (type) {
      case SessionType.focus:
        return Icons.timer;
      case SessionType.practice:
        return Icons.play_arrow;
      case SessionType.tutoring:
        return Icons.school;
      case SessionType.manual:
        return Icons.edit_note;
    }
  }

  Color _sessionColor(SessionType type, BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    switch (type) {
      case SessionType.focus:
        return cs.tertiary;
      case SessionType.practice:
        return cs.primary;
      case SessionType.tutoring:
        return cs.secondary;
      case SessionType.manual:
        return cs.onSurfaceVariant;
    }
  }

  Color _scoreColor(BuildContext context, double score) {
    final cs = Theme.of(context).colorScheme;
    if (score >= 80) return cs.primary;
    if (score >= 50) return cs.tertiary;
    return cs.error;
  }
}
