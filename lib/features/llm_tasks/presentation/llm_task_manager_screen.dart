import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart'
    show IdleTask, PrepDeferralReason;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/features/llm_tasks/services/llm_task_service.dart';
import 'package:studyking/features/llm_tasks/services/prep_queue_service.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../providers/llm_task_providers.dart';

class LlmTaskManagerScreen extends ConsumerStatefulWidget {
  const LlmTaskManagerScreen({super.key});

  @override
  ConsumerState<LlmTaskManagerScreen> createState() => _LlmTaskManagerScreenState();
}

class _LlmTaskManagerScreenState extends ConsumerState<LlmTaskManagerScreen> {
  static final Logger _logger = const Logger('LlmTaskManagerScreen');

  LlmTaskService? _taskService;
  final Set<String> _notifiedFailedTaskIds = {};

  /// When this screen was mounted. The portal replays the whole persisted task
  /// history on every notification (and the box load notifies after the first
  /// build, #1040), so a failed task is only announced when its failure is
  /// newer than this screen - a transition the student witnessed, not history
  /// (#3990).
  final DateTime _mountedAt = DateTime.now();
  bool _inDidChangeDependencies = false;
  String? _selectedTaskType;
  String? _selectedSessionId;

  @override
  void initState() {
    super.initState();
    _taskService = ref.read(llmTaskServiceProvider);
    // Seed from the failures already in the history: only failures that
    // transition while this screen is open should notify (#3990).
    _notifiedFailedTaskIds.addAll(
      _taskService!.getAllTasks()
          .where((t) => t.status == LlmTaskStatus.failed)
          .map((t) => t.id),
    );
    _taskService!.addListener(_onTasksChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inDidChangeDependencies = true;
    _onTasksChanged();
    _inDidChangeDependencies = false;
  }

  @override
  void dispose() {
    _taskService?.removeListener(_onTasksChanged);
    super.dispose();
  }

  void _onTasksChanged() {
    if (!mounted) return;
    setState(() {});
    final taskService = ref.read(llmTaskServiceProvider);
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    for (final task in taskService.getAllTasks()) {
      if (task.status == LlmTaskStatus.failed &&
          task.error != null &&
          (task.endTime?.isAfter(_mountedAt) ?? false) &&
          _notifiedFailedTaskIds.add(task.id)) {
        if (_inDidChangeDependencies) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final l10n = AppLocalizations.of(context);
            if (l10n == null) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.aiTaskFailedNotification(task.feature)),
                duration: Timeouts.animationMedium,
                // No retry handler registered means a retry could not re-run
                // the work, so the action is hidden (#2127).
                action: taskService.canRetryTask(task)
                    ? SnackBarAction(
                        label: l10n.retry,
                        onPressed: () => taskService.retryTask(task.id),
                      )
                    : null,
              ),
            );
          });
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.aiTaskFailedNotification(task.feature)),
              duration: Timeouts.animationMedium,
              action: taskService.canRetryTask(task)
                  ? SnackBarAction(
                      label: l10n.retry,
                      onPressed: () => taskService.retryTask(task.id),
                    )
                  : null,
            ),
          );
        }
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final taskService = ref.watch(llmTaskServiceProvider);
    final tasks = taskService.getAllTasks();
    final activeTasks = taskService.getActiveTasks();
    final hasTokenData = tasks.any((t) => t.tokensUsed > 0);
    final taskManager = ref.watch(llmTaskManagerProvider);
    final budgetService = ref.watch(prepBudgetServiceProvider);
    // Rebuild when new usage is metered while this screen is open: the meter
    // instance itself is stable, so watching it alone never rebuilds (#992).
    ref.watch(llmUsageRevisionProvider);
    final usageMeter = ref.watch(llmUsageMeterProvider);
    // Vision Next-Term §4.2: queued/deferred prep jobs never become LlmTasks
    // until they start, so the portal must also read the shared prep queue to
    // show work that quiet hours / device load / subject opt-out / budget are
    // pausing.
    final prepQueue = ref.watch(prepQueueServiceProvider);
    final queuedPrep = prepQueue.queuedTasks;
    final filteredTasks = _filteredTasks(tasks);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final useCompactFilterLayout = screenWidth < 600;
    final filterWidth = useCompactFilterLayout ? 160.0 : 220.0;

    return Scaffold(
      appBar: AppBar(
        title: N77Head(l10n.llmTaskManager),
      ),
      body: Column(
        children: [
          _buildFilterToolbar(
            context,
            l10n,
            tasks,
            activeTasks,
            filterWidth: filterWidth,
            compact: useCompactFilterLayout,
          ),
          const Divider(height: 1),
          Expanded(
            child: tasks.isEmpty && queuedPrep.isEmpty
                ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_outline,
                      size: 64, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(l10n.noLlmTasksYet,
                      style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
            )
          // #2002: headers + task list share one scroll view so the
          // queued-prep section (up to 50 waiting jobs), the budget bars
          // and the token meter can never overflow the fixed-height
          // Expanded on phone sizes — everything scrolls as slivers.
          : CustomScrollView(
              slivers: [
                // Actual metered token/cost for the session picked in the
                // session filter, next to the task-list estimates (#2581).
                if (_selectedSessionId != null) ...[
                  SliverToBoxAdapter(
                    child: _buildSessionUsageDrilldown(
                        context, l10n, usageMeter),
                  ),
                  const SliverToBoxAdapter(child: Divider(height: 1)),
                ],
                if (queuedPrep.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _buildQueuedPrepSection(
                        context, l10n, prepQueue, queuedPrep),
                  ),
                if (queuedPrep.isNotEmpty)
                  const SliverToBoxAdapter(child: Divider(height: 1)),
                SliverToBoxAdapter(
                  child: _buildPrepBudgetBars(context, l10n, budgetService),
                ),
                const SliverToBoxAdapter(child: Divider(height: 1)),
                if (hasTokenData)
                  SliverToBoxAdapter(
                    child: _buildTokenUsageMeter(
                        context, tasks, l10n, budgetService, taskService),
                  ),
                if (hasTokenData)
                  const SliverToBoxAdapter(child: Divider(height: 1)),
                SliverPadding(
                  padding: ResponsiveUtils.listPadding(context),
                  sliver: SliverList.builder(
                    itemCount: filteredTasks.length,
                    itemBuilder: (context, index) {
                      final task =
                          filteredTasks[filteredTasks.length - 1 - index];
                      return _buildTaskCard(context, task, l10n, taskManager);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskTypeFilter(List<LlmTask> tasks, {double? width}) {
    return _TaskTypeFilterDropdown(
      taskType: _selectedTaskType,
      onChanged: (String? newValue) {
        setState(() => _selectedTaskType = newValue);
      },
      allTasks: tasks,
      width: width,
    );
  }

  Widget _buildSessionFilter(List<LlmTask> tasks, {double? width}) {
    return _SessionFilterDropdown(
      sessionId: _selectedSessionId,
      onChanged: (String? newValue) {
        setState(() => _selectedSessionId = newValue);
      },
      allTasks: tasks,
      width: width,
    );
  }

  Widget _buildActiveChip(
    BuildContext context,
    AppLocalizations l10n,
    List<LlmTask> activeTasks,
  ) {
    return Chip(
      label: Text(l10n.activeCount(activeTasks.length)),
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
    );
  }

  /// Filter toolbar below the app bar across all widths: keeps the outlined
  /// dropdown labels clear of the AppBar edge on wide windows while wrapping
  /// gracefully on 320-360dp phones (#895).
  Widget _buildFilterToolbar(
    BuildContext context,
    AppLocalizations l10n,
    List<LlmTask> tasks,
    List<LlmTask> activeTasks, {
    required double filterWidth,
    required bool compact,
  }) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      padding: EdgeInsets.symmetric(
        horizontal: N77Style.maybeOf(context) != null
            ? ResponsiveUtils.screenPadding(context).left
            : compact
            ? 12
            : 16,
        vertical: 12,
      ),
      child: Wrap(
        spacing: compact ? 8 : 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _buildTaskTypeFilter(tasks, width: filterWidth),
          _buildSessionFilter(tasks, width: filterWidth),
          if (activeTasks.isNotEmpty) _buildActiveChip(context, l10n, activeTasks),
        ],
      ),
    );
  }

  /// Filters the task list by the selected task-type, if any.
  List<LlmTask> _filteredTasks(List<LlmTask> tasks) {
    var result = tasks;
    if (_selectedTaskType != null) {
      result = result.where((t) => t.taskType == _selectedTaskType).toList();
    }
    if (_selectedSessionId != null) {
      // Tasks without a teaching session are always shown (see the
      // _SessionFilterDropdown doc contract); teachingSessionId is null for
      // internal prep-attribution ids too (#2171).
      result = result.where((t) => t.teachingSessionId == null || t.teachingSessionId == _selectedSessionId).toList();
    }
    return result;
  }

  /// Actual metered usage (tokens/cost) for the session selected in the
  /// session filter, read from [LlmUsageMeter.getRecordsBySession]. Task
  /// cards only carry per-task estimates that can diverge from the meter, so
  /// without this a student cannot see what a lesson actually spent
  /// (Vision Next-Term §0 steerability / §4.4 prep-vs-live, #2581).
  Widget _buildSessionUsageDrilldown(
    BuildContext context,
    AppLocalizations l10n,
    LlmUsageMeter meter,
  ) {
    final sessionId = _selectedSessionId;
    if (sessionId == null) return const SizedBox.shrink();
    final records = meter.getRecordsBySession(sessionId);
    final totalTokens = records.fold<int>(0, (sum, r) => sum + r.totalTokens);
    final totalCost = records.fold<double>(0, (sum, r) => sum + r.cost);
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: ResponsiveUtils.cardPadding(context),
      color: cs.surfaceContainerHighest.withValues(alpha: 0.2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.receipt_long, size: 18, color: cs.secondary),
              const SizedBox(width: 8),
              Text(
                l10n.sessionUsageTitle,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.title,
                    ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  sessionId,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (records.isEmpty)
            Text(
              l10n.sessionUsageEmpty,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            )
          else ...[
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                _buildUsageStat(context, l10n.totalTokens,
                    _formatTokens(totalTokens, l10n.localeName)),
                _buildUsageStat(context, l10n.totalCost,
                    formatCurrency(totalCost, l10n.localeName,
                        minFractionDigits: 2, maxFractionDigits: 4)),
              ],
            ),
            const SizedBox(height: 8),
            // Most recent calls first (getRecordsBySession is newest-first);
            // cap the detail rows so a long lesson cannot bloat the portal.
            ...records.take(5).map(
                  (record) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${record.feature} · ${record.modelId}',
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          l10n.tokensLabel(_formatTokens(
                              record.totalTokens, l10n.localeName)),
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatCurrency(record.cost, l10n.localeName,
                              minFractionDigits: 2, maxFractionDigits: 4),
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: cs.tertiary),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          DateFormat.jm(l10n.localeName)
                              .format(record.timestamp),
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }

  Widget _buildTokenUsageMeter(
    BuildContext context,
    List<LlmTask> tasks,
    AppLocalizations l10n,
    PrepBudgetService budgetService,
    LlmTaskService taskService,
  ) {
    // Portal totals come from LlmTaskService (#889), which excludes
    // aggregated parent tasks whose summed spend duplicates their per-call
    // children; folding every task here would double-count agent turns and
    // prep runs.
    final totalTokens = taskService.totalTokenUsage;
    // #2009: the summary uses the same 2-4 fraction-digit currency policy as
    // the per-task cards. LLM costs are routinely sub-cent, so rounding the
    // total to cents showed "$0.00" above cards showing "$0.0020" - zero
    // spend while tasks show real spend.
    final totalCost = taskService.totalEstimatedCost;
    final completedTasks = tasks.where((t) => t.status == LlmTaskStatus.done).length;
    final failedTasks = tasks.where((t) => t.status == LlmTaskStatus.failed).length;

    return Container(
      padding: ResponsiveUtils.cardPadding(context),
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.monetization_on,
                  size: 18, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.tokenUsageSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ResponsiveUtils.breakpointOf(context).isMobile)
            Wrap(
              spacing: 16,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: (MediaQuery.sizeOf(context).width -
                      ResponsiveUtils.cardPadding(context).horizontal - 32) / 2,
                  child: _buildUsageStat(context, l10n.totalTokens, _formatTokens(totalTokens, l10n.localeName)),
                ),
                SizedBox(
                  width: (MediaQuery.sizeOf(context).width -
                      ResponsiveUtils.cardPadding(context).horizontal - 32) / 2,
                  child: _buildUsageStat(context, l10n.totalCost, formatCurrency(totalCost, l10n.localeName, minFractionDigits: 2, maxFractionDigits: 4)),
                ),
                SizedBox(
                  width: (MediaQuery.sizeOf(context).width -
                      ResponsiveUtils.cardPadding(context).horizontal - 32) / 2,
                  child: _buildUsageStat(context, l10n.done, '$completedTasks'),
                ),
                SizedBox(
                  width: (MediaQuery.sizeOf(context).width -
                      ResponsiveUtils.cardPadding(context).horizontal - 32) / 2,
                  child: _buildUsageStat(context, l10n.failed, '$failedTasks'),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(child: _buildUsageStat(context, l10n.totalTokens, _formatTokens(totalTokens, l10n.localeName))),
                const SizedBox(width: 16),
                Expanded(child: _buildUsageStat(context, l10n.totalCost, formatCurrency(totalCost, l10n.localeName, minFractionDigits: 2, maxFractionDigits: 4))),
                const SizedBox(width: 16),
                Expanded(child: _buildUsageStat(context, l10n.done, '$completedTasks')),
                const SizedBox(width: 16),
                Expanded(child: _buildUsageStat(context, l10n.failed, '$failedTasks')),
              ],
            ),
          if (totalTokens > 0) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: AppRadius.circularXs,
              child: LinearProgressIndicator(
                value: completedTasks > 0
                    ? completedTasks / tasks.length
                    : 0,
                minHeight: 6,
                backgroundColor: Theme.of(context).colorScheme.errorContainer,
                valueColor: AlwaysStoppedAnimation<Color>(
                  Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ],
          // Vision Next-Term §0 thesis: students must be able to see where
          // tokens go (preparation must dominate live chat).
          _buildTokenAllocation(context, budgetService, l10n),
        ],
      ),
    );
  }

  /// Prep-vs-live token allocation row (Vision Next-Term §0 thesis:
  /// "Students must be able to see where tokens go"). Reads the split straight
  /// from [PrepBudgetService] so a student with "Prepare while I'm away" can
  /// confirm that off-period preparation dominates live chat spend. Renders a
  /// header with a dominance badge, Prep/Live stat cards, and a ratio bar.
  Widget _buildTokenAllocation(
    BuildContext context,
    PrepBudgetService budgetService,
    AppLocalizations l10n,
  ) {
    final prepTokens = budgetService.totalPrepTokens();
    final liveTokens = budgetService.totalLiveTokens();
    final allocationTotal = prepTokens + liveTokens;
    if (allocationTotal == 0) return const SizedBox.shrink();

    final prepPercent = (prepTokens / allocationTotal * 100).round();
    final livePercent = 100 - prepPercent;
    final prepDominant = prepTokens >= liveTokens;
    final cs = Theme.of(context).colorScheme;
    final allocStyle = Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: AppWeight.emphasis,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // #3458: no flexible child meant the title plus the dominance badge
        // overflowed at large text scales; the badge wraps to its own line.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.pie_chart, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.tokenAllocation,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: AppWeight.title,
                        ),
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: (prepDominant ? cs.primaryContainer : cs.errorContainer)
                    .withValues(alpha: 0.3),
                borderRadius: AppRadius.circularMd,
              ),
              child: Text(
                prepDominant ? l10n.prepDominant : l10n.liveDominant,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: prepDominant ? cs.primary : cs.error,
                      fontWeight: AppWeight.title,
                    ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (ResponsiveUtils.breakpointOf(context).isMobile)
          Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              Text(
                l10n.prepTokensAlloc(
                  formatDecimal(prepTokens.toDouble(), l10n.localeName),
                  prepPercent,
                ),
                style: allocStyle,
              ),
              Text(
                l10n.liveTokensAlloc(
                  formatDecimal(liveTokens.toDouble(), l10n.localeName),
                  livePercent,
                ),
                style: allocStyle,
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.prepTokensAlloc(
                    formatDecimal(prepTokens.toDouble(), l10n.localeName),
                    prepPercent,
                  ),
                  style: allocStyle,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  l10n.liveTokensAlloc(
                    formatDecimal(liveTokens.toDouble(), l10n.localeName),
                    livePercent,
                  ),
                  style: allocStyle,
                ),
              ),
            ],
          ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: AppRadius.circularXs,
          child: LinearProgressIndicator(
            value: allocationTotal > 0 ? prepTokens / allocationTotal : 0,
            minHeight: 6,
            backgroundColor: cs.errorContainer,
            valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
          ),
        ),
      ],
    );
  }

  Widget _buildUsageStat(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: AppWeight.emphasis,
          ),
        ),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  String _formatTokens(int tokens, String localeName) {
    return formatCompactNumber(tokens, localeName);
  }

  /// Vision Next-Term §4.2: "All prep jobs are visible tasks
  /// (queued → running → done/failed …)". Deferred prep has no [LlmTask] yet,
  /// so these cards come from the shared [PrepQueueService] and explain why
  /// each job is waiting, with cancel + try-now actions.
  Widget _buildQueuedPrepSection(
    BuildContext context,
    AppLocalizations l10n,
    PrepQueueService queue,
    List<IdleTask> queuedTasks,
  ) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: ResponsiveUtils.cardPadding(context),
      color: cs.surfaceContainerHighest.withValues(alpha: 0.2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.pause_circle_outline, size: 18, color: cs.tertiary),
              const SizedBox(width: 8),
              Text(
                l10n.prepQueuedSectionTitle,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.title,
                    ),
              ),
              const Spacer(),
              Text(
                '${queuedTasks.length}',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...queuedTasks.map(
            (task) => _buildQueuedPrepCard(context, l10n, queue, task),
          ),
        ],
      ),
    );
  }

  Widget _buildQueuedPrepCard(
    BuildContext context,
    AppLocalizations l10n,
    PrepQueueService queue,
    IdleTask task,
  ) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.hourglass_empty, size: 18, color: cs.tertiary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    task.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: AppWeight.title,
                        ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: cs.tertiary.withValues(alpha: 0.1),
                    borderRadius: AppRadius.circularMd,
                  ),
                  child: Text(
                    l10n.llmStatusQueued,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: cs.tertiary,
                          fontWeight: AppWeight.medium,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _deferralReasonLabel(l10n, task.deferredReason),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            // #1685: attempts are persisted across restarts; surfacing them
            // makes a repeatedly crashing job diagnosable before the retry
            // cap gives up on it.
            if (task.attempts > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Icon(Icons.replay, size: 14, color: cs.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(
                      l10n.attemptsCount(task.attempts),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 4,
                children: [
                  if (task.deferredReason != null)
                    TextButton.icon(
                      onPressed: () => _retryQueuedTask(queue, task),
                      icon: const Icon(Icons.play_arrow, size: 18),
                      label: Text(l10n.prepTryNow),
                    ),
                  TextButton.icon(
                    onPressed: () => queue.cancel(task),
                    icon: const Icon(Icons.close, size: 18),
                    label: Text(l10n.cancelTask),
                    style: TextButton.styleFrom(foregroundColor: cs.error),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Runs one queued prep task on demand (#2006): exactly the card the
  /// student tapped, never the oldest task in the queue. A failing executor
  /// must not surface as an unhandled async error - it is logged and reported
  /// with a snackbar instead.
  Future<void> _retryQueuedTask(PrepQueueService queue, IdleTask task) async {
    try {
      await queue.retryTask(task.id);
    } catch (e, stackTrace) {
      _logger.w(
        'Try-now failed for queued prep task "${task.id}"',
        e,
        stackTrace,
      );
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      if (l10n == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.prepTryNowFailed)),
      );
    }
  }

  String _deferralReasonLabel(
    AppLocalizations l10n,
    PrepDeferralReason? reason,
  ) {
    switch (reason) {
      case PrepDeferralReason.quietHours:
        return l10n.prepDeferredQuietHours;
      case PrepDeferralReason.systemLoad:
        return l10n.prepDeferredSystemLoad;
      case PrepDeferralReason.subjectDisabled:
        return l10n.prepDeferredSubjectDisabled;
      case PrepDeferralReason.budgetExhausted:
        return l10n.prepDeferredBudget;
      case PrepDeferralReason.toolRequested:
        return l10n.prepDeferredToolRequested;
      case null:
        return l10n.llmStatusQueued;
    }
  }

  Widget _buildPrepBudgetBars(
    BuildContext context,
    AppLocalizations l10n,
    PrepBudgetService service,
  ) {
    final budget = service.budget;
    final spending = service.spendingByCategory();
    final costs = service.costByCategory();
    // #2402: a failed persisted-budget load leaves the fail-closed deny-all
    // budget in place, so `budget.enabled == false` alone is indistinguishable
    // from the student switching prep off. The load error takes precedence.
    final loadError = ref.watch(prepBudgetLoadErrorProvider);
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: ResponsiveUtils.cardPadding(context),
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // #3458: the pause icon wraps under the title at large text scales.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.account_tree,
                      size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.preparationBudget,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: AppWeight.title,
                          ),
                    ),
                  ),
                ],
              ),
              if (loadError != null)
                Icon(Icons.error_outline, size: 16, color: cs.error)
              else if (!budget.enabled)
                Icon(Icons.pause, size: 16, color: cs.onSurfaceVariant),
            ],
          ),
          const SizedBox(height: 12),
          if (loadError != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.prepBudgetLoadError(loadError),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.error,
                        ),
                  ),
                ),
                TextButton(
                  onPressed: () => ref
                      .read(prepBudgetSettingsProvider.notifier)
                      .reload(),
                  child: Text(l10n.retry),
                ),
              ],
            ),
          ] else if (!budget.enabled) ...[
            Text(
              l10n.prepBudgetDisabled,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ] else ...[
            ...PrepCategory.values.map((category) => _buildBudgetBar(
                context,
                l10n,
                category,
                budget,
                spending[category] ?? 0,
                service.remainingFor(category),
                costs[category] ?? 0.0)),
          ],
        ],
      ),
    );
  }

  Widget _buildBudgetBar(
    BuildContext context,
    AppLocalizations l10n,
    PrepCategory category,
    PrepBudget budget,
    int spent,
    int remaining,
    double estimatedCost,
  ) {
    final cap = budget.caps[category] ?? 0;
    // Tokens reserved by running jobs are already gone from [remaining], so
    // the bar counts them too (#3850).
    final used = spent > cap - remaining ? spent : cap - remaining;
    final spentRatio = cap > 0 ? (used / cap).clamp(0.0, 1.0) : 0.0;
    final isOverBudget = cap > 0 && used >= cap;
    final color = cap > 0 && used >= cap
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Single-line header: category, then "spent / cap · cost ·
          // remaining" counters (issue #896). Keeping the cost/remaining on
          // the existing line avoids growing the fixed-height body column.
          Row(
            children: [
              Expanded(
                child: Text(
                  _prepCategoryLabel(category, l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(fontWeight: AppWeight.medium),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${formatCompactNumber(spent, l10n.localeName)} / ${formatCompactNumber(cap, l10n.localeName)} · ${l10n.prepBudgetBarDetail(formatCurrency(estimatedCost, l10n.localeName, minFractionDigits: 2, maxFractionDigits: 2), formatCompactNumber(remaining, l10n.localeName))}',
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: AppRadius.circularXs,
            child: LinearProgressIndicator(
              value: spentRatio,
              minHeight: 6,
              backgroundColor: Theme.of(context)
                  .colorScheme
                  .onSurfaceVariant
                  .withValues(alpha: 0.2),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          if (isOverBudget) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.warning_amber_rounded,
                    size: 14, color: Theme.of(context).colorScheme.error),
                const SizedBox(width: 4),
                Text(
                  l10n.prepBudgetOverBudget,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: AppWeight.medium,
                      ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _prepCategoryLabel(PrepCategory category, AppLocalizations l10n) {
    switch (category) {
      case PrepCategory.pdfIngestion:
        return l10n.prepCategoryPdfIngestion;
      case PrepCategory.questionVariants:
        return l10n.prepCategoryQuestionVariants;
      case PrepCategory.lessonPrep:
        return l10n.prepCategoryLessonPrep;
      case PrepCategory.embeddings:
        return l10n.prepCategoryEmbeddings;
      case PrepCategory.background:
        return l10n.prepCategoryBackground;
    }
  }

  Widget _buildTaskCard(BuildContext context, LlmTask task, AppLocalizations l10n, LlmTaskManager taskManager) {
    final cs = Theme.of(context).colorScheme;
    final statusColor = AppTheme.statusColor(task.status, context);

    final statusIcon = switch (task.status) {
      LlmTaskStatus.running => Icons.sync,
      LlmTaskStatus.done => Icons.check_circle,
      LlmTaskStatus.failed => Icons.error,
      LlmTaskStatus.cancelled => Icons.cancel,
      LlmTaskStatus.queued => Icons.hourglass_empty,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(statusIcon, color: statusColor, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.feature,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: AppWeight.title,
                        ),
                      ),
                      // Vision Next-Term §0/§4.2: surface the human-readable
                      // description (e.g. "Pre-generate lesson: Organic Chemistry
                      // Chapter 3") so students can see WHERE their prep tokens go.
                      // Fall back to the raw taskType only for legacy tasks that
                      // carry no description.
                      if (task.description != null)
                        Text(
                          task.description!,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        )
                      else if (task.taskType != null)
                        Text(
                          'Type: ${task.taskType}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      // #2171: sessionId is reserved for real teaching
                      // sessions. Internal prep-attribution ids persisted
                      // before the split are hidden by teachingSessionId so
                      // they never render as a session chip.
                      if (task.teachingSessionId != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Chip(
                            label: Text(
                              task.teachingSessionId!,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: cs.secondary,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    borderRadius: AppRadius.circularMd,
                  ),
                  child: Text(
                    _llmTaskStatusLabel(task.status, l10n),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: statusColor, fontWeight: AppWeight.medium),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.memory, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(l10n.modelLabel(task.modelId),
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.access_time, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                      // #2005: startTime is stamped at creation, so a queued
                      // task that never ran must not claim a start time.
                      task.status == LlmTaskStatus.queued
                          ? l10n.queuedAtLabel(_formatTime(task.startTime))
                          : l10n.startedLabel(_formatTime(task.startTime)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ),
            if (task.endTime != null) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.access_time_filled, size: 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(l10n.endedLabel(_formatTime(task.endTime!)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                ],
              ),
            ],
            if (task.tokensUsed > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.2),
                  borderRadius: AppRadius.circularSm,
                  border: Border.all(color: cs.primary.withValues(alpha: 0.2)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.token, size: 14, color: cs.primary),
                    const SizedBox(width: 4),
                    Text(
                      l10n.tokensLabel(_formatTokens(task.tokensUsed, l10n.localeName)),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.primary),
                    ),
                    if (task.estimatedCost > 0) ...[
                      const SizedBox(width: 12),
                      Icon(Icons.attach_money, size: 14, color: cs.tertiary),
                      const SizedBox(width: 4),
                      Text(
                        formatCurrency(task.estimatedCost, l10n.localeName, minFractionDigits: 2, maxFractionDigits: 4),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.tertiary),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (task.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.3),
                    borderRadius: AppRadius.circularSm,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, size: 14, color: Theme.of(context).colorScheme.error),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(task.error!,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.error,
                            )),
                      ),
                    ],
                  ),
                ),
              ),
            if (task.status == LlmTaskStatus.failed &&
                taskManager.canRetryTask(task))
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => _retryTask(task, taskManager),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(l10n.retry),
                ),
              ),
            if (task.status == LlmTaskStatus.running || task.status == LlmTaskStatus.queued)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => taskManager.cancelTask(task.id),
                  icon: const Icon(Icons.cancel, size: 18),
                  label: Text(l10n.cancelTask),
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _retryTask(LlmTask task, LlmTaskManager taskManager) {
    final newTaskId = taskManager.retryTask(task.id);
    if (newTaskId.isEmpty) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n?.retryNotAllowed ?? 'Cannot retry this task')),
      );
    }
  }

  String _formatTime(DateTime dt) {
    final l10n = AppLocalizations.of(context)!;
    return DateFormat.jm(l10n.localeName).format(dt);
  }

  String _llmTaskStatusLabel(LlmTaskStatus status, AppLocalizations l10n) {
    switch (status) {
      case LlmTaskStatus.queued:
        return l10n.llmStatusQueued;
      case LlmTaskStatus.running:
        return l10n.inProgress;
      case LlmTaskStatus.done:
        return l10n.completed;
      case LlmTaskStatus.failed:
        return l10n.failed;
      case LlmTaskStatus.cancelled:
        return l10n.llmStatusCancelled;
    }
  }
}

/// A little smaller, so that all of the words can be read. The label says that
/// they filter: the choice needs the space an icon would take.
TextStyle? _filterText(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium;

/// Dropdown to filter the task list by [LlmTask.taskType].
/// Shows "All types" plus one entry per distinct taskType present in [allTasks].
/// When a taskType matches a [PrepCategory] key (e.g. `pdf_ingestion`), the
/// option is labelled with the localized category name; unknown taskTypes
/// fall back to their raw string.
class _TaskTypeFilterDropdown extends StatelessWidget {
  final String? taskType;
  final void Function(String?) onChanged;
  final List<LlmTask> allTasks;
  final double? width;

  const _TaskTypeFilterDropdown({
    required this.taskType,
    required this.onChanged,
    required this.allTasks,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final distinctTypes = allTasks
        .where((t) => t.taskType != null)
        .map((t) => t.taskType!)
        .toSet()
        .toList()
      ..sort();

    final items = <DropdownMenuEntry<String>>[
      DropdownMenuEntry(value: 'all', label: l10n.allTypes),
      ...distinctTypes.map(
        (t) => DropdownMenuEntry(
          value: t,
          label: _taskTypeFilterLabel(t, l10n),
        ),
      ),
    ];

    return DropdownMenu<String>(
      width: width,
      label: Text(l10n.taskTypeFilterLabel),
      initialSelection: taskType ?? 'all',
      onSelected: (String? newValue) => onChanged(newValue == 'all' ? null : newValue),
      dropdownMenuEntries: items,
      textStyle: _filterText(context),
    );
  }
}

/// Maps a raw taskType string to a display label:
/// - If it matches a [PrepCategory] key, returns the localized category name.
/// - Otherwise, returns the raw key unchanged.
String _taskTypeFilterLabel(String taskType, AppLocalizations l10n) {
  final category = PrepCategory.fromTaskTypeKey(taskType);
  if (category != null) {
    return switch (category) {
      PrepCategory.pdfIngestion => l10n.prepCategoryPdfIngestion,
      PrepCategory.questionVariants => l10n.prepCategoryQuestionVariants,
      PrepCategory.lessonPrep => l10n.prepCategoryLessonPrep,
      PrepCategory.embeddings => l10n.prepCategoryEmbeddings,
      PrepCategory.background => l10n.prepCategoryBackground,
    };
  }
  return taskType;
}

/// Dropdown to filter the task list by teaching session ID.
/// Shows "All sessions" plus one entry per distinct teaching session present
/// in [allTasks]. Internal prep-attribution ids (`task_*`/`idle_*` persisted in
/// `sessionId` before #2171) are excluded via [LlmTask.teachingSessionId] so
/// implementation ids are never presented as teaching sessions.
/// Tasks without a sessionId are always shown regardless of the selected
/// session filter — only tasks that *do* carry a sessionId are constrained,
/// mirroring the per-session attribution criterion in Vision Next-Term §0 /
/// §4.4.
class _SessionFilterDropdown extends StatelessWidget {
  final String? sessionId;
  final void Function(String?) onChanged;
  final List<LlmTask> allTasks;
  final double? width;

  const _SessionFilterDropdown({
    required this.sessionId,
    required this.onChanged,
    required this.allTasks,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final distinctSessions = allTasks
        .map((t) => t.teachingSessionId)
        .whereType<String>()
        .toSet()
        .toList()
      ..sort();

    final items = <DropdownMenuEntry<String>>[
      DropdownMenuEntry(value: 'all', label: l10n.allSessions),
      ...distinctSessions.map(
        (s) => DropdownMenuEntry(value: s, label: s),
      ),
    ];

    return DropdownMenu<String>(
      width: width,
      label: Text(l10n.sessionFilterLabel),
      initialSelection: sessionId ?? 'all',
      onSelected: (String? newValue) => onChanged(newValue == 'all' ? null : newValue),
      dropdownMenuEntries: items,
      textStyle: _filterText(context),
    );
  }
}
