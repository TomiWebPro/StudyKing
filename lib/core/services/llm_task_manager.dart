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

  /// Identifier of the aggregated parent task that owns this task's spend, or
  /// `null` when this task owns its own spend. Stamped at creation from the
  /// ambient [llmTaskParentKey] zone (idle prep runs, agent turns, lesson
  /// generation) or passed explicitly. When a child completes, its final
  /// tokens/cost roll up into the parent, which keeps them even after the
  /// child is evicted by the task cap (#2780), so the reported total never
  /// depends on which children happen to survive.
  final String? parentTaskId;

  /// Whether this task is an aggregated parent (agent turn / idle prep run)
  /// whose [tokensUsed]/[estimatedCost] are the sum of its per-call child
  /// tasks, which remain in [LlmTaskManager.tasks] (#889). Aggregated parents
  /// are the single owner of their children's spend: the portal counts the
  /// parent (with the rolled-up total) and excludes the children it owns
  /// (#2780).
  final bool isAggregatedParent;

  /// Identifier of the durable entity that produced (and can re-run) this
  /// task, e.g. the `IdleTask.id` of the off-period prep job behind a
  /// background task. [LlmTaskManager.retryTask] hands the task to the
  /// registered [LlmTaskManager.onRetry] handler, which uses this id to find
  /// and re-enqueue the original work (#2127). Null when no owner can re-run
  /// the task, in which case a retry must not create a dead queued record.
  final String? sourceId;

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
    this.parentTaskId,
    this.isAggregatedParent = false,
    this.sourceId,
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
    'parentTaskId': parentTaskId,
    'isAggregatedParent': isAggregatedParent,
    'sourceId': sourceId,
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
    parentTaskId: json['parentTaskId'] as String?,
    isAggregatedParent: json['isAggregatedParent'] as bool? ?? false,
    sourceId: json['sourceId'] as String?,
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
    String? parentTaskId,
    bool? isAggregatedParent,
    String? sourceId,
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
      parentTaskId: parentTaskId ?? this.parentTaskId,
      isAggregatedParent: isAggregatedParent ?? this.isAggregatedParent,
      sourceId: sourceId ?? this.sourceId,
    );
  }
}

/// Zone key under which [IdleExecutor] publishes the in-flight prep run's
/// attribution id while the prep closure executes (issue #575).
/// [LlmTaskManager.createTask] stamps it as the default `sessionId` on child
/// tasks created without an explicit one, so the executor can aggregate only
/// its own children's tokens instead of every task created mid-run.
const Symbol prepAttributionKey = #studykingPrepAttribution;

/// Zone key under which an aggregated parent (idle prep run, agent turn,
/// lesson generation) publishes its task id while its children execute.
/// [LlmTaskManager.createTask] stamps it as the default
/// [LlmTask.parentTaskId], so a child's spend rolls up into its parent
/// instead of every consumer re-summing [LlmTaskManager.tasks] (#2780).
const Symbol llmTaskParentKey = #studykingLlmTaskParent;

class LlmTaskManager {
  static final Logger _logger = const Logger('LlmTaskManager');
  final List<LlmTask> _tasks = [];
  int _counter = 0;
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();
  // Set when the persisted history could not be read completely: a save
  // would clear-and-rewrite the box and permanently drop the unread part.
  bool _restoreIncomplete = false;

  /// [box] is a test seam: production callers leave it null and [init] opens
  /// the encrypted Hive box, while unit tests inject a hand-written fake.
  LlmTaskManager({@visibleForTesting Box<dynamic>? box}) : _box = box;

  List<LlmTask> get tasks => List.unmodifiable(_tasks);

  List<LlmTask> get activeTasks =>
      _tasks.where((t) => t.status == LlmTaskStatus.running || t.status == LlmTaskStatus.queued).toList();

  Future<void> init() async {
    try {
      _box ??= await HiveInitializer.box<dynamic>(HiveBoxNames.llmTasks);
    } catch (e) {
      // Callers (e.g. the provider) fire init() without awaiting it: a
      // failed box open must never surface as an unhandled async error.
      // Without a box the manager keeps working in memory and saves are
      // no-ops (issue #2429).
      _logger.w('Failed to open the LLM tasks box; persistence disabled', e);
      _notify();
      return;
    }
    try {
      final reconciled = _loadFromBox();
      if (reconciled) {
        // Persist the reconciliation so a second restart does not reload the
        // ghost running/queued tasks (issue #1678).
        await _saveToBox();
      }
    } catch (e) {
      // A partially restored history must never be written back over the
      // box: the next save would clear the entries that could not be read.
      _restoreIncomplete = true;
      _logger.w('Failed to restore persisted LLM tasks', e);
    }
    // Consumers (e.g. the portal screen) register their listener before
    // this future completes and render once from the initially empty
    // list; notify exactly once so persisted tasks appear on cold start
    // without waiting for the next task mutation (#1040).
    _notify();
  }

  /// Loads persisted tasks and reconciles tasks that were still
  /// running/queued when the previous process died: nothing can still be
  /// executing them after a restart, so they become failed with an
  /// "interrupted by restart" reason instead of staying active forever
  /// (issue #1678). Returns whether any task was reconciled.
  ///
  /// Entries that cannot be decoded (partial write from an aborted save,
  /// legacy shape) are logged and skipped: one malformed record must not
  /// abort the restore of every other record (issue #2429). The decoded
  /// list is committed only after the whole box was read, so a box-level
  /// read failure cannot leave a partial history behind either.
  bool _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return false;
    final restored = <LlmTask>[];
    for (final entry in box.values) {
      if (entry is! Map) continue;
      try {
        restored.add(LlmTask.fromJson(Map<String, dynamic>.from(entry)));
      } catch (e) {
        _logger.w('Skipping malformed persisted LLM task entry', e);
      }
    }
    _tasks
      ..clear()
      ..addAll(restored);
    var reconciled = false;
    for (var i = 0; i < _tasks.length; i++) {
      final task = _tasks[i];
      if (task.status == LlmTaskStatus.running ||
          task.status == LlmTaskStatus.queued) {
        _tasks[i] = task.copyWith(
          status: LlmTaskStatus.failed,
          endTime: DateTime.now(),
          error: 'Interrupted by app restart',
        );
        reconciled = true;
      }
    }
    if (_tasks.isNotEmpty) {
      final maxId = _tasks.map((t) {
        final parts = t.id.split('_');
        return parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      }).fold(0, (a, b) => a > b ? a : b);
      _counter = maxId;
    }
    return reconciled;
  }

  Future<void> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    if (_restoreIncomplete) {
      // Clearing the box now would permanently delete the history that
      // could not be read during init (issue #2429).
      return;
    }
    // Snapshot the live list BEFORE the first await (issue #2170): a
    // concurrent createTask/prune mutating _tasks mid-loop would shift
    // indexes under the iterator, skipping tasks or reading past the end
    // and abandoning the rest of the save. Later mutations schedule their
    // own save, so writing this snapshot never loses state permanently.
    final snapshot = List<LlmTask>.of(_tasks);
    try {
      // The clear must fully complete before the puts start. Firing
      // both unawaited lets Hive's async keystore updates interleave,
      // which nondeterministically either drops the just-written
      // tasks or leaves stale ones behind for the next init().
      await box.clear();
      for (final task in snapshot) {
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
    String? sourceId,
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
      sourceId: sourceId,
      // Default to the ambient prep attribution id when the caller passes
      // none: per-call tasks created inside an idle-prep run inherit the
      // run's id so the executor can tell its own children apart from
      // concurrent foreground work (issue #575). Callers with an explicit
      // sessionId (e.g. foreground lesson turns) are never re-stamped.
      sessionId: sessionId ?? Zone.current[prepAttributionKey] as String?,
      // Spend ownership (#2780): a child created inside an aggregated
      // parent's run inherits the parent's id (explicitly or via the
      // ambient zone) so its spend can roll up into exactly one owner.
      parentTaskId:
          parentTaskId ?? Zone.current[llmTaskParentKey] as String?,
    ));
    _pruneTasksOverCap();
    _persist();
    _notify();
    return id;
  }

  /// The task with [id], or null when it was never created or was evicted by
  /// the cap. Lets consumers read an aggregated parent's owned spend instead
  /// of re-summing its children (#2780).
  LlmTask? taskById(String id) {
    for (final task in _tasks) {
      if (task.id == id) return task;
    }
    return null;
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
      final removed = _tasks.removeAt(idx);
      // Evict the removed task's owned children with it (#2780): a child's
      // spend was rolled into this parent, so letting the child outlive the
      // owner would either double-count it (owner still counted) or shrink
      // the total to whichever children survived. Only terminal children
      // are dropped - in-flight children are never evicted (#1039).
      _tasks.removeWhere(
        (t) => t.parentTaskId == removed.id && _isTerminal(t.status),
      );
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
    final wasTerminal = _isTerminal(task.status);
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
      _rollUpSpend(
        task.parentTaskId,
        _tasks[idx].tokensUsed - task.tokensUsed,
        _tasks[idx].estimatedCost - task.estimatedCost,
      );
      _persist();
      _notify();
      return;
    }
    _tasks[idx] = task.copyWith(
      status: LlmTaskStatus.done,
      endTime: DateTime.now(),
      // A no-arg completion must never erase spend already recorded on the
      // task: zero means "keep the recorded total" (an aggregated parent's
      // total comes from its rolled-up children, #2780).
      tokensUsed: tokensUsed > 0 ? tokensUsed : task.tokensUsed,
      estimatedCost: estimatedCost > 0 ? estimatedCost : task.estimatedCost,
    );
    final completed = _tasks[idx];
    // Spend ownership (#2780): the completed task's spend rolls into its
    // aggregated parent so the parent's total - and the portal that counts
    // the parent - no longer depends on which children survive the task cap.
    // The first completion rolls the whole final total; a later late-usage
    // update on an already-terminal task rolls only the delta.
    _rollUpSpend(
      completed.parentTaskId,
      wasTerminal
          ? completed.tokensUsed - task.tokensUsed
          : completed.tokensUsed,
      wasTerminal
          ? completed.estimatedCost - task.estimatedCost
          : completed.estimatedCost,
    );
    _persist();
    _notify();
  }

  /// Adds [tokens]/[cost] to the spend owner [ownerId] (#2780).
  ///
  /// The owner may be terminal: a child finishing after its parent completed
  /// still has to land somewhere, and the portal counts the owner rather than
  /// the child, so dropping it would lose the spend. A no-op when the owner
  /// was evicted by the cap (the child then counts on its own).
  void _rollUpSpend(String? ownerId, int tokens, double cost) {
    if (ownerId == null || (tokens == 0 && cost == 0.0)) return;
    final idx = _tasks.indexWhere((t) => t.id == ownerId);
    if (idx == -1) return;
    final owner = _tasks[idx];
    _tasks[idx] = owner.copyWith(
      tokensUsed: owner.tokensUsed + tokens,
      estimatedCost: owner.estimatedCost + cost,
    );
  }

  /// Marks a completed parent task as aggregated (#889): its token/cost
  /// totals are the sum of per-call child tasks, so the portal counts the
  /// parent as the single owner and excludes the children it owns (#2780).
  /// Separate from [completeTask] so existing subclasses overriding
  /// [completeTask] keep compiling and behaving.
  void markAggregatedParent(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(isAggregatedParent: true);
    _persist();
    _notify();
  }

  /// Completes [taskId] and flags it via [markAggregatedParent] (#889).
  /// Takes no caller-supplied total (#2780): the parent's spend is the sum
  /// rolled up from its children as they completed, so a re-summed figure
  /// can never overwrite - and silently shrink - the owned total.
  void completeAggregatedTask(String taskId) {
    completeTask(taskId);
    markAggregatedParent(taskId);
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

  /// Retries the work behind a failed [LlmTask] by handing it to the
  /// [onRetry] handler registered by the service that produced it (e.g. the
  /// app-wide [IdleExecutor] re-enqueues the prep job named by
  /// [LlmTask.sourceId]).
  ///
  /// Never creates a task itself: a fresh `queued` [LlmTask] with no owner to
  /// start it is a dead record that accumulates as phantom "active" work
  /// while the original failure stays (#2127). When no handler is
  /// registered, the retry is refused and `''` is returned.
  String retryTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('retryTask called for unknown task $taskId; ignoring');
      return '';
    }
    final oldTask = _tasks[idx];
    final handler = onRetry;
    if (handler == null) {
      _logger.w(
        'retryTask called for $taskId but no retry handler is registered; '
        'refusing to create an unowned queued task',
      );
      return '';
    }
    handler(oldTask);
    return '';
  }

  /// Optional handler registered by the service that produced the work,
  /// invoked by [retryTask] with the failed task. Null means nothing can
  /// re-run the work, so retries are refused (and the portal hides the
  /// Retry affordance via [canRetry]) instead of queueing a dead task.
  void Function(LlmTask task)? onRetry;

  /// Whether a [retryTask] handler is registered.
  bool get canRetry => onRetry != null;

  void Function(String feature, String error)? onTaskFailed;

  final List<VoidCallback> _listeners = [];
  void addListener(VoidCallback listener) => _listeners.add(listener);
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
  void _notify() {
    for (final listener in _listeners) {
      listener();
    }
  }
}
