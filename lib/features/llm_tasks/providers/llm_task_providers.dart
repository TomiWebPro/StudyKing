import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/idle_executor_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart' show IdleTask;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/features/llm_tasks/services/llm_task_service.dart';
import 'package:studyking/features/llm_tasks/services/prep_queue_service.dart';

final llmTaskServiceProvider = Provider<LlmTaskService>((ref) {
  final manager = ref.watch(llmTaskManagerProvider);
  return LlmTaskService(manager: manager);
});

/// Bridges [LlmTaskManager] mutations into Riverpod (#1765): the manager
/// is a mutable object with its own listener list, so plain providers
/// watching [llmTaskServiceProvider] computed once and never saw new
/// tasks. This adapter forwards every manager notification as a
/// [ChangeNotifier] notification, so any provider that watches
/// [llmTaskManagerChangeNotifierProvider] rebuilds on task lifecycle
/// events (create/start/complete/fail/cancel) without screens having to
/// hand-roll a listener + setState workaround.
class LlmTaskManagerChangeNotifier extends ChangeNotifier {
  LlmTaskManagerChangeNotifier(this.manager) {
    manager.addListener(_forward);
  }

  final LlmTaskManager manager;

  void _forward() => notifyListeners();

  @override
  void dispose() {
    manager.removeListener(_forward);
    super.dispose();
  }
}

final llmTaskManagerChangeNotifierProvider =
    ChangeNotifierProvider<LlmTaskManagerChangeNotifier>((ref) {
  return LlmTaskManagerChangeNotifier(ref.watch(llmTaskManagerProvider));
});

/// Bridge between the shared off-period prep queue and the task portal
/// (Vision Next-Term §4.2: deferred prep must appear as `queued` so the student
/// can see and steer it). The screen watches this to render the "queued
/// preparation" section with cancel / try-now actions.
///
/// Watches [idleExecutorProvider] so the portal and the mentor agent/bulk
/// ingestion observe the SAME queue.
final prepQueueServiceProvider = ChangeNotifierProvider<PrepQueueService>((ref) {
  return PrepQueueService(executors: [ref.watch(idleExecutorProvider)]);
});

/// Waiting prep tasks (oldest first) for the portal's queued section.
final queuedPrepTasksProvider = Provider<List<IdleTask>>((ref) {
  return ref.watch(prepQueueServiceProvider).queuedTasks;
});

final allTasksProvider = Provider<List<LlmTask>>((ref) {
  ref.watch(llmTaskManagerChangeNotifierProvider);
  final service = ref.watch(llmTaskServiceProvider);
  return service.getAllTasks();
});

final activeTasksProvider = Provider<List<LlmTask>>((ref) {
  ref.watch(llmTaskManagerChangeNotifierProvider);
  final service = ref.watch(llmTaskServiceProvider);
  return service.getActiveTasks();
});

/// autoDispose so filters nobody watches are evicted instead of retained
/// forever (#1766); value equality on [LlmTaskFilter] means equal filters
/// share one provider entry.
final filteredTasksProvider =
    Provider.autoDispose.family<List<LlmTask>, LlmTaskFilter>((ref, filter) {
  ref.watch(llmTaskManagerChangeNotifierProvider);
  final service = ref.watch(llmTaskServiceProvider);
  return service.getFilteredTasks(
    feature: filter.feature,
    status: filter.status,
  );
});

final taskTokenUsageProvider = Provider<Map<String, int>>((ref) {
  ref.watch(llmTaskManagerChangeNotifierProvider);
  final service = ref.watch(llmTaskServiceProvider);
  return service.tokenUsageByFeature;
});

final taskCostProvider = Provider<Map<String, double>>((ref) {
  ref.watch(llmTaskManagerChangeNotifierProvider);
  final service = ref.watch(llmTaskServiceProvider);
  return service.costByFeature;
});

final totalTaskTokensProvider = Provider<int>((ref) {
  ref.watch(llmTaskManagerChangeNotifierProvider);
  final service = ref.watch(llmTaskServiceProvider);
  return service.totalTokenUsage;
});

final totalTaskCostProvider = Provider<double>((ref) {
  ref.watch(llmTaskManagerChangeNotifierProvider);
  final service = ref.watch(llmTaskServiceProvider);
  return service.totalEstimatedCost;
});

class LlmTaskFilter {
  final String? feature;
  final LlmTaskStatus? status;

  const LlmTaskFilter({this.feature, this.status});

  /// Value equality (#1766): `Provider.family` keys its cache by
  /// `==`/`hashCode`, so equal filters must compare equal or every
  /// rebuild that constructs a fresh filter leaks a provider entry.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LlmTaskFilter &&
          other.feature == feature &&
          other.status == status;

  @override
  int get hashCode => Object.hash(feature, status);
}
