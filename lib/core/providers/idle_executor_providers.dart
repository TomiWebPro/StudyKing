import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmTaskManagerProvider, llmUsageMeterProvider, systemMonitorServiceProvider;
import 'package:studyking/core/providers/prep_budget_providers.dart'
    show
        preparationGateProvider,
        prepBudgetServiceProvider,
        prepBudgetSettingsProvider;
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/prep_budget.dart'
    show PrepBudget, PrepBudgetService;

/// The single off-period preparation queue (Vision Next-Term §4.1–§4.3).
///
/// Every prep producer shares this one [IdleExecutor]:
/// - bulk ingestion of uploaded materials ([bulkIngestionServiceProvider]),
/// - prep tools the mentor defers through `AgentLoop` (PDF → knowledge base,
///   question variants, lesson pre-generation, mastery refresh),
/// - post-lesson work enqueued by the tutor.
///
/// Sharing one queue is what makes Vision Next-Term §4.2 true: "All prep jobs
/// are visible tasks (queued → running → done/failed, retry/cancel) — the
/// existing task-manager portal is the UI." With per-owner executors, prep
/// enqueued by the agent lived in a queue the portal could never read, so
/// deferred work was invisible (issue: prep-deferred-jobs-invisible-in-portal).
///
/// Quiet-hours and per-subject opt-in predicates come from the persisted
/// [PrepBudget], and a [PrepBudgetService] is injected so the executor can defer
/// over-budget prep before creating a parent `LlmTask` (§4.2/§4.4).
///
/// The executor is created ONCE per container lifetime: budget edits update it
/// in place via [IdleExecutor.updatePrepBudget] (through `ref.listen`) instead
/// of rebuilding it. Rebuilding disposed the running executor while its
/// in-flight task was still awaiting, and the fresh executor restored the
/// same persisted task as re-runnable — executing it twice (issue #574).
///
/// Per-subject opt-in uses the reactive [preparationGateProvider] so that when
/// the budget loads asynchronously the gate predicates update automatically —
/// eliminating the race condition where an enqueued task would execute because
/// `disabledSubjects` was still at its construction-time default (empty).
final idleExecutorProvider = Provider<IdleExecutor>((ref) {
  final taskManager = ref.watch(llmTaskManagerProvider);
  final systemMonitor = ref.watch(systemMonitorServiceProvider);
  final usageMeter = ref.watch(llmUsageMeterProvider);
  final gate = ref.watch(preparationGateProvider);
  final initialBudget = ref.read(prepBudgetSettingsProvider);
  // The container's single shared budget service (#1763): read (not watch)
  // so budget edits — which rebuild prepBudgetServiceProvider — push the
  // replacement instance into the live executor via the listen below
  // instead of rebuilding (and disposing) the executor mid-run (#574).
  // Overrides of prepBudgetServiceProvider are honoured because this read
  // resolves through the container like every other consumer.
  final budgetService = ref.read(prepBudgetServiceProvider);
  final executor = IdleExecutor(
    llmTaskManager: taskManager,
    studentId: 'default',
    systemMonitor: systemMonitor,
    shouldDeferForQuietHours: initialBudget.shouldDeferForQuietHours,
    isPrepEnabledForSubject: null, // Use reactive gate instead of capture-by-construction
    preparationGate: gate,
    usageMeter: usageMeter,
    prepBudgetService: budgetService,
  );
  // Push budget edits into the live executor; never rebuild it (issue #574).
  ref.listen<PrepBudget>(prepBudgetSettingsProvider, (_, next) {
    executor.updatePrepBudget(next);
  });
  // Keep the executor pointed at the container's current shared service
  // instance when the provider rebuilds (budget edit) or is overridden (#1763).
  ref.listen<PrepBudgetService>(prepBudgetServiceProvider, (_, next) {
    executor.updatePrepBudgetService(next);
  });
  executor.init();
  executor.startIdleMonitoring();
  ref.onDispose(executor.dispose);
  return executor;
});
