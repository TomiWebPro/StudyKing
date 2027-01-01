// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/progress_export_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/core/utils/study_time.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/providers/app_providers.dart' show notificationServiceProvider;
import 'package:studyking/core/providers/study_progress_provider.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/sessions/presentation/utils/session_utils.dart';
import 'package:studyking/features/sessions/services/session_export_service.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:intl/intl.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SessionHistoryScreen extends ConsumerStatefulWidget {
  final SessionRepository? sessionRepository;

  /// The current student, overriding the shared [StudentIdService].
  /// Test-only, same pattern as `SessionTrackerScreen.fixedStudentId`.
  final String? fixedStudentId;
  final StudentIdService? studentIdService;

  /// Injectable collaborators for the comprehensive export. Production
  /// leaves them null and the screen constructs the real services; tests
  /// substitute hand-written fakes to exercise failure paths (#1498).
  final AttemptRepository? attemptRepository;
  final QuestionRepository? questionRepository;
  final MasteryGraphService? masteryGraphService;

  /// Injectable subject lookup used by the subject filter and the PDF
  /// export; tests substitute an in-memory fake so no Hive box is read.
  final SubjectRepository? subjectRepository;

  /// Injectable badge lookup for the comprehensive export; tests
  /// substitute a fake so no Hive box is opened.
  final BadgeService? badgeService;

  /// Local calendar day used for the date filter and its rolling year.
  final DateTime? calendarDate;

  const SessionHistoryScreen({
    this.calendarDate,
    super.key,
    this.sessionRepository,
    this.fixedStudentId,
    this.studentIdService,
    this.attemptRepository,
    this.questionRepository,
    this.masteryGraphService,
    this.subjectRepository,
    this.badgeService,
  });

  @override
  ConsumerState<SessionHistoryScreen> createState() =>
      _SessionHistoryScreenState();
}

class _SessionHistoryScreenState extends ConsumerState<SessionHistoryScreen>
    with AutomaticKeepAliveClientMixin, InFlightStateMixin<SessionHistoryScreen> {
  static final Logger _logger = const Logger('SessionHistoryScreen');
  static const String _exportKey = 'export';
  late SessionRepository _sessionRepository;
  late StudentIdService _studentIdService;
  List<Session> _allSessions = [];
  List<Session> _filteredSessions = [];
  DateTime? _selectedDate;
  String? _selectedSubject;
  String? _selectedSubjectName;
  bool _isLoading = true;
  bool _hasError = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _sessionRepository = widget.sessionRepository ?? SessionRepository();
    _studentIdService = widget.studentIdService ?? StudentIdService.shared;
    _loadSessions();
  }

  @override
  void dispose() {
    super.dispose();
  }

  /// The current student id, or a failure when it cannot be read.
  ///
  /// History and its exports are per-student (#1497): mixing every id in the
  /// box would show another profile's sessions after a restored backup or a
  /// `setStudentId`. An unreadable/empty id is a failure, never an empty
  /// filter that silently falls back to all rows (#1498).
  Future<Result<String>> _resolveStudentId() async {
    final fixed = widget.fixedStudentId;
    if (fixed != null && fixed.isNotEmpty) return Result.success(fixed);
    try {
      await _studentIdService.init();
    } catch (e) {
      _logger.w('Failed to initialize student id service', e);
      return Result.failure(e.toString());
    }
    final result = _studentIdService.getStudentId();
    if (result.isFailure) return Result.failure(result.error);
    final id = result.data ?? '';
    if (id.isEmpty) return Result.failure('Student id unavailable');
    return Result.success(id);
  }

  Future<void> _loadSessions() async {
    // A reload can be scheduled from an async continuation (stale-session
    // dismissal, undo) after the route was popped; setState on a disposed
    // State throws, so bail out first (#1206).
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      final studentIdResult = await _resolveStudentId();
      if (studentIdResult.isFailure) {
        _logger.w('Failed to resolve student id', studentIdResult.error);
        if (mounted) {
          setState(() {
            _isLoading = false;
            _hasError = true;
          });
        }
        return;
      }
      final sessionsResult =
          await _sessionRepository.getByStudent(studentIdResult.data!);
      if (sessionsResult.isFailure) {
        // getByStudent() reports read failures as Result.failure (it does not
        // throw), so without this check the failure would render as an
        // empty history and the error/retry state would be unreachable.
        _logger.w('Failed to load sessions', sessionsResult.error);
        if (mounted) {
          setState(() {
            _isLoading = false;
            _hasError = true;
          });
        }
        return;
      }
      final sessions = sessionsResult.data ?? [];
      if (mounted) {
        setState(() {
          _allSessions = sessions.toList()
            ..sort((a, b) => b.startTime.millisecondsSinceEpoch.compareTo(a.startTime.millisecondsSinceEpoch));
          _isLoading = false;
        });
        _filterSessions();
      }
    } catch (e) {
      _logger.w('Error loading sessions', e);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  void _filterSessions() {
    var result = _allSessions;

    if (_selectedDate != null) {
      result = result.where((s) => s.startTime.isSameDay(_selectedDate!)).toList();
    }

    if (_selectedSubject != null && _selectedSubject!.isNotEmpty) {
      result = result.where((s) => s.subjectId == _selectedSubject).toList();
    }

    if (mounted) {
      setState(() {
        _filteredSessions = result;
      });
    }
  }

  void _clearFilters() {
    setState(() {
      _selectedDate = null;
      _selectedSubject = null;
      _selectedSubjectName = null;
    });
    _filterSessions();
  }

  /// Resolve display names for the subjects referenced by [sessions]
  /// so the (user-facing, localized) PDF shows names instead of raw
  /// IDs (#1119). Unknown subjects are simply absent from the map and
  /// the PDF falls back to the ID. CSV stays invariant raw-ID data.
  Future<Map<String, String>> _loadSubjectNames(List<Session> sessions) async {
    final subjectIds = sessions.map((s) => s.subjectId).nonNulls.toSet();
    if (subjectIds.isEmpty) return const {};
    try {
      final subjectRepo = widget.subjectRepository ?? SubjectRepository();
      await subjectRepo.init();
      final result = await subjectRepo.getAll();
      if (result.isFailure) {
        _logger.w('Failed to load subjects for PDF export', result.error);
        return const {};
      }
      final byId = {for (final subject in result.data ?? []) subject.id: subject.name};
      return {
        for (final id in subjectIds)
          if (byId[id] != null) id: byId[id]!,
      };
    } catch (e) {
      _logger.w('Failed to load subjects for PDF export', e);
      return const {};
    }
  }

  Future<void> _handleExport(String format) =>
      runInFlight<void>(_exportKey, () => _performExport(format));

  Future<void> _performExport(String format) async {
    final l10n = AppLocalizations.of(context)!;
    final sessions = _filteredSessions;
    final shareOrigin = _sharePositionOrigin();

    // Only the session-list formats need sessions. The comprehensive
    // formats export attempts/mastery/badges and never read this list,
    // so they must stay reachable with an empty/filtered list (#1122).
    const sessionFormats = {'csv', 'pdf', 'json'};
    if (sessions.isEmpty && sessionFormats.contains(format)) {
      if (mounted) {
        showAppSnackBar(context, l10n.noSessionsYet, kind: AppSnackBarKind.info);
      }
      return;
    }

    try {
      final filename = 'session_history_${DateTime.now().millisecondsSinceEpoch}';
      switch (format) {
        case 'csv':
          final csvResult = await SessionExportService.shareCSV(sessions, filename, l10n: l10n, sharePositionOrigin: shareOrigin);
          if (mounted) {
            if (csvResult.isSuccess && csvResult.data == ShareOutcome.shared) {
              showAppSnackBar(context, l10n.sessionHistoryExportedCsv, kind: AppSnackBarKind.success);
            } else if (csvResult.isSuccess) {
              _showShareOutcome(l10n, csvResult.data!);
            } else {
              showAppSnackBar(context, l10n.exportFailed(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
            }
          }
        case 'pdf':
          final subjectNames = await _loadSubjectNames(sessions);
          final pdfResult = await SessionExportService.sharePDF(sessions, filename, l10n, subjectNames: subjectNames, sharePositionOrigin: shareOrigin);
          if (mounted) {
            if (pdfResult.isSuccess && pdfResult.data == ShareOutcome.shared) {
              showAppSnackBar(context, l10n.sessionHistoryExportedPdf, kind: AppSnackBarKind.success);
            } else if (pdfResult.isSuccess) {
              _showShareOutcome(l10n, pdfResult.data!);
            } else {
              showAppSnackBar(context, l10n.exportFailed(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
            }
          }
        case 'json':
          final jsonResult = await SessionExportService.shareJSON(sessions, filename, l10n: l10n, sharePositionOrigin: shareOrigin);
          if (mounted) {
            if (jsonResult.isSuccess && jsonResult.data == ShareOutcome.shared) {
              showAppSnackBar(context, l10n.sessionHistoryExportedJson, kind: AppSnackBarKind.success);
            } else if (jsonResult.isSuccess) {
              _showShareOutcome(l10n, jsonResult.data!);
            } else {
              showAppSnackBar(context, l10n.exportFailed(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
            }
          }
        case 'comprehensive':
        case 'comprehensive_pdf':
        case 'comprehensive_json':
          {
            final attemptRepo = widget.attemptRepository ?? AttemptRepository();
            final attemptInit = await attemptRepo.init();
            if (attemptInit.isFailure) {
              _logger.w('Attempt repository init failed for comprehensive export',
                  attemptInit.error);
              _showExportFailure(l10n);
              return;
            }
            final questionRepo = widget.questionRepository ?? QuestionRepository();
            final questionInit = await questionRepo.init();
            if (questionInit.isFailure) {
              _logger.w('Question repository init failed for comprehensive export', questionInit.error);
              _showExportFailure(l10n);
              return;
            }
            final masteryService = widget.masteryGraphService ?? MasteryGraphService();
            final masteryInit = await masteryService.init();
            if (masteryInit.isFailure) {
              _logger.w('Mastery service init failed for comprehensive export',
                  masteryInit.error);
              _showExportFailure(l10n);
              return;
            }
            // A failed or empty id read must abort: exporting anyway would
            // produce a report with no identity while reporting success.
            final studentIdResult = await _resolveStudentId();
            if (studentIdResult.isFailure) {
              _logger.w('Student id unavailable for comprehensive export',
                  studentIdResult.error);
              _showExportFailure(l10n);
              return;
            }
            final studentId = studentIdResult.data!;
            // One shared construction point (#833): the same wiring the
            // Dashboard and mentor read, so session time and the
            // session/tutor/focus counts cannot silently disappear from the
            // comprehensive report.
            final tracker = createStudyProgressTracker(
              attemptRepo: attemptRepo,
              sessionRepo: _sessionRepository,
              masteryService: masteryService,
              questionRepo: questionRepo,
              badgeService: widget.badgeService,
              l10n: l10n,
              debugName: 'SessionHistoryScreen comprehensive export',
            );
            final exportService = ProgressExportService(
              attemptRepo: attemptRepo,
              masteryService: masteryService,
              tracker: tracker,
              topicRepository: TopicRepository(),
            );
            final compFilename = 'comprehensive_report_${DateTime.now().millisecondsSinceEpoch}';
            final compResult = switch (format) {
              'comprehensive' =>
                await exportService.shareComprehensiveCSV(studentId, compFilename, l10n, sharePositionOrigin: shareOrigin),
              'comprehensive_pdf' =>
                await exportService.shareComprehensivePDF(studentId, compFilename, l10n, sharePositionOrigin: shareOrigin),
              'comprehensive_json' =>
                await exportService.shareComprehensiveJSON(studentId, compFilename, l10n, sharePositionOrigin: shareOrigin),
              _ => Result<ShareOutcome>.failure('Unsupported export format'),
            };
            if (mounted) {
              if (compResult.isSuccess && compResult.data == ShareOutcome.shared) {
                showAppSnackBar(context, l10n.comprehensiveReportExported, kind: AppSnackBarKind.success);
              } else if (compResult.isSuccess) {
                _showShareOutcome(l10n, compResult.data!);
              } else {
                showAppSnackBar(context, l10n.exportFailed(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
              }
            }
          }
      }
    } catch (e) {
      _logger.w('Export failed', e);
      if (mounted) {
        showAppSnackBar(context, l10n.exportFailed(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
      }
    }
  }

  void _showExportFailure(AppLocalizations l10n) {
    if (!mounted) return;
    showAppSnackBar(context, l10n.exportFailed(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
  }

  /// Feedback for a share that completed without a confirmed target: a
  /// dismissed sheet exported nothing, and an unavailable status means the
  /// platform cannot report what happened - neither is a success (#1334).
  void _showShareOutcome(AppLocalizations l10n, ShareOutcome outcome) {
    if (!mounted) return;
    final message = ShareHelper.outcomeMessage(l10n, outcome);
    if (message == null) return;
    showAppSnackBar(context, message, kind: AppSnackBarKind.info);
  }

  /// Anchor for the iPad share popover: the screen's global rect, or null
  /// so the export services fall back to the screen center (#2205).
  Rect? _sharePositionOrigin() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return null;
  }

  void _showExportSheet(AppLocalizations l10n, ThemeData theme) {
    // Scroll-controlled with a bounded height (#1838): the six two-line
    // export tiles need ~545 dp, more than the default 9/16 sheet cap on
    // phone-sized screens, so the bottom tiles used to be clipped and
    // unreachable. The scroll view keeps every tile reachable at any
    // screen height and text scale.
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: AppTheme.bottomSheetShape,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.sessionHistoryExport,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: AppWeight.emphasis),
                  ),
                  const SizedBox(height: 16),
                  _exportTile(l10n, ctx, Icons.table_chart, l10n.exportCsv, l10n.sessionHistoryDescription, 'csv'),
                  const Divider(height: 1, indent: 72),
                  _exportTile(l10n, ctx, Icons.picture_as_pdf, l10n.exportPdf, l10n.sessionHistoryDescription, 'pdf'),
                  const Divider(height: 1, indent: 72),
                  _exportTile(l10n, ctx, Icons.code, l10n.labelJson, l10n.sessionHistoryDescription, 'json'),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(
                      l10n.exportComprehensiveReport,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: AppWeight.emphasis,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  _exportTile(l10n, ctx, Icons.assignment, l10n.comprehensiveCsv, l10n.exportAllDataDescription, 'comprehensive'),
                  const Divider(height: 1, indent: 72),
                  _exportTile(l10n, ctx, Icons.picture_as_pdf, l10n.comprehensivePdf, l10n.exportAllDataDescription, 'comprehensive_pdf'),
                  const Divider(height: 1, indent: 72),
                  _exportTile(l10n, ctx, Icons.code, l10n.comprehensiveJson, l10n.exportAllDataDescription, 'comprehensive_json'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _exportTile(AppLocalizations l10n, BuildContext ctx, IconData icon, String title, String subtitle, String format) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: isInFlight(_exportKey)
          ? null
          : () {
              Navigator.pop(ctx);
              _handleExport(format);
            },
    );
  }

  /// True while a session's timer is plausibly still running app-wide.
  ///
  /// Such a row must not be deleted: deleting only removes the Hive entry,
  /// while the live timer later re-saves the same id when it completes,
  /// resurrecting the record as a completed session (#2657). The stale
  /// path ([_isStale]) is different: there the timer would already have
  /// auto-completed, so dismissal is safe.
  bool _isRunningLive(Session session) =>
      session.status == SessionStatus.inProgress &&
      session.endTime == null &&
      !session.completed &&
      !_isStale(session);

  /// Whether an OS alarm may be waiting for [session].
  static bool _mayRemind(Session session) =>
      session.reminderScheduled && session.startTime.isAfter(DateTime.now());

  /// Puts a deleted session back, with its lesson reminder (#4073).
  ///
  /// The row is saved as not armed first: if arming fails, the scheduler sees
  /// that and arms it on its next pass.
  Future<Result<void>> _restoreSession(
    Session session,
    NotificationService notifications,
    String fallbackTitle,
  ) async {
    if (!_mayRemind(session)) {
      return _sessionRepository.save(session.id, session);
    }
    final saved = await _sessionRepository.save(
      session.id,
      session.copyWith(reminderScheduled: false),
    );
    if (saved.isFailure) return saved;
    final armed = await notifications.scheduleLessonReminder(
      sessionId: session.id,
      lessonTitle:
          session.tutorMetadata?.topicTitle ?? session.topicId ?? fallbackTitle,
      startTime: session.startTime,
    );
    if (armed.isFailure) {
      _logger.w('Restored lesson has no reminder yet', armed.error);
      return Result.success(null);
    }
    // Null means that notifications are off: there is no alarm to record.
    if (armed.data == null) return Result.success(null);
    return _sessionRepository.save(session.id, session);
  }

  Future<bool> _deleteSession(Session session) async {
    final l10n = AppLocalizations.of(context)!;
    final notifications = ref.read(notificationServiceProvider);
    if (_isRunningLive(session)) {
      showAppSnackBar(context, l10n.sessionRunningCannotDelete, kind: AppSnackBarKind.info);
      return false;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteSession),
        content: Text(l10n.deleteSessionConfirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: AppTheme.destructiveButtonStyle(context),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final deleteResult = await _sessionRepository.delete(session.id);
        if (deleteResult.isFailure) {
          _logger.w('Failed to delete session', deleteResult.error);
          if (mounted) {
            showAppSnackBar(context, l10n.failedToDeleteSession(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
          }
          return false;
        }
        // The lesson is gone, so its alarm goes too, after the delete.
        if (_mayRemind(session)) {
          final cancelled =
              await notifications.cancelLessonReminder(session.id);
          if (cancelled.isFailure) {
            _logger.w('Reminder of a deleted lesson stayed armed', cancelled.error);
          }
        }
        if (mounted) {
          setState(() {
            _allSessions.remove(session);
            _filteredSessions.remove(session);
          });
          showAppSnackBar(
            context,
            l10n.sessionDeleted,
            kind: AppSnackBarKind.success,
            action: SnackBarAction(
              label: l10n.undo,
              onPressed: () async {
                  try {
                    final saveResult = await _restoreSession(
                        session, notifications, l10n.lesson);
                    if (saveResult.isFailure) {
                      _logger.w(
                          'Failed to restore session on undo', saveResult.error);
                      if (mounted) {
                        showAppSnackBar(
                          context,
                          l10n.failedToSaveSession(
                              saveResult.error ?? l10n.somethingWentWrong),
                          kind: AppSnackBarKind.error,
                        );
                      }
                      return;
                    }
                  } catch (e) {
                    _logger.w('Failed to restore session on undo', e);
                    if (mounted) {
                      showAppSnackBar(
                        context,
                        l10n.failedToSaveSession(l10n.somethingWentWrong),
                        kind: AppSnackBarKind.error,
                      );
                    }
                    return;
                  }
                  if (!mounted) return;
                  await _loadSessions();
                },
            ),
          );
        }
        return true;
      } catch (e) {
        _logger.w('Failed to delete session', e);
        if (mounted) {
          showAppSnackBar(context, l10n.failedToDeleteSession(l10n.somethingWentWrong), kind: AppSnackBarKind.error);
        }
        return false;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final totalMs = _filteredSessions.fold<int>(
      0,
      (sum, s) => sum + s.actualDurationMs,
    );
    final totalTokens = _filteredSessions.fold<int>(
      0,
      (sum, s) => sum + (s.tutorMetadata?.totalTokensUsed ?? 0),
    );

    return Scaffold(
      appBar: AppBar(
        title: N77Head(
          l10n.sessionHistory,
          fact: _isLoading || _hasError
              ? null
              : l10n.sessionsCount(_filteredSessions.length),
        ),
        actions: [
          if (_selectedDate != null || _selectedSubject != null)
            Semantics(
              label: l10n.clearFilters,
              child: IconButton(
                icon: const Icon(Icons.clear),
                onPressed: _clearFilters,
                tooltip: l10n.clearFilters,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.share),
              tooltip: l10n.sessionHistoryExport,
              onPressed: isInFlight(_exportKey)
                  ? null
                  : () => _showExportSheet(l10n, theme),
            ),
        ],
      ),
      body: _isLoading
          ? const LoadingScreen()
          : _hasError
              ? _buildErrorState(theme)
              : FocusTraversalGroup(
            // One page: with long words or large text the summary may be
            // higher than a phone.
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: Container(
                  padding: ResponsiveUtils.screenPadding(context),
                  color: hasRoomBehind(context)
                      ? null
                      : theme.colorScheme.primary.withValues(alpha: 0.05),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FocusTraversalGroup(
                        child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Semantics(
                            button: true,
                            selected: _selectedDate != null,
                            label: l10n.filterByDate,
                            child: SizedBox(
                              width: ResponsiveUtils.breakpointOf(context).isMobile ? double.infinity : null,
                              child: OutlinedButton.icon(
                                onPressed: () => _showDatePicker(),
                                icon: Icon(Icons.calendar_today, color: theme.colorScheme.primary),
                                label: Text(
                                  _selectedDate != null
                                      ? DateFormat.yMd(l10n.localeName).format(_selectedDate!)
                                      : l10n.filterByDate,
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                          Semantics(
                            button: true,
                            selected: _selectedSubject != null,
                            label: l10n.filterBySubject,
                            child: SizedBox(
                              width: ResponsiveUtils.breakpointOf(context).isMobile ? double.infinity : null,
                              child: OutlinedButton.icon(
                                onPressed: () => _showSubjectFilter(),
                                icon: Icon(Icons.folder, color: theme.colorScheme.primary),
                                label: Text(
                                  _selectedSubject != null
                                      ? (_selectedSubjectName ?? _selectedSubject!)
                                      : l10n.filterBySubject,
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      ),
                    ],
                  ),
                )),

                SliverToBoxAdapter(child: MergeSemantics(
                  child: Padding(
                  padding: ResponsiveUtils.screenPadding(context),
                  child: SizedBox(
                  width: hasRoomBehind(context) ? double.infinity : null,
                  child: Wrap(
                    spacing: R99Style.maybeOf(context) == null ? 12 : 36,
                    runSpacing: 12,
                    alignment: hasRoomBehind(context)
                        ? WrapAlignment.start
                        : WrapAlignment.spaceEvenly,
                    children: [
                      _buildSummaryStat(context, l10n.sessionsLabel, formatDecimal(_filteredSessions.length.toDouble(), l10n.localeName), Icons.history),
                      _buildSummaryStat(context, l10n.totalTime, formatDurationFromContext(context, Duration(milliseconds: totalMs)), Icons.access_time),
                      _buildSummaryStat(
                        context,
                        l10n.average,
                        _filteredSessions.isNotEmpty
                            ? formatDurationFromContext(context, Duration(milliseconds: totalMs ~/ _filteredSessions.length))
                            : formatDurationFromContext(context, Duration.zero),
                        Icons.schedule,
                      ),
                      _buildSummaryStat(
                        context,
                        l10n.totalTokens,
                        formatCompactNumber(totalTokens, l10n.localeName),
                        Icons.token,
                      ),
                    ],
                  ),
                  ),
                ),
                )),

                if (_filteredSessions.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildEmptyState(theme),
                  )
                else
                  _buildSessionsList(theme),
              ],
            ),
            ),
        );
  }

  Widget _buildSummaryStat(BuildContext context, String label, String value, IconData icon) {
    final card = MetricCard(
      label: label,
      value: value,
      icon: icon,
      accent: Theme.of(context).colorScheme.primary,
    );
    if (N77Style.maybeOf(context) == null) return card;
    final wide = MediaQuery.textScalerOf(context).scale(148);
    // On a phone two of them are as wide as the page.
    final half = (MediaQuery.sizeOf(context).width -
            ResponsiveUtils.screenPadding(context).horizontal -
            12) /
        2;
    return SizedBox(
      width: ResponsiveUtils.breakpointOf(context).isXs
          ? math.max(wide, half)
          : wide,
      child: card,
    );
  }

  Widget _buildErrorState(ThemeData theme) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
          const SizedBox(height: 16),
          Text(
            l10n.errorOccurred,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _loadSessions,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.retry),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    final l10n = AppLocalizations.of(context)!;
    final filtered = _selectedDate != null || _selectedSubject != null;
    return EmptyStateWidget(
      icon: Icons.history,
      title: filtered ? l10n.noSessionsFoundForFilters : l10n.noSessionsYet,
      subtitle: filtered ? l10n.tryAdjustingFilters : l10n.startStudyingToTrack,
    );
  }

  bool _isStale(Session session) {
    if (session.endTime != null || session.completed) return false;
    if (session.status == SessionStatus.completed ||
        session.status == SessionStatus.cancelled) {
      return false;
    }
    final elapsed = DateTime.now().difference(session.startTime);
    final planned = session.plannedDuration;
    if (planned != null) {
      // Timer sessions are persisted at start with endTime == null and can
      // run up to their planned duration (180 minutes in the focus timer),
      // so a session still within its planned length (plus the recent
      // window of grace) is plausibly running and never stale. Past that
      // the timer would have auto-completed it, so it is abandoned.
      return elapsed > planned + Timeouts.recentSessionWindow;
    }
    if (session.status == SessionStatus.inProgress) {
      // No planned duration recorded (legacy rows): an explicitly running
      // session gets the maximum timer length, plus the recent window,
      // before it can be considered abandoned.
      return elapsed > maxTimerSessionDuration + Timeouts.recentSessionWindow;
    }
    return elapsed > Timeouts.recentSessionWindow;
  }

  Future<void> _dismissStaleSession(Session session) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.staleSessionLabel),
        content: Text(l10n.dismissStaleSessionConfirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.keepSession),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.dismiss),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      // Canonical study-time rule (#2562, architect-marker:
      // canonical-study-time): [creditedStudyDurationMs] decides how much
      // time this session actually earned. A started session (inProgress,
      // or a recorded actualDurationMs) closes as completed with exactly
      // that credited time. A never-started planned lesson was missed, not
      // studied: close it as cancelled with zero credited minutes so it
      // cannot inflate totals, streaks, or the daily cap.
      final now = DateTime.now();
      final creditedMs = creditedStudyDurationMs(session, now);
      final started = SessionRepository.sessionActuallyHappened(session);
      final dismissed = started
          ? session.copyWith(
              completed: true,
              status: SessionStatus.completed,
              endTime: now,
              actualDurationMs: creditedMs,
            )
          : session.copyWith(
              completed: false,
              status: SessionStatus.cancelled,
              endTime: now,
              actualDurationMs: 0,
            );
      final saveResult = await _sessionRepository.save(dismissed.id, dismissed);
      if (saveResult.isFailure) {
        _logger.w('Failed to dismiss stale session', saveResult.error);
        if (mounted) {
          showAppSnackBar(context, l10n.somethingWentWrong, kind: AppSnackBarKind.error);
        }
        return;
      }
      // The route can be popped while the save is in flight: reloading
      // then would setState on a disposed State (#1206).
      if (!mounted) return;
      _loadSessions();
    }
  }

  Widget _buildSessionsList(ThemeData theme) {
    final l10n = AppLocalizations.of(context)!;
    return SliverList.separated(
      itemCount: _filteredSessions.length,
      separatorBuilder: (context, index) => hasRoomBehind(context)
          ? const SizedBox.shrink()
          : const Divider(height: 1),
      itemBuilder: (context, index) {
        final session = _filteredSessions[index];
        final position = _allSessions.indexOf(session);
        final icon = sessionIcon(session.type);
        final color = sessionColor(session.type, theme);
        final isStale = _isStale(session);

        return Semantics(
          hint: l10n.swipeToDelete,
          child: Dismissible(
          key: Key(session.id),
          direction: DismissDirection.endToStart,
          confirmDismiss: (direction) => _deleteSession(session),
          background: Semantics(
            excludeSemantics: true,
            child: Container(
            alignment: AlignmentDirectional.centerEnd,
            padding: const EdgeInsetsDirectional.only(end: 16),
            color: Theme.of(context).colorScheme.error,
            child: Icon(Icons.delete, color: Theme.of(context).colorScheme.onError),
          ),),
          child: hasRoomBehind(context)
              ? _buildEntry(session, _allSessions.length - position)
              : Card(
            margin: EdgeInsets.symmetric(horizontal: ResponsiveUtils.horizontalSpacing(context), vertical: 4),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (isStale ? theme.colorScheme.error : color).withValues(alpha: 0.1),
                  borderRadius: AppRadius.circularSm,
                ),
                child: Icon(isStale ? Icons.error_outline : icon,
                    color: isStale ? theme.colorScheme.error : color),
              ),
              title: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.sessionNumber(_allSessions.length - position),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.title,
                    ),
                  ),
                  Icon(icon, size: 14, color: color),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  ..._sessionFacts(session),
                  if (isStale)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.errorContainer,
                              borderRadius: AppRadius.circularSm,
                            ),
                            child: Text(l10n.staleSessionLabel,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                )),
                          ),
                          _dismissButton(session, flush: false),
                        ],
                      ),
                    ),
                ],
              ),
              // The stale chip and its dismiss action live in the subtitle:
              // keeping the wide labelled button in the trailing slot left
              // the title row ~70px and overflowed it at phone widths
              // (#3398). Non-stale rows keep the duration/delete trailing.
              trailing: isStale
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            formatDurationFromContext(context, session.actualDuration),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: AppWeight.emphasis,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _sessionControl(session),
                      ],
                    ),
              isThreeLine: true,
            ),
          ),
          ),
        );
      },
    );
  }

  /// The dismiss action of a stale session, under its facts.
  Widget _dismissButton(Session session, {bool flush = true}) =>
      TextButton.icon(
        onPressed: () => _dismissStaleSession(session),
        style: !flush
            ? null
            : const ButtonStyle(
                padding: WidgetStatePropertyAll(
                  EdgeInsetsDirectional.only(end: 12),
                ),
              ),
        icon: const Icon(Icons.close, size: 16),
        label: Text(AppLocalizations.of(context)!.dismissSession),
      );

  /// What is known about [session], one line each.
  List<Widget> _sessionFacts(Session session) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = session.tutorMetadata?.totalTokensUsed;
    return [
      Text(
        '${formatDateFromContext(context, session.startTime)} • '
        '${session.questionsAnswered > 0 ? l10n.questionsCountLabel(session.questionsAnswered) : l10n.noQuestions}',
        style: theme.textTheme.bodySmall,
      ),
      if (session.correctAnswers > 0)
        Text(
          l10n.correctOf(session.correctAnswers, session.questionsAnswered),
          style: theme.textTheme.bodySmall?.copyWith(
            color: session.questionsAnswered > 0 &&
                    session.correctAnswers >= (session.questionsAnswered / 2)
                ? theme.colorScheme.primary
                : theme.colorScheme.tertiary,
          ),
        ),
      if (tokens != null && tokens > 0)
        Text(
          l10n.tokensLabel(formatCompactNumber(tokens, l10n.localeName)),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
    ];
  }

  /// The entry as a line of the 1999 ledger, or as a key.
  Widget _buildEntry(Session session, int number) {
    final l10n = AppLocalizations.of(context)!;
    final style = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    final stale = _isStale(session);
    final icon = stale ? Icons.error_outline : sessionIcon(session.type);
    final title = l10n.sessionNumber(number);
    // That it was not finished is no danger.
    final alarm = style?.alarm ?? city!.low;
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stale) Text(l10n.staleSessionLabel, style: TextStyle(color: alarm)),
        ..._sessionFacts(session),
        if (stale) _dismissButton(session),
      ],
    );
    final time = stale
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                formatDurationFromContext(context, session.actualDuration),
                style: style != null
                    ? R99Figure.valueStyle(
                        context,
                        style,
                      ).apply(fontSizeFactor: 0.62)
                    : N77Type.style(size: 17, color: city!.text),
              ),
              const SizedBox(width: 8),
              _sessionControl(session),
            ],
          );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: ResponsiveUtils.screenPadding(context).left,
      ),
      child: style != null
          ? R99LedgerRow(
              style: style,
              icon: icon,
              title: title,
              subtitle: facts,
              trailing: time,
            )
          : N77Row(
              style: city!,
              leading: N77Tile(
                style: city,
                icon: icon,
                color: stale ? alarm : null,
              ),
              title: title,
              subtitle: facts,
              trailing: time,
            ),
    );
  }

  /// Deletes [session], or tells that its timer is still running.
  Widget _sessionControl(Session session) {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    // Deleting a running session would be undone by its completion write
    // (#2657), so no destructive action is offered while it is live.
    if (_isRunningLive(session)) {
      return Semantics(
        label: l10n.inProgress,
        child: Icon(Icons.timer_outlined, color: colors.primary),
      );
    }
    return Semantics(
      label: l10n.deleteSession,
      button: true,
      child: IconButton(
        icon: Icon(Icons.delete_outline, color: colors.error),
        tooltip: l10n.deleteSession,
        onPressed: () => _deleteSession(session),
      ),
    );
  }

  Future<void> _showDatePicker() async {
    final l10n = AppLocalizations.of(context)!;
    final today = widget.calendarDate ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? today,
      currentDate: today,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today,
      helpText: l10n.selectDateToFilter,
    );

    if (picked != null) {
      if (!mounted) return;
      setState(() {
        _selectedDate = picked;
      });
      _filterSessions();
    }
  }

  Future<void> _showSubjectFilter() async {
    final l10n = AppLocalizations.of(context)!;
    final subjectIds = _allSessions.map((s) => s.subjectId).nonNulls.toSet().toList()..sort();
    if (subjectIds.isEmpty) return;

    final subjectRepo = widget.subjectRepository ?? SubjectRepository();
    await subjectRepo.init();
    final subjectNames = <String, String>{};
    for (final id in subjectIds) {
      final result = await subjectRepo.get(id);
      final subject = result.data;
      subjectNames[id] = subject?.name ?? l10n.unknown;
    }

    if (!mounted) return;
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.filterBySubjectTitle),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: subjectIds.length,
            itemBuilder: (context, index) {
              final id = subjectIds[index];
              final name = subjectNames[id] ?? l10n.unknown;
              return ListTile(
                title: Text(name),
                selected: id == _selectedSubject,
                onTap: () => Navigator.pop(context, id),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            // Explicit '' sentinel for Clear (#1755): a bare pop returns
            // null, indistinguishable from barrier/back dismissal.
            onPressed: () => Navigator.pop(context, ''),
            child: Text(l10n.clearFilterLabel),
          ),
        ],
      ),
    );

    // #1755: null means dismissed (barrier/back) — leave the active
    // filter untouched, mirroring the date picker's `picked != null`
    // guard. The '' sentinel from Clear maps back to null.
    if (selected == null || !mounted) return;
    setState(() {
      // Keep the id for filtering, but display the resolved subject name:
      // production ids are generated (subject_1729...) and must never be
      // shown as the filter label (#1958).
      // #1755: the '' sentinel from Clear maps back to null.
      _selectedSubject = selected.isEmpty ? null : selected;
      _selectedSubjectName = selected.isEmpty ? null : subjectNames[selected];
    });
    _filterSessions();
  }
}
