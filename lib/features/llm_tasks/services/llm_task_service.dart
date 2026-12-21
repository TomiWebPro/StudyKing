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

  /// Tasks whose spend counts toward portal totals (#889/#2780). Every
  /// spend has exactly one owner: a task that was rolled into a parent is
  /// excluded while that parent exists (the parent carries the total,
  /// including spend from children the task cap already evicted), while a
  /// parent-less task - a leaf, an owner whose parent was evicted, or an
  /// aggregated parent - is counted once.
  List<LlmTask> get _tasksCountedInTotals {
    final tasks = _manager.tasks;
    final ids = {for (final t in tasks) t.id};
    final explicitParentIds = <String>{
      for (final t in tasks)
        if (t.parentTaskId != null && ids.contains(t.parentTaskId))
          t.parentTaskId!,
    };
    // A settled prep run stamps its attribution id as the session on the
    // parent and on every child it settled. A child created outside the
    // idle/agent zone carries no explicit parent link, so the shared
    // session is the only ownership evidence left: the aggregated parent
    // already holds that spend (its total is the settled children sum),
    // and counting the siblings again would double it (#2780).
    final aggregatedSessions = <String>{
      for (final t in tasks)
        if (t.isAggregatedParent && t.sessionId != null) t.sessionId!,
    };
    return tasks.where((t) {
      final parentId = t.parentTaskId;
      if (parentId != null && explicitParentIds.contains(parentId)) {
        return false; // owned by a live parent
      }
      if (!t.isAggregatedParent &&
          t.sessionId != null &&
          aggregatedSessions.contains(t.sessionId)) {
        return false; // settled into the aggregated parent of its session
      }
      // Legacy parents (persisted before parent links existed) are still
      // recognised by the heuristic: their unlinked children are counted
      // instead of the parent, so they are not excluded twice.
      if (!explicitParentIds.contains(t.id) &&
          _isLegacyAggregatedParent(t, tasks)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Heuristic for parents persisted before the [LlmTask.isAggregatedParent]
  /// flag existed: an idle parent's children carry `sessionId == parent.id`
  /// (the prep attribution stamp), and an agent parent's children were
  /// created inside its start..end window. Both are recognised only when
  /// the children's tokens and cost sum exactly to the parent's, so
  /// genuine leaf tasks (completed sequentially, empty window) are never
  /// excluded.
  static bool _isLegacyAggregatedParent(LlmTask task, List<LlmTask> tasks) {
    if (task.tokensUsed <= 0 && task.estimatedCost <= 0) return false;
    final end = task.endTime;
    if (end == null) return false;

    bool sumsMatch(Iterable<LlmTask> children) {
      var tokens = 0;
      var cost = 0.0;
      for (final child in children) {
        tokens += child.tokensUsed;
        cost += child.estimatedCost;
      }
      return tokens == task.tokensUsed &&
          tokens > 0 &&
          (cost - task.estimatedCost).abs() < 1e-9;
    }

    final attributed = tasks.where(
      (t) => t.id != task.id && t.sessionId == task.id,
    );
    if (attributed.isNotEmpty && sumsMatch(attributed)) return true;

    final inWindow = tasks.where(
      (t) =>
          t.id != task.id &&
          !t.startTime.isBefore(task.startTime) &&
          !t.startTime.isAfter(end),
    );
    return inWindow.isNotEmpty && sumsMatch(inWindow);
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

  /// Completes a parent task whose spend was already rolled up from its
  /// children and flags it as the owner so portal totals count it once
  /// (#889/#2780).
  void completeAggregatedTask(String taskId) {
    _manager.completeAggregatedTask(taskId);
  }

  void failTask(String taskId, String error) => _manager.failTask(taskId, error);

  void cancelTask(String taskId) => _manager.cancelTask(taskId);

  String retryTask(String taskId) => _manager.retryTask(taskId);

  /// Whether a retry handler is registered. When false, Retry could not
  /// re-run the work, so the portal hides the affordance (#2127).
  bool get canRetry => _manager.canRetry;

  void addListener(VoidCallback listener) => _manager.addListener(listener);

  void removeListener(VoidCallback listener) => _manager.removeListener(listener);
}
