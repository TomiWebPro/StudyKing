import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/badges_card.dart';
import 'package:studyking/features/dashboard/presentation/widgets/collapsible_card.dart' show DashboardCard;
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
import 'package:studyking/l10n/generated/app_localizations.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  final String studentId;

  const DashboardScreen({
    super.key,
    required this.studentId,
  });

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with AutomaticKeepAliveClientMixin {
  final _exportSectionKey = GlobalKey();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  void _scrollToExport() {
    final context = _exportSectionKey.currentContext;
    if (context != null) {
      Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 300));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final l10n = AppLocalizations.of(context)!;
    final studentId = widget.studentId;

    final allMasteryAsync = ref.watch(dashboardAllMasteryProvider(studentId));
    final snapshotAsync = ref.watch(dashboardMasterySnapshotProvider(studentId));
    final overallStatsAsync =
        ref.watch(dashboardOverallStatsProvider(studentId));
    final dailyTrendAsync =
        ref.watch(dashboardDailyTrendProvider(studentId));
    final focusStatsAsync =
        ref.watch(dashboardFocusStatsProvider(studentId));
    final adherenceAsync =
        ref.watch(dashboardAdherenceDataProvider(studentId));
    final topicNamesAsync =
        ref.watch(dashboardTopicNamesProvider(studentId));
    final badgesAsync = ref.watch(dashboardBadgesProvider(studentId));
    final workloadAsync = ref.watch(dashboardWorkloadProvider(studentId));
    final dueReviewsAsync =
        ref.watch(dashboardDueReviewsProvider(studentId));
    final checklistProgressAsync =
        ref.watch(dashboardChecklistProgressProvider(studentId));
    final lastFocusSessionAsync =
        ref.watch(dashboardLastFocusSessionProvider(studentId));
    final learningInsightsAsync =
        ref.watch(dashboardLearningInsightsProvider(studentId));

    final allMasteryData = allMasteryAsync.valueOrNull ?? [];
    final snapshotData = snapshotAsync.valueOrNull;
    final overallStatsData = overallStatsAsync.valueOrNull;
    final dailyTrendData = dailyTrendAsync.valueOrNull ?? [];
    final focusStatsData = focusStatsAsync.valueOrNull;
    final adherenceData =
        adherenceAsync.valueOrNull ?? const AdherenceData();
    final topicNamesData = topicNamesAsync.valueOrNull ?? {};
    final badgesData = badgesAsync.valueOrNull ?? [];
    final workloadData = workloadAsync.valueOrNull;
    final dueReviewsData = dueReviewsAsync.valueOrNull;
    final lastFocusSession = lastFocusSessionAsync.valueOrNull;
    final learningInsightsData = learningInsightsAsync.valueOrNull;

    final hasAnyData = allMasteryData.isNotEmpty ||
        snapshotData != null ||
        overallStatsData != null ||
        dailyTrendData.isNotEmpty ||
        focusStatsData != null ||
        !adherenceData.isEmpty ||
        topicNamesData.isNotEmpty ||
        badgesData.isNotEmpty ||
        (workloadData != null && workloadData.totalQuestions > 0) ||
        (dueReviewsData != null && dueReviewsData.totalDue > 0);

    final isLoading = overallStatsAsync.isLoading ||
        snapshotAsync.isLoading ||
        dailyTrendAsync.isLoading ||
        focusStatsAsync.isLoading ||
        adherenceAsync.isLoading ||
        topicNamesAsync.isLoading ||
        badgesAsync.isLoading ||
        workloadAsync.isLoading ||
        dueReviewsAsync.isLoading;

    final showSkeleton = !hasAnyData && isLoading;

    final checklistProgress = checklistProgressAsync.valueOrNull ?? const ChecklistProgress();

    final isFirstRun = !checklistProgress.isComplete && !hasAnyData;

    final daysSinceLastActivity = StudentIdService.shared.getDaysSinceLastActivity();

    final asyncSnapshot =
        ref.watch(dashboardSourceCountProvider(studentId));

    final syllabusGoalsAsync = ref.watch(dashboardSyllabusProgressProvider(studentId));
    final syllabusGoals = syllabusGoalsAsync.valueOrNull ?? [];

    final syllabusBreakdownAsync = ref.watch(dashboardSyllabusBreakdownProvider(studentId));
    final syllabusBreakdown = syllabusBreakdownAsync.valueOrNull ?? [];
    final selectedSyllabus = ref.watch(dashboardSelectedSyllabusProvider);
    final selectedSyllabusTopicIds = selectedSyllabus == null
        ? null
        : syllabusBreakdown
            .where((b) => b.subjectId == selectedSyllabus)
            .firstOrNull
            ?.topicIds
            .toSet();

    final vs = ResponsiveUtils.verticalSpacing(context);

    return Scaffold(
      body: RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(dashboardInitProvider);
      },
      child: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DashboardHeader(onExportTap: _scrollToExport),
              if (daysSinceLastActivity >= 1) ...[
                SizedBox(height: vs),
                AbsenceBanner(daysSinceLastActivity: daysSinceLastActivity),
              ],
              SizedBox(height: vs),
              NextUpCard(studentId: studentId),
              SizedBox(height: vs),
              if (!checklistProgress.isComplete)
                EmptyDashboardChecklist(progress: checklistProgress),
              if (!checklistProgress.isComplete)
                SizedBox(height: vs),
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
                if (showSkeleton)
                  _buildSkeletonLoading(context)
                else ...[
                  DashboardCard(
                    asyncValue: overallStatsAsync,
                    onRetry:
                        _onRetry(dashboardOverallStatsProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry:
                          _onRetry(dashboardOverallStatsProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: SummaryRow(overallStats: overallStatsData),
                  ),
                  SizedBox(height: vs),
                  Card(
                    key: _exportSectionKey,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: ExportSection(studentId: studentId),
                    ),
                  ),
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: focusStatsAsync,
                    onRetry:
                        _onRetry(dashboardFocusStatsProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry:
                          _onRetry(dashboardFocusStatsProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: Semantics(
                      button: true,
                      label: l10n.focusMode,
                      child: InkWell(
                        onTap: () =>
                            Navigator.pushNamed(context, AppRoutes.focusMode),
                        child: Row(
                          children: [
                            Expanded(
                              child: SessionSummaryCard(
                                todayStats: focusStatsData != null
                                    ? {
                                        'totalSeconds':
                                            focusStatsData.totalSeconds,
                                        'completedSessions':
                                            focusStatsData.completedSessions,
                                        'totalSessions':
                                            focusStatsData.totalSessions,
                                        'plannedMinutes':
                                            focusStatsData.plannedMinutes,
                                        'hours': formatHours(
                                            focusStatsData.totalSeconds
                                                .toDouble(),
                                            l10n.localeName),
                                      }
                                    : null,
                                lastPracticeSession: lastFocusSession,
                              ),
                            ),
                            Icon(
                              Directionality.of(context) == TextDirection.rtl
                                  ? Icons.chevron_left
                                  : Icons.chevron_right,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: dailyTrendAsync,
                    onRetry:
                        _onRetry(dashboardDailyTrendProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry:
                          _onRetry(dashboardDailyTrendProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: DailyActivityHeatmap(dailyTrend: dailyTrendData),
                  ),
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: adherenceAsync,
                    onRetry:
                        _onRetry(dashboardAdherenceDataProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry:
                          _onRetry(dashboardAdherenceDataProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: PlanAdherenceCard(
                      averageAdherence: adherenceData.averageAdherence,
                      weeklyAdherence: adherenceData.weeklyAdherence,
                      daysSinceLastActivity: daysSinceLastActivity,
                    ),
                  ),
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: snapshotAsync,
                    onRetry:
                        _onRetry(dashboardMasterySnapshotProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry: _onRetry(
                          dashboardMasterySnapshotProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: MasteryProgressCard(
                      snapshot: snapshotData,
                      syllabusMastery: selectedSyllabus == null
                          ? null
                          : allMasteryData
                              .where((m) =>
                                  selectedSyllabusTopicIds?.contains(m.topicId) ??
                                  false)
                              .toList(),
                      subjectTitle: selectedSyllabus == null
                          ? null
                          : syllabusBreakdown
                              .where((b) => b.subjectId == selectedSyllabus)
                              .firstOrNull
                              ?.subjectTitle,
                    ),
                  ),
                  SizedBox(height: vs),
                  _buildRemainingLessonsCard(context, studentId),
                  if (syllabusGoals.isNotEmpty) ...[
                    SizedBox(height: vs),
                    _buildSyllabusProgress(
                      context,
                      syllabusGoals,
                      studentId,
                      allMasteryData,
                      syllabusBreakdown,
                      allMasteryAsync.hasValue,
                      syllabusBreakdownAsync.hasValue,
                    ),
                  ],
                  if (syllabusBreakdown.isNotEmpty) ...[
                    SizedBox(height: vs),
                    DashboardCard(
                      asyncValue: syllabusBreakdownAsync,
                      loadingSkeleton: _cardSkeleton(context),
                      body: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SyllabusSwitcher(breakdowns: syllabusBreakdown),
                          const SizedBox(height: 12),
                          SyllabusBreakdownCard(
                            breakdowns: syllabusBreakdown,
                            selectedSubjectId: selectedSyllabus,
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: workloadAsync,
                    onRetry:
                        _onRetry(dashboardWorkloadProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry:
                          _onRetry(dashboardWorkloadProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: workloadData != null
                        ? WorkloadCard(
                            workload: workloadData,
                            resolveTopicName: (id) =>
                                topicNamesData[id] ?? l10n.unknown,
                          )
                        : Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: Text(
                                l10n.noSessionsYet,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ),
                  ),
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: dueReviewsAsync,
                    onRetry:
                        _onRetry(dashboardDueReviewsProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry: _onRetry(
                          dashboardDueReviewsProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: dueReviewsData != null &&
                            dueReviewsData.totalDue > 0
                        ? DueReviewsCard(data: dueReviewsData)
                        : Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: Text(
                                l10n.allCaughtUp,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ),
                  ),
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: allMasteryAsync,
                    onRetry:
                        _onRetry(dashboardAllMasteryProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry: _onRetry(
                          dashboardAllMasteryProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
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
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: Text(
                                l10n.noWeakAreasFound,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ),
                  ),
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: allMasteryAsync,
                    onRetry:
                        _onRetry(dashboardAllMasteryProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry: _onRetry(
                          dashboardAllMasteryProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: TopicBreakdownCard(
                      allMastery: allMasteryData,
                      resolveTopicName: (id) =>
                          topicNamesData[id] ?? l10n.unknown,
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
                  SizedBox(height: vs),
                  DashboardCard(
                    asyncValue: badgesAsync,
                    onRetry:
                        _onRetry(dashboardBadgesProvider(studentId)),
                    errorWidget: ErrorRetryWidget(
                      message: l10n.somethingWentWrong,
                      onRetry:
                          _onRetry(dashboardBadgesProvider(studentId)),
                    ),
                    loadingSkeleton: _cardSkeleton(context),
                    body: BadgesCard(badges: badgesData),
                  ),
                  if (learningInsightsData != null) ...[
                    SizedBox(height: vs),
                    DashboardCard(
                      asyncValue: learningInsightsAsync,
                      onRetry:
                          _onRetry(dashboardLearningInsightsProvider(studentId)),
                      errorWidget: ErrorRetryWidget(
                        message: l10n.somethingWentWrong,
                        onRetry:
                            _onRetry(dashboardLearningInsightsProvider(studentId)),
                      ),
                      loadingSkeleton: _cardSkeleton(context),
                      body: LearningInsightsCard(insights: learningInsightsData),
                    ),
                  ],
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  VoidCallback _onRetry(ProviderBase<Object?> provider) => () {
        ref.invalidate(provider);
      };

  Widget _cardSkeleton(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Column(
      children: [
        ShimmerWidget(width: 120, height: 20, color: color),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ShimmerWidget(width: double.infinity, height: 60, color: color),
      ],
    );
  }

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

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book, color: Theme.of(context).colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Text(l10n.subjectProgress, style: Theme.of(context).textTheme.titleMedium),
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
                child: SyllabusProgressCard(
                  studentId: studentId,
                  goal: goal,
                ),
              );
            }),
          ],
        ),
      ),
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
      BuildContext context, AsyncValue<int> sourceCountAsync) {
    final l10n = AppLocalizations.of(context)!;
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
      icon: Icons.quiz,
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

  Widget _buildSkeletonLoading(BuildContext context) {
    final theme = Theme.of(context);
    final baseColor = theme.colorScheme.surfaceContainerHighest;
    final vs = ResponsiveUtils.verticalSpacing(context);
    return Column(
      children: List.generate(6, (_) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShimmerWidget(width: 120, height: 20, color: baseColor),
                SizedBox(height: vs),
                ShimmerWidget(
                    width: double.infinity, height: 60, color: baseColor),
              ],
            ),
          ),
        ),
      )),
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
    final estimateAsync =
        ref.watch(dashboardMasteryRemainingLessonsProvider(studentId));
    return DashboardCard(
      asyncValue: estimateAsync,
      onRetry: _onRetry(dashboardMasteryRemainingLessonsProvider(studentId)),
      errorWidget: ErrorRetryWidget(
        message: l10n.somethingWentWrong,
        onRetry: _onRetry(dashboardMasteryRemainingLessonsProvider(studentId)),
      ),
      loadingSkeleton: _cardSkeleton(context),
      body: MasteryRemainingLessonsCard(
        estimate: estimateAsync.valueOrNull ?? RemainingLessonsEstimate(0, 0),
      ),
    );
  }

}
