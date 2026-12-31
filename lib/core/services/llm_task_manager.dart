import 'package:studyking/core/data/box_rewrite.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/errors/result.dart';
import '../data/hive_box_names.dart';
import '../theme/llm_task_status.dart';
import '../utils/json_decode.dart';
import '../utils/logger.dart';
import 'init_gate.dart';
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

  /// Real input/output token split reported when the task completed, when
  /// known (0 otherwise). Aggregated prep parents sum these across their
  /// per-call children so the idle-prep bridge can record any unmetered
  /// delta with the real split instead of inventing one (#1289).
  final int inputTokens;
  final int outputTokens;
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
  ///
  /// Reserved for real teaching sessions: prep-run correlation ids live in
  /// [attributionId] instead (issue #2171).
  final String? sessionId;

  /// Correlation id of the off-period prep run that created this task, when
  /// it was created inside one (issues #575/#2171). Stamped from the ambient
  /// [prepAttributionKey] zone value so [IdleExecutor] can aggregate only its
  /// own children's spend. This is an internal aggregation key, never a
  /// teaching session: the portal must not display or filter on it.
  final String? attributionId;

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
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.error,
    this.description,
    this.cancelCompleter,
    this.taskType,
    this.sessionId,
    this.attributionId,
    this.isAggregatedParent = false,
    this.parentTaskId,
    this.sourceId,
  });

  /// Teaching session id that is safe to show/filter on, or `null` when
  /// [sessionId] is absent or holds an internal prep-attribution id persisted
  /// before [attributionId] existed (issue #2171).
  String? get teachingSessionId =>
      isPrepAttributionId(sessionId) ? null : sessionId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'feature': feature,
    'modelId': modelId,
    'status': status.name,
    // Persist instants with an explicit UTC marker (#2215): an offsetless
    // local string would be reinterpreted in whatever timezone loads it.
    'startTime': startTime.toUtc().toIso8601String(),
    'endTime': endTime?.toUtc().toIso8601String(),
    'tokensUsed': tokensUsed,
    'estimatedCost': estimatedCost,
    'inputTokens': inputTokens,
    'outputTokens': outputTokens,
    'error': error,
    'description': description,
    'taskType': taskType,
    'sessionId': sessionId,
    'attributionId': attributionId,
    'isAggregatedParent': isAggregatedParent,
    'parentTaskId': parentTaskId,
    'sourceId': sourceId,
  };

  /// Decodes one persisted task through the shared [JsonDecode] policy.
  ///
  /// Throws [JsonDecodeException] (a [FormatException]) with the offending
  /// field name on corrupt data; `_loadFromBox` catches it per entry so one
  /// bad record never aborts the rest of the restore.
  factory LlmTask.fromJson(Map<String, dynamic> json) {
    final rawSessionId =
        JsonDecode.nullableString(json['sessionId'], 'sessionId');
    // Pre-#2171 records stored the prep attribution key (the parent task id
    // or `idle_<id>`) in sessionId. Move it to the dedicated field on load so
    // the portal never lists internal ids as teaching sessions.
    final attributionId =
        JsonDecode.nullableString(json['attributionId'], 'attributionId') ??
            (isPrepAttributionId(rawSessionId) ? rawSessionId : null);
    return LlmTask(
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
      inputTokens: JsonDecode.toInt(json['inputTokens'], 'inputTokens', fallback: 0),
      outputTokens: JsonDecode.toInt(json['outputTokens'], 'outputTokens', fallback: 0),
      error: JsonDecode.nullableString(json['error'], 'error'),
      description: JsonDecode.nullableString(json['description'], 'description'),
      taskType: JsonDecode.nullableString(json['taskType'], 'taskType'),
      sessionId: attributionId != null && attributionId == rawSessionId
          ? null
          : rawSessionId,
      attributionId: attributionId,
      isAggregatedParent: JsonDecode.toBool(json['isAggregatedParent'], 'isAggregatedParent', fallback: false),
      parentTaskId: JsonDecode.nullableString(json['parentTaskId'], 'parentTaskId'),
      sourceId: JsonDecode.nullableString(json['sourceId'], 'sourceId'),
    );
  }

  LlmTask copyWith({
    String? id,
    String? feature,
    String? modelId,
    LlmTaskStatus? status,
    DateTime? startTime,
    DateTime? endTime,
    int? tokensUsed,
    double? estimatedCost,
    int? inputTokens,
    int? outputTokens,
    String? error,
    String? description,
    Completer<void>? cancelCompleter,
    String? taskType,
    String? sessionId,
    String? attributionId,
    bool? isAggregatedParent,
    String? parentTaskId,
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
      inputTokens: inputTokens ?? this.inputTokens,
      outputTokens: outputTokens ?? this.outputTokens,
      error: error ?? this.error,
      description: description ?? this.description,
      cancelCompleter: cancelCompleter ?? this.cancelCompleter,
      taskType: taskType ?? this.taskType,
      sessionId: sessionId ?? this.sessionId,
      attributionId: attributionId ?? this.attributionId,
      isAggregatedParent: isAggregatedParent ?? this.isAggregatedParent,
      parentTaskId: parentTaskId ?? this.parentTaskId,
      sourceId: sourceId ?? this.sourceId,
    );
  }
}

/// Whether [id] has the shape of an internal prep-attribution id: a parent
/// [LlmTask] id (`task_<counter>_<epoch>`) or the `idle_<id>` fallback stamped
/// by `IdleExecutor` when no parent task exists. Teaching session ids are
/// `tutor_<epoch>` or UUIDs, so they never match. Used only to keep
/// pre-#2171 persisted data from surfacing internal ids in the task portal.
bool isPrepAttributionId(String? id) =>
    id != null && (id.startsWith('task_') || id.startsWith('idle_'));

/// Zone key under which [IdleExecutor] publishes the in-flight prep run's
/// attribution id while the prep closure executes (issue #575).
/// [LlmTaskManager.createTask] stamps it as the default
/// [LlmTask.attributionId] on child tasks created without an explicit teaching
/// session, so the executor can aggregate only its own children's tokens
/// instead of every task created mid-run (issue #2171 keeps it out of
/// [LlmTask.sessionId]).
const Symbol prepAttributionKey = #studykingPrepAttribution;

/// Zone key of the [RunTaskScope] collecting the tasks of the current run.
const Symbol runTaskScopeKey = #studykingRunTaskScope;

/// Collects the ids of the tasks created by one agent run (#1761).
///
/// The task manager is shared by every LLM surface, so "every task created
/// while the run was open" also catches concurrent runs. Only tasks created
/// by code started through [run] are recorded; a nested scope reports to the
/// scope it was created in too.
class RunTaskScope {
  RunTaskScope() : _outer = Zone.current[runTaskScopeKey] as RunTaskScope?;

  final RunTaskScope? _outer;
  final Set<String> _taskIds = <String>{};

  /// Ids of the tasks created inside [run].
  Set<String> get taskIds => _taskIds;

  R run<R>(R Function() body) =>
      runZoned(body, zoneValues: {runTaskScopeKey: this});

  void _add(String taskId) {
    _taskIds.add(taskId);
    _outer?._add(taskId);
  }
}

/// Totals of the per-call child tasks attributed to one agent run (#2211).
///
/// Returned by [LlmTaskManager.attributeRunSpend] so callers can bridge the
/// same totals into the usage meter without re-sweeping the task list with a
/// divergent predicate.
class AttributedTaskUsage {
  const AttributedTaskUsage({
    this.tokensUsed = 0,
    this.estimatedCost = 0.0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.childTaskIds = const <String>[],
  });

  /// Summed tokens of the attributed children.
  final int tokensUsed;

  /// Summed estimated cost of the attributed children.
  final double estimatedCost;

  /// Summed input tokens of the attributed children (real split, #1289).
  final int inputTokens;

  /// Summed output tokens of the attributed children (real split, #1289).
  final int outputTokens;

  /// Ids of the children that were attributed, for the caller's meter bridge.
  final List<String> childTaskIds;

  /// Whether any attributed child spent tokens.
  bool get hasSpend => tokensUsed > 0;
}

class LlmTaskManager with InitGate {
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
  // Set when the persisted history could not be read completely: a save
  // would clear-and-rewrite the box and permanently drop the unread part.
  bool _restoreIncomplete = false;

  /// [box] is a test seam: production callers leave it null and [init] opens
  /// the encrypted Hive box, while unit tests inject a hand-written fake.
  LlmTaskManager({@visibleForTesting Box<dynamic>? box}) : _box = box;

  List<LlmTask> get tasks => List.unmodifiable(_tasks);

  /// Monotonic version of the task list, bumped on every mutation. Lets
  /// consumers cache derived aggregates (e.g. portal totals) and recompute
  /// them once per list version instead of once per accessor (#2003).
  int get revision => _revision;

  List<LlmTask> get activeTasks =>
      _tasks.where((t) => t.status == LlmTaskStatus.running || t.status == LlmTaskStatus.queued).toList();

  @override
  Logger get initLogger => _logger;

  @override
  String get initLabel => 'LlmTaskManager';

  @override
  String get initFailureMessage =>
      'Failed to open the LLM tasks box; persistence disabled and tasks '
      'kept in memory only (#2282, #2429)';

  /// Idempotent: only the first call opens the box; later calls return
  /// the same future instead of reloading over newer in-memory state.
  Future<void> init() => initOnce(_doInit);

  Future<void> _doInit() async {
    try {
      _box ??= await HiveInitializer.box<dynamic>(HiveBoxNames.llmTasks);
      try {
        final reconciled = _loadFromBox();
        if (reconciled) {
          // Persist the reconciliation so a second restart does not reload the
          // ghost running/queued tasks (issue #1678).
          await _saveToBox();
        }
      } catch (e, stackTrace) {
        // A partially restored history must never be written back over the
        // box: the next save would clear the entries that could not be read.
        _restoreIncomplete = true;
        _logger.w('Failed to restore persisted LLM tasks', e, stackTrace);
      }
    } finally {
      // Consumers (e.g. the portal screen) register their listener before
      // this future completes and render once from the initially empty
      // list; notify exactly once so persisted tasks appear on cold start
      // without waiting for the next task mutation (#1040).
      _notify();
    }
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
    final loaded = <LlmTask>[];
    for (final entry in box.values) {
      if (entry is! Map) continue;
      try {
        loaded.add(LlmTask.fromJson(Map<String, dynamic>.from(entry)));
      } catch (e) {
        _logger.w('Skipping malformed persisted LLM task entry', e);
      }
    }
    // Reconcile only the persisted tasks: anything restored as
    // running/queued died with the previous process (issue #1678).
    // Pre-init tasks created in THIS process are genuinely live and must
    // not be marked interrupted (#2282).
    // Restore chronologically (issue #2401). Hive iterates string keys
    // lexicographically, so the raw box order is task_10 < task_1000 < task_11
    // < task_2 < task_9 - not append order. The portal renders the list
    // newest-first from the end and [_pruneTasksOverCap] treats the head as
    // the oldest terminal task, so both would be wrong after a reload once
    // counters reach four digits. Sort the persisted tasks by startTime, then
    // by the numeric id counter (ids are `task_<counter>_<millis>`) so
    // same-millisecond tasks keep their creation order.
    loaded.sort((a, b) {
      final byStart = a.startTime.compareTo(b.startTime);
      if (byStart != 0) return byStart;
      final byCounter = _idCounter(a.id).compareTo(_idCounter(b.id));
      return byCounter != 0 ? byCounter : a.id.compareTo(b.id);
    });
    var reconciled = false;
    for (var i = 0; i < loaded.length; i++) {
      final task = loaded[i];
      if (task.status == LlmTaskStatus.running ||
          task.status == LlmTaskStatus.queued) {
        loaded[i] = task.copyWith(
          status: LlmTaskStatus.failed,
          endTime: DateTime.now(),
          error: 'Interrupted by app restart',
        );
        reconciled = true;
      }
    }
    // Merge rather than clear: tasks created while init was in flight
    // (#2282) must survive the load; persisted (older) tasks come first.
    final preInit = List<LlmTask>.from(_tasks);
    final existingIds = preInit.map((t) => t.id).toSet();
    _tasks
      ..clear()
      ..addAll(loaded.where((t) => !existingIds.contains(t.id)))
      ..addAll(preInit);
    if (_tasks.isNotEmpty) {
      final maxId = _tasks.map((t) => _idCounter(t.id)).fold(0, (a, b) => a > b ? a : b);
      _counter = maxId;
    }
    _migrateLegacyParentLinks();
    return reconciled;
  }

  /// One-time migration of records persisted before explicit lineage existed
  /// (#2003/#2004): a child created inside a prep run carries the run's task
  /// id as its prep attribution stamp (`attributionId` since #2171,
  /// `sessionId` before it), so that stamp is real
  /// lineage and can be promoted to [LlmTask.parentTaskId]. No sum matching
  /// and no time-window guessing: anything without that explicit stamp is
  /// counted as its own task.
  void _migrateLegacyParentLinks() {
    final byId = {for (final task in _tasks) task.id: task};
    var migrated = 0;
    for (var i = 0; i < _tasks.length; i++) {
      final task = _tasks[i];
      final stamp = task.attributionId ?? task.sessionId;
      if (task.parentTaskId != null || stamp == null) continue;
      final parent = byId[stamp];
      if (parent == null || parent.id == task.id) continue;
      _tasks[i] = task.copyWith(parentTaskId: stamp);
      migrated++;
    }
    if (migrated > 0) {
      _logger.d('Migrated $migrated task(s) to explicit parent lineage');
      _persist();
    }
  }

  /// Test seam: injects the backing box directly (a hand-written fake with
  /// a gated `put`) so a save can be held mid-flight while the live task
  /// list is mutated, proving the save writes its snapshot (issue #1037).
  @visibleForTesting
  set boxForTesting(Box<dynamic> box) => _box = box;

  /// Numeric creation counter encoded in a task id (`task_<counter>_<millis>`),
  /// or 0 for ids that do not follow that scheme.
  static int _idCounter(String id) {
    final parts = id.split('_');
    return parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  }

  /// Merges tasks written to the box by an external writer (e.g. a backup
  /// restore) into memory, keeping live tasks: a task already known here wins
  /// because it may be running. Restored queued/running tasks cannot still be
  /// executing (their process is gone), so they are reconciled to failed like
  /// on a cold start. The merged list is persisted again so the next save
  /// cannot drop the restored history (#557).
  Future<void> reloadFromBox() {
    _saveChain = _saveChain.then((_) async {
      final box = _box;
      if (box == null || !box.isOpen) return;
      final knownIds = {for (final task in _tasks) task.id};
      var restoredAny = false;
      for (final entry in box.values) {
        if (entry is! Map) continue;
        try {
          var task = LlmTask.fromJson(Map<String, dynamic>.from(entry));
          if (knownIds.contains(task.id)) continue;
          if (task.status == LlmTaskStatus.running ||
              task.status == LlmTaskStatus.queued) {
            task = task.copyWith(
              status: LlmTaskStatus.failed,
              endTime: DateTime.now(),
              error: 'Interrupted by app restart',
            );
          }
          _tasks.add(task);
          knownIds.add(task.id);
          restoredAny = true;
        } catch (e) {
          _logger.w('Skipping malformed persisted LLM task entry', e);
        }
      }
      if (restoredAny) {
        _notify();
        await _saveToBox();
      }
    });
    return _saveChain;
  }

  Future<void> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) {
      if (initFailed) {
        _logger.w(
          'LlmTaskManager box unavailable after failed init; '
          '${_tasks.length} task(s) kept in memory only (#2282)',
        );
      }
      return;
    }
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
      // The snapshot above is taken before the first await: createTask/
      // startTask/completeTask mutate _tasks synchronously while this save is
      // suspended on a Hive write, and iterating the live list across those
      // awaits threw ConcurrentModificationError (issue #1037), aborting the
      // save with a partially written box (issue #2170). The chained
      // follow-up save still persists the newer state afterwards.
      await rewriteBox(box, {
        for (final task in snapshot) task.id: task.toJson(),
      });
    } catch (e) {
      _logger.w('Failed to persist LLM tasks to box', e);
    }
  }

  /// Schedules an ordered box save. Saves run one after another, each
  /// writing the full current state, so rapid successive mutations
  /// coalesce without ever interleaving their writes. A save scheduled
  /// while init is still in flight waits for init first (#2282), so a
  /// mutation made immediately after the provider hands this instance
  /// out is persisted instead of being silently skipped.
  void _persist() {
    _saveChain = _saveChain.then((_) async {
      // A save scheduled while init is in flight waits for it first
      // (#2282), so a mutation made right after hand-out is persisted.
      await ready;
      await _saveToBox();
    });
  }

  /// Completes once every save scheduled so far has finished.
  Future<void> get persistenceComplete => _saveChain;

  /// Retire this instance after a successful study-data wipe (#607).
  /// Late callbacks on old services must not rewrite the cleared box.
  Result<void> detachAfterClear() {
    _box = null;
    _tasks.clear();
    _notify();
    return Result.success(null);
  }

  String createTask({
    required String feature,
    required String modelId,
    String? description,
    String? taskType,
    String? sessionId,
    String? parentTaskId,
    String? sourceId,
  }) {
    final id = 'task_${++_counter}_${DateTime.now().millisecondsSinceEpoch}';
    // Prep-run correlation (#575/#2171): a task created inside an idle-prep
    // run without an explicit teaching session inherits the run's attribution
    // id in the dedicated [LlmTask.attributionId] field, never in sessionId
    // (which stays reserved for real TutorSession ids). Callers with an
    // explicit sessionId (e.g. foreground lesson turns) are never re-stamped.
    final ambientAttribution = Zone.current[prepAttributionKey] as String?;
    _tasks.add(LlmTask(
      id: id,
      feature: feature,
      modelId: modelId,
      startTime: DateTime.now(),
      description: description,
      taskType: taskType,
      sourceId: sourceId,
      sessionId: sessionId,
      attributionId: sessionId == null ? ambientAttribution : null,
      parentTaskId: parentTaskId,
    ));
    (Zone.current[runTaskScopeKey] as RunTaskScope?)?._add(id);
    _pruneTasksOverCap();
    _persist();
    _notify();
    return id;
  }

  /// Maximum retained tasks. When the list exceeds the cap only
  /// terminal tasks (done/failed/cancelled) are pruned, oldest first;
  /// running/queued tasks are never evicted (#1039), so the list may
  /// legitimately exceed the cap while many tasks are in flight.
  ///
  /// A terminal child of a still-running aggregated parent is also
  /// protected (#2780): portal totals count the children while the parent
  /// runs, so evicting a finished child mid-run would silently drop its
  /// spend from both the totals and the parent's end-of-run attribution
  /// sweep. Once the parent is terminal its children prune normally, so
  /// the cap still bounds memory when no parent is running. Ownership is
  /// explicit lineage ([LlmTask.parentTaskId]) or the prep attribution
  /// stamp (`sessionId == parent.id`, #575/#2003) — never guessed from
  /// time windows or matching sums.
  static const int _maxTasks = 1000;

  static bool _isTerminal(LlmTaskStatus status) =>
      status == LlmTaskStatus.done ||
      status == LlmTaskStatus.failed ||
      status == LlmTaskStatus.cancelled;

  /// Whether [task] belongs to a parent that is still in flight: the
  /// explicit [LlmTask.parentTaskId] when set, else the attribution stamp
  /// [LlmTask.sessionId] naming the parent task (#2780). A sessionId that
  /// names no live task (e.g. a lesson session) never protects.
  bool _belongsToRunningParent(LlmTask task) {
    final ownerId = task.parentTaskId ?? task.sessionId;
    if (ownerId == null || ownerId == task.id) return false;
    return _tasks.any(
      (t) => t.id == ownerId && !_isTerminal(t.status),
    );
  }

  void _pruneTasksOverCap() {
    while (_tasks.length > _maxTasks) {
      // _tasks is append-ordered, so the first prunable entry is the
      // oldest terminal task not owned by a running parent (#2780).
      final idx = _tasks.indexWhere(
        (t) => _isTerminal(t.status) && !_belongsToRunningParent(t),
      );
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
    // Terminal states are sticky (#170): a late completion must not
    // rewrite a done/failed row either (cancelled is handled above).
    if (_isTerminal(task.status)) return;
    _tasks[idx] = task.copyWith(
      status: LlmTaskStatus.done,
      endTime: DateTime.now(),
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
    );
    _persist();
    _notify();
  }

  /// Completes [taskId] with the real input/output token split alongside the
  /// totals. Separate from [completeTask] so existing subclasses overriding
  /// [completeTask] keep compiling and behaving (same pattern as
  /// [completeAggregatedTask]). The split lets the idle-prep bridge record
  /// any unmetered delta with real counts instead of a fabricated ratio
  /// (#1289).
  void completeTaskWithTokenSplit(
    String taskId, {
    int tokensUsed = 0,
    int inputTokens = 0,
    int outputTokens = 0,
    double estimatedCost = 0.0,
  }) {
    completeTask(
      taskId,
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
    );
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(
      inputTokens: inputTokens,
      outputTokens: outputTokens,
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

  /// Attributes the spend of [parentTaskId]'s per-call children to it and
  /// returns the totals for the caller's meter bridge (#2211).
  ///
  /// A child is any task whose [LlmTask.attributionId] (legacy records:
  /// [LlmTask.sessionId]) equals [attributionSessionId] - the id stamped
  /// from [prepAttributionKey] on
  /// tasks created inside the run (#575) - excluding the parent itself. This
  /// is the single attribution predicate shared by the agent surfaces;
  /// callers must not re-implement the sweep.
  ///
  /// When [completeParent] is true the parent is completed through
  /// [completeAggregatedTask] (#889). When false the parent keeps its
  /// current status - a run that ends in failure must stay failed - but
  /// still receives the totals and the aggregated-parent flag, so portal
  /// totals count the children once instead of parent + children.
  AttributedTaskUsage attributeRunSpend(
    String parentTaskId, {
    required String attributionSessionId,
    bool completeParent = true,
  }) {
    var tokensUsed = 0;
    var estimatedCost = 0.0;
    var inputTokens = 0;
    var outputTokens = 0;
    final childTaskIds = <String>[];
    for (final task in _tasks) {
      if (task.id == parentTaskId ||
          (task.attributionId ?? task.sessionId) != attributionSessionId) {
        continue;
      }
      // Nested prep parents summarize calls already counted here.
      if (task.isAggregatedParent) continue;
      tokensUsed += task.tokensUsed;
      estimatedCost += task.estimatedCost;
      inputTokens += task.inputTokens;
      outputTokens += task.outputTokens;
      childTaskIds.add(task.id);
    }
    final usage = AttributedTaskUsage(
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      childTaskIds: List.unmodifiable(childTaskIds),
    );
    final idx = _tasks.indexWhere((t) => t.id == parentTaskId);
    if (idx == -1) {
      _logger.w(
        'attributeRunSpend called for unknown task $parentTaskId; '
        'returning child totals only',
      );
      if (completeParent) {
        // Keep the old idle-prep contract: completion is still delegated to
        // [completeTask] so subclasses/fakes observe it (it logs and no-ops
        // for a truly unknown id).
        completeAggregatedTask(
          parentTaskId,
          tokensUsed: tokensUsed,
          estimatedCost: estimatedCost,
        );
      }
      return usage;
    }
    if (completeParent) {
      completeAggregatedTask(
        parentTaskId,
        tokensUsed: tokensUsed,
        estimatedCost: estimatedCost,
      );
    } else {
      _tasks[idx] = _tasks[idx].copyWith(
        tokensUsed: tokensUsed,
        estimatedCost: estimatedCost,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        isAggregatedParent: true,
      );
      _persist();
      _notify();
    }
    return usage;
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
    // A late failure must not overwrite an earlier failure's error (#170).
    // A done row is deliberately still updatable: the streaming catch
    // meters the partial usage first (completing the row) and only then
    // marks the stream failed.
    if (task.status == LlmTaskStatus.failed) return;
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
  /// Only failed tasks can be retried: the manager is a ledger with no
  /// handle on the original operation, so re-running anything else would
  /// duplicate live work. Never creates a task itself: a fresh `queued`
  /// [LlmTask] with no owner to start it is a dead record that accumulates
  /// as phantom "active" work while the original failure stays (#2127).
  /// When no handler is registered, the retry is refused.
  ///
  /// Returns the retried task's id when the handler accepted it, `''` when
  /// the task does not exist, is not failed or has no handler (the portal
  /// keeps its Retry affordance hidden or shows the refusal snackbar).
  String retryTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      _logger.w('retryTask called for unknown task $taskId; ignoring');
      return '';
    }
    final oldTask = _tasks[idx];
    if (oldTask.status != LlmTaskStatus.failed) {
      _logger.w(
        'Cannot retry task ${oldTask.id} with status '
        '${oldTask.status.name}; only failed tasks can be retried',
      );
      return '';
    }
    final handler = onRetry;
    if (handler == null) {
      _logger.w(
        'retryTask called for $taskId but no retry handler is registered; '
        'refusing to create an unowned queued task',
      );
      return '';
    }
    handler(oldTask);
    return oldTask.id;
  }

  /// Optional handler registered by the service that produced the work,
  /// invoked by [retryTask] with the failed task. Null means nothing can
  /// re-run the work, so retries are refused (and the portal hides the
  /// Retry affordance via [canRetry]) instead of queueing a dead task.
  void Function(LlmTask task)? onRetry;

  /// Which failed tasks the [onRetry] handler can actually re-run. Null means
  /// all of them.
  bool Function(LlmTask task)? retryableTask;

  /// Whether a [retryTask] handler is registered.
  bool get canRetry => onRetry != null;

  /// Whether Retry would do anything for [task].
  bool canRetryTask(LlmTask task) =>
      canRetry && (retryableTask?.call(task) ?? true);

  void Function(String feature, String error)? onTaskFailed;

  final List<VoidCallback> _listeners = [];
  void addListener(VoidCallback listener) => _listeners.add(listener);
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
  void _notify() {
    _revision++;
    // A copy: a listener may remove itself while being notified (#1932).
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }
}
