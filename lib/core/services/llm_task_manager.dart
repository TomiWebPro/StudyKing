import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import '../data/hive_box_names.dart';
import '../theme/llm_task_status.dart';
import '../utils/logger.dart';
export '../theme/llm_task_status.dart';

class LlmTask {
  final String id;
  final String feature;
  final String modelId;
  final LlmTaskStatus status;
  final DateTime startTime;
  final DateTime? endTime;
  final int tokensUsed;
  final double estimatedCost;
  final String? error;
  final String? description;
  final Completer<void>? cancelCompleter;

  /// Coarse task category for filtering/categorisation in the LLM task manager
  /// portal (e.g. `mentor`, `tutor`, `background`, `pdf_ingestion`). See
  /// [LlmUsageRecord.taskType] and Vision Next-Term §4.2.
  final String? taskType;

  /// Identifier of the teaching session (`TutorSession.id`) this task belongs
  /// to, or `null` when not attributable to a specific lesson. Lets the student
  /// filter the task list to a single lesson's token spend
  /// (Vision Next-Term §0 steerability / §4.4).
  final String? sessionId;

  /// Whether this task is an aggregated parent (agent turn / idle prep run)
  /// whose [tokensUsed]/[estimatedCost] are the sum of its per-call child
  /// tasks, which remain in [LlmTaskManager.tasks] (#889). Aggregated parents
  /// keep their summed spend for per-task display but are excluded from
  /// portal totals and per-feature breakdowns, which count the children.
  final bool isAggregatedParent;

  /// Id of the aggregated parent task that summed this task's per-call spend,
  /// or `null` when this task carries its own spend. Explicit lineage
  /// (#2003/#2004) replaces the old time-window/identical-sum heuristic:
  /// children are linked when the parent aggregates them, and legacy records
  /// are migrated from the prep attribution stamp (`sessionId == parent.id`).
  final String? parentTaskId;

  LlmTask({
    required this.id,
    required this.feature,
    required this.modelId,
    this.status = LlmTaskStatus.queued,
    required this.startTime,
    this.endTime,
    this.tokensUsed = 0,
    this.estimatedCost = 0.0,
    this.error,
    this.description,
    this.cancelCompleter,
    this.taskType,
    this.sessionId,
    this.isAggregatedParent = false,
    this.parentTaskId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'feature': feature,
    'modelId': modelId,
    'status': status.name,
    'startTime': startTime.toIso8601String(),
    'endTime': endTime?.toIso8601String(),
    'tokensUsed': tokensUsed,
    'estimatedCost': estimatedCost,
    'error': error,
    'description': description,
    'taskType': taskType,
    'sessionId': sessionId,
    'isAggregatedParent': isAggregatedParent,
    'parentTaskId': parentTaskId,
  };

  factory LlmTask.fromJson(Map<String, dynamic> json) => LlmTask(
    id: json['id'] as String,
    feature: json['feature'] as String,
    modelId: json['modelId'] as String,
    status: LlmTaskStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => LlmTaskStatus.queued,
    ),
    startTime: DateTime.parse(json['startTime'] as String),
    endTime: json['endTime'] != null ? DateTime.parse(json['endTime'] as String) : null,
    tokensUsed: (json['tokensUsed'] as num?)?.toInt() ?? 0,
    estimatedCost: (json['estimatedCost'] as num?)?.toDouble() ?? 0.0,
    error: json['error'] as String?,
    description: json['description'] as String?,
    taskType: json['taskType'] as String?,
    sessionId: json['sessionId'] as String?,
    isAggregatedParent: json['isAggregatedParent'] as bool? ?? false,
    parentTaskId: json['parentTaskId'] as String?,
  );

  LlmTask copyWith({
    String? id,
    String? feature,
    String? modelId,
    LlmTaskStatus? status,
    DateTime? startTime,
    DateTime? endTime,
    int? tokensUsed,
    double? estimatedCost,
    String? error,
    String? description,
    Completer<void>? cancelCompleter,
    String? taskType,
    String? sessionId,
    bool? isAggregatedParent,
    String? parentTaskId,
  }) {
    return LlmTask(
      id: id ?? this.id,
      feature: feature ?? this.feature,
      modelId: modelId ?? this.modelId,
      status: status ?? this.status,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      tokensUsed: tokensUsed ?? this.tokensUsed,
      estimatedCost: estimatedCost ?? this.estimatedCost,
      error: error ?? this.error,
      description: description ?? this.description,
      cancelCompleter: cancelCompleter ?? this.cancelCompleter,
      taskType: taskType ?? this.taskType,
      sessionId: sessionId ?? this.sessionId,
      isAggregatedParent: isAggregatedParent ?? this.isAggregatedParent,
      parentTaskId: parentTaskId ?? this.parentTaskId,
    );
  }
}

/// Zone key under which [IdleExecutor] publishes the in-flight prep run's
/// attribution id while the prep closure executes (issue #575).
/// [LlmTaskManager.createTask] stamps it as the default `sessionId` on child
/// tasks created without an explicit one, so the executor can aggregate only
/// its own children's tokens instead of every task created mid-run.
const Symbol prepAttributionKey = #studykingPrepAttribution;

class LlmTaskManager {
  static final Logger _logger = const Logger('LlmTaskManager');
  final List<LlmTask> _tasks = [];
  int _counter = 0;
  // Bumped on every mutation. Consumers (e.g. LlmTaskService totals) cache
  // derived views keyed by this revision so a rebuild does not rescan the
  // whole task list repeatedly (issue #2003).
  int _revision = 0;
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  List<LlmTask> get tasks => List.unmodifiable(_tasks);

  /// Monotonic version of the task list, bumped on every mutation. Lets
  /// consumers cache derived aggregates (e.g. portal totals) and recompute
  /// them once per list version instead of once per accessor (#2003).
  int get revision => _revision;

  List<LlmTask> get activeTasks =>
      _tasks.where((t) => t.status == LlmTaskStatus.running || t.status == LlmTaskStatus.queued).toList();

  Future<void> init() async {
    _box = await HiveInitializer.box<dynamic>(HiveBoxNames.llmTasks);
    _loadFromBox();
    // Consumers (e.g. the portal screen) register their listener before
    // this future completes and render once from the initially empty
    // list; notify exactly once so persisted tasks appear on cold start
    // without waiting for the next task mutation (#1040).
    _notify();
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _tasks.clear();
    for (final entry in box.values) {
      if (entry is Map) {
        _tasks.add(LlmTask.fromJson(Map<String, dynamic>.from(entry)));
      }
    }
    if (_tasks.isNotEmpty) {
      final maxId = _tasks.map((t) {
        final parts = t.id.split('_');
        return parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      }).fold(0, (a, b) => a > b ? a : b);
      _counter = maxId;
    }
    _migrateLegacyParentLinks();
  }

  /// One-time migration of records persisted before explicit lineage existed
  /// (#2003/#2004): a child created inside a prep run carries the run's task
  /// id as its `sessionId` (the prep attribution stamp), so that stamp is real
  /// lineage and can be promoted to [LlmTask.parentTaskId]. No sum matching
  /// and no time-window guessing: anything without that explicit stamp is
  /// counted as its own task.
  void _migrateLegacyParentLinks() {
    final byId = {for (final task in _tasks) task.id: task};
    var migrated = 0;
    for (var i = 0; i < _tasks.length; i++) {
      final task = _tasks[i];
      final sessionId = task.sessionId;
      if (task.parentTaskId != null || sessionId == null) continue;
      final parent = byId[sessionId];
      if (parent == null || parent.id == task.id) continue;
      _tasks[i] = task.copyWith(parentTaskId: sessionId);
      migrated++;
    }
    if (migrated > 0) {
      _logger.d('Migrated $migrated task(s) to explicit parent lineage');
      _persist();
    }
  }

  Future<void> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    try {
      // The clear must fully complete before the puts start. Firing
      // both unawaited lets Hive's async keystore updates interleave,
      // which nondeterministically either drops the just-written
      // tasks or leaves stale ones behind for the next init().
      await box.clear();
      for (final task in _tasks) {
        await box.put(task.id, task.toJson());
      }
    } catch (e) {
      _logger.w('Failed to persist LLM tasks to box', e);
    }
  }

  /// Schedules an ordered box save. Saves run one after another, each
  /// writing the full current state, so rapid successive mutations
  /// coalesce without ever interleaving their writes.
  void _persist() {
    _saveChain = _saveChain.then((_) => _saveToBox());
  }

  /// Completes once every save scheduled so far has finished.
  @visibleForTesting
  Future<void> get persistenceComplete => _saveChain;

  String createTask({
    required String feature,
    required String modelId,
    String? description,
    String? taskType,
    String? sessionId,
    String? parentTaskId,
  }) {
    final id = 'task_${++_counter}_${DateTime.now().millisecondsSinceEpoch}';
    _tasks.add(LlmTask(
      id: id,
      feature: feature,
      modelId: modelId,
      startTime: DateTime.now(),
      description: description,
      taskType: taskType,
      // Default to the ambient prep attribution id when the caller passes
      // none: per-call tasks created inside an idle-prep run inherit the
      // run's id so the executor can tell its own children apart from
      // concurrent foreground work (issue #575). Callers with an explicit
      // sessionId (e.g. foreground lesson turns) are never re-stamped.
      sessionId: sessionId ?? Zone.current[prepAttributionKey] as String?,
      parentTaskId: parentTaskId,
    ));
    _pruneTasksOverCap();
    _persist();
    _notify();
    return id;
  }

  /// Maximum retained tasks. When the list exceeds the cap only
  /// terminal tasks (done/failed/cancelled) are pruned, oldest first;
  /// running/queued tasks are never evicted (#1039), so the list may
  /// legitimately exceed the cap while many tasks are in flight.
  static const int _maxTasks = 1000;

  static bool _isTerminal(LlmTaskStatus status) =>
      status == LlmTaskStatus.done ||
      status == LlmTaskStatus.failed ||
      status == LlmTaskStatus.cancelled;

  void _pruneTasksOverCap() {
    while (_tasks.length > _maxTasks) {
      // _tasks is append-ordered, so the first terminal entry is the
      // oldest terminal task.
      final idx = _tasks.indexWhere((t) => _isTerminal(t.status));
      if (idx == -1) return;
      _tasks.removeAt(idx);
    }
  }

  /// Whether [taskId] exists and is currently cancelled (#728).
  bool isCancelled(String taskId) =>
      _tasks.any((t) => t.id == taskId && t.status == LlmTaskStatus.cancelled);

  void startTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('startTask called for unknown task $taskId; ignoring');
      return;
    }
    if (_tasks[idx].status == LlmTaskStatus.cancelled) {
      _logger.w('Refusing to start cancelled task $taskId (#728)');
      return;
    }
    _tasks[idx] = _tasks[idx].copyWith(
      status: LlmTaskStatus.running,
    );
    _persist();
    _notify();
  }

  void completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0}) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('completeTask called for unknown task $taskId; ignoring');
      return;
    }
    final task = _tasks[idx];
    if (task.status == LlmTaskStatus.cancelled) {
      // Late completion after a portal cancel (#728): never flip a
      // cancelled task to done, but keep the usage actually spent
      // metered on the cancelled record.
      _logger.w(
        'Refusing to mark cancelled task $taskId as done; '
        'recording late usage instead',
      );
      _tasks[idx] = task.copyWith(
        status: LlmTaskStatus.cancelled,
        tokensUsed: tokensUsed > 0 ? tokensUsed : task.tokensUsed,
        estimatedCost:
            estimatedCost > 0 ? estimatedCost : task.estimatedCost,
      );
      _persist();
      _notify();
      return;
    }
    _tasks[idx] = task.copyWith(
      status: LlmTaskStatus.done,
      endTime: DateTime.now(),
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
    );
    _persist();
    _notify();
  }

  /// Marks a completed parent task as aggregated (#889): its token/cost
  /// totals are the sum of per-call child tasks that remain on this
  /// manager, so portal totals must count the children only. Separate
  /// from [completeTask] so existing subclasses overriding [completeTask]
  /// keep compiling and behaving.
  void markAggregatedParent(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(isAggregatedParent: true);
    _persist();
    _notify();
  }

  /// Completes [taskId] with aggregated child totals and flags it via
  /// [markAggregatedParent] (#889). Delegates to [completeTask] so
  /// subclasses/fakes overriding it still observe the completion.
  ///
  /// [childTaskIds] records explicit lineage (#2003/#2004): each listed child
  /// is stamped with [LlmTask.parentTaskId] = [taskId] so totals can tell an
  /// aggregate from a genuine leaf without re-deriving it from overlapping
  /// time windows or identical sums.
  void completeAggregatedTask(
    String taskId, {
    int tokensUsed = 0,
    double estimatedCost = 0.0,
    Iterable<String> childTaskIds = const <String>[],
  }) {
    completeTask(taskId, tokensUsed: tokensUsed, estimatedCost: estimatedCost);
    markAggregatedParent(taskId);
    _linkChildren(taskId, childTaskIds);
  }

  /// Stamps [parentTaskId] onto every listed child that is still unlinked.
  /// Children that already belong to another aggregate (or no longer exist)
  /// are left untouched: lineage is recorded once and never guessed twice.
  void _linkChildren(String parentTaskId, Iterable<String> childTaskIds) {
    var linked = 0;
    for (final childId in childTaskIds) {
      final idx = _tasks.indexWhere((t) => t.id == childId);
      if (idx == -1) continue;
      final child = _tasks[idx];
      if (child.parentTaskId != null || child.id == parentTaskId) continue;
      _tasks[idx] = child.copyWith(parentTaskId: parentTaskId);
      linked++;
    }
    if (linked > 0) {
      _persist();
      _notify();
    }
  }

  void failTask(String taskId, String error) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('failTask called for unknown task $taskId; ignoring');
      return;
    }
    final task = _tasks[idx];
    if (task.status == LlmTaskStatus.cancelled) {
      // A request aborted because of a portal cancel (#728) must not
      // flip the task to failed (nor fire failure hooks); keep it
      // cancelled and retain the abort reason for diagnostics.
      _logger.w(
        'Refusing to mark cancelled task $taskId as failed: $error',
      );
      _tasks[idx] = task.copyWith(
        status: LlmTaskStatus.cancelled,
        error: error,
      );
      _persist();
      _notify();
      return;
    }
    _tasks[idx] = task.copyWith(
      status: LlmTaskStatus.failed,
      endTime: DateTime.now(),
      error: error,
    );
    _persist();
    _notify();
    onTaskFailed?.call(_tasks[idx].feature, error);
  }

  void cancelTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('cancelTask called for unknown task $taskId; ignoring');
      return;
    }
    final task = _tasks[idx];
    if (task.status == LlmTaskStatus.running || task.status == LlmTaskStatus.queued) {
      final completer = task.cancelCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
      _tasks[idx] = task.copyWith(
        status: LlmTaskStatus.cancelled,
        endTime: DateTime.now(),
      );
      _persist();
      _notify();
    }
  }

  Completer<void>? registerCancelCompleter(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('registerCancelCompleter called for unknown task $taskId; ignoring');
      return null;
    }
    final completer = Completer<void>();
    _tasks[idx] = _tasks[idx].copyWith(cancelCompleter: completer);
    if (_tasks[idx].status == LlmTaskStatus.cancelled) {
      // Registered after the portal already cancelled (#728): hand
      // back an already-completed completer so racers abort at once.
      completer.complete();
    }
    return completer;
  }

  String retryTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('retryTask called for unknown task $taskId; ignoring');
      return '';
    }
    final oldTask = _tasks[idx];
    return createTask(
      feature: oldTask.feature,
      modelId: oldTask.modelId,
      description: oldTask.description,
      taskType: oldTask.taskType,
      sessionId: oldTask.sessionId,
    );
  }

  void Function(String feature, String error)? onTaskFailed;

  final List<VoidCallback> _listeners = [];
  void addListener(VoidCallback listener) => _listeners.add(listener);
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
  void _notify() {
    _revision++;
    for (final listener in _listeners) {
      listener();
    }
  }
}
