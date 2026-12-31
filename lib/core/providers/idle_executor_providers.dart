// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';


import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmTaskManagerProvider, llmUsageMeterProvider, systemMonitorServiceProvider;
import 'package:studyking/core/providers/prep_budget_providers.dart'
    show
        preparationGateProvider,
        prepBudgetServiceProvider,
        prepBudgetSettingsProvider;
import 'package:studyking/core/services/box_owner_registry.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/prep_budget.dart' show PrepBudget;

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
  final executor = IdleExecutor(
    llmTaskManager: taskManager,
    systemMonitor: systemMonitor,
    shouldDeferForQuietHours: initialBudget.shouldDeferForQuietHours,
    isPrepEnabledForSubject: null, // Use reactive gate instead of capture-by-construction
    preparationGate: gate,
    usageMeter: usageMeter,
    // The app-wide instance, so an override reaches this gate too (#1763).
    prepBudgetService: ref.read(prepBudgetServiceProvider),
  );
  // Portal Retry must re-run the idle prep that failed instead of queueing a
  // dead LlmTask nobody starts (#2127): the executor owns the mapping from a
  // failed parent task back to its IdleTask via LlmTask.sourceId.
  taskManager.onRetry = executor.retryOwnedTask;
  // Only prep parents carry the source the executor re-runs from.
  taskManager.retryableTask = (task) => task.sourceId != null;
  // Push budget edits into the live executor; never rebuild it (issue #574).
  ref.listen<PrepBudget>(prepBudgetSettingsProvider, (_, next) {
    executor.updatePrepBudget(
      next,
      service: ref.read(prepBudgetServiceProvider),
    );
  });
  // Fire-and-forget by design: the executor's shared InitGate serializes
  // pending work behind init (see initComplete), so this is an explicit
  // unawaited call instead of a discarded future.
  unawaited(executor.init());
  executor.startIdleMonitoring();
  BoxOwnerRegistry.register(
    HiveBoxNames.idleTasks,
    executor,
    executor.reloadFromBox,
  );
  ref.onDispose(() {
    BoxOwnerRegistry.unregister(HiveBoxNames.idleTasks, executor);
    if (taskManager.onRetry == executor.retryOwnedTask) {
      taskManager.onRetry = null;
      taskManager.retryableTask = null;
    }
    // Cannot await inside onDispose: dispose schedules the final save on the
    // ordered chain and returns it. Durability across process death is
    // covered by the lifecycle-pause flush in main.dart (issue #2172).
    executor.dispose();
  });
  return executor;
});
