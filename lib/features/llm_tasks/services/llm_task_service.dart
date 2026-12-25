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
    final revision = _manager.revision;
    final cached = _cachedCounted;
    if (cached != null && _cachedRevision == revision) return cached;

    totalsScanCount++;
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
    // already holds that spend, and counting the siblings again would
    // double it (#2780).
    final aggregatedSessions = <String>{
      for (final t in tasks)
        if (t.isAggregatedParent && t.sessionId != null) t.sessionId!,
    };
    final excluded = <String>{
      for (final t in tasks)
        if ((t.parentTaskId != null &&
                explicitParentIds.contains(t.parentTaskId)) ||
            (!t.isAggregatedParent &&
                t.sessionId != null &&
                aggregatedSessions.contains(t.sessionId)))
          t.id,
    };
    // Legacy aggregated parents (persisted before explicit lineage existed)
    // are recognised by the heuristic: their unlinked children are counted
    // instead of the parent, so they are not excluded twice. Only flagged
    // parents are considered - an unflagged task is never guessed from its
    // window (#2003/#2004).
    //
    // The attribution pass runs first, like master's ordered set build, and
    // the window pass never counts an already-excluded task as another
    // parent's child: a coarse clock (Windows) can stamp a parent and its
    // only child with the same start time, and each would otherwise look
    // like the other's parent and both would drop out of the totals.
    for (final task in tasks) {
      if (!task.isAggregatedParent ||
          excluded.contains(task.id) ||
          explicitParentIds.contains(task.id)) {
        continue;
      }
      final attributed = tasks.where(
        (t) => t.id != task.id && t.sessionId == task.id,
      );
      if (attributed.isNotEmpty && _isSumOf(task, attributed)) {
        excluded.add(task.id);
      }
    }
    for (final task in tasks) {
      if (!task.isAggregatedParent ||
          excluded.contains(task.id) ||
          explicitParentIds.contains(task.id)) {
        continue;
      }
      final end = task.endTime;
      if (end == null) continue;
      final inWindow = tasks.where(
        (t) =>
            t.id != task.id &&
            !excluded.contains(t.id) &&
            !t.startTime.isBefore(task.startTime) &&
            !t.startTime.isAfter(end),
      );
      if (inWindow.isNotEmpty && _isSumOf(task, inWindow)) {
        excluded.add(task.id);
      }
    }
    final counted = tasks.where((t) => !excluded.contains(t.id)).toList();
    _cachedRevision = revision;
    _cachedCounted = counted;
    return counted;
  }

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

  /// Completes a parent task whose spend was rolled up from its per-call
  /// children and flags it as the owner so portal totals count it once
  /// (#889/#2780). [childTaskIds] records explicit lineage on the children
  /// (#2003/#2004); caller-supplied totals are only a fallback when the
  /// parent has no rolled-up spend yet (#2780).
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
