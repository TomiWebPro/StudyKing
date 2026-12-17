import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import '../data/hive_box_names.dart';
import '../errors/result.dart';
import '../theme/llm_task_status.dart';
import '../utils/json_decode.dart';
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
    'isAggregatedParent': isAggregatedParent,
    'sourceId': sourceId,
  };

  /// Decodes one persisted task through the shared [JsonDecode] policy.
  ///
  /// Throws [JsonDecodeException] (a [FormatException]) with the offending
  /// field name on corrupt data; `_loadFromBox` catches it per entry so one
  /// bad record never aborts the rest of the restore.
  factory LlmTask.fromJson(Map<String, dynamic> json) => LlmTask(
    id: JsonDecode.requireString(json['id'], 'id'),
    feature: JsonDecode.requireString(json['feature'], 'feature'),
    modelId: JsonDecode.requireString(json['modelId'], 'modelId'),
    status: JsonDecode.toEnum(
      json['status'],
      'status',
      LlmTaskStatus.values,
      fallback: LlmTaskStatus.queued,
    ),
    startTime: JsonDecode.toDateTime(json['startTime'], 'startTime'),
    endTime: JsonDecode.nullableDateTime(json['endTime'], 'endTime'),
    tokensUsed: JsonDecode.toInt(json['tokensUsed'], 'tokensUsed', fallback: 0),
    estimatedCost: JsonDecode.toDouble(json['estimatedCost'], 'estimatedCost', fallback: 0.0),
    error: JsonDecode.nullableString(json['error'], 'error'),
    description: JsonDecode.nullableString(json['description'], 'description'),
    taskType: JsonDecode.nullableString(json['taskType'], 'taskType'),
    sessionId: JsonDecode.nullableString(json['sessionId'], 'sessionId'),
    isAggregatedParent: JsonDecode.toBool(json['isAggregatedParent'], 'isAggregatedParent', fallback: false),
    sourceId: JsonDecode.nullableString(json['sourceId'], 'sourceId'),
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

class LlmTaskManager {
  static final Logger _logger = const Logger('LlmTaskManager');
  final List<LlmTask> _tasks = [];
  int _counter = 0;
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  /// [box] is a test seam: production callers leave it null and [init] opens
  /// the encrypted Hive box, while unit tests inject a hand-written fake.
  LlmTaskManager({@visibleForTesting Box<dynamic>? box}) : _box = box;

  List<LlmTask> get tasks => List.unmodifiable(_tasks);

  List<LlmTask> get activeTasks =>
      _tasks.where((t) => t.status == LlmTaskStatus.running || t.status == LlmTaskStatus.queued).toList();

  /// Opens the persisted tasks box. Extracted as a seam so tests can
  /// exercise the box-open failure path of [init].
  @visibleForTesting
  Future<Box<dynamic>> openBox() =>
      HiveInitializer.box<dynamic>(HiveBoxNames.llmTasks);

  /// Opens the tasks box and restores persisted tasks.
  ///
  /// Returns a [Result] instead of throwing: a box-open failure is the
  /// caller's to surface (`llm_providers.dart` logs it), so the failure is
  /// never silently swallowed here as an "empty start" and the
  /// fire-and-forget `init()` can never become an unhandled async error.
  /// A single malformed record never aborts loading of the rest: each entry
  /// is parsed in its own try/catch and only the bad entry is skipped
  /// (logged at `.w` with its box key).
  Future<Result<void>> init() async {
    try {
      final box = _box ?? await openBox();
      if (!box.isOpen) {
        _logger.w('LlmTaskManager.init could not open the tasks box: box is closed');
        return Result.failure('could not open tasks box: box is closed');
      }
      _box = box;
    } catch (e) {
      _logger.w('LlmTaskManager.init could not open the tasks box', e);
      return Result.failure('could not open tasks box: $e');
    }
    final reconciled = _loadFromBox();
    if (reconciled) {
      // Persist the reconciliation so a second restart does not reload the
      // ghost running/queued tasks (issue #1678).
      await _saveToBox();
    }
    // Consumers (e.g. the portal screen) register their listener before
    // this future completes and render once from the initially empty
    // list; notify exactly once so persisted tasks appear on cold start
    // without waiting for the next task mutation (#1040).
    _notify();
    return Result.success(null);
  }

  /// Loads persisted tasks and reconciles tasks that were still
  /// running/queued when the previous process died: nothing can still be
  /// executing them after a restart, so they become failed with an
  /// "interrupted by restart" reason instead of staying active forever
  /// (issue #1678). Returns whether any task was reconciled.
  bool _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return false;
    _tasks.clear();
    for (final key in box.keys) {
      try {
        final entry = box.get(key);
        if (entry is Map) {
          _tasks.add(LlmTask.fromJson(Map<String, dynamic>.from(entry)));
        } else {
          _logger.w('Skipping non-map LLM task for key=$key');
        }
      } catch (e) {
        _logger.w('Skipping malformed LLM task for key=$key', e);
      }
    }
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
  void completeAggregatedTask(
    String taskId, {
    int tokensUsed = 0,
    double estimatedCost = 0.0,
  }) {
    completeTask(taskId, tokensUsed: tokensUsed, estimatedCost: estimatedCost);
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
