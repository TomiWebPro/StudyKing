// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/widgets/responsive_header_extent.dart';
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
import 'package:studyking/core/providers/app_providers.dart'
    show ShellTab, ShellTabRequest, shellTabRequestProvider;
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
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
    unawaited(_loadSourceCount());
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

  bool get _hasCode =>
      _subject.code != null && _subject.code!.trim().isNotEmpty;

  bool get _hasTeacher =>
      _subject.teacher != null && _subject.teacher!.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = ColorUtils.stringToColor(_subject.color);
    final l10n = AppLocalizations.of(context)!;
    final highContrast = MediaQuery.highContrastOf(context);
    // What is actually painted behind the hero content (gradient stops or the
    // solid high-contrast colour), so every foreground ink is chosen against
    // its real background instead of a raw palette colour.
    final heroBackgrounds = ColorUtils.subjectHeroBackgrounds(
      color,
      theme.colorScheme.surface,
      highContrast: highContrast,
    );
    final heroInk = ColorUtils.contrastingTextColorFor(heroBackgrounds);
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    final roomy = hasRoomBehind(context);
    final head = N77Head.of(context);
    final cs = theme.colorScheme;
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final screenPad = ResponsiveUtils.screenPadding(context);
    final horizontalPadding = EdgeInsets.only(
      left: screenPad.left,
      right: screenPad.right,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final touchTarget =
        theme.extension<AppTouchTargetsExtension>()?.largeTouchTargets == true
        ? 56.0
        : 48.0;
    // Non-roomy header extent is measured from the actual title/meta
    // content (ResponsiveHeaderExtent) instead of a fixed clamp, so a
    // two-line title plus code/teacher meta cannot overflow into the tab
    // strip at large text scales or on short viewports. Roomy (2077/1999)
    // headers keep their measured extent from N77Head below.
    final headerHeight = ResponsiveHeaderExtent.customToolbar(
      context,
      title: _subject.name,
      titleStyle: theme.textTheme.headlineSmall?.copyWith(
        fontWeight: AppWeight.emphasis,
      ),
      leadingWidth: canPop ? touchTarget + 4.0 : 0.0,
      trailingWidth: 44.0 + 14.0 + 8.0 + touchTarget,
      horizontalPadding: horizontalPadding.horizontal,
      minContentHeight: touchTarget,
      verticalPadding: ResponsiveUtils.breakpointOf(context).isTablet
          ? 28.0
          : 24.0,
      metaItems: [
        if (_hasCode)
          HeaderMetaItem(
            text: _subject.code!,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: AppWeight.title,
            ),
            chromeWidth: 18,
            chromeHeight: 6,
          ),
        if (_hasTeacher)
          HeaderMetaItem(
            text: _subject.teacher!,
            style: theme.textTheme.bodySmall,
            leadingIconSize: 14,
            gapAfterIcon: 4,
          ),
      ],
    );
    final tabHeight = ResponsiveHeaderExtent.tabStrip(context);
    final tabBarHeight = ResponsiveHeaderExtent.tabSection(context);
    final tabSpecs = <(IconData, String)>[
      (Icons.book, l10n.lessonsTab),
      (Icons.play_arrow, l10n.practiceTab),
      (Icons.topic, l10n.topics),
      (Icons.description_outlined, l10n.sources),
      (Icons.history, l10n.historyTab),
      (Icons.bar_chart, l10n.statsTab),
    ];
    final tabs = [
      for (final (icon, label) in tabSpecs)
        _buildTab(icon, label, tabHeight, scaler),
    ];
    final tabLabels = [for (final (_, label) in tabSpecs) label];

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: roomy ? null : headerHeight,
            floating: false,
            pinned: true,
            automaticallyImplyLeading: roomy ? true : false,
            elevation: roomy ? null : 0,
            scrolledUnderElevation: roomy ? null : 0,
            surfaceTintColor: roomy ? null : Colors.transparent,
            backgroundColor:
                archive?.background ??
                city?.ground ??
                color.withValues(alpha: 0.1),
            // The volume itself: its binding, its title, its shelf mark.
            toolbarHeight: !roomy
                ? headerHeight
                : head != null
                ? head.height
                : MediaQuery.textScalerOf(context).scale(92).clamp(92.0, 168.0),
            titleSpacing: !roomy || head != null
                ? null
                : Navigator.canPop(context)
                ? 4
                : 24,
            title: archive != null
                ? _volume(
                    theme,
                    R99Spine(
                      color: color,
                      width: 18,
                      height: 66,
                      tag: _subject.id,
                    ),
                    archive.textMuted,
                  )
                : head != null
                ? N77Head(_subject.name, fact: _subject.code)
                : city != null
                ? _volume(
                    theme,
                    N77Tile(
                      style: city,
                      icon: _subject.icon,
                      size: 56,
                      color: city.inkOf(color),
                    ),
                    city.textSoft,
                  )
                : null,
            actions: !roomy
                ? null
                : [
                    Semantics(
                      label: l10n.settings,
                      child: IconButton(
                        key: _menuButton,
                        icon: const Icon(Icons.more_vert),
                        tooltip: l10n.moreOptions,
                        onPressed: _showMoreOptions,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
            flexibleSpace: roomy
                ? null
                : _buildSubjectHeader(
                    context,
                    theme: theme,
                    color: color,
                    heroBackgrounds: heroBackgrounds,
                    heroInk: heroInk,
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
              horizontalPadding: head == null
                  ? horizontalPadding
                  : EdgeInsets.symmetric(
                      horizontal: ResponsiveUtils.screenPadding(context).left,
                    ),
              tabAlignment: head == null ? null : TabAlignment.start,
              surfaceColor: cs.surface,
              dividerColor: cs.outlineVariant,
            ),
          ),
          SliverFillRemaining(
            child: Padding(
              padding: ResponsiveUtils.screenPadding(context),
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
                    onSourcesChanged: _loadSourceCount,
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
    required List<Color> heroBackgrounds,
    required Color heroInk,
    required bool highContrast,
    required bool canPop,
    required EdgeInsets horizontalPadding,
    required AppLocalizations l10n,
  }) {
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    // Same hero painting as the pre-redesign flexible space (gradient stops
    // or the solid high-contrast colour) so heroInk remains the ink chosen
    // against what is actually behind the header content.
    final headerDecoration = highContrast
        ? BoxDecoration(color: color)
        : BoxDecoration(
            gradient: LinearGradient(
              colors: heroBackgrounds,
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
            ),
          );
    final hasCode = _hasCode;
    final hasTeacher = _hasTeacher;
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
                BackButton(color: heroInk),
                const SizedBox(width: 4),
              ],
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: CircleAvatar(
                  radius: 24,
                  backgroundColor: cs.surface,
                  child: Text(
                    _subject.name.isNotEmpty
                        ? _subject.name[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      color: ColorUtils.contrastingTextColor(cs.surface),
                      fontSize: 24,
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
                        color: heroInk,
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
                                  color: heroInk,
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
                                  color: heroInk.withValues(alpha: 0.8),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    _subject.teacher!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: heroInk.withValues(alpha: 0.8),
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
              IconButton(
                key: _menuButton,
                icon: const Icon(Icons.more_vert),
                color: heroInk,
                tooltip: l10n.moreOptions,
                onPressed: _showMoreOptions,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _volume(ThemeData theme, Widget mark, Color soft) => Row(
    spacing: 18,
    children: [
      mark,
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _subject.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineMedium?.copyWith(
                color: theme.colorScheme.onSurface,
                height: 1.12,
              ),
            ),
            if (_subject.code case final code?)
              Text(
                code,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: soft,
                ),
              ),
          ],
        ),
      ),
    ],
  );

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

  final _menuButton = GlobalKey();

  /// Shows [entries] in a sheet. On a wide window the foot of it is far from
  /// the button, so with a room they open right below that.
  void _openMenu(WidgetBuilder entries) {
    final button = _menuButton.currentContext?.findRenderObject();
    if (button is! RenderBox || MediaQuery.sizeOf(context).width < 700) {
      showModalBottomSheet(context: context, builder: entries);
      return;
    }
    final corner = button.localToGlobal(button.size.bottomRight(Offset.zero));
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, animation, _) => LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            PositionedDirectional(
              top: corner.dy + 4,
              end: Directionality.of(context) == TextDirection.rtl
                  ? corner.dx - button.size.width
                  : constraints.maxWidth - corner.dx,
              width: 300,
              child: SizeTransition(
                sizeFactor: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                ),
                alignment: Alignment.topCenter,
                child: Material(
                  color: Theme.of(context).popupMenuTheme.color,
                  shape: Theme.of(context).popupMenuTheme.shape,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: entries(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMoreOptions() {
    final l10n = AppLocalizations.of(context)!;
    _openMenu(
      // StatefulBuilder so the source entry can switch between the count,
      // the failure/retry row and nothing when a retry finishes (#2246).
      (context) => StatefulBuilder(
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
                    leading: const Icon(Icons.description_outlined),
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
    // The dashboard is the home tab. Pushing it would leave one more copy in
    // this tab's stack on every visit (#2280).
    ref.read(shellTabRequestProvider.notifier).state = ShellTabRequest(
      ShellTab.home,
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
      if (mounted) _refreshSubjects();
    } catch (e) {
      _logger.w('Failed to edit subject: $e');
    }
  }

  void _refreshSubjects() {
    // The list screen caches by repository identity, while dashboard and
    // settings watch the list and its derived session counts (#373).
    ref.invalidate(subjectsRepositoryProvider);
    ref.invalidate(subjectListProvider);
    ref.invalidate(subjectSessionCountsProvider);
  }

  Future<void> _confirmDelete() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final repo = await ref.read(subjectsRepositoryProvider.future);
      // Count first so the dialog can say exactly what a delete destroys and
      // what history it keeps. A failed read must not be shown as "nothing
      // to delete" (#2246 pattern).
      final dependentsResult = await repo.getDependents(_subject.id);
      if (!mounted) return;
      if (dependentsResult.isFailure) {
        _logger.w(
            'Failed to read dependents of subject ${_subject.id}: ${dependentsResult.error}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
        return;
      }
      final dependents = dependentsResult.data!;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.deleteSubject),
          content: Text(
            dependents.isEmpty
                ? l10n.deleteSubjectConfirmation
                : l10n.deleteSubjectDependents(
                    dependents.topics,
                    dependents.lessons,
                    dependents.questions,
                    dependents.sources,
                    dependents.masteryStates,
                    dependents.sessions,
                    dependents.attempts,
                  ),
          ),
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
      final deleteResult = await repo.deleteSubject(_subject.id);
      if (deleteResult.isFailure) {
        _logger.w('Delete subject failed: ${deleteResult.error}');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
        return;
      }
      final report = deleteResult.data!;
      // The subject row and its provider are gone: drop cached reads so no
      // surface keeps rendering the deleted subject or its topic titles.
      ref.invalidate(subjectsRepositoryProvider);
      ref.invalidate(topicTitlesProvider);
      ref.read(subjectsRevisionProvider.notifier).state++;
      if (!mounted) return;
      _refreshSubjects();
      if (report.hasFailures) {
        // The subject is deleted but part of its content could not be
        // cleaned up: surface it instead of a silent success.
        _logger.w(
            'Subject ${_subject.id} deleted with cleanup failures: ${report.failures}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.deleteSubject)),
        );
      }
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
        scrollable: true,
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
                child: Text(l10n.correctOf(correct, questions)),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: AppWeight.emphasis),
            ),
          ),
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

  /// Called when a source may have been deleted or reprocessed.
  final Future<void> Function() onSourcesChanged;

  const _SubjectSourcesTab({
    super.key,
    required this.subjectId,
    required this.subjectName,
    required this.onUpload,
    required this.onSourcesChanged,
    this.sourceRepository,
  });

  @override
  ConsumerState<_SubjectSourcesTab> createState() => _SubjectSourcesTabState();
}

class _SubjectSourcesTabState extends ConsumerState<_SubjectSourcesTab> {
  static final Logger _logger = const Logger('SubjectDetailScreen.SubjectSourcesTab');
  // One repository instance for the whole tab lifetime; falls back to the
  // shared ingestion provider instead of constructing a new repository on
  // every access.
  late final SourceRepository _sourceRepo =
      widget.sourceRepository ?? ref.read(ingestionSourceRepositoryProvider);
  List<_SourceItem> _items = [];
  bool _isLoading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The detail screen can delete or reprocess the source, so list and count
  /// are read again on return (#4095), as the content library does. The list
  /// stays on screen meanwhile and keeps its scroll position.
  Future<void> _openSource(String id) async {
    await Navigator.pushNamed(context, AppRoutes.sourceDetail, arguments: id);
    if (!mounted) return;
    unawaited(widget.onSourcesChanged());
    await _load(showProgress: false);
  }

  Future<void> _load({bool showProgress = true}) async {
    setState(() { _isLoading = showProgress; _loadFailed = false; });
    try {
      final sourceInit = await _sourceRepo.init();
      if (sourceInit.isFailure) {
        _logger.w('Failed to open sources box: ${sourceInit.error}');
        if (mounted) setState(() { _isLoading = false; _loadFailed = true; });
        return;
      }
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
                // #4202: at large text sizes the label wraps and the count
                // moves below it.
                subtitle: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.15),
                        borderRadius: AppRadius.circularXs,
                      ),
                      child: Text(
                        processingStatusLabel(item.status, l10n),
                        style: theme.textTheme.labelSmall?.copyWith(color: statusColor, fontWeight: AppWeight.medium),
                      ),
                    ),
                    if (item.questionCount > 0)
                      Text(l10n.questionsCount(item.questionCount), style: theme.textTheme.bodySmall),
                  ],
                ),
                trailing: DirectionalChevron(),
                onTap: () => _openSource(item.id),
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
  final TabAlignment? tabAlignment;
  final Color surfaceColor;
  final Color dividerColor;

  const _SubjectTabBarDelegate({
    required this.controller,
    required this.tabs,
    required this.labels,
    required this.tabHeight,
    required this.totalHeight,
    required this.horizontalPadding,
    required this.tabAlignment,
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
                tabAlignment: tabAlignment,
                padding: horizontalPadding,
                // Indicator and label colours come from AppTheme.tabBarTheme:
                // the solid pill indicator needs the onPrimary label, and a
                // widget-level indicatorColor is ignored when the theme defines
                // an indicator (#2493).
                tabs: tabs,
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: dividerColor),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _SubjectTabBarDelegate oldDelegate) {
    return totalHeight != oldDelegate.totalHeight ||
        tabHeight != oldDelegate.tabHeight ||
        horizontalPadding != oldDelegate.horizontalPadding ||
        tabAlignment != oldDelegate.tabAlignment ||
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
