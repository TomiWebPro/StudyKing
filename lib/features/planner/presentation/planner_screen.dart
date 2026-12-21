// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'widgets/study_plan_tab.dart';
import 'widgets/calendar_view_widget.dart';
import 'widgets/roadmaps_tab.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Calendar-day difference `a - b` in whole days. Both arguments are
/// local timestamps; the computation is done on UTC-normalized dates so
/// a DST transition (a 23h or 25h calendar day) cannot shift the result
/// the way elapsed-time `difference().inDays` does.
int _calendarDayDiff(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcA.difference(utcB).inDays;
}

class PlannerScreen extends ConsumerStatefulWidget {
  final String? fixedStudentId;
  final int initialTab;

  const PlannerScreen({super.key, this.fixedStudentId, this.initialTab = 0});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen>
    with SingleTickerProviderStateMixin {
  static final Logger _logger = const Logger('PlannerScreen');
  late TabController _tabController;
  List<Subject> _allSubjects = [];
  bool _subjectsLoadFailed = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Serialized on purpose: running both loads concurrently interleaved
      // their state updates, so one load's error could be overwritten by the
      // next load's assignment before it ever rendered (#2052).
      final notifier = ref.read(plannerProvider.notifier);
      await notifier.loadInitialData();
      if (!mounted) return;
      await notifier.loadAdditionalData();
    });
    _loadSubjects();
  }

  Future<void> _loadSubjects() async {
    try {
      final repo = ref.read(subjectRepositoryProvider);
      await repo.init();
      final result = await repo.getAll();
      if (!mounted) return;
      if (result.isFailure) {
        // A failed read is not "no subjects": the dialog must say so
        // instead of showing an empty picker (#1344).
        _logger.w('Failed to load subjects', result.error);
        setState(() => _subjectsLoadFailed = true);
        return;
      }
      setState(() {
        _allSubjects = result.data ?? [];
        _subjectsLoadFailed = false;
      });
    } catch (e) {
      _logger.w('Failed to load subjects', e);
      if (mounted) setState(() => _subjectsLoadFailed = true);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _showCreateRoadmapDialog({RoadmapModel? existing}) async {
    final l10n = AppLocalizations.of(context)!;
    var goalText = existing?.goal ?? '';
    // The edit dialog's Days field follows updateRoadmap's
    // "complete in N days from now" semantics, so it must
    // pre-fill the *remaining* days until the target. The old
    // pre-fill (target - createdAt) was the roadmap's total
    // lifetime: it inflated by the roadmap's age after every
    // update and silently extended the plan when saved unchanged.
    //
    // Calendar-day diff (not elapsed 24h periods) so a DST
    // spring-forward day (23h) inside the window can't truncate
    // the count by one. See _calendarDayDiff. `now` is read from
    // clockProvider to match the anchor updateRoadmap uses, so the
    // pre-filled value stays consistent with the re-anchored target.
    final now = ref.read(clockProvider).now();
    final remainingDays = existing?.targetCompletionDate == null
        ? null
        : _calendarDayDiff(existing!.targetCompletionDate!, now);
    var daysText = remainingDays == null
        ? '30'
        : '${remainingDays < 0 ? 0 : remainingDays}';
    var selectedSubjectId = existing?.subjectId ?? '';
    var daysError = '';

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          semanticLabel: existing != null ? l10n.edit : l10n.createRoadmap,
          title: Text(existing != null ? l10n.edit : l10n.createRoadmap),
          content: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: goalText,
                  onChanged: (value) => goalText = value,
                  decoration: InputDecoration(
                    labelText: l10n.roadmapGoal,
                    hintText: l10n.roadmapGoalHint,
                    border: const OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: daysText,
                  onChanged: (value) => daysText = value,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: l10n.days,
                    border: const OutlineInputBorder(),
                    errorText: daysError.isNotEmpty ? daysError : null,
                  ),
                ),
                const SizedBox(height: 12),
                if (_subjectsLoadFailed)
                  Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: Theme.of(ctx).colorScheme.error,
                        size: AppIconSize.inline,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.failedToLoadSubjects,
                          style: Theme.of(ctx).textTheme.bodyMedium,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await _loadSubjects();
                          // The dialog is its own route: only setDialogState
                          // rebuilds it with the retried values.
                          if (ctx.mounted) setDialogState(() {});
                        },
                        child: Text(l10n.retry),
                      ),
                    ],
                  )
                else
                  Builder(builder: (context) {
                    final dropdown = safeDropdown<String>(
                      items: [
                        DropdownMenuItem(value: '', child: Text(l10n.none)),
                        ..._allSubjects.map(
                          (s) => DropdownMenuItem(
                            value: s.id,
                            child:
                                Text(s.name, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                      current: selectedSubjectId.isEmpty
                          ? null
                          : selectedSubjectId,
                    );
                    return DropdownButtonFormField<String>(
                      initialValue: dropdown.value,
                      decoration: InputDecoration(
                        labelText: l10n.subjectOptional,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      hint: Text(l10n.subjectOptional),
                      isExpanded: true,
                      items: dropdown.items,
                      onChanged: (v) {
                        setDialogState(() {
                          selectedSubjectId = v ?? '';
                        });
                      },
                    );
                  }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () {
                final goal = goalText.trim();
                if (goal.isEmpty) return;
                final daysStr = daysText.trim();
                final days = int.tryParse(daysStr);
                if (daysStr.isNotEmpty && days == null) {
                  setDialogState(() {
                    daysError = l10n.enterValidNumber;
                  });
                  return;
                }
                Navigator.pop(ctx, {
                  'goal': goal,
                  'days': daysStr.isNotEmpty ? daysStr : '30',
                  'subjectId': selectedSubjectId,
                });
              },
              child: Text(existing != null ? l10n.save : l10n.generateRoadmap),
            ),
          ],
        ),
      ),
    );

    if (result == null || result['goal']!.isEmpty) return;

    final goal = result['goal']!;
    final days = int.tryParse(result['days'] ?? '') ?? 30;
    final subjectId = result['subjectId']?.isNotEmpty == true
        ? result['subjectId']
        : null;

    if (!mounted) return;
    final notifier = ref.read(plannerProvider.notifier);
    if (existing != null) {
      await notifier.updateRoadmap(
        roadmapId: existing.id,
        goal: goal,
        days: days,
        l10n: AppLocalizations.of(context)!,
        subjectId: subjectId,
      );
    } else {
      await notifier.createRoadmap(
        goal: goal,
        days: days,
        l10n: AppLocalizations.of(context)!,
        subjectId: subjectId,
      );
    }
  }

  Future<void> _confirmDeleteRoadmap(
    RoadmapModel roadmap,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.delete),
        content: Text(l10n.roadmapDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: AppTheme.destructiveButtonStyle(context),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(plannerProvider.notifier).deleteRoadmap(roadmap.id, l10n);
    }
  }

  // Both actions overwrite the stored plan (regenerate persists a
  // brand-new plan, redistribute rewrites upcoming days), so they must
  // ask first and do nothing on cancel — mirroring _confirmDeleteRoadmap.
  Future<void> _confirmRegeneratePlan(AppLocalizations l10n) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: l10n.regeneratePlan,
      message: l10n.regeneratePlanConfirm,
      confirmLabel: l10n.regeneratePlan,
      destructive: true,
    );
    if (confirmed && mounted) {
      await ref.read(plannerProvider.notifier).regenerateFromAdherence(l10n);
    }
  }

  Future<void> _confirmRedistributeWorkload(
    AppLocalizations l10n,
    int missedMinutes,
  ) async {
    final confirmed = await showConfirmationDialog(
      context,
      title: l10n.redistribute,
      message: l10n.redistributeConfirm,
      confirmLabel: l10n.redistribute,
    );
    if (confirmed && mounted) {
      await ref
          .read(plannerProvider.notifier)
          .redistributeWorkload(missedMinutes, l10n);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);

    ref.listen<PlannerState>(plannerProvider, (prev, next) {
      if (next.error != null && prev?.error != next.error) {
        final l = AppLocalizations.of(context)!;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              next.error!.contains('{') || next.error!.contains('Exception')
                  ? l.somethingWentWrong
                  : next.error!,
            ),
          ),
        );
        ref.read(plannerProvider.notifier).clearMessages();
      }
      if (next.successMessage != null &&
          prev?.successMessage != next.successMessage) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(next.successMessage!)));
        ref.read(plannerProvider.notifier).clearMessages();
      }
    });

    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: Text(
          ResponsiveUtils.breakpointOf(context).isXs &&
                  (state.plan != null || MediaQuery.textScalerOf(context).scale(16) > 20)
              ? l10n.studyPlannerShort
              : l10n.studyPlanner,
        ),
        actions: [_PlanSwitcher()],
        commands: [
          if (state.plan != null) ...[
            AppBarAction(
              Icons.date_range,
              l10n.catchUp,
              () => showCatchUpSheet(context, ref),
            ),
            AppBarAction(
              Icons.refresh,
              l10n.redistribute,
              () => _confirmRedistributeWorkload(
                l10n,
                state.plan!.targetMinutesPerDay.toInt(),
              ),
            ),
            AppBarAction(
              Icons.restart_alt,
              l10n.regeneratePlan,
              () => _confirmRegeneratePlan(l10n),
              destructive: true,
            ),
          ],
        ],
        bottom: TabBar(
          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2),
          labelStyle: Theme.of(context).textTheme.labelLarge,
          padding: ResponsiveUtils.centeredPadding(
            context,
            ResponsiveUtils.screenPadding(context),
            ResponsiveUtils.formMaxWidth,
          ).copyWith(top: 0, bottom: 0),
          isScrollable: MediaQuery.textScalerOf(context).scale(16) > 18,
          tabAlignment: MediaQuery.textScalerOf(context).scale(16) > 18
              ? TabAlignment.start
              : TabAlignment.fill,
          labelPadding: EdgeInsets.symmetric(
            horizontal: MediaQuery.textScalerOf(context).scale(16) > 18
                ? 12
                : 4,
          ),
          controller: _tabController,
          tabs: [
            Tab(text: l10n.planTab),
            Tab(text: l10n.calendar),
            Tab(
              text: ResponsiveUtils.breakpointOf(context).isXs
                  ? l10n.roadmapsTab
                  : l10n.roadmaps,
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          StudyPlanTab(fixedStudentId: widget.fixedStudentId),
          state.plan != null
              ? CalendarViewWidget(
                  plan: state.plan!,
                  asOf: ref.watch(clockProvider).now(),
                  roadmaps: state.roadmaps,
                  onDayTap: (topicId, topicTitle, subjectId) {
                    if (topicId.isEmpty) return;
                    Navigator.pushNamed(
                      context,
                      AppRoutes.tutor,
                      arguments: TutorArgs(
                        topicId: topicId,
                        topicTitle: topicTitle,
                        subjectId: subjectId,
                      ),
                    );
                  },
                )
              : EmptyStateWidget(
                  icon: Icons.calendar_month,
                  title: l10n.noStudyPlanYet,
                  actionLabel: l10n.createStudyPlan,
                  actionIcon: Icons.auto_awesome,
                  onAction: () => _tabController.animateTo(0),
                ),
          RoadmapsTab(
            onCreateRoadmap: _showCreateRoadmapDialog,
            onEdit: (roadmap) => _showCreateRoadmapDialog(existing: roadmap),
            onDelete: (roadmap) => _confirmDeleteRoadmap(roadmap, l10n),
          ),
        ],
      ),
    );
  }
}

class _PlanSwitcher extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final plansAsync = ref.watch(plansProvider);
    final activeId = ref.watch(activePlanIdProvider);

    return plansAsync.when(
      data: (plans) {
        if (plans.isEmpty) return const SizedBox.shrink();
        final dropdown = safeDropdown<String>(
          items: plans.map((p) {
            return DropdownMenuItem<String>(
              value: p.planId,
              child: Text(
                _planLabel(p, l10n),
                overflow: TextOverflow.ellipsis,
              ),
            );
          }),
          current: activeId,
          fallback: plans.first.planId,
        );
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Tooltip(
            message: l10n.switchStudyPlan,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: dropdown.value,
                isExpanded: true,
                icon: const Icon(Icons.swap_horiz),
                onChanged: (planId) async {
                  if (planId == null) return;
                  await ref
                      .read(plannerProvider.notifier)
                      .switchActivePlan(planId);
                },
                items: dropdown.items,
              ),
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  String _planLabel(PersonalLearningPlan plan, AppLocalizations l10n) {
    if (plan.name.isNotEmpty) return plan.name;
    final goals = plan.syllabusGoals;
    if (goals.isNotEmpty) {
      return goals.map((g) => g.subjectTitle).join(', ');
    }
    return l10n.activeStudyPlan;
  }
}
