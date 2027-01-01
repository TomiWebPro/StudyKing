// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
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
import 'widgets/planner_commands.dart';
import 'widgets/overflow_cue_tab_bar.dart';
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

/// Whether every one of [labels] fits inside its share of [availableWidth]
/// when a [TabBar] spreads its tabs evenly, measured with the same
/// [labelStyle], [textScaler] and horizontal [labelPadding] the bar uses.
///
/// This is a width question, not a text-scale question: a 1200px desktop
/// column fits three tabs at 2.0x, while a 375px phone does not. Driving
/// `isScrollable` from the measurement keeps the desktop row evenly spread
/// at every scale and still scrolls on phones at large scales.
bool _tabLabelsFit({
  required List<String> labels,
  required TextStyle? labelStyle,
  required TextScaler textScaler,
  required TextDirection textDirection,
  required double availableWidth,
  required double labelPadding,
}) {
  if (labels.isEmpty || availableWidth <= 0) return false;
  final slotWidth = availableWidth / labels.length;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: labelStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final needed = painter.width + labelPadding * 2;
    painter.dispose();
    if (needed > slotWidth) return false;
  }
  return true;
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPlanner());
    _loadSubjects();
  }

  Future<void> _loadPlanner() async {
    if (!mounted) return;
    // Serialized on purpose: running both loads concurrently interleaved
    // their state updates, so one load's error could be overwritten by the
    // next load's assignment before it ever rendered (#2052).
    final notifier = ref.read(plannerProvider.notifier);
    await notifier.loadInitialData();
    if (!mounted || !notifier.mounted) return;
    await notifier.loadAdditionalData();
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
    var goalMissing = false;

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
                  onChanged: (value) {
                    goalText = value;
                    if (goalMissing) {
                      setDialogState(() => goalMissing = false);
                    }
                  },
                  decoration: InputDecoration(
                    errorText: goalMissing ? l10n.requiredField : null,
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
                if (goal.isEmpty) {
                  setDialogState(() => goalMissing = true);
                  return;
                }
                final daysStr = daysText.trim();
                final days = int.tryParse(daysStr);
                if (daysStr.isNotEmpty && days == null) {
                  setDialogState(() {
                    daysError = l10n.enterValidNumber;
                  });
                  return;
                }
                if (days != null && (days < 1 || days > 365)) {
                  setDialogState(() {
                    daysError = l10n.roadmapDaysRange;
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
    final confirmed = await confirmPlannerCommand(
      context,
      PlannerCommand.regenerate,
    );
    if (confirmed && mounted) {
      await ref.read(plannerProvider.notifier).regenerateFromAdherence(l10n);
    }
  }

  Future<void> _confirmRedistributeWorkload(AppLocalizations l10n) async {
    // Redistribute the minutes actually missed on past plan days (#2132):
    // the plan's global daily target is NOT the missed amount.
    final missedResult =
        await ref.read(plannerProvider.notifier).computeMissedMinutes();
    if (!mounted) return;
    if (missedResult.isFailure) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.failedToRedistributeWorkload)),
      );
      return;
    }
    final missedMinutes = missedResult.data ?? 0;
    if (missedMinutes <= 0) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.nothingToRedistribute)),
      );
      return;
    }
    final confirmed = await confirmPlannerCommand(
      context,
      PlannerCommand.redistribute,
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
    final isXs = ResponsiveUtils.breakpointOf(context).isXs;
    // The plan switcher and the overflow menu squeeze the title width; only
    // reserve a single line when nothing narrows the title.
    final hasPlanSwitcher =
        (ref.watch(plansProvider).valueOrNull ?? const <PersonalLearningPlan>[])
            .isNotEmpty;
    // On a phone the switcher leaves the title no room, so it takes its own
    // row under it (#4266). The 2077 title carries the name of the plan.
    final switcherBelow =
        hasPlanSwitcher &&
        (isXs ||
            ResponsiveUtils.breakpointOf(context).isMobile &&
                MediaQuery.textScalerOf(context).scale(16) > 20) &&
        N77Style.maybeOf(context) == null;
    final switcherInBar = hasPlanSwitcher && !switcherBelow;
    final titleLines = isXs && !switcherInBar ? 1 : 2;

    // An accepted provider switch rebuilds the planner's providers while this
    // screen is open (#166): load the new notifier, which starts empty.
    ref.listen(plannerProvider.notifier, (prev, next) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPlanner());
    });

    ref.listen<PlannerState>(plannerProvider, (prev, next) {
      if (next.error != null && prev?.error != next.error) {
        final l = AppLocalizations.of(context)!;
        showAppSnackBar(
          context,
          switch (next.error!) {
            'failedToLoadPlan' ||
            'failedToLoadRoadmaps' ||
            'failedToLoadPendingActions' ||
            'failedToCheckAdherence' => l.plannerLoadFailed,
            'failedToSwitchPlan' => l.planSwitchFailed,
            final message
                when message.contains('{') || message.contains('Exception') =>
              l.somethingWentWrong,
            final message => message,
          },
          kind: AppSnackBarKind.error,
        );
        ref.read(plannerProvider.notifier).clearMessages();
      }
      if (next.successMessage != null &&
          prev?.successMessage != next.successMessage) {
        showAppSnackBar(
          context,
          next.successMessage!,
          kind: AppSnackBarKind.success,
        );
        ref.read(plannerProvider.notifier).clearMessages();
      }
    });

    final textScaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: 2);
    final tabBarPadding = ResponsiveUtils.centeredPadding(
      context,
      ResponsiveUtils.screenPadding(context),
      ResponsiveUtils.formMaxWidth,
    ).copyWith(top: 0, bottom: 0);
    final tabLabels = <String>[
      l10n.planTab,
      l10n.calendar,
      ResponsiveUtils.breakpointOf(context).isXs
          ? l10n.roadmapsTab
          : l10n.roadmaps,
    ];
    const filledLabelPadding = 4.0;
    const scrollableLabelPadding = 12.0;
    final tabLabelsFit = _tabLabelsFit(
      labels: tabLabels,
      labelStyle: Theme.of(context).textTheme.labelLarge,
      textScaler: textScaler,
      textDirection: Directionality.of(context),
      availableWidth:
          MediaQuery.sizeOf(context).width - tabBarPadding.horizontal,
      // Measured with the padding used when the tabs are filled evenly: a
      // label may be too wide for the scrollable padding yet still fit the
      // filled slot, and only the filled case must avoid ellipsis.
      labelPadding: filledLabelPadding,
    );

    final tabBar = TabBar(
      textScaler: textScaler,
      labelStyle: Theme.of(context).textTheme.labelLarge,
      padding: tabBarPadding,
      isScrollable: !tabLabelsFit,
      tabAlignment: tabLabelsFit ? TabAlignment.fill : TabAlignment.start,
      labelPadding: EdgeInsets.symmetric(
        horizontal: tabLabelsFit ? filledLabelPadding : scrollableLabelPadding,
      ),
      controller: _tabController,
      tabs: [for (final label in tabLabels) Tab(text: label)],
    );
    PreferredSizeWidget bottom = OverflowCueTabBar(
      tabBar: tabBar,
      background:
          N77Style.maybeOf(context)?.ground ??
          R99Style.maybeOf(context)?.background ??
          Theme.of(context).appBarTheme.backgroundColor ??
          Theme.of(context).colorScheme.surface,
    );
    if (switcherBelow) {
      final height = math.max(
        kMinInteractiveDimension,
        textScaler.scale(Theme.of(context).textTheme.labelLarge!.fontSize!) *
                1.5 +
            16,
      );
      bottom = PreferredSize(
        preferredSize: Size.fromHeight(height + bottom.preferredSize.height),
        child: Column(
          children: [
            SizedBox(
              height: height,
              child: Padding(
                padding: tabBarPadding,
                child: _PlanRow(),
              ),
            ),
            bottom,
          ],
        ),
      );
    }

    return Scaffold(
      appBar: ScreenAppBar(
        // At XS the title is the short form, so one line is enough at large
        // text scales - unless the plan switcher narrows the title.
        toolbarHeight: ScreenAppBar.heightFor(context, titleLines: titleLines),
        titleLines: titleLines,
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: N77Head(
          isXs &&
                  (state.plan != null || MediaQuery.textScalerOf(context).scale(16) > 20)
              ? l10n.studyPlannerShort
              : l10n.studyPlanner,
          fact: N77Style.maybeOf(context) == null
              ? null
              : _PlanSwitcher.nameOf(ref, l10n),
        ),
        actions: [if (!switcherBelow) _PlanSwitcher()],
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
              () => _confirmRedistributeWorkload(l10n),
            ),
            AppBarAction(
              Icons.restart_alt,
              l10n.regeneratePlan,
              () => _confirmRegeneratePlan(l10n),
              destructive: true,
            ),
          ],
        ],
        bottom: bottom,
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

/// The plan switcher as a full-width row naming the current plan.
class _PlanRow extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final plans = ref.watch(plansProvider).value;
    if (plans == null || plans.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: PopupMenuButton<String>(
        tooltip: l10n.switchStudyPlan,
        initialValue: ref.watch(activePlanIdProvider) ?? plans.first.planId,
        onSelected: (planId) =>
            ref.read(plannerProvider.notifier).switchActivePlan(planId),
        itemBuilder: (_) => [
          for (final plan in plans)
            PopupMenuItem(
              value: plan.planId,
              child: Text(
                _PlanSwitcher._planLabel(plan, l10n),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _PlanSwitcher.nameOf(ref, l10n)!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.swap_horiz),
            ],
          ),
        ),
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
        if (N77Style.maybeOf(context) != null) {
          return _menu(context, ref, plans, activeId, l10n);
        }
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
            // Apart from the title, which may be a long word.
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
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
            )),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      // A failed plan-list read is not "no plans": keep an affordance so
      // the switcher cannot silently vanish on a Hive read error (#2370).
      error: (_, __) => IconButton(
        tooltip: l10n.retry,
        icon: const Icon(Icons.error_outline),
        onPressed: () => ref.invalidate(plansProvider),
      ),
    );
  }

  /// Beside a large title there is no room for a name.
  Widget _menu(
    BuildContext context,
    WidgetRef ref,
    List<PersonalLearningPlan> plans,
    String? activeId,
    AppLocalizations l10n,
  ) => PopupMenuButton<String>(
    icon: const Icon(Icons.swap_horiz),
    tooltip: l10n.switchStudyPlan,
    initialValue: activeId ?? plans.first.planId,
    onSelected: (planId) =>
        ref.read(plannerProvider.notifier).switchActivePlan(planId),
    itemBuilder: (_) => [
      for (final plan in plans)
        PopupMenuItem(
          value: plan.planId,
          child: Text(_planLabel(plan, l10n), overflow: TextOverflow.ellipsis),
        ),
    ],
  );

  static String? nameOf(WidgetRef ref, AppLocalizations l10n) {
    final plans = ref.watch(plansProvider).value;
    if (plans == null || plans.isEmpty) return null;
    final active = ref.watch(activePlanIdProvider);
    return _planLabel(
      plans.firstWhere((p) => p.planId == active, orElse: () => plans.first),
      l10n,
    );
  }

  static String _planLabel(PersonalLearningPlan plan, AppLocalizations l10n) {
    if (plan.name.isNotEmpty) return plan.name;
    final goals = plan.syllabusGoals;
    if (goals.isNotEmpty) {
      return goals.map((g) => g.subjectTitle).join(', ');
    }
    return l10n.activeStudyPlan;
  }
}
