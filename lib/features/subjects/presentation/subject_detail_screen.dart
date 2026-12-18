import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_lessons_tab.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_practice_tab.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_topics_tab.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_history_tab.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_stats_tab.dart';

class SubjectDetailScreen extends ConsumerStatefulWidget {
  final Subject subject;
  final SessionRepository? sessionRepository;
  final SourceRepository? sourceRepository;

  /// Test/preview override for the current student id, forwarded to the
  /// history/stats tabs so their sessions are scoped per student (#1774)
  /// without touching the StudentIdService singleton in widget tests.
  final String? fixedStudentId;

  const SubjectDetailScreen({
    super.key,
    required this.subject,
    this.sessionRepository,
    this.sourceRepository,
    this.fixedStudentId,
  });

  @override
  ConsumerState<SubjectDetailScreen> createState() => _SubjectDetailScreenState();
}

class _SubjectDetailScreenState extends ConsumerState<SubjectDetailScreen> with SingleTickerProviderStateMixin {
  static final Logger _logger = const Logger('SubjectDetailScreen');
  late TabController _tabController;
  // Editable copy of the subject: the widget's Subject is immutable and
  // goes stale after an edit, so the header renders this field instead.
  late Subject _subject;
  int _sourceCount = 0;
  // Distinguishes "the subject has no sources" from "the source read
  // failed": a failed read must never be rendered as zero sources (#2246).
  bool _sourceCountLoadFailed = false;
  // Bumped after returning from upload: recreates the sources tab so it
  // re-reads the list instead of showing the pre-upload snapshot (#513).
  int _sourcesRevision = 0;

  @override
  void initState() {
    super.initState();
    _subject = widget.subject;
    _tabController = TabController(length: 6, vsync: this);
    _loadSourceCount();
  }

  Future<void> _loadSourceCount() async {
    try {
      final repo = widget.sourceRepository ?? SourceRepository();
      await repo.init();
      final sourcesResult = await repo.getBySubject(widget.subject.id);
      if (sourcesResult.isFailure) {
        _logger.w('Failed to load source count: ${sourcesResult.error}');
        if (mounted) setState(() => _sourceCountLoadFailed = true);
        return;
      }
      final sources = sourcesResult.data ?? [];
      if (mounted) {
        setState(() {
          _sourceCount = sources.length;
          _sourceCountLoadFailed = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load source count', e);
      if (mounted) setState(() => _sourceCountLoadFailed = true);
    }
  }

  /// Uploads are pushed from the menu sheet and the sources tab: await the
  /// route, then refresh both the header count and the tab list on return
  /// so newly uploaded sources are visible without re-entering the screen
  /// (#513).
  Future<void> _openUpload() async {
    await Navigator.pushNamed(
      context,
      AppRoutes.upload,
      arguments: widget.subject.id,
    );
    if (!mounted) return;
    await _loadSourceCount();
    if (!mounted) return;
    setState(() => _sourcesRevision++);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = ColorUtils.stringToColor(_subject.color);
    final l10n = AppLocalizations.of(context)!;
    final highContrast = MediaQuery.highContrastOf(context);
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;

    final screenPad = ResponsiveUtils.screenPadding(context);
    final contentPadding = ResponsiveUtils.centeredPadding(
      context,
      screenPad,
      ResponsiveUtils.flowMaxWidth,
    );
    final horizontalPadding = EdgeInsets.only(
      left: contentPadding.left,
      right: contentPadding.right,
    );

    final scaler = MediaQuery.textScalerOf(context);
    final headerHeight = _computeHeaderHeight(
      context,
      theme: theme,
      horizontalPadding: horizontalPadding.horizontal,
      canPop: canPop,
      scaler: scaler,
    );
    final tabHeight = _computeTabHeight(theme, scaler);
    final tabBarHeight = tabHeight + 8.0 + 1.0;

    final tabSpecs = <(IconData, String)>[
      (Icons.book, l10n.lessonsTab),
      (Icons.play_arrow, l10n.practiceTab),
      (Icons.topic, l10n.topics),
      (Icons.source, l10n.sources),
      (Icons.history, l10n.historyTab),
      (Icons.bar_chart, l10n.statsTab),
    ];
    final tabs = [
      for (final (icon, label) in tabSpecs) _buildTab(icon, label, tabHeight, scaler),
    ];
    final tabLabels = [for (final (_, label) in tabSpecs) label];

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            floating: false,
            automaticallyImplyLeading: false,
            toolbarHeight: headerHeight,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            backgroundColor: cs.surface,
            flexibleSpace: _buildSubjectHeader(
              context,
              theme: theme,
              color: color,
              highContrast: highContrast,
              canPop: canPop,
              horizontalPadding: horizontalPadding,
              l10n: l10n,
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _SubjectTabBarDelegate(
              controller: _tabController,
              tabs: tabs,
              labels: tabLabels,
              tabHeight: tabHeight,
              totalHeight: tabBarHeight,
              horizontalPadding: horizontalPadding,
              surfaceColor: cs.surface,
              dividerColor: cs.outlineVariant,
            ),
          ),
          SliverFillRemaining(
            child: Padding(
              padding: contentPadding,
              child: TabBarView(
                controller: _tabController,
                children: [
                  SubjectLessonsTab(subjectId: widget.subject.id),
                  SubjectPracticeTab(
                    onStartPractice: () => _startPractice(isSpacedRepetition: false),
                    onStartSpacedRepetition: () => _startPractice(isSpacedRepetition: true),
                  ),
                  SubjectTopicsTab(subjectId: widget.subject.id),
                  _SubjectSourcesTab(
                    key: ValueKey(_sourcesRevision),
                    subjectId: widget.subject.id,
                    subjectName: _subject.name,
                    sourceRepository: widget.sourceRepository,
                    onUpload: _openUpload,
                  ),
                  SubjectHistoryTab(
                    subjectId: widget.subject.id,
                    onSessionTap: (session) => _showSessionDetails(session),
                    sessionRepository: widget.sessionRepository,
                    fixedStudentId: widget.fixedStudentId,
                  ),
                  SubjectStatsTab(
                    subjectId: widget.subject.id,
                    sessionRepository: widget.sessionRepository,
                    fixedStudentId: widget.fixedStudentId,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _computeHeaderHeight(
    BuildContext context, {
    required ThemeData theme,
    required double horizontalPadding,
    required bool canPop,
    required TextScaler scaler,
  }) {
    final touchTarget =
        theme.extension<AppTouchTargetsExtension>()?.largeTouchTargets == true
            ? 56.0
            : 48.0;
    final hasCode = _subject.code != null && _subject.code!.trim().isNotEmpty;
    final hasTeacher =
        _subject.teacher != null && _subject.teacher!.trim().isNotEmpty;
    final leadingWidth = canPop ? touchTarget + 4.0 : 0.0;
    final avatarAndGaps = 44.0 + 14.0 + 8.0 + touchTarget;
    final titleMaxWidth = math.max(
      80.0,
      MediaQuery.sizeOf(context).width -
          horizontalPadding -
          leadingWidth -
          avatarAndGaps,
    );

    final titleStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: AppWeight.emphasis,
    );
    final tp = TextPainter(
      text: TextSpan(text: _subject.name, style: titleStyle),
      maxLines: 2,
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: titleMaxWidth);

    var metaHeight = 0.0;
    if (hasCode || hasTeacher) {
      final lineHeight =
          scaler.scale(theme.textTheme.labelSmall?.fontSize ?? 11) *
                  (theme.textTheme.labelSmall?.height ?? 1.3) +
              10.0;
      final wrapsTwoRows = hasCode && hasTeacher && titleMaxWidth < 260.0;
      metaHeight = 6.0 + (wrapsTwoRows ? lineHeight * 2 + 4.0 : lineHeight);
    }

    final verticalPad =
        ResponsiveUtils.breakpointOf(context).isTablet ? 28.0 : 24.0;
    final contentHeight = math.max(touchTarget, tp.height + metaHeight);
    return (contentHeight + verticalPad).ceilToDouble();
  }

  double _computeTabHeight(ThemeData theme, TextScaler scaler) {
    final labelStyle = theme.textTheme.labelLarge;
    final labelLineHeight =
        scaler.scale(labelStyle?.fontSize ?? 14) * (labelStyle?.height ?? 1.4);
    return math.max(44.0, labelLineHeight + 16.0).ceilToDouble();
  }

  Tab _buildTab(
    IconData icon,
    String label,
    double tabHeight,
    TextScaler scaler,
  ) {
    final iconSize = scaler.scale(18).clamp(18.0, 26.0);
    return Tab(
      height: tabHeight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: iconSize),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }

  Widget _buildSubjectHeader(
    BuildContext context, {
    required ThemeData theme,
    required Color color,
    required bool highContrast,
    required bool canPop,
    required EdgeInsets horizontalPadding,
    required AppLocalizations l10n,
  }) {
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final headerDecoration = highContrast
        ? BoxDecoration(color: cs.surface)
        : BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color.alphaBlend(
                  color.withValues(alpha: isDark ? 0.20 : 0.12),
                  cs.surface,
                ),
                Color.alphaBlend(
                  color.withValues(alpha: isDark ? 0.08 : 0.04),
                  cs.surface,
                ),
              ],
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
            ),
          );

    final hasCode = _subject.code != null && _subject.code!.trim().isNotEmpty;
    final hasTeacher =
        _subject.teacher != null && _subject.teacher!.trim().isNotEmpty;
    final verticalPad =
        ResponsiveUtils.breakpointOf(context).isTablet ? 14.0 : 12.0;

    return Container(
      key: const ValueKey('subject-detail-header'),
      decoration: headerDecoration,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: horizontalPadding.left,
            right: horizontalPadding.right,
            top: verticalPad,
            bottom: verticalPad,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (canPop) ...[
                BackButton(color: cs.onSurface),
                const SizedBox(width: 4),
              ],
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: color,
                  child: Text(
                    _subject.name.isNotEmpty
                        ? _subject.name[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      color: ColorUtils.contrastingTextColor(color),
                      fontSize: 20,
                      fontWeight: AppWeight.emphasis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _subject.name,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: cs.onSurface,
                        fontWeight: AppWeight.emphasis,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                    ),
                    if (hasCode || hasTeacher) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (hasCode)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: highContrast
                                    ? cs.surface
                                    : Color.alphaBlend(
                                        color.withValues(
                                          alpha: isDark ? 0.24 : 0.14,
                                        ),
                                        cs.surface,
                                      ),
                                borderRadius: AppRadius.circularXs,
                                border: Border.all(
                                  color: highContrast
                                      ? cs.outline
                                      : color.withValues(alpha: 0.40),
                                ),
                              ),
                              child: Text(
                                _subject.code!,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurface,
                                  fontWeight: AppWeight.title,
                                ),
                              ),
                            ),
                          if (hasTeacher)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.person_outline,
                                  size: 14,
                                  color: cs.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    _subject.teacher!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                label: l10n.settings,
                child: IconButton(
                  icon: const Icon(Icons.more_vert),
                  color: cs.onSurface,
                  tooltip: l10n.moreOptions,
                  onPressed: _showMoreOptions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _startPractice({required bool isSpacedRepetition}) {
    if (!mounted) return;
    Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(
        subjectId: widget.subject.id,
        isSpacedRepetition: isSpacedRepetition,
      ),
    );
  }

  void _showMoreOptions() {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet(
      context: context,
      // StatefulBuilder so the source entry can switch between the count,
      // the failure/retry row and nothing when a retry finishes (#2246).
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                label: l10n.editSubject,
                child: ListTile(
                  leading: const Icon(Icons.edit),
                  title: Text(l10n.editSubject),
                  onTap: () {
                    Navigator.pop(context);
                    _editSubject();
                  },
                ),
              ),
              Semantics(
                label: l10n.uploadContent,
                child: ListTile(
                  leading: const Icon(Icons.cloud_upload),
                  title: Text(l10n.uploadContent),
                  onTap: () {
                    Navigator.pop(context);
                    _openUpload();
                  },
                ),
              ),
              if (_sourceCount > 0)
                Semantics(
                  label: l10n.viewSources,
                  child: ListTile(
                    leading: const Icon(Icons.source),
                    title: Text(l10n.sourcesCountLabel(_sourceCount)),
                    onTap: () {
                      Navigator.pop(context);
                      _tabController.animateTo(3);
                    },
                  ),
                )
              else if (_sourceCountLoadFailed)
                // A failed read must not look like "no sources": keep the
                // entry visible, say the count is unavailable and offer a
                // retry that refreshes this sheet in place (#2246).
                Semantics(
                  label: l10n.sources,
                  child: ListTile(
                    leading: Icon(
                      Icons.error_outline,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(l10n.sources),
                    subtitle: Text(l10n.somethingWentWrong),
                    trailing: IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: l10n.retry,
                      onPressed: () async {
                        await _loadSourceCount();
                        if (context.mounted) setSheetState(() {});
                      },
                    ),
                    onTap: () async {
                      await _loadSourceCount();
                      if (context.mounted) setSheetState(() {});
                    },
                  ),
                ),
              Semantics(
                label: l10n.dashboard,
                child: ListTile(
                  leading: const Icon(Icons.dashboard),
                  title: Text(l10n.dashboard),
                  onTap: () {
                    Navigator.pop(context);
                    _openDashboard();
                  },
                ),
              ),
              Semantics(
                label: l10n.deleteSubject,
                child: ListTile(
                  leading: Icon(Icons.delete, color: Theme.of(context).colorScheme.error),
                  title: Text(l10n.deleteSubject, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  onTap: () {
                    Navigator.pop(context);
                    _confirmDelete();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // A failed student-id read used to become an empty string and still open
  // the dashboard: report the failure instead of navigating with '' (#2247).
  void _openDashboard() {
    final studentIdResult = ref.read(studentIdServiceProvider).getStudentId();
    final studentId = studentIdResult.data ?? '';
    if (studentIdResult.isFailure || studentId.isEmpty) {
      _logger.w('Failed to read student id for dashboard: ${studentIdResult.error}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
      );
      return;
    }
    Navigator.pushNamed(
      context,
      AppRoutes.dashboard,
      arguments: DashboardArgs(studentId: studentId),
    );
  }

  Future<void> _editSubject() async {
    if (!mounted) return;
    try {
      final repo = await ref.read(subjectsRepositoryProvider.future);
      final subjectResult = await repo.get(widget.subject.id);
      if (subjectResult.isFailure) {
        _logger.w('Failed to load subject for edit: ${subjectResult.error}');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
        return;
      }
      final subject = subjectResult.data;
      if (!mounted) return;
      if (subject == null) {
        // The subject was deleted underneath this screen: the entry would
        // otherwise appear dead with no feedback (#2248).
        _logger.w('Subject ${widget.subject.id} no longer exists for edit');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
        return;
      }
      // Not pushNamed<bool>: the app router builds untyped routes, and
      // requesting a typed route would throw on the result cast.
      final edited = await Navigator.pushNamed(
        context,
        AppRoutes.subjectSelection,
        arguments: subject,
      );
      if (edited != true || !mounted) return;
      // Subject is immutable and the form saved a new instance: re-read it
      // so the header shows the renamed subject instead of the stale one.
      final refreshedResult = await repo.get(widget.subject.id);
      if (refreshedResult.isFailure) {
        _logger.w(
            'Failed to reload subject after edit: ${refreshedResult.error}');
      } else {
        final refreshed = refreshedResult.data;
        if (refreshed != null && mounted) {
          setState(() => _subject = refreshed);
        }
      }
      // The list screen keeps the repository future it built with; drop it
      // so the next build re-reads the renamed subject.
      ref.invalidate(subjectsRepositoryProvider);
    } catch (e) {
      _logger.w('Failed to edit subject: $e');
    }
  }

  Future<void> _confirmDelete() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteSubject),
        content: Text(l10n.deleteSubjectConfirmation),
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
    if (confirmed != true || !mounted) return;
    try {
      final repo = await ref.read(subjectsRepositoryProvider.future);
      final deleteResult = await repo.delete(widget.subject.id);
      if (deleteResult.isFailure) {
        _logger.w('Delete subject failed: ${deleteResult.error}');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.deleteSubject)),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      _logger.w('Delete subject failed', e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
    }
  }

  void _showSessionDetails(Session session) {
    final questions = session.questionsAnswered;
    final correct = session.correctAnswers;
    final l10n = AppLocalizations.of(context)!;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.sessionDetails),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _detailRow(l10n.date, formatDateFromContext(context, session.startTime)),
            _detailRow(l10n.duration, formatDurationFromContext(context, session.actualDuration)),
            _detailRow(l10n.questions, formatDecimal(questions.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)),
            if (correct > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(l10n.correctOf(correct, questions)),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: AppWeight.emphasis)),
        ],
      ),
    );
  }
}

class _SubjectSourcesTab extends ConsumerStatefulWidget {
  final String subjectId;
  final String subjectName;
  final SourceRepository? sourceRepository;
  // Owned by the parent: pushes the upload route, then refreshes the source
  // count and recreates this tab so the new sources appear (#513).
  final Future<void> Function() onUpload;

  const _SubjectSourcesTab({
    super.key,
    required this.subjectId,
    required this.subjectName,
    required this.onUpload,
    this.sourceRepository,
  });

  @override
  ConsumerState<_SubjectSourcesTab> createState() => _SubjectSourcesTabState();
}

class _SubjectSourcesTabState extends ConsumerState<_SubjectSourcesTab> {
  static final Logger _logger = const Logger('SubjectDetailScreen.SubjectSourcesTab');
  SourceRepository get _sourceRepo => widget.sourceRepository ?? SourceRepository();
  List<_SourceItem> _items = [];
  bool _isLoading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _isLoading = true; _loadFailed = false; });
    try {
      await _sourceRepo.init();
      final sourcesResult = await _sourceRepo.getBySubject(widget.subjectId);
      if (sourcesResult.isFailure) {
        _logger.w('Failed to load sources: ${sourcesResult.error}');
        if (mounted) setState(() { _isLoading = false; _loadFailed = true; });
        return;
      }
      final sources = sourcesResult.data ?? [];
      if (mounted) {
        setState(() {
          _items = sources.map((s) => _SourceItem(
            id: s.id,
            title: s.title,
            type: s.type,
            status: s.statusEnum,
            questionCount: s.generatedQuestionIds.length,
          )).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load sources', e);
      if (mounted) setState(() { _isLoading = false; _loadFailed = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    if (_isLoading) return const LoadingScreen();

    if (_loadFailed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(l10n.somethingWentWrong, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                l10n.somethingWentWrong,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ],
        ),
      );
    }

    if (_items.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.folder_open,
        title: l10n.noSourcesForSubject,
        actionIcon: Icons.cloud_upload,
        actionLabel: l10n.uploadMaterials,
        onAction: () => widget.onUpload(),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Text(
            l10n.sourcesCount(_items.length),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: _items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = _items[index];
              final cs = theme.colorScheme;
              final statusColor = item.status == ProcessingStatus.completed
                  ? cs.primary
                  : item.status == ProcessingStatus.failed
                      ? cs.error
                      : cs.tertiary;
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Icon(_typeIcon(item.type), color: theme.colorScheme.primary, size: 20),
                ),
                title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        processingStatusLabel(item.status, l10n),
                        style: theme.textTheme.labelSmall?.copyWith(color: statusColor, fontWeight: AppWeight.medium),
                      ),
                    ),
                    if (item.questionCount > 0) ...[
                      const SizedBox(width: 8),
                      Text(l10n.questionsCount(item.questionCount), style: theme.textTheme.bodySmall),
                    ],
                  ],
                ),
                trailing: DirectionalChevron(),
                onTap: () => Navigator.pushNamed(context, AppRoutes.sourceDetail, arguments: item.id),
              );
            },
          ),
        ),
      ],
    );
  }

  IconData _typeIcon(SourceType type) {
    switch (type) {
      case SourceType.pdf: return Icons.picture_as_pdf;
      case SourceType.syllabus: return Icons.menu_book;
      case SourceType.textbook: return Icons.book;
      case SourceType.video: return Icons.video_library;
      case SourceType.lectureNotes: return Icons.note;
      case SourceType.externalResource: return Icons.article;
      case SourceType.image: return Icons.image;
      case SourceType.webPage: return Icons.language;
      case SourceType.audio: return Icons.headphones;
      case SourceType.document: return Icons.description;
    }
  }
}

class _SubjectTabBarDelegate extends SliverPersistentHeaderDelegate {
  final TabController controller;
  final List<Widget> tabs;
  final List<String> labels;
  final double tabHeight;
  final double totalHeight;
  final EdgeInsets horizontalPadding;
  final Color surfaceColor;
  final Color dividerColor;

  const _SubjectTabBarDelegate({
    required this.controller,
    required this.tabs,
    required this.labels,
    required this.tabHeight,
    required this.totalHeight,
    required this.horizontalPadding,
    required this.surfaceColor,
    required this.dividerColor,
  });

  @override
  double get minExtent => totalHeight;

  @override
  double get maxExtent => totalHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      color: surfaceColor,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: SizedBox(
              height: tabHeight,
              width: double.infinity,
              child: TabBar(
                controller: controller,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                padding: horizontalPadding,
                // Indicator and label colours come from AppTheme.tabBarTheme:
                // the solid pill indicator needs the onPrimary label, and a
                // widget-level indicatorColor is ignored when the theme defines
                // an indicator (#2493).
                tabs: tabs,
              ),
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: dividerColor,
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _SubjectTabBarDelegate oldDelegate) {
    return totalHeight != oldDelegate.totalHeight ||
        tabHeight != oldDelegate.tabHeight ||
        horizontalPadding != oldDelegate.horizontalPadding ||
        surfaceColor != oldDelegate.surfaceColor ||
        dividerColor != oldDelegate.dividerColor ||
        controller != oldDelegate.controller ||
        !listEquals(labels, oldDelegate.labels);
  }
}

class _SourceItem {
  final String id;
  final String title;
  final SourceType type;
  final ProcessingStatus status;
  final int questionCount;

  const _SourceItem({
    required this.id,
    required this.title,
    required this.type,
    required this.status,
    required this.questionCount,
  });
}
