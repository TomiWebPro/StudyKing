import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/services/llm_task_manager.dart';

class LlmTaskService {
  final LlmTaskManager _manager;

  LlmTaskService({required LlmTaskManager manager}) : _manager = manager;

  List<LlmTask> getAllTasks() => _manager.tasks;

  List<LlmTask> getActiveTasks() => _manager.activeTasks;

  List<LlmTask> getTasksByFeature(String feature) {
    return _manager.tasks.where((t) => t.feature == feature).toList();
  }

  List<LlmTask> getTasksByStatus(LlmTaskStatus status) {
    return _manager.tasks.where((t) => t.status == status).toList();
  }

  List<LlmTask> getTasksByTaskType(String? taskType) {
    if (taskType == null) return List<LlmTask>.from(_manager.tasks);
    return _manager.tasks.where((t) => t.taskType == taskType).toList();
  }

  List<LlmTask> getTasksBySession(String sessionId) {
    return _manager.tasks.where((t) => t.teachingSessionId == sessionId).toList();
  }

  List<LlmTask> getFilteredTasks({String? feature, LlmTaskStatus? status, String? taskType, String? sessionId}) {
    var tasks = _manager.tasks;
    if (feature != null) {
      tasks = tasks.where((t) => t.feature == feature).toList();
    }
    if (status != null) {
      tasks = tasks.where((t) => t.status == status).toList();
    }
    if (taskType != null) {
      tasks = tasks.where((t) => t.taskType == taskType).toList();
    }
    if (sessionId != null) {
      tasks = tasks.where((t) => t.teachingSessionId == sessionId).toList();
    }
    return tasks;
  }

  /// Tasks whose spend counts toward portal totals (#889). Aggregated
  /// parent tasks (agent turns and idle prep runs) carry the sum of their
  /// per-call child tasks, which remain in [LlmTaskManager.tasks]; counting
  /// both would double-count the same physical spend. Parents keep their
  /// summed tokens for per-task display but are excluded here.
  ///
  /// Lineage is explicit (#2003/#2004): a task is an aggregate when it was
  /// flagged at completion or when another task names it as
  /// [LlmTask.parentTaskId]. No time-window or identical-sum guessing.
  List<LlmTask> get _tasksCountedInTotals {
    final revision = _manager.revision;
    final cached = _cachedCounted;
    if (cached != null && _cachedRevision == revision) return cached;

    totalsScanCount++;
    final tasks = _manager.tasks;
    // One pass to index every parent id, one pass to filter: O(n) per list
    // version instead of O(n²) per accessor.
    final parentIds = <String>{};
    for (final task in tasks) {
      final parentId = task.parentTaskId;
      if (parentId != null) parentIds.add(parentId);
    }
    final counted = tasks
        .where((t) => !t.isAggregatedParent && !parentIds.contains(t.id))
        .toList();
    _cachedRevision = revision;
    _cachedCounted = counted;
    return counted;
  }

  /// Number of times the totals view was recomputed from the task list.
  /// Exposed so the #2003 iteration-budget test can assert a fixed budget
  /// (one scan per [LlmTaskManager.revision]) instead of a wall-clock time.
  @visibleForTesting
  int totalsScanCount = 0;

  int _cachedRevision = -1;
  List<LlmTask>? _cachedCounted;

  int get totalTokenUsage =>
      _tasksCountedInTotals.fold(0, (sum, t) => sum + t.tokensUsed);

  double get totalEstimatedCost =>
      _tasksCountedInTotals.fold(0.0, (sum, t) => sum + t.estimatedCost);

  Map<String, int> get tokenUsageByFeature {
    final usage = <String, int>{};
    for (final task in _tasksCountedInTotals) {
      usage[task.feature] = (usage[task.feature] ?? 0) + task.tokensUsed;
    }
    return usage;
  }

  Map<String, int> get tokenUsageByTaskType {
    final usage = <String, int>{};
    for (final task in _tasksCountedInTotals) {
      final key = task.taskType ?? 'unknown';
      usage[key] = (usage[key] ?? 0) + task.tokensUsed;
    }
    return usage;
  }

  Map<String, double> get costByFeature {
    final cost = <String, double>{};
    for (final task in _tasksCountedInTotals) {
      cost[task.feature] = (cost[task.feature] ?? 0) + task.estimatedCost;
    }
    return cost;
  }

  String createTask({
    required String feature,
    required String modelId,
    String? taskType,
    String? sessionId,
    String? parentTaskId,
  }) {
    return _manager.createTask(
      feature: feature,
      modelId: modelId,
      taskType: taskType,
      sessionId: sessionId,
      parentTaskId: parentTaskId,
    );
  }

  void startTask(String taskId) => _manager.startTask(taskId);

  void completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0}) {
    _manager.completeTask(taskId, tokensUsed: tokensUsed, estimatedCost: estimatedCost);
  }

  /// Completes a parent task whose totals aggregate its per-call children
  /// and flags it so portal totals count the children once (#889).
  /// [childTaskIds] records explicit lineage on the children (#2003/#2004).
  void completeAggregatedTask(
    String taskId, {
    int tokensUsed = 0,
    double estimatedCost = 0.0,
    Iterable<String> childTaskIds = const <String>[],
  }) {
    _manager.completeAggregatedTask(
      taskId,
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
      childTaskIds: childTaskIds,
    );
  }

  void failTask(String taskId, String error) => _manager.failTask(taskId, error);

  void cancelTask(String taskId) => _manager.cancelTask(taskId);

  String retryTask(String taskId) => _manager.retryTask(taskId);

  /// Whether a retry handler is registered. When false, Retry could not
  /// re-run the work, so the portal hides the affordance (#2127).
  bool get canRetry => _manager.canRetry;

  /// Whether Retry would do anything for [task].
  bool canRetryTask(LlmTask task) => _manager.canRetryTask(task);

  void addListener(VoidCallback listener) => _manager.addListener(listener);

  void removeListener(VoidCallback listener) => _manager.removeListener(listener);
}
