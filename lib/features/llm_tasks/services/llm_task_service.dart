import 'package:flutter/foundation.dart' show VoidCallback;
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
    return _manager.tasks.where((t) => t.sessionId == sessionId).toList();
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
      tasks = tasks.where((t) => t.sessionId == sessionId).toList();
    }
    return tasks;
  }

  /// Tasks whose spend counts toward portal totals (#889). Aggregated
  /// parent tasks (agent turns and idle prep runs) carry the sum of their
  /// per-call child tasks, which remain in [LlmTaskManager.tasks]; counting
  /// both would double-count the same physical spend. Parents keep their
  /// summed tokens for per-task display but are excluded here.
  List<LlmTask> get _tasksCountedInTotals {
    final aggregateIds = _aggregatedParentIds(_manager.tasks);
    return _manager.tasks
        .where((t) => !aggregateIds.contains(t.id))
        .toList();
  }

  /// Ids of flagged parents plus parents persisted before the
  /// [LlmTask.isAggregatedParent] flag existed. The latter are recognised by
  /// a heuristic: an idle parent's children carry `attributionId == parent.id`
  /// (the prep attribution stamp; pre-#2171 records still store it in
  /// `sessionId`), and an agent parent's children were created inside its
  /// start..end window. Both are recognised only when the children's tokens
  /// and cost sum exactly to the parent's, so genuine leaf tasks (completed
  /// sequentially, empty window) are never excluded.
  ///
  /// The window check runs last and never counts a known parent as a child.
  /// A coarse clock (Windows) can stamp a parent and its only child with the
  /// same start time; each would then look like the other's parent and both
  /// would drop out of the totals.
  static Set<String> _aggregatedParentIds(List<LlmTask> tasks) {
    final ids = <String>{
      for (final task in tasks)
        if (task.isAggregatedParent || _isSumOf(task, _childrenOf(task, tasks)))
          task.id,
    };
    for (final task in tasks) {
      final end = task.endTime;
      if (end == null || ids.contains(task.id)) continue;
      final inWindow = tasks.where(
        (t) =>
            !ids.contains(t.id) &&
            !t.startTime.isBefore(task.startTime) &&
            !t.startTime.isAfter(end),
      );
      if (_isSumOf(task, inWindow)) ids.add(task.id);
    }
    return ids;
  }

  /// Children of [task] by prep attribution: [LlmTask.attributionId] since
  /// #2171, `sessionId` for records persisted before it.
  static Iterable<LlmTask> _childrenOf(LlmTask task, List<LlmTask> tasks) =>
      tasks.where((t) => t.attributionId == task.id || t.sessionId == task.id);

  /// Whether completed [task] carries exactly the summed spend of
  /// [candidates], ignoring [task] itself.
  static bool _isSumOf(LlmTask task, Iterable<LlmTask> candidates) {
    if (task.endTime == null) return false;
    var tokens = 0;
    var cost = 0.0;
    for (final child in candidates) {
      if (child.id == task.id) continue;
      tokens += child.tokensUsed;
      cost += child.estimatedCost;
    }
    return tokens > 0 &&
        tokens == task.tokensUsed &&
        (cost - task.estimatedCost).abs() < 1e-9;
  }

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
  }) {
    return _manager.createTask(
      feature: feature,
      modelId: modelId,
      taskType: taskType,
      sessionId: sessionId,
    );
  }

  void startTask(String taskId) => _manager.startTask(taskId);

  void completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0}) {
    _manager.completeTask(taskId, tokensUsed: tokensUsed, estimatedCost: estimatedCost);
  }

  /// Completes a parent task whose totals aggregate its per-call children
  /// and flags it so portal totals count the children once (#889).
  void completeAggregatedTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0}) {
    _manager.completeAggregatedTask(
      taskId,
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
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
