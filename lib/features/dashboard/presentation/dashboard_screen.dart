import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show
        ShellTab,
        ShellTabRequest,
        shellTabProvider,
        shellTabRequestProvider,
        shellTabReselectedProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_room.dart';
import 'package:studyking/features/dashboard/presentation/widgets/archive_cover.dart';
import 'package:studyking/features/dashboard/presentation/widgets/city_cover.dart';
import 'package:studyking/features/dashboard/presentation/widgets/badges_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/collapsible_card.dart'
    show DashboardCard;
import 'package:studyking/features/dashboard/presentation/widgets/dashboard_header.dart';
import 'package:studyking/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart';
import 'package:studyking/features/dashboard/presentation/widgets/absence_banner.dart';
import 'package:studyking/features/dashboard/presentation/widgets/dashboard_nav_card.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/dashboard/presentation/widgets/export_section.dart';
import 'package:studyking/features/dashboard/presentation/widgets/mastery_progress_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/mastery_remaining_lessons_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/plan_adherence_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/syllabus_switcher.dart';
import 'package:studyking/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/summary_row.dart';
import 'package:studyking/features/dashboard/presentation/widgets/topic_breakdown_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/weak_areas_card.dart';
import 'package:studyking/features/dashboard/presentation/screens/topic_detail_screen.dart';
import 'package:studyking/features/dashboard/presentation/widgets/daily_activity_heatmap.dart';
import 'package:studyking/features/dashboard/presentation/widgets/due_reviews_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/workload_card.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/features/dashboard/presentation/widgets/next_up_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/learning_insights_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/lessons_needing_review_card.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/session_summary_card.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart'
    show flashcardDueCountProvider;
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/features/planner/presentation/widgets/syllabus_progress_card.dart';
import 'package:studyking/features/planner/providers/adherence_providers.dart'
    show adherenceSummaryProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  final String studentId;

  /// Local clock used by the date/week cover and relative mastery labels.
  final DateTime Function() clock;

  const DashboardScreen({
    super.key,
    required this.studentId,
    this.clock = DateTime.now,
  });

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('DashboardScreen');
  final _exportSectionKey = GlobalKey();
  final _scrollController = ScrollController();

  /// Where the pages below the cover begin in the 1999 interface.
  final _belowCover = GlobalKey();

  // Session-scoped: set only when the checklist transitions from incomplete
  // to complete while the dashboard is mounted, cleared on dismissal. A
  // completed checklist at first build (app restart) never celebrates.
  bool _showChecklistCelebration = false;

  @override
  void dispose() {
    _offset.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  void _scrollBelowCover() {
    final below = _belowCover.currentContext;
    if (below == null) return;
    final still = MediaQuery.disableAnimationsOf(context);
    unawaited(
      Scrollable.ensureVisible(
        below,
        // The bar at the top lies over the page.
        alignment: 0.08,
        duration: still ? Duration.zero : const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
      ),
    );
  }

  void _scrollToExport() {
    final context = _exportSectionKey.currentContext;
    if (context != null) {
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 300),
      );
    }
  }

  /// Scroll position, for the bar of the 1999 cover.
  final _offset = ValueNotifier<double>(0);

  void _openTab(ShellTab tab) =>
      ref.read(shellTabProvider.notifier).state = tab;

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final l10n = AppLocalizations.of(context)!;
    final studentId = widget.studentId;

    ref.listen(shellTabReselectedProvider, (_, request) {
      if (request?.tab != ShellTab.home || !_scrollController.hasClients) {
        return;
      }
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(0);
      } else {
        unawaited(
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeInOutCubic,
          ),
        );
      }
    });

    // What was done on the other tabs is part of these numbers. Every one of
    // them is read again, and the old one stays until then.
    ref.listen(shellTabProvider, (previous, next) {
      if (next != ShellTab.home || previous == next) return;
      // Whoever comes back sees the house being built, not a dark room.
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      ref
        ..invalidate(dashboardInitProvider)
        ..invalidate(dashboardSourceCountProvider(studentId))
        ..invalidate(dashboardChecklistProgressProvider(studentId));
    });

    final allMasteryAsync = ref.watch(dashboardAllMasteryProvider(studentId));
    final snapshotAsync = ref.watch(
      dashboardMasterySnapshotProvider(studentId),
    );
    final overallStatsAsync = ref.watch(
      dashboardOverallStatsProvider(studentId),
    );
    final dailyTrendAsync = ref.watch(dashboardDailyTrendProvider(studentId));
    final focusStatsAsync = ref.watch(dashboardFocusStatsProvider(studentId));
    final weeklyFocusMsAsync = ref.watch(
      dashboardWeeklyFocusMsProvider(studentId),
    );
    // The focus card shows both reads, so a retry must refresh both.
    void retryFocusCard() {
      ref.invalidate(dashboardFocusStatsProvider(studentId));
      ref.invalidate(dashboardWeeklyFocusMsProvider(studentId));
    }

    final adherenceAsync = ref.watch(dashboardAdherenceDataProvider(studentId));
    // Streak / low-day / 7-day-trend extras for the adherence card
    // (#1801). Failures degrade to "section hidden" instead of
    // blanking the headline adherence card.
    final adherenceSummaryAsync = ref.watch(
      adherenceSummaryProvider(studentId),
    );
    final topicNamesAsync = ref.watch(dashboardTopicNamesProvider(studentId));
    final badgesAsync = ref.watch(dashboardBadgesProvider(studentId));
    final workloadAsync = ref.watch(dashboardWorkloadProvider(studentId));
    final dueReviewsAsync = ref.watch(dashboardDueReviewsProvider(studentId));
    final checklistProgressAsync = ref.watch(
      dashboardChecklistProgressProvider(studentId),
    );
    // #538: the checklist card only renders while incomplete, so the
    // celebration needs this transition listener to ever be reachable.
    ref.listen<AsyncValue<ChecklistProgress>>(
      dashboardChecklistProgressProvider(studentId),
      (previous, next) {
        final before = previous?.valueOrNull;
        final after = next.valueOrNull;
        if (before != null &&
            !before.isComplete &&
            after != null &&
            after.isComplete &&
            mounted) {
          setState(() => _showChecklistCelebration = true);
        }
      },
    );
    final lastFocusSessionAsync = ref.watch(
      dashboardLastFocusSessionProvider(studentId),
    );
    final learningInsightsAsync = ref.watch(
      dashboardLearningInsightsProvider(studentId),
    );

    final allMasteryData = allMasteryAsync.valueOrNull ?? [];
    final snapshotData = snapshotAsync.valueOrNull;
    final overallStatsData = overallStatsAsync.valueOrNull;
    final dailyTrendData = dailyTrendAsync.valueOrNull ?? [];
    final focusStatsData = focusStatsAsync.valueOrNull;
    final adherenceData = adherenceAsync.valueOrNull ?? const AdherenceData();
    final adherenceSummary = adherenceSummaryAsync.valueOrNull;
    final topicNamesData = topicNamesAsync.valueOrNull ?? {};
    final badgesData = badgesAsync.valueOrNull ?? [];
    final workloadData = workloadAsync.valueOrNull;
    final dueReviewsData = dueReviewsAsync.valueOrNull;
    final lastFocusSession = lastFocusSessionAsync.valueOrNull;
    final learningInsightsData = learningInsightsAsync.valueOrNull;

    // #1255: the providers resolve to non-null for a brand-new student
    // (MasterySnapshot/OverallStats zero objects, and getDailyTrend fills
    // every day), so checking presence alone made isFirstRun unreachable.
    // Require actual content/activity instead.
    final hasAnyData =
        allMasteryData.isNotEmpty ||
        (snapshotData != null && !snapshotData.isEmpty) ||
        (overallStatsData != null && !overallStatsData.isEmpty) ||
        dailyTrendData.any(
          (d) => d.attempts > 0 || d.sessions > 0 || d.focusSeconds > 0,
        ) ||
        focusStatsData != null ||
        !adherenceData.isEmpty ||
        topicNamesData.isNotEmpty ||
        badgesData.isNotEmpty ||
        (workloadData != null && workloadData.totalQuestions > 0) ||
        (dueReviewsData != null && dueReviewsData.totalDue > 0);

    // Optional cards can resolve empty. Reserve compact slots on phones
    // so removing all three still shifts the page by less than one card.
    final optionalHeight = ResponsiveUtils.breakpointOf(context).isXs
        ? 56.0
        : 150.0;
    final checklistProgress = checklistProgressAsync.valueOrNull;
    final isFirstRun =
        checklistProgress != null &&
        !checklistProgress.isComplete &&
        !hasAnyData &&
        !overallStatsAsync.hasError;

    final daysSinceLastActivity = StudentIdService.shared
        .getDaysSinceLastActivity();

    final asyncSnapshot = ref.watch(dashboardSourceCountProvider(studentId));

    final syllabusGoalsAsync = ref.watch(
      dashboardSyllabusProgressProvider(studentId),
    );
    final syllabusGoals = syllabusGoalsAsync.valueOrNull ?? [];

    final syllabusBreakdownAsync = ref.watch(
      dashboardSyllabusBreakdownProvider(studentId),
    );
    final syllabusBreakdown = syllabusBreakdownAsync.valueOrNull ?? [];
    final selectedSyllabus = ref.watch(dashboardSelectedSyllabusProvider);
    // A selection whose subject is no longer in the breakdown (plan
    // regenerated/switched, subject deleted, or a failed breakdown read) must
    // not keep filtering the dashboard: WeakAreasCard would silently fall
    // back to all topics while MasteryProgressCard renders an empty syllabus,
    // and the switcher that could clear it may not even be built (#2055).
    final hasSelectedSyllabus =
        selectedSyllabus != null &&
        syllabusBreakdown.any((b) => b.subjectId == selectedSyllabus);
    final effectiveSelectedSyllabus = hasSelectedSyllabus
        ? selectedSyllabus
        : null;
    if (selectedSyllabus != null &&
        !hasSelectedSyllabus &&
        !syllabusBreakdownAsync.isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ref.read(dashboardSelectedSyllabusProvider) == selectedSyllabus) {
          ref.read(dashboardSelectedSyllabusProvider.notifier).state = null;
        }
      });
    }
    final selectedSyllabusTopicIds = effectiveSelectedSyllabus == null
        ? null
        : syllabusBreakdown
              .where((b) => b.subjectId == effectiveSelectedSyllabus)
              .firstOrNull
              ?.topicIds
              .toSet();

    final vs = ResponsiveUtils.verticalSpacing(context);
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    // Behind a cover a section that has nothing to say is left out.
    final quiet = archive != null || city != null;

    final padding = ResponsiveUtils.centeredPadding(
      context,
      ResponsiveUtils.screenPadding(context),
      ResponsiveUtils.dashboardMaxWidth,
    );
    final sections = [
      if (daysSinceLastActivity >= 1) ...[
        SizedBox(height: vs),
        AbsenceBanner(daysSinceLastActivity: daysSinceLastActivity),
      ],
      SizedBox(height: vs),
      NextUpCard(studentId: studentId),
      SizedBox(height: vs),
      if (checklistProgress != null &&
          (!checklistProgress.isComplete || _showChecklistCelebration)) ...[
        EmptyDashboardChecklist(
          progress: checklistProgress,
          onCelebrationDismissed: () =>
              setState(() => _showChecklistCelebration = false),
        ),
        SizedBox(height: vs),
      ],
      _buildPlannerCard(context),
      SizedBox(height: vs),
      _buildSourcesCard(context, asyncSnapshot),
      SizedBox(height: vs),
      LessonsNeedingReviewCard(studentId: studentId),
      SizedBox(height: vs),
      if (isFirstRun) ...[
        SizedBox(height: vs),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              l10n.statsAppearAfterLearning,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ] else ...[
        _buildQuestionBankCard(context),
        SizedBox(height: vs),
        _buildFlashcardsCard(context),
        SizedBox(height: vs),
        _buildSessionHistoryCard(context),
        SizedBox(height: vs),
        DashboardCard(
          key: const ValueKey('dashboard-summary'),
          asyncValue: overallStatsAsync,
          onRetry: _onRetry(dashboardOverallStatsProvider(studentId)),
          errorWidget: ErrorRetryWidget(
            title: l10n.dashboardLoadFailed,
            onRetry: _onRetry(dashboardOverallStatsProvider(studentId)),
          ),
          loadingSkeleton: const SummaryRow.loading(),
          body: SummaryRow(overallStats: overallStatsData),
        ),
        SizedBox(height: vs),
        Card(
          key: _exportSectionKey,
          child: Padding(
            padding: ResponsiveUtils.cardPadding(context),
            child: ExportSection(studentId: studentId),
          ),
        ),
        SizedBox(height: vs),
        DashboardCard(
          key: const ValueKey('dashboard-focus'),
          asyncValue: focusStatsAsync,
          onRetry: retryFocusCard,
          errorWidget: ErrorRetryWidget(
            title: l10n.dashboardLoadFailed,
            onRetry: retryFocusCard,
          ),
          loadingSkeleton: _cardSkeleton(
            ResponsiveUtils.breakpointOf(context).isXs ? 270 : 155,
          ),
          body: Semantics(
            button: true,
            label: l10n.focusMode,
            child: InkWell(
              onTap: () => Navigator.pushNamed(context, AppRoutes.focusMode),
              child: Row(
                children: [
                  Expanded(
                    child: SessionSummaryCard(
                      weeklyMs: weeklyFocusMsAsync.valueOrNull ?? 0,
                      todayStats: focusStatsData != null
                          ? {
                              'totalSeconds': focusStatsData.totalSeconds,
                              'completedSessions':
                                  focusStatsData.completedSessions,
                              'totalSessions': focusStatsData.totalSessions,
                              'plannedMinutes': focusStatsData.plannedMinutes,
                              'hours': formatHours(
                                focusStatsData.totalSeconds.toDouble(),
                                l10n.localeName,
                              ),
                            }
                          : null,
                      lastPracticeSession: lastFocusSession,
                      topicTitles:
                          ref.watch(topicTitlesProvider).valueOrNull ??
                          const {},
                    ),
                  ),
                  DirectionalChevron(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(height: vs),
        DashboardCard(
          key: const ValueKey('dashboard-activity'),
          asyncValue: dailyTrendAsync,
          onRetry: _onRetry(dashboardDailyTrendProvider(studentId)),
          errorWidget: ErrorRetryWidget(
            title: l10n.dashboardLoadFailed,
            onRetry: _onRetry(dashboardDailyTrendProvider(studentId)),
          ),
          loadingSkeleton: _cardSkeleton(305),
          body: DailyActivityHeatmap(
            dailyTrend: dailyTrendData,
            now: widget.clock(),
          ),
        ),
        SizedBox(height: vs),
        DashboardCard(
          key: const ValueKey('dashboard-adherence'),
          asyncValue: adherenceAsync,
          onRetry: _onRetry(dashboardAdherenceDataProvider(studentId)),
          errorWidget: ErrorRetryWidget(
            title: l10n.dashboardLoadFailed,
            onRetry: _onRetry(dashboardAdherenceDataProvider(studentId)),
          ),
          loadingSkeleton: _cardSkeleton(90),
          body: PlanAdherenceCard(
            averageAdherence: adherenceData.averageAdherence,
            weeklyAdherence: adherenceData.weeklyAdherence,
            currentStreak: adherenceSummary?.currentStreak ?? 0,
            bestStreak: adherenceSummary?.bestStreak ?? 0,
            lowAdherenceDays: adherenceSummary?.lowAdherenceDays ?? 0,
            weeklyTrend: adherenceSummary?.weeklyTrend ?? const [],
          ),
        ),
        if (!quiet || snapshotData?.isEmpty != true) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-mastery'),
            asyncValue: snapshotAsync,
            onRetry: _onRetry(dashboardMasterySnapshotProvider(studentId)),
            errorWidget: ErrorRetryWidget(
              title: l10n.dashboardLoadFailed,
              onRetry: _onRetry(dashboardMasterySnapshotProvider(studentId)),
            ),
            loadingSkeleton: _cardSkeleton(175),
            body: MasteryProgressCard(
              snapshot: snapshotData,
              asOf: widget.clock(),
              syllabusMastery: effectiveSelectedSyllabus == null
                  ? null
                  : allMasteryData
                        .where(
                          (m) =>
                              selectedSyllabusTopicIds?.contains(m.topicId) ??
                              false,
                        )
                        .toList(),
              syllabusTotalTopics: effectiveSelectedSyllabus == null
                  ? null
                  : syllabusBreakdown
                        .where((b) => b.subjectId == effectiveSelectedSyllabus)
                        .firstOrNull
                        ?.totalTopics,
              subjectTitle: effectiveSelectedSyllabus == null
                  ? null
                  : syllabusBreakdown
                        .where((b) => b.subjectId == effectiveSelectedSyllabus)
                        .firstOrNull
                        ?.subjectTitle,
            ),
          ),
        ],
        // Without a single answer it would be a guess.
        if (!quiet || allMasteryData.isNotEmpty) ...[
          SizedBox(height: vs),
          _buildRemainingLessonsCard(context, studentId),
        ],
        if (syllabusGoalsAsync.isLoading || syllabusGoals.isNotEmpty) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-syllabus-progress'),
            asyncValue: syllabusGoalsAsync,
            loadingSkeleton: _cardSkeleton(optionalHeight),
            body: _buildSyllabusProgress(
              context,
              syllabusGoals,
              studentId,
              allMasteryData,
              syllabusBreakdown,
              allMasteryAsync.hasValue,
              syllabusBreakdownAsync.hasValue,
            ),
          ),
        ],
        if (syllabusBreakdownAsync.isLoading ||
            syllabusBreakdown.isNotEmpty ||
            selectedSyllabus != null) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-syllabus-breakdown'),
            asyncValue: syllabusBreakdownAsync,
            loadingSkeleton: _cardSkeleton(optionalHeight),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SyllabusSwitcher(breakdowns: syllabusBreakdown),
                const SizedBox(height: 12),
                SyllabusBreakdownCard(
                  breakdowns: syllabusBreakdown,
                  selectedSubjectId: effectiveSelectedSyllabus,
                ),
              ],
            ),
          ),
        ],
        // Without questions there is no work to count.
        if (!quiet ||
            (workloadData?.totalQuestions ?? 0) > 0 ||
            !workloadAsync.hasValue) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-workload'),
            padBody: false,
            asyncValue: workloadAsync,
            onRetry: _onRetry(dashboardWorkloadProvider(studentId)),
            errorWidget: ErrorRetryWidget(
              title: l10n.dashboardLoadFailed,
              onRetry: _onRetry(dashboardWorkloadProvider(studentId)),
            ),
            loadingSkeleton: _cardSkeleton(125),
            body: workloadData != null
                ? WorkloadCard(
                    workload: workloadData,
                    resolveTopicName: (id) =>
                        topicNamesData[id] ?? l10n.unknown,
                  )
                : Padding(
                    padding: ResponsiveUtils.cardPadding(context),
                    child: Center(
                      child: Text(
                        l10n.noSessionsYet,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
        if (!quiet ||
            (dueReviewsData?.totalDue ?? 0) > 0 ||
            !dueReviewsAsync.hasValue) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-due-reviews'),
            padBody: false,
            asyncValue: dueReviewsAsync,
            onRetry: _onRetry(dashboardDueReviewsProvider(studentId)),
            errorWidget: ErrorRetryWidget(
              title: l10n.dashboardLoadFailed,
              onRetry: _onRetry(dashboardDueReviewsProvider(studentId)),
            ),
            loadingSkeleton: _cardSkeleton(110),
            body: dueReviewsData != null && dueReviewsData.totalDue > 0
                ? DueReviewsCard(data: dueReviewsData)
                : Padding(
                    padding: ResponsiveUtils.cardPadding(context),
                    child: Center(
                      child: Text(
                        l10n.allCaughtUp,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
        if (!quiet ||
            allMasteryData.isNotEmpty ||
            !allMasteryAsync.hasValue) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-weak-areas'),
            padBody: false,
            asyncValue: allMasteryAsync,
            onRetry: _onRetry(dashboardAllMasteryProvider(studentId)),
            errorWidget: ErrorRetryWidget(
              title: l10n.dashboardLoadFailed,
              onRetry: _onRetry(dashboardAllMasteryProvider(studentId)),
            ),
            loadingSkeleton: _cardSkeleton(125),
            body: allMasteryData.isNotEmpty
                ? WeakAreasCard(
                    allMastery: allMasteryData,
                    resolveTopicName: (id) =>
                        topicNamesData[id] ?? l10n.unknown,
                    syllabusTopicIds: selectedSyllabusTopicIds,
                    onTopicTap: (topicId) => Navigator.pushNamed(
                      context,
                      AppRoutes.topicDetail,
                      arguments: TopicDetailArgs(
                        topicId: topicId,
                        studentId: studentId,
                      ),
                    ),
                  )
                : Padding(
                    padding: ResponsiveUtils.cardPadding(context),
                    child: Center(
                      child: Text(
                        quiet
                            ? l10n.noAnswersForWeakAreas
                            : l10n.noWeakAreasFound,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
          ),
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-topic-breakdown'),
            padBody: false,
            asyncValue: allMasteryAsync,
            onRetry: _onRetry(dashboardAllMasteryProvider(studentId)),
            errorWidget: ErrorRetryWidget(
              title: l10n.dashboardLoadFailed,
              onRetry: _onRetry(dashboardAllMasteryProvider(studentId)),
            ),
            loadingSkeleton: _cardSkeleton(145),
            body: TopicBreakdownCard(
              allMastery: allMasteryData,
              resolveTopicName: (id) => topicNamesData[id] ?? l10n.unknown,
              onTopicTap: (topicId) => Navigator.pushNamed(
                context,
                AppRoutes.topicDetail,
                arguments: TopicDetailArgs(
                  topicId: topicId,
                  studentId: studentId,
                ),
              ),
            ),
          ),
        ],
        if (!quiet || badgesData.isNotEmpty || !badgesAsync.hasValue) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-badges'),
            asyncValue: badgesAsync,
            onRetry: _onRetry(dashboardBadgesProvider(studentId)),
            errorWidget: ErrorRetryWidget(
              title: l10n.dashboardLoadFailed,
              onRetry: _onRetry(dashboardBadgesProvider(studentId)),
            ),
            loadingSkeleton: _cardSkeleton(95),
            body: BadgesCard(badges: badgesData),
          ),
        ],
        if (learningInsightsAsync.isLoading ||
            learningInsightsData?['hasData'] == true) ...[
          SizedBox(height: vs),
          DashboardCard(
            key: const ValueKey('dashboard-learning-insights'),
            padBody: false,
            asyncValue: learningInsightsAsync,
            onRetry: _onRetry(dashboardLearningInsightsProvider(studentId)),
            errorWidget: ErrorRetryWidget(
              title: l10n.dashboardLoadFailed,
              onRetry: _onRetry(dashboardLearningInsightsProvider(studentId)),
            ),
            loadingSkeleton: _cardSkeleton(optionalHeight),
            body: LearningInsightsCard(insights: learningInsightsData),
          ),
        ],
      ],
    ];
    final toolbarHeight = ScreenAppBar.heightFor(context);
    final header = DashboardHeader(
      toolbarHeight: toolbarHeight,
      maxWidth: quiet ? double.infinity : ResponsiveUtils.dashboardMaxWidth,
      onExportTap: _scrollToExport,
    );
    if (quiet) {
      final topInset = MediaQuery.paddingOf(context).top + toolbarHeight;
      final dueReviews = dueReviewsData?.totalDue ?? 0;
      final activeDays = {
        for (final day in dailyTrendData)
          if (day.attempts > 0 || day.sessions > 0 || day.focusSeconds > 0)
            day.date,
      };
      void practice() => ref.read(shellTabRequestProvider.notifier).state =
          ShellTabRequest(ShellTab.practice);
      final links = [
        // In 2077 the navigation beside it has the same words.
        if (city == null)
          (Icons.timer_outlined, l10n.focusTab, () => _openTab(ShellTab.focus)),
        (
          Icons.event_note_outlined,
          l10n.studyPlanner,
          () => unawaited(Navigator.pushNamed(context, AppRoutes.planner)),
        ),
        (
          Icons.style_outlined,
          l10n.flashcards,
          () => unawaited(Navigator.pushNamed(context, AppRoutes.flashcards)),
        ),
      ];
      final below = Padding(
        padding: padding + EdgeInsets.only(top: city == null ? 20 : 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: sections,
        ),
      );
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: R99CoverBar(
          ground: archive?.background ?? city!.ground,
          offset: _offset,
          child: header,
        ),
        body: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) {
              final offset = notification.metrics.pixels;
              _offset.value = offset;
              R99Cover.maybeOf(context)?.sunk.value = offset;
            }
            return false;
          },
          child: RefreshIndicator(
            edgeOffset: topInset,
            onRefresh: () => _refreshDashboard(studentId),
            child: SingleChildScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (archive != null) ...[
                    ArchiveCover(
                      onMore: _scrollBelowCover,
                      style: archive,
                      topInset: topInset,
                      stats: overallStatsData,
                      dueReviews: dueReviews,
                      activeDays: activeDays,
                      onPractice: practice,
                      links: [
                        for (final (_, name, open) in links) (name, open),
                      ],
                      clock: widget.clock,
                    ),
                    R99Sheet(key: _belowCover, style: archive, child: below),
                  ] else if (city != null) ...[
                    CityCover(
                      style: city,
                      topInset: topInset,
                      stats: overallStatsData,
                      dueReviews: dueReviews,
                      activeDays: activeDays,
                      onPractice: practice,
                      links: links,
                      clock: widget.clock,
                    ),
                    N77Sheet(key: _belowCover, style: city, child: below),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: header,
      body: RefreshIndicator(
        onRefresh: () => _refreshDashboard(studentId),
        child: SingleChildScrollView(
          padding: padding,
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: sections,
          ),
        ),
      ),
    );
  }

  /// Reloads all dashboard cards and waits for the active card queries
  /// before the refresh indicator is dismissed (#353).
  Future<void> _refreshDashboard(String studentId) async {
    // These cards bypass dashboardInitProvider and otherwise stay cached
    // across pulls (#353).
    ref.invalidate(dashboardInitProvider);
    try {
      await Future.wait<void>([
        ref.read(dashboardInitProvider.future),
        ref.refresh(dashboardSourceCountProvider(studentId).future),
        ref.refresh(dashboardSyllabusProgressProvider(studentId).future),
        ref.refresh(dashboardChecklistProgressProvider(studentId).future),
        ref.refresh(dashboardUpcomingLessonsProvider(studentId).future),
        ref.refresh(dashboardWeakTopicsProvider(studentId).future),
        ref.refresh(lessonsNeedingReviewProvider(studentId).future),
        ref.refresh(flashcardDueCountProvider.future),
        ref.read(dashboardAllMasteryProvider(studentId).future),
        ref.read(dashboardMasterySnapshotProvider(studentId).future),
        ref.read(dashboardOverallStatsProvider(studentId).future),
        ref.read(dashboardDailyTrendProvider(studentId).future),
        ref.read(dashboardFocusStatsProvider(studentId).future),
        ref.read(dashboardAdherenceDataProvider(studentId).future),
        ref.read(dashboardTopicNamesProvider(studentId).future),
        ref.read(dashboardBadgesProvider(studentId).future),
        ref.read(dashboardWorkloadProvider(studentId).future),
        ref.read(dashboardDueReviewsProvider(studentId).future),
        ref.read(dashboardLastFocusSessionProvider(studentId).future),
        ref.read(dashboardLearningInsightsProvider(studentId).future),
        ref.read(dashboardSyllabusBreakdownProvider(studentId).future),
      ]);
    } catch (e) {
      // The cards that watch dashboardInitProvider show the error.
      _logger.w('Dashboard refresh failed', e);
    }
  }

  VoidCallback _onRetry(ProviderBase<Object?> provider) => () {
    ref.invalidate(provider);
  };

  Widget _cardSkeleton(double height) =>
      ShimmerWidget(width: double.infinity, height: height);

  Widget _buildSyllabusProgress(
    BuildContext context,
    List<SyllabusGoal> goals,
    String studentId,
    List<MasteryState> allMasteryData,
    List<SyllabusBreakdown> syllabusBreakdown,
    bool masteryReady,
    bool breakdownReady,
  ) {
    final l10n = AppLocalizations.of(context)!;
    // Only pass pre-computed overrides when the shared fetches have completed.
    // This eliminates redundant per-card getAllMasteryStates() calls — the
    // data is already fetched once via dashboardAllMasteryProvider +
    // dashboardSyllabusBreakdownProvider. Before readiness, each card falls
    // back to its own FutureBuilder fetch.
    final useSharedData = masteryReady && breakdownReady;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.menu_book,
              color: Theme.of(context).colorScheme.primary,
              size: AppIconSize.inline,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.subjectProgress,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const Divider(),
        ...goals.map((goal) {
          if (useSharedData) {
            final breakdown = syllabusBreakdown.firstWhere(
              (b) => b.subjectId == goal.subjectId,
              orElse: () => SyllabusBreakdown(
                subjectId: goal.subjectId,
                subjectTitle: goal.subjectTitle,
              ),
            );
            final topicIds = breakdown.topicIds.toSet();
            final scopedMastery = allMasteryData
                .where((m) => topicIds.contains(m.topicId))
                .toList();
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SyllabusProgressCard(
                studentId: studentId,
                goal: goal,
                masteryStatesOverride: scopedMastery,
                totalTopicsOverride: breakdown.totalTopics,
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SyllabusProgressCard(studentId: studentId, goal: goal),
          );
        }),
      ],
    );
  }

  Widget _buildSessionHistoryCard(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return DashboardNavCard(
      icon: Icons.history,
      iconColor: Theme.of(context).colorScheme.primary,
      title: l10n.sessionHistory,
      subtitle: l10n.sessionHistoryDescription,
      onTap: () => Navigator.pushNamed(context, AppRoutes.sessionHistory),
    );
  }

  Widget _buildSourcesCard(
    BuildContext context,
    AsyncValue<int> sourceCountAsync,
  ) {
    final l10n = AppLocalizations.of(context)!;
    if (sourceCountAsync.hasError) {
      // Distinguish a failed read from an empty library: keep the navigation
      // entry but show the failure and offer a retry.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DashboardNavCard(
            icon: Icons.source,
            iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
            title: l10n.contentLibrary,
            subtitle: l10n.sourcesLoadFailed,
            onTap: () => Navigator.pushNamed(context, AppRoutes.contentLibrary),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('dashboard-sources-retry'),
              onPressed: () => ref.invalidate(
                dashboardSourceCountProvider(widget.studentId),
              ),
              icon: const Icon(Icons.refresh, size: AppIconSize.small),
              label: Text(l10n.retry),
            ),
          ),
        ],
      );
    }
    final count = sourceCountAsync.valueOrNull ?? 0;
    final isZero = count == 0 && !sourceCountAsync.isLoading;
    return DashboardNavCard(
      icon: Icons.source,
      iconColor: isZero
          ? Theme.of(context).colorScheme.onSurfaceVariant
          : Theme.of(context).colorScheme.primary,
      title: l10n.contentLibrary,
      subtitle: isZero
          ? l10n.noSourcesAvailable
          : (sourceCountAsync.isLoading
                ? l10n.loading
                : l10n.sourcesCount(count)),
      onTap: () => Navigator.pushNamed(context, AppRoutes.contentLibrary),
    );
  }

  Widget _buildQuestionBankCard(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return DashboardNavCard(
      icon: Icons.quiz_outlined,
      iconColor: Theme.of(context).colorScheme.primary,
      title: l10n.questionBank,
      subtitle: l10n.manageQuestions,
      onTap: () => Navigator.pushNamed(context, AppRoutes.questionBank),
    );
  }

  /// Dashboard entry that makes generated flashcards discoverable. Before this
  /// card existed, cards produced by ingestion had no student-facing surface and
  /// the SM-2 review service was never reachable.
  Widget _buildFlashcardsCard(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dueAsync = ref.watch(flashcardDueCountProvider);
    final due = dueAsync.valueOrNull ?? 0;
    final subtitle = dueAsync.isLoading
        ? l10n.loading
        : due > 0
        ? l10n.flashcardDueCount(due)
        : l10n.flashcardsDescription;
    return DashboardNavCard(
      icon: Icons.style,
      iconColor: Theme.of(context).colorScheme.primary,
      title: l10n.flashcards,
      subtitle: subtitle,
      onTap: () => Navigator.pushNamed(context, AppRoutes.flashcards),
    );
  }

  Widget _buildPlannerCard(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return DashboardNavCard(
      icon: Icons.calendar_month,
      iconColor: Theme.of(context).colorScheme.primary,
      title: l10n.studyPlanner,
      subtitle: l10n.studyPlanOverview,
      onTap: () => Navigator.pushNamed(context, AppRoutes.planner),
    );
  }

  Widget _buildRemainingLessonsCard(BuildContext context, String studentId) {
    final l10n = AppLocalizations.of(context)!;
    final estimateAsync = ref.watch(
      dashboardMasteryRemainingLessonsProvider(studentId),
    );
    return DashboardCard(
      key: const ValueKey('dashboard-remaining-lessons'),
      padBody: false,
      asyncValue: estimateAsync,
      onRetry: _onRetry(dashboardMasteryRemainingLessonsProvider(studentId)),
      errorWidget: ErrorRetryWidget(
        title: l10n.dashboardLoadFailed,
        onRetry: _onRetry(dashboardMasteryRemainingLessonsProvider(studentId)),
      ),
      loadingSkeleton: _cardSkeleton(125),
      body: MasteryRemainingLessonsCard(
        estimate: estimateAsync.valueOrNull ?? RemainingLessonsEstimate(0, 0),
      ),
    );
  }
}
