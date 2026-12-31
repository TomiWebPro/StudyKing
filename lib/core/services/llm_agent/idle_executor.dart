// ignore_for_file: discarded_futures, unawaited_futures
import 'package:studyking/core/data/box_memory_owner.dart';
import 'package:studyking/core/data/box_rewrite.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart'
    show PreparationGate;
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/llm_agent/agent_tool.dart'
    show prepReservationKey;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart' show LlmUsageMeter;
import 'package:studyking/core/services/prep_budget.dart'
    show PrepBudget, PrepBudgetService, PrepCategory, PrepReservation;
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/services/init_gate.dart';

/// Rebuilds the executable closure for an [IdleTask] that was restored from
/// persistence without one.
///
/// Closures cannot be serialized to Hive (Vision Next-Term §4.1: "the task
/// closure must be reconstructed from taskType/feature, not serialized
/// directly"). Services that own a class of prep task register a
/// [TaskReconstructor] with the [IdleExecutor]; at execution time the executor
/// consults it to (re)attach a fresh closure for any restored task that carries
/// a `feature`/`jobId` it recognises. Returns `null` when the task cannot be
/// resumed in this process (e.g. it belonged to a service that has no
/// registered reconstructor).
typedef TaskReconstructor = IdleTaskAction? Function(IdleTask task);

typedef IdleTaskAction = Future<Result<void>> Function();

/// Serialisable description of a deferred agent prep-tool call.
///
/// [AgentLoop] persists this JSON in [IdleTask.payload] when it defers a
/// `PrepTool`; after a restart the owning agent registers a
/// [TaskReconstructor] that decodes it and re-attaches the tool closure, and
/// the executor can terminally fail a task whose agent is not present in the
/// process instead of leaving it at the head of the shared queue forever
/// (issue #1827).
class AgentPrepToolPayload {
  static final Logger _logger = const Logger('AgentPrepToolPayload');

  /// Payload discriminator written into [IdleTask.payload].
  static const String kind = 'agent_prep_tool';

  final String toolName;
  final Map<String, dynamic> args;

  const AgentPrepToolPayload({required this.toolName, required this.args});

  String encode() => jsonEncode({'kind': kind, 'tool': toolName, 'args': args});

  /// Decodes [payload] when it is an agent prep-tool payload; returns null for
  /// absent/malformed blobs and for payloads owned by another reconstructor.
  static AgentPrepToolPayload? tryParse(String? payload) {
    if (payload == null) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['kind'] != kind) return null;
      final toolName = decoded['tool'];
      if (toolName is! String || toolName.isEmpty) return null;
      final rawArgs = decoded['args'];
      return AgentPrepToolPayload(
        toolName: toolName,
        args: rawArgs is Map
            ? Map<String, dynamic>.from(rawArgs)
            : <String, dynamic>{},
      );
    } catch (e) {
      _logger.w('Ignoring unparseable idle-task payload', e);
      return null;
    }
  }
}

/// Why a queued [IdleTask] has not started yet.
///
/// Vision Next-Term §4.2 requires prep jobs to be visible as
/// `queued → running → done/failed` in the task-manager portal. A job that a
/// gate defers used to leave no trace anywhere a student could see (only a
/// debug log), so the portal looked idle while prep was merely paused.
/// Recording the reason on the task lets the portal say *why* the work is
/// waiting and offer cancel / try-now affordances.
enum PrepDeferralReason {
  /// Inside the student's quiet-hours window.
  quietHours,

  /// Device under CPU/battery pressure (§4.3).
  systemLoad,

  /// The student paused prep for this syllabus (§4.2 per-subject opt-in).
  subjectDisabled,

  /// The category's preparation token budget is exhausted (§4.2/§4.4).
  budgetExhausted,

  /// A prep tool asked to be deferred without naming one of the concrete
  /// gates above (e.g. it hit an internal condition and returned the
  /// deferrable marker). Keeps the portal honest: the task is paused, not
  /// queued-and-about-to-run.
  toolRequested,
}

PrepDeferralReason? _parseDeferralReason(Object? name) {
  if (name is! String) return null;
  for (final reason in PrepDeferralReason.values) {
    if (reason.name == name) return reason;
  }
  return null;
}

class IdleTask {
  static final Logger _logger = const Logger('IdleTask');

  /// Error prefix marking a prep result the tool asked to defer (e.g. a
  /// budget or subject gate hit inside the tool). [runPrep] encodes it;
  /// [IdleExecutor] decodes it to keep the task queued instead of failing it.
  static const String deferrableMarker = 'deferrable:';

  /// Fresh and restored prep tasks share the same success and failure contract.
  static Future<Result<void>> runPrep(
    Future<Map<String, dynamic>> Function() task,
  ) async {
    try {
      final result = await task();
      if (result['success'] == true) return Result.success(null);
      final error = result['error'] ?? result['message'] ?? 'Prep tool returned failure';
      if (result['deferrable'] == true) {
        // Preserve the tool's own gate reason (when it names one) so the
        // portal shows *why* the task is paused instead of a generic queued
        // state (issue #1684).
        final reason = _parseDeferralReason(result['deferralReason']);
        final reasonPrefix = reason != null ? '${reason.name}:' : '';
        return Result.failure('$deferrableMarker$reasonPrefix$error');
      }
      return Result.failure(error.toString());
    } catch (e, stackTrace) {
      _logger.w('Prep tool execution failed', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  /// Decodes a [runPrep] deferrable failure into the tool-supplied reason
  /// (when present) and its human-readable message.
  ///
  /// The encoded shape is `deferrable:<reasonName>:<message>` when the tool
  /// named a [PrepDeferralReason], or `deferrable:<message>` otherwise.
  static ({PrepDeferralReason? reason, String message}) parseDeferrable(
    String error,
  ) {
    final rest = error.startsWith(deferrableMarker)
        ? error.substring(deferrableMarker.length)
        : error;
    final separator = rest.indexOf(':');
    if (separator > 0) {
      final reason = _parseDeferralReason(rest.substring(0, separator).trim());
      if (reason != null) {
        return (reason: reason, message: rest.substring(separator + 1).trim());
      }
    }
    return (reason: null, message: rest.trim());
  }

  final String id;
  final String description;
  final DateTime createdAt;

  /// Executable closure. NOT persisted: functions cannot be serialised to
  /// Hive. Restored tasks carry `null` here and are re-attached via the
  /// [IdleExecutor]'s [TaskReconstructor] at execution time. Mutable so the
  /// reconstructor can set it after construction.
  IdleTaskAction? taskFn;

  final bool requiresHeavy;
  final String? taskType;
  final String? feature;

  /// Subject this prep task belongs to, for per-subject opt-in enforcement
  /// (Vision Next-Term §4.2 "per-syllabus opt-in"). When non-null and the
  /// subject has been disabled by the student, the [IdleExecutor] defers the
  /// task so no tokens are spent on a syllabus the student paused.
  final String? subjectId;

  /// Optional opaque identifier linking this idle task to the durable entity
  /// that owns it (e.g. a `BulkIngestionJob.id`). The owning service's
  /// [TaskReconstructor] uses it to look up the config needed to rebuild the
  /// executable closure after a restart.
  final String? jobId;

  /// Optional serialisable payload blob carrying whatever extra context a
  /// [TaskReconstructor] needs to rebuild the closure (Vision Next-Term §4.1
  /// PrepTool registry - the taskType/feature key, plus a payload). Stored as
  /// a raw string so future tools can evolve their own encoding without a new
  /// adapter.
  final String? payload;

  bool isRunning;
  bool isCompleted;
  String? error;

  /// How many times this task has started execution. Incremented on every
  /// attempt and persisted, so a failure history survives restarts and a
  /// poisoned task can be diagnosed (and is never retried forever).
  int attempts;

  /// Reason this task is currently waiting, or `null` when no gate is
  /// deferring it (e.g. it is about to run, or it already ran).
  ///
  /// Mutated by [IdleExecutor] on every deferral and cleared when execution
  /// starts, so the task-manager portal can render
  /// `queued (deferred: quiet hours / device load / subject paused / budget)`
  /// instead of hiding paused prep work (Vision Next-Term §4.2).
  PrepDeferralReason? deferredReason;

  /// Pre-run token estimate supplied by the enqueuing [PrepTool] so the
  /// [IdleExecutor] budget gate can consult
  /// [PrepBudgetService.canSpend] *before* creating the parent
  /// [LlmTask] on [LlmTaskManager]. When both are zero (the default) the
  /// estimate-based category-cap check is skipped, but the prep-budget
  /// master switch ("Prepare while I'm away") is still enforced: a
  /// zero-estimate prep task defers whenever the switch is off
  /// (issue #884).
  final int estimatedInputTokens;
  final int estimatedOutputTokens;

  IdleTask({
    required this.id,
    required this.description,
    required this.createdAt,
    this.taskFn,
    this.requiresHeavy = false,
    this.taskType,
    this.feature,
    this.subjectId,
    this.jobId,
    this.payload,
    this.isRunning = false,
    this.isCompleted = false,
    this.error,
    this.deferredReason,
    this.attempts = 0,
    this.estimatedInputTokens = 0,
    this.estimatedOutputTokens = 0,
  });

  /// Serialisable snapshot used for Hive persistence. The `taskFn` closure is
  /// intentionally excluded - it is reconstructed at load time via the
  /// [TaskReconstructor].
  Map<String, dynamic> toPersistJson() => {
        'id': id,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
        'requiresHeavy': requiresHeavy,
        'taskType': taskType,
        'feature': feature,
        'subjectId': subjectId,
        'jobId': jobId,
        'payload': payload,
        'isRunning': isRunning,
        'isCompleted': isCompleted,
        'error': error,
        'deferredReason': deferredReason?.name,
        'attempts': attempts,
        'estimatedInputTokens': estimatedInputTokens,
        'estimatedOutputTokens': estimatedOutputTokens,
      };

  factory IdleTask.fromPersistJson(Map<String, dynamic> json) => IdleTask(
        id: json['id'] as String,
        description: json['description'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        requiresHeavy: json['requiresHeavy'] as bool? ?? false,
        taskType: json['taskType'] as String?,
        feature: json['feature'] as String?,
        subjectId: json['subjectId'] as String?,
        jobId: json['jobId'] as String?,
        payload: json['payload'] as String?,
        // A task that was `isRunning` at termination never reached completion;
        // reset it so the next poll retries it instead of skipping it.
        isRunning: false,
        isCompleted: json['isCompleted'] as bool? ?? false,
        error: json['error'] as String?,
        // A persisted deferral reason is only informational; the executor
        // re-evaluates every gate on the next poll and overwrites it then.
        deferredReason: _parseDeferralReason(json['deferredReason']),
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        estimatedInputTokens: (json['estimatedInputTokens'] as num?)?.toInt() ?? 0,
        estimatedOutputTokens: (json['estimatedOutputTokens'] as num?)?.toInt() ?? 0,
      );
}

class IdleExecutor with InitGate implements BoxMemoryOwner {
  static final Logger _logger = const Logger('IdleExecutor');

  /// Maximum execution attempts for one idle task before it is given up as
  /// poisoned (issue #1685).
  ///
  /// [IdleTask.attempts] is persisted and incremented on every start, but a
  /// task that crashes the process is restored with `isRunning` reset and
  /// would be retried forever otherwise. Once a task reaches this cap it is
  /// marked terminal with an explanatory error instead of being re-run.
  static const int maxAttempts = 3;

  final LlmTaskManager? _llmTaskManager;
  final SystemMonitorService? _systemMonitor;

  /// Bridges aggregate prep spend to the [LlmUsageMeter] so that
  /// [PrepBudgetService.spendingByCategory] attributes off-period work to the
  /// correct prep category (Vision Next-Term §4.2/§4.4). Without this bridge,
  /// individual LLM calls inside a prep pipeline record on the meter under
  /// sub-feature task types (e.g. `classification`), and the parent task's
  /// `feature`/`taskType` (e.g. `pdf_ingestion`) is invisible to the budget
  /// layer - spendByCategory reads zero for the category the student configured.
  final LlmUsageMeter? _usageMeter;

  /// Optional callback consulted before running a task. When it returns true
  /// the task is left in the queue and retried on the next poll, implementing
  /// vision Next-Term §4.2 quiet-hours: heavy prep defers so the student is
  /// not disturbed at night. Inject in tests with a stubbed [DateTime] for a
  /// deterministic fake-clock (e.g. 2am within a 22-8 window).
  ///
  /// Non-final so [updatePrepBudget] can refresh it when the student edits
  /// quiet hours without rebuilding the executor (issue #574).
  bool Function(DateTime now)? _shouldDeferForQuietHours;

  /// Optional callback consulted before running a task that carries a
  /// [IdleTask.subjectId]. When it returns false the task is left in the queue
  /// (deferred) and no tokens are spent, realising vision Next-Term §4.2
  /// "per-syllabus opt-in": a student who toggles a subject off gets no prep
  /// for that syllabus while away. Inject in tests with a predicate mirroring a
  /// `PrepBudget` whose `disabledSubjects` contains the subject. When `null` but
  /// [preparationGate] is non-null, the gate's reactive predicates are used
  /// instead — eliminating the race condition where capture-by-construction sees
  /// an empty `disabledSubjects` during async budget load.
  final bool Function(String subjectId)? _isPrepEnabledForSubject;

  /// Reactive preparation gate providing freshly-computed per-subject predicates.
  /// When present, takes precedence over [_isPrepEnabledForSubject] for the
  /// subject-opt-in check so that async budget loads never leave disabled subjects
  /// unguarded (Vision Next-Term §4.2).
  final PreparationGate? _preparationGate;

  /// Vision Next-Term §4.2 prep-budget gate. When present,
  /// [_tryExecuteNext] consults [PrepBudgetService.canSpend] *before*
  /// creating the parent [LlmTask] on [LlmTaskManager], so that an
  /// exhausted category cap defers the task (task stays `queued`) instead
  /// of starting the task and only failing at the [PrepTool.execute] level.
  /// Inject in tests with a fake whose `canSpend` can be toggled.
  ///
  /// Non-final so [updatePrepBudget] can point it at the edited budget
  /// without rebuilding the executor (issue #574).
  PrepBudgetService? _prepBudgetService;

  /// Ordered closure reconstructors consulted lazily by [_tryExecuteNext] for
  /// tasks restored from persistence with no executable [IdleTask.taskFn]
  /// (Vision Next-Term §4.1: the closure must be rebuilt from taskType/feature,
  /// never serialised). Each owning service registers its own reconstructor
  /// via [addTaskReconstructor] once its durable state has been restored; the
  /// executor tries them in registration order and runs the first closure
  /// returned. A single shared slot silently dropped one owner's restored
  /// tasks when a second owner registered (issue #573), so registration is
  /// additive across owners. Within one owner, re-registration replaces the
  /// previous entry and the returned disposer releases it on teardown
  /// (issue #2214), so repeated attach/init cycles cannot grow the registry or
  /// leave a disposed service's closure behind. [setTaskReconstructor] is kept
  /// only as a legacy alias that replaces the whole list.
  final List<({Object? owner, TaskReconstructor reconstruct})>
      _taskReconstructors = [];

  /// Callbacks invoked by [cancelQueuedTask] before a waiting task is
  /// removed, so the durable owner of the task can mirror the cancel onto
  /// its entity (issue #577: cancelling a queued ingestion task from the
  /// portal must also cancel the bulk-ingestion job it belongs to).
  /// Additive like [_taskReconstructors]: registering never drops another
  /// owner's handler.
  final List<void Function(IdleTask task)> _taskCancellationHandlers = [];

  final List<IdleTask> _queue = [];
  int _counter = 0;
  Timer? _idleCheckTimer;
  bool _isExecuting = false;

  /// Set by [dispose]; once true this instance never picks up work again.
  /// Guards the issue-#574 double-run: with one executor per container
  /// lifetime the in-flight task's post-await continuation finishes on THIS
  /// instance, and no second instance restores the same persisted task as
  /// re-runnable mid-flight.
  bool _disposed = false;

  // --- Hive persistence (Vision Next-Term §4.2: queue survives termination) ---
  /// Backing Hive box. Injectable for tests via [attachBox]/[boxForTesting]
  /// (hand-written fake boxes); production callers leave it null and [init]
  /// opens the real box.
  Box? _box;
  // True once the in-flight init has finished (successfully or not).
  // enqueue/execution only await the init future while it is still pending
  // (issue #894), so the common no-init / init-done paths keep their
  // synchronous behaviour.
  bool _initDone = false;
  // Trailing save future: serialises box writes so overlapping mutations
  // cannot interleave their clear/put sequences (mirrors LlmTaskManager).
  Future<void> _saveChain = Future<void>.value();

  /// Completes once every box save scheduled so far has finished.
  @visibleForTesting
  Future<void> get persistenceComplete => _saveChain;

  /// Attaches [box] as the persistence box without opening real Hive storage.
  /// Lets tests exercise save failures (e.g. a box whose `put` throws) and
  /// assert that enqueue reports them to the caller (issue #1643).
  @visibleForTesting
  void attachBox(Box<dynamic> box) {
    _box = box;
  }

  /// Completes once the in-flight [init()] (box open + queue restore) has
  /// finished. Lets tests deterministically await the fire-and-forget init()
  /// that [AgentFactory.create] invokes, so they can prove the box is opened by
  /// production code rather than by an explicit test-side init() call.
  /// Resolves immediately (as a completed future) if init() was never called.
  @visibleForTesting
  Future<void> get initComplete => ready;

  /// Whether the background polling timer spawned by [startIdleMonitoring] is
  /// currently live. True between [startIdleMonitoring] and [stopIdleMonitoring];
  /// false otherwise (including before monitoring starts and after disposal).
  /// Used by provider tests to assert the timer is cancelled on scope teardown
  /// (Vision Next-Term §4.3/§4.4).
  @visibleForTesting
  bool get isMonitoring => _idleCheckTimer?.isActive == true;

  IdleExecutor({
    LlmTaskManager? llmTaskManager,
    SystemMonitorService? systemMonitor,
    bool Function(DateTime now)? shouldDeferForQuietHours,
    bool Function(String subjectId)? isPrepEnabledForSubject,
    PreparationGate? preparationGate,
    LlmUsageMeter? usageMeter,
    PrepBudgetService? prepBudgetService,
    TaskReconstructor? taskReconstructor,
  })  : _llmTaskManager = llmTaskManager,
        _systemMonitor = systemMonitor,
        _shouldDeferForQuietHours = shouldDeferForQuietHours,
        _isPrepEnabledForSubject = isPrepEnabledForSubject,
        _preparationGate = preparationGate,
        _usageMeter = usageMeter,
        _prepBudgetService = prepBudgetService {
    if (taskReconstructor != null) {
      addTaskReconstructor(taskReconstructor);
    }
  }

  /// Opens the idle-tasks box and restores any queued/running tasks left over
  /// from a previous process. Restored tasks carry no executable closure; they
  /// are re-attached lazily by [_tryExecuteNext] via [_taskReconstructors].
  ///
  /// This is invoked fire-and-forget by owning providers/factories (mirroring
  /// `ingestion_providers.dart:179`), so it must never throw: an unawaited
  /// failure here would surface as an unhandled async error and crash the app.
  /// When the box cannot be opened (e.g. Hive is not initialised, or a test
  /// runs without Hive), the failure is logged and persistence is disabled
  /// until a later call retries: a failed open is never cached, so init() can
  /// recover once Hive becomes available (issue #2400). Idempotent otherwise:
  /// concurrent/retry calls share the same in-flight future (see
  /// [initComplete]).
  Future<void> init() {
    // The gate caches its attempt (master's InitGate), so a failed open must
    // be cleared before retrying; otherwise the second init() would be a
    // no-op and persistence could never recover (issue #2400).
    if (initFailed) resetInitForRetry();
    return initOnce(_doInit);
  }

  @override
  Logger get initLogger => _logger;

  @override
  String get initLabel => 'IdleExecutor';

  @override
  String get initFailureMessage =>
      'IdleExecutor.init could not open the idle-tasks box; '
      'persistence disabled until the next init() retries';

  Future<void> _doInit() async {
    // Never cache a failed open (issue #2400): the completed future would
    // make every later init() a no-op for the process lifetime, so
    // persistence could not recover once Hive becomes available (startup,
    // sign-in). init() clears the failed attempt before retrying; meanwhile
    // the queue keeps working in memory. The InitGate logs the failure and
    // records initFailed - the open failure propagates from here, and _box
    // stays null because the assignment below only happens on success. This
    // file must not raise the raw throw itself (architecture #208).
    var restoredCount = 0;
    try {
      _box ??= await HiveInitializer.box<dynamic>(HiveBoxNames.idleTasks);
      restoredCount = _loadFromBox();
    } finally {
      _initDone = true;
    }
    // Consumers (e.g. the prep portal) register their listener before this
    // fire-and-forget init completes and render once from the initially empty
    // queue. Notify after `_initDone` is set (a listener may enqueue, which
    // must not await this very init future) and only when something was
    // actually restored, so restored tasks reach listeners exactly like
    // `LlmTaskManager.init` does for its tasks (#1928 / #1040).
    if (restoredCount > 0) _notify();
  }

  /// Registers an additional closure reconstructor consulted by
  /// [_tryExecuteNext] for tasks restored without an executable
  /// [IdleTask.taskFn]. Owning services call this from their own `init()`
  /// after they have restored the durable state the reconstructor needs to
  /// look up. Reconstructors are tried in registration order; the first
  /// non-null closure wins. Registering never removes another owner's
  /// reconstructor (issue #573).
  ///
  /// When [owner] is supplied, an earlier registration from the same owner is
  /// replaced instead of appended (issue #2214: TutorService re-attaches on
  /// every TutorScreen visit and BulkIngestionService registers on every
  /// provider build, so the registry used to grow for the process lifetime).
  /// The returned disposer removes exactly this registration; owning services
  /// call it from `dispose()` so a torn-down owner is never consulted again.
  VoidCallback addTaskReconstructor(
    TaskReconstructor reconstructor, {
    Object? owner,
  }) {
    if (owner != null) {
      _taskReconstructors.removeWhere((entry) => identical(entry.owner, owner));
    }
    final entry = (owner: owner, reconstruct: reconstructor);
    _taskReconstructors.add(entry);
    var removed = false;
    return () {
      if (removed) return;
      removed = true;
      _taskReconstructors.remove(entry);
    };
  }

  /// Number of live reconstructor registrations. Re-registering an owner
  /// replaces its entry, so re-attaching a service must not change this.
  @visibleForTesting
  int get taskReconstructorCount => _taskReconstructors.length;

  /// Legacy single-slot registration: replaces every registered reconstructor
  /// with [reconstructor] (or clears the list when null). Prefer
  /// [addTaskReconstructor] — replacing the list drops other owners'
  /// restored tasks (issue #573). Kept for backward-compatible callers.
  void setTaskReconstructor(TaskReconstructor? reconstructor) {
    _taskReconstructors.clear();
    if (reconstructor != null) {
      addTaskReconstructor(reconstructor);
    }
  }

  /// Unregisters a reconstructor previously added with
  /// [addTaskReconstructor] (e.g. when the agent that registered it is
  /// disposed). No-op when it was never registered.
  void removeTaskReconstructor(TaskReconstructor reconstructor) {
    _taskReconstructors.removeWhere(
      (entry) => entry.reconstruct == reconstructor,
    );
  }

  /// Registers a callback invoked by [cancelQueuedTask] when a waiting task
  /// is cancelled, before the task is removed from the queue. Owning services
  /// use it to cancel the durable entity behind the task (issue #577: a
  /// portal cancel of a queued ingestion task must not orphan its
  /// bulk-ingestion job). Handlers are additive; a throwing handler is
  /// logged and never blocks the cancel or the remaining handlers.
  void addTaskCancellationHandler(void Function(IdleTask task) handler) {
    _taskCancellationHandlers.add(handler);
  }

  /// Refreshes the prep-budget gates in place when the student edits the
  /// budget, so the owning provider never has to rebuild (and dispose) this
  /// executor mid-run (issue #574). Rebuilds the [PrepBudgetService] around
  /// the same meter and re-binds the quiet-hours predicate to [budget].
  void updatePrepBudget(PrepBudget budget, {PrepBudgetService? service}) {
    final meter = _usageMeter;
    if (service != null) {
      _prepBudgetService = service;
    } else if (meter != null) {
      _prepBudgetService = PrepBudgetService(meter: meter, budget: budget);
    }
    _shouldDeferForQuietHours = budget.shouldDeferForQuietHours;
  }

  /// Restores persisted tasks into the queue and returns how many were
  /// restored. Callers use the count to decide whether listeners need a
  /// notification (#1928).
  ///
  /// [replace] is the external-mutation reload (#3773): the box is
  /// authoritative (cleared or restored behind our back), so the stale
  /// mirror is dropped first. Running tasks are dropped too: keeping
  /// them would let the next save write them back into a cleared box.
  int _loadFromBox({bool replace = false}) {
    final box = _box;
    if (box == null || !box.isOpen) return 0;
    // Merge restored tasks by id instead of clearing the live queue
    // (issue #894): init() is fire-and-forget, so tasks may already have
    // been enqueued — or be running — while the box was opening. Those
    // live tasks must survive the restore. A live task wins over a
    // persisted snapshot with the same id because it carries the
    // executable closure (and may currently be running).
    //
    // [replace] is the external-mutation reload (#3773): the box is
    // authoritative (cleared or restored behind our back), so the stale
    // mirror is dropped first. Running tasks are dropped too: keeping
    // them would let the next save write them back into a cleared box.
    if (replace) _queue.clear();
    final knownIds = {for (final task in _queue) task.id};
    var restoredCount = 0;
    for (final entry in box.values) {
      if (entry is Map) {
        try {
          final restored =
              IdleTask.fromPersistJson(Map<String, dynamic>.from(entry));
          if (knownIds.contains(restored.id)) continue;
          _queue.add(restored);
          knownIds.add(restored.id);
          restoredCount++;
        } catch (e) {
          _logger.w('Failed to restore an idle task from box', e);
        }
      }
    }
    if (restoredCount > 0) {
      // Oldest first, so work persisted by a previous process runs before
      // tasks enqueued while the box was opening (FIFO by enqueue time).
      _queue.sort((a, b) {
        final byCreatedAt = a.createdAt.compareTo(b.createdAt);
        return byCreatedAt != 0 ? byCreatedAt : a.id.compareTo(b.id);
      });
      _logger.d('Restored $restoredCount idle task(s) from persistence');
    }
    // Restore the monotonic counter from the highest stored id so newly
    // generated ids never collide with restored ones across a restart
    // (mirrors LlmTaskManager._loadFromBox). Never move the counter
    // backwards: tasks enqueued before/during init may already have used
    // higher ids.
    if (_queue.isNotEmpty) {
      final maxId = _queue.map((t) {
        final parts = t.id.split('_');
        return parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      }).fold(0, (a, b) => a > b ? a : b);
      if (maxId > _counter) _counter = maxId;
    }
    return restoredCount;
  }

  @override
  Set<String> get ownedBoxNames => {HiveBoxNames.idleTasks};

  /// Runs an external mutation of the idle-tasks box (sign-out clear, backup
  /// restore) between saves and reloads the in-memory queue afterwards, so
  /// the next save cannot resurrect cleared tasks or overwrite restored ones
  /// (#3773).
  @override
  Future<T> runWithBoxQuiesced<T>(Future<T> Function() action) {
    final result = Completer<T>();
    _saveChain = _saveChain.then((_) async {
      T? value;
      Object? error;
      StackTrace? stackTrace;
      try {
        value = await action();
      } catch (e, st) {
        error = e;
        stackTrace = st;
      }
      await ready;
      _loadFromBox(replace: true);
      _notify();
      if (error != null) {
        result.completeError(error, stackTrace);
      } else {
        result.complete(value as T);
      }
    });
    return result.future;
  }

  /// Test seam: injects the backing box directly (a hand-written fake with
  /// a gated `put`) so a save can be held mid-flight while the live queue is
  /// mutated, proving the save writes its snapshot (issue #1037).
  @visibleForTesting
  set boxForTesting(Box<dynamic> box) => _box = box;

  /// Writes the full queue to the box, reporting write failures instead of
  /// swallowing them (issue #1643). Returns success when no box is attached
  /// (e.g. tests), matching the previous no-op behaviour.
  Future<Result<void>> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) return Result.success(null);
    try {
      // Snapshot before the first await (issue #1037): enqueue/cancel/
      // removeTasksWhere mutate _queue synchronously while this save is
      // suspended on a Hive write, and iterating the live list across those
      // awaits threw ConcurrentModificationError, aborting the save with a
      // partially written box. The chained follow-up save still persists
      // the newer state afterwards.
      //
      // rewriteBox serialises every write (issue #1643): new values go in
      // first and stale keys are removed last, so no unawaited clear can
      // interleave with the puts and drop just-written tasks.
      final snapshot = List<IdleTask>.of(_queue);
      await rewriteBox(box, {
        for (final task in snapshot) task.id: task.toPersistJson(),
      });
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to persist idle tasks to box', e);
      return Result.failure('Failed to persist idle tasks: $e');
    }
  }

  /// Schedules an ordered box save and returns the outcome of THAT save.
  /// Saves run one after another, each writing the full current state, so
  /// rapid successive mutations coalesce without ever interleaving their
  /// writes. No-op (success) when no box is open (e.g. tests): returning an
  /// already-completed future keeps enqueue from adding a turn to the save
  /// chain when there is nothing to write.
  Future<Result<void>> _persist() {
    final box = _box;
    if (box == null || !box.isOpen) {
      return Future<Result<void>>.value(Result.success(null));
    }
    final save = _saveChain.then((_) => _saveToBox());
    _saveChain = save;
    return save;
  }

  /// Merges idle tasks written to the box by an external writer (e.g. a
  /// backup restore) into the queue, then persists the merged list so a
  /// later save cannot drop them (#557).
  ///
  /// Queued on the save chain so it cannot interleave with an in-flight save.
  Future<void> reloadFromBox() {
    _saveChain = _saveChain.then((_) async {
      _loadFromBox();
      await _saveToBox();
    });
    return _saveChain;
  }

  /// Evicts queued/persisted tasks matching [test] and persists the removal.
  /// Used by owning services (e.g. [BulkIngestionService]) to drop stale tasks
  /// they re-own before re-enqueuing fresh ones after a restart.
  void removeTasksWhere(bool Function(IdleTask task) test) {
    // Never evict the in-flight task (#1895): its finally block updates the
    // same object, and dropping it here loses its persisted state/outcome.
    _queue.removeWhere((task) => !task.isRunning && test(task));
    unawaited(_persist());
    _notify();
  }

  List<IdleTask> get queue => List.unmodifiable(_queue);
  bool get hasPendingTasks => _queue.any((t) => !t.isCompleted && !t.isRunning);

  /// Tasks that are waiting to run (neither running nor completed), including
  /// ones a gate is currently deferring. This is the executor's contribution to
  /// the task-manager portal's "queued" section (Vision Next-Term §4.2): pair it
  /// with [IdleTask.deferredReason] to explain *why* prep is waiting.
  List<IdleTask> get queuedTasks =>
      List.unmodifiable(_queue.where((t) => !t.isCompleted && !t.isRunning));

  /// Removes a waiting task from the queue, e.g. when the student cancels it
  /// from the task portal. A running task is not removed here: its
  /// [IdleTask.taskFn] is already executing, so the portal cancel is delivered
  /// through the parent [LlmTask]'s cancel completer instead (see
  /// [_executeTask], #3846); returns `false` for a running or unknown id.
  ///
  /// Registered [addTaskCancellationHandler] callbacks fire first, while the
  /// task is still in the queue, so owners can cancel their durable entity
  /// before the task disappears (issue #577).
  bool cancelQueuedTask(String taskId) {
    final index = _queue.indexWhere((t) => t.id == taskId);
    if (index == -1 || _queue[index].isRunning) return false;
    final task = _queue[index];
    _notifyOwnersOfCancellation(task);
    // Remove by identity instead of the stale index: a handler may have
    // mutated the queue, and IdleTask has no equality override.
    _queue.remove(task);
    unawaited(_persist());
    _notify();
    return true;
  }

  /// Runs the next queued task immediately if every gate now allows it - the
  /// portal's "try now" action for a student who wants to resume deferred prep
  /// instead of waiting for quiet hours to end or the polling timer to fire.
  ///
  /// When [taskId] is given, only that waiting task is considered: the
  /// student tapped one card, so the oldest task in the queue must never run
  /// instead (issue #2006). Gates still apply to the tapped task; an unknown
  /// or no-longer-waiting id is ignored. No-op while another task is
  /// executing (the poll will pick it up).
  Future<void> retryDeferredNow({String? taskId}) =>
      _tryExecuteNext(onlyTaskId: taskId);

  /// Re-queues the idle task that produced [task] after a portal Retry.
  ///
  /// Registered as [LlmTaskManager.onRetry] by the app-wide executor provider
  /// (#2127): a retried prep task must actually run again, instead of the
  /// manager creating a fresh `queued` [LlmTask] that no component ever
  /// starts. The owning idle task is found through [LlmTask.sourceId], which
  /// [_tryExecuteNext] stamps when it creates the parent task. Unknown or
  /// already-evicted owners are logged and ignored - a retry never guesses.
  Future<void> retryOwnedTask(LlmTask task) async {
    final sourceId = task.sourceId;
    if (sourceId == null) {
      _logger.w(
        'Retry requested for "${task.description}" but no idle task owns it; '
        'ignoring',
      );
      return;
    }
    final index = _queue.indexWhere((t) => t.id == sourceId);
    if (index == -1) {
      _logger.w(
        'Retry requested for idle task "$sourceId" but it is no longer '
        'queued; ignoring',
      );
      return;
    }
    final idleTask = _queue[index];
    idleTask
      ..isCompleted = false
      ..isRunning = false
      ..error = null
      ..deferredReason = null
      // An explicit student Retry grants a fresh attempt budget: a task that
      // already hit the retry cap (#1685) must actually run again instead of
      // being re-failed by the cap check before it ever starts.
      ..attempts = 0;
    _logger.d('Re-queued idle task "$sourceId" after portal retry');
    unawaited(_persist());
    _notify();
    await _tryExecuteNext();
  }

  /// Records that [task] is deferred and why, notifying portal listeners only
  /// when the reason actually changes (the poll re-runs gates every 30s).
  void _markDeferred(IdleTask task, PrepDeferralReason reason) {
    if (task.deferredReason == reason) return;
    task.deferredReason = reason;
    unawaited(_persist());
    _notify();
  }

  Future<void> startIdleMonitoring({Duration interval = const Duration(seconds: 30)}) async {
    _idleCheckTimer?.cancel();
    _idleCheckTimer = Timer.periodic(interval, (_) => _tryExecuteNext());
  }

  void stopIdleMonitoring() {
    _idleCheckTimer?.cancel();
    _idleCheckTimer = null;
  }

  /// Hard cap on the in-memory idle queue. Overflow is handled by
  /// [_evictOverflow], never by dropping arbitrary entries.
  static const int _maxQueueLength = 50;

  /// Enforces [_maxQueueLength] without losing work that can still make
  /// progress (issue #407).
  ///
  /// Only *completed* tasks are evicted. A running task must survive (its
  /// completion and token spend would otherwise never be persisted), and a
  /// task owned by a durable job ([IdleTask.jobId]) must survive so its owner
  /// can still resume or retry it through the portal. Pending tasks - including
  /// ones a gate is deferring - are kept too, because eviction would silently
  /// discard prep the student is still waiting for. When nothing is evictable
  /// the queue is allowed to exceed the cap (correctness over the memory
  /// bound) and the overflow is logged.
  void _evictOverflow() {
    while (_queue.length > _maxQueueLength) {
      final index = _queue.indexWhere(
        (t) => t.isCompleted && !t.isRunning && t.jobId == null,
      );
      if (index == -1) {
        _logger.w(
          'Idle queue holds ${_queue.length} tasks but none is evictable '
          '(no completed, unowned task); keeping pending/running work',
        );
        return;
      }
      final evicted = _queue.removeAt(index);
      _logger.d('Evicted completed idle task "${evicted.description}"');
    }
  }

  /// Enqueues a background task. The returned [Result] reports whether the
  /// queued task was persisted to the box: a failure means the task will run
  /// in-process but is lost on restart (issue #1643).
  Future<Result<void>> enqueue(
    String description,
    Future<void> Function() task, {
    bool requiresHeavy = false,
    String? jobId,
    String? payload,
  }) {
    // If the fire-and-forget init() is still opening the box, wait for the
    // restore before touching the queue so this task cannot be wiped (or
    // overtaken) by it (issue #894). No-op when init was never called or
    // has already finished.
    if (initStarted && !_initDone) {
      return ready.then((_) => _enqueueTask(
            description,
            task,
            requiresHeavy: requiresHeavy,
            jobId: jobId,
            payload: payload,
          ));
    }
    return _enqueueTask(
      description,
      task,
      requiresHeavy: requiresHeavy,
      jobId: jobId,
      payload: payload,
    );
  }

  Future<Result<void>> _enqueueTask(
    String description,
    Future<void> Function() task, {
    required bool requiresHeavy,
    String? jobId,
    String? payload,
  }) {
    final id = 'idle_${++_counter}_${DateTime.now().millisecondsSinceEpoch}';
    _queue.add(IdleTask(
      id: id,
      description: description,
      createdAt: DateTime.now(),
      taskFn: () => Result.capture(task, context: description),
      requiresHeavy: requiresHeavy,
      jobId: jobId,
      payload: payload,
    ));
    _evictOverflow();
    final persistence = _persist();
    // The queue changed: notify even when a task is already running, because
    // _tryExecuteNext returns early then and the running task's finally is the
    // only other notification - the portal would never see this task until the
    // running one finishes (issue #576).
    _notify();
    _tryExecuteNext();
    return persistence;
  }

  /// Enqueues a prep tool. Like [enqueue], the returned [Result] reports
  /// whether the queued task was persisted (issue #1643).
  Future<Result<void>> enqueuePrepTool(
    String description,
    Future<Map<String, dynamic>> Function() task, {
    required bool requiresHeavy,
    required String feature,
    required String taskType,
    String? subjectId,
    int estimatedInputTokens = 0,
    int estimatedOutputTokens = 0,
    String? jobId,
    String? payload,
  }) {
    // Same init-pending guard as [enqueue] (issue #894): never touch the
    // queue while the restore is still in flight.
    if (initStarted && !_initDone) {
      return ready.then((_) => _enqueuePrepTool(
            description,
            task,
            requiresHeavy: requiresHeavy,
            feature: feature,
            taskType: taskType,
            subjectId: subjectId,
            estimatedInputTokens: estimatedInputTokens,
            estimatedOutputTokens: estimatedOutputTokens,
            jobId: jobId,
            payload: payload,
          ));
    }
    return _enqueuePrepTool(
      description,
      task,
      requiresHeavy: requiresHeavy,
      feature: feature,
      taskType: taskType,
      subjectId: subjectId,
      estimatedInputTokens: estimatedInputTokens,
      estimatedOutputTokens: estimatedOutputTokens,
      jobId: jobId,
      payload: payload,
    );
  }

  Future<Result<void>> _enqueuePrepTool(
    String description,
    Future<Map<String, dynamic>> Function() task, {
    required bool requiresHeavy,
    required String feature,
    required String taskType,
    String? subjectId,
    int estimatedInputTokens = 0,
    int estimatedOutputTokens = 0,
    String? jobId,
    String? payload,
  }) {
    final id = 'idle_${++_counter}_${DateTime.now().millisecondsSinceEpoch}';
    _queue.add(IdleTask(
      id: id,
      description: description,
      createdAt: DateTime.now(),
      taskFn: () => IdleTask.runPrep(task),
      requiresHeavy: requiresHeavy,
      feature: feature,
      taskType: taskType,
      subjectId: subjectId,
      estimatedInputTokens: estimatedInputTokens,
      estimatedOutputTokens: estimatedOutputTokens,
      jobId: jobId,
      payload: payload,
    ));
    _evictOverflow();
    final persistence = _persist();
    // Same visibility guarantee as [enqueue] (issue #576).
    _notify();
    _tryExecuteNext();
    return persistence;
  }

  /// Visible so tests can advance deferred tasks without waiting on the
  /// 30s polling timer.
  @visibleForTesting
  Future<void> processNext() => _tryExecuteNext();

  /// Per-task deferral gate: returns why [task] must wait, or `null` when it
  /// may run now. Quiet hours is deliberately NOT part of this helper — it is
  /// a global gate evaluated once for the whole queue in [_tryExecuteNext].
  PrepDeferralReason? _deferralReasonFor(IdleTask task) {
    // Vision Next-Term §4.3: heavy off-period prep must defer when the device
    // is stressed (CPU > 80%, battery < 20%, battery-saver on). The task is
    // left in the queue and retried on the next poll / enqueue.
    if (task.requiresHeavy &&
        _systemMonitor != null &&
        !_systemMonitor.canRunHeavyPrepNow) {
      return PrepDeferralReason.systemLoad;
    }

    // Vision Next-Term §4.2: the "Prepare while I'm away" master switch is
    // evaluated before the per-subject opt-in (issue #2220). [PreparationGate]
    // folds `budget.enabled` into its per-subject predicate, so when prep was
    // off globally every subject-scoped task was reported as "subject paused"
    // and the portal told the student to re-enable the syllabus instead of the
    // master switch. Checking the switch first records the real cause; the
    // subject gate below then only ever means a genuine per-subject opt-out.
    final prepBudget = _prepBudgetService;
    if (prepBudget != null && !prepBudget.isEnabled) {
      _logger.d(
        'Deferring task "${task.description}" - prep master switch off '
        '(Prepare while I\'m away disabled)',
      );
      return PrepDeferralReason.budgetExhausted;
    }

    // Vision Next-Term §4.2: per-subject opt-in. A student may disable prep for
    // a specific syllabus in Settings; such tasks are deferred (never executed,
    // no tokens spent). Uses the reactive preparation gate when present (fresh
    // predicates from async-loaded budget), falling back to the injection-time
    // callback for deterministic test fakes.
    final subjectId = task.subjectId;
    bool? subjectBlocked;
    if (subjectId != null) {
      final gate = _preparationGate;
      if (gate != null) {
        subjectBlocked = !gate.currentState.isPrepEnabledForSubject(subjectId);
      } else {
        subjectBlocked = _isPrepEnabledForSubject != null &&
            !_isPrepEnabledForSubject(subjectId);
      }
    }
    if (subjectBlocked == true) return PrepDeferralReason.subjectDisabled;

    // Vision Next-Term §4.2/§4.4: prep-budget gate. Before creating the parent
    // [LlmTask] on [LlmTaskManager], consult the atomic
    // [PrepBudgetService.tryReserve] with the task's pre-run token estimate.
    // When the category cap is exhausted the task is left in the queue (status
    // `queued`, never `running`/`failed`) and retried on the next poll - so the
    // student sees a deferred task that resumes when the budget window resets,
    // rather than a failure that requires manual retry.
    //
    // The master switch ("Prepare while I'm away") is enforced independently
    // of the estimate (issue #884): when it is off the task defers even if it
    // carries no token estimate, instead of spending unbudgeted tokens. The
    // estimate-based cap check still only applies when an estimate was
    // supplied, so a zero-estimate task on an enabled budget is not blocked
    // by an exhausted cap it never declared against.
    if (_prepBudgetService != null) {
      final prepBudgetService = _prepBudgetService!;
      // A null taskType (tasks from enqueue() or older persisted payloads)
      // is charged to background instead of skipping the cap (issue #2213).
      final taskType = task.taskType ?? LlmTaskType.background.name;
      final category = PrepCategory.values.firstWhere(
        (c) => c.taskTypeKey == taskType,
        orElse: () => PrepCategory.background,
      );
      final estimatedTokens =
          task.estimatedInputTokens + task.estimatedOutputTokens;
      if (!prepBudgetService.isEnabled ||
          (estimatedTokens > 0 &&
              !prepBudgetService.canSpend(category, estimatedTokens))) {
        return PrepDeferralReason.budgetExhausted;
      }
    }
    return null;
  }

  /// Re-attaches the executable closure for a task restored from persistence
  /// (Vision Next-Term §4.1: the closure must be rebuilt from taskType/feature,
  /// never serialised). Returns true when [task] is executable afterwards.
  /// Every registered [TaskReconstructor] is tried in order; the first
  /// non-null closure wins so two owners can share one executor (issue #573).
  /// When no reconstructor recognises the task it is LEFT QUEUED (not
  /// drained): a later-registered owner can still resume it, and the portal
  /// keeps showing it instead of silently reporting success.
  bool _attachClosure(IdleTask task) {
    if (task.taskFn != null) return true;
    IdleTaskAction? closure;
    for (final entry in _taskReconstructors) {
      try {
        closure = entry.reconstruct(task);
      } catch (e, stackTrace) {
        // One owner's throwing reconstructor must not prevent the others
        // from resuming this task (#1931).
        _logger.w(
          'Idle task reconstructor threw for "${task.description}"; '
          'trying the next one',
          e,
          stackTrace,
        );
        closure = null;
        continue;
      }
      if (closure != null) break;
    }
    if (closure == null) {
      final agentPrep = AgentPrepToolPayload.tryParse(task.payload);
      if (agentPrep != null) {
        // The payload names an agent prep tool, but no reconstructor in this
        // process can resume it (the agent that owned it was never created).
        // Leaving it queued would starve every later task in the shared
        // queue forever, so fail it terminally with a logged reason
        // (issue #1827).
        task.isCompleted = true;
        task.error = 'No reconstructor for deferred agent prep tool '
            '"${agentPrep.toolName}" in this process';
        _logger.w(task.error!);
        unawaited(_persist());
        _notify();
        return false;
      }
      _logger.d(
        'No reconstructor matched idle task "${task.description}" '
        '(feature=${task.feature}, taskType=${task.taskType}, '
        'jobId=${task.jobId}); leaving queued for a later owner',
      );
      _notify();
      return false;
    }
    // The reconstructor returns the closure directly (a pure lookup); attach
    // it so the normal execution path below runs the restored task.
    task.taskFn = closure;
    return true;
  }

  Future<void> _tryExecuteNext({String? onlyTaskId}) async {
    if (_disposed || _isExecuting) return;
    // Never pick work while the init restore is still in flight: restored
    // (older) tasks must enter the queue before anything is picked, so
    // FIFO order is preserved (issue #894). No-op once init has finished
    // or was never called.
    if (initStarted && !_initDone) await ready;
    if (_disposed || _isExecuting) return;
    // Snapshot: execution mutates task flags, so iterate over a copy.
    // A targeted "try now" (issue #2006) only considers the card the student
    // tapped - never the oldest task in the queue - and is a no-op when that
    // task already ran or is running.
    final waiting = onlyTaskId == null
        ? _queue.where((t) => !t.isCompleted && !t.isRunning).toList()
        : _queue
            .where(
                (t) => t.id == onlyTaskId && !t.isCompleted && !t.isRunning)
            .toList();
    if (waiting.isEmpty) {
      if (onlyTaskId != null) {
        _logger.d(
          'Try-now requested for idle task "$onlyTaskId" but it is no longer '
          'waiting; ignoring',
        );
      }
      return;
    }

    // Vision Next-Term §4.2 quiet-hours: defer ALL off-period prep tasks when
    // the student has configured a quiet-hours window and the current time is
    // within it. This prevents notifications, network traffic, and CPU use
    // during sleep hours - not just heavy tasks (a light task at 2am is still
    // disruptive). The check is delegated to the injected callback so tests
    // can supply a fake clock deterministically. Global: no per-task gate can
    // clear while the window is active, so every waiting task is marked and
    // the poll exits.
    final shouldDeferForQuietHours = _shouldDeferForQuietHours;
    if (shouldDeferForQuietHours != null) {
      bool withinQuietHours;
      try {
        withinQuietHours = shouldDeferForQuietHours(DateTime.now());
      } catch (e, stackTrace) {
        // This runs from fire-and-forget entry points (poll timer, enqueue),
        // so an escaping predicate error would become an unhandled async
        // error (#1931). The window cannot be determined: leave the queue
        // untouched for the next poll.
        _logger.w(
          'Quiet-hours predicate threw; leaving the queue for the next poll',
          e,
          stackTrace,
        );
        return;
      }
      if (withinQuietHours) {
        _logger.d(
          'Deferring ${waiting.length} task(s) - within quiet hours',
        );
        for (final task in waiting) {
          _markDeferred(task, PrepDeferralReason.quietHours);
        }
        return;
      }
    }

    // Head-of-line fix: a deferred task must not starve the rest of the
    // shared queue (every producer shares one IdleExecutor). Evaluate the
    // per-task gates for each waiting task in order; record the reason and
    // continue on deferral, and execute the first runnable task.
    for (final candidate in waiting) {
      // A listener may have cancelled this task while an earlier deferral
      // was notified; never act on entries no longer in the queue.
      if (!_queue.contains(candidate)) continue;
      // Retry cap (issue #1685): [IdleTask.attempts] is persisted, so a task
      // that crashes the process on every run comes back after each restart
      // with isRunning reset and would be re-run forever. Once its attempt
      // budget is spent, mark it terminal (failed) instead of selecting it
      // again, and keep scanning so it cannot starve later tasks.
      if (candidate.attempts >= maxAttempts) {
        candidate.error = 'Gave up after ${candidate.attempts} attempts';
        candidate.isCompleted = true;
        _logger.w(
          'Idle task "${candidate.description}" exceeded the retry cap '
          '(${candidate.attempts}/$maxAttempts attempts); marking it failed',
        );
        unawaited(_persist());
        _notify();
        continue;
      }
      try {
        final reason = _deferralReasonFor(candidate);
        if (reason != null) {
          final message =
              'Deferring task "${candidate.description}" (${reason.name})';
          if (reason == PrepDeferralReason.systemLoad) {
            _logger.w(message);
          } else {
            _logger.d(message);
          }
          _markDeferred(candidate, reason);
          // _markDeferred notifies listeners; one may have re-entered the
          // executor and started a run. Stop scanning in that case.
          if (_disposed || _isExecuting) return;
          continue;
        }
        if (!_attachClosure(candidate)) continue;
      } catch (e, stackTrace) {
        // A throwing gate predicate, budget check or reconstructor must
        // never escape as an unhandled async error: log it and leave the
        // task queued for the next poll (#1931).
        _logger.w(
          'Idle task "${candidate.description}" could not be evaluated; '
          'leaving it queued',
          e,
          stackTrace,
        );
        continue;
      }
      await _executeTask(candidate, rearm: onlyTaskId == null);
      return;
    }
  }

  /// Runs one specific waiting task immediately - the portal's per-card
  /// "try now" action. Alias of the targeted [_tryExecuteNext] mode kept for
  /// [PrepQueueService.retryNow] (issue #2006 semantics: exactly the card the
  /// student tapped, never the oldest task).
  Future<void> retryTaskNow(String taskId) =>
      _tryExecuteNext(onlyTaskId: taskId);

  Future<void> _executeTask(IdleTask next, {bool rearm = true}) async {
    // #2782: whether THIS run ended in a deferral (a task that asked to be
    // retried later, e.g. the deferrable marker). The finally block re-arms
    // the backlog only after real work; a deferral must wait for the poll.
    var deferredThisRun = false;
    // Atomic check-and-reserve (issue #1933): the estimate stays reserved
    // while the task runs, so a concurrent prep task metering the same
    // LlmUsageMeter cannot pass the cap check before this one records its
    // spend. Released in the finally block below on every exit path.
    PrepReservation? budgetReservation;
    if (_prepBudgetService != null) {
      final prepBudgetService = _prepBudgetService!;
      final taskType = next.taskType ?? LlmTaskType.background.name;
      final category = PrepCategory.values.firstWhere(
        (c) => c.taskTypeKey == taskType,
        orElse: () => PrepCategory.background,
      );
      final estimatedTokens =
          next.estimatedInputTokens + next.estimatedOutputTokens;
      if (estimatedTokens > 0) {
        budgetReservation =
            prepBudgetService.tryReserve(category, estimatedTokens);
        if (budgetReservation == null) {
          _markDeferred(next, PrepDeferralReason.budgetExhausted);
          return;
        }
      }
    }
    _isExecuting = true;
    next.isRunning = true;
    next.attempts += 1;
    // Every gate passed: the task is no longer deferred, so the portal must
    // stop showing a pause reason for it (Vision Next-Term §4.2).
    next.deferredReason = null;
    unawaited(_persist());

    final manager = _llmTaskManager;
    var taskId = '';
    Completer<void>? cancelCompleter;
    try {
      taskId = manager?.createTask(
            feature: next.feature ?? 'idle_executor',
            modelId: 'background',
            taskType: next.taskType ?? LlmTaskType.background.name,
            // Propagate the human-readable IdleTask.description onto the parent
            // LlmTask (Vision Next-Term §0 token principle / §4.2 visibility):
            // the task-manager portal needs it to tell students WHAT the off-period
            // prep is doing, not just that a "background/background" job is running.
            description: next.description,
            // Ownership link for portal Retry (#2127): the handler registered
            // on the manager re-enqueues this exact idle task instead of
            // queueing a dead LlmTask nobody starts.
            sourceId: next.id,
          ) ??
          '';
      // Portal-cancel channel for the running prep task (#3846): the portal's
      // Cancel button calls LlmTaskManager.cancelTask, which can only signal a
      // registered completer. Without one the LlmTask row flipped to cancelled
      // while this closure kept running and spending tokens. Registered before
      // startTask: an already-cancelled task yields an already-completed
      // completer (registerCancelCompleter handles that), so the run bails
      // below instead of starting work nobody waits for.
      cancelCompleter = taskId.isNotEmpty
          ? manager?.registerCancelCompleter(taskId)
          : null;
      if (taskId.isNotEmpty && !(cancelCompleter?.isCompleted ?? false)) {
        manager?.startTask(taskId);
      }

      // Ownership correlation (issue #575): the prep closure runs inside a zone
      // carrying [attributionId], which LlmTaskManager.createTask stamps as the
      // default [LlmTask.attributionId] on every child task created without an explicit teaching session (#2171).
      // Foreground tutor/mentor calls carry their own sessionId, so the
      // aggregation below matches only this run's children — concurrent work is
      // never charged to the prep task or its budget category.
      final attributionId = taskId.isNotEmpty ? taskId : 'idle_${next.id}';

      if (cancelCompleter != null && cancelCompleter.isCompleted) {
        // Cancelled between task creation and registration: never start the
        // work (startTask already refused the cancelled row).
        _logger.d('Idle task cancelled before start: ${next.description}');
        _abortCancelledRun(manager, attributionId, taskId, next);
        return;
      }
      _logger.d('Executing idle task: ${next.description}');
      final work = runZoned(
        () => next.taskFn!(),
        zoneValues: {
          prepAttributionKey: attributionId,
          // A prep run is never part of the agent turn that queued it (#1761).
          runTaskScopeKey: null,
          // #3442: the lease taken above is the single reservation for this
          // run - prep tools reuse it (reservePrepBudget) instead of
          // reserving the same estimate again in their own category.
          prepReservationKey: budgetReservation,
        },
      );
      // Race the closure against a portal cancel so the cancel stops this run
      // at the next await. Dart cannot kill the closure, but aborting its
      // in-flight child LLM tasks makes their raced calls throw, which unwinds
      // it instead of running to completion and spending more tokens.
      Result<void>? result;
      if (cancelCompleter != null) {
        final outcome = await Future.any<Object?>([
          work,
          cancelCompleter.future.then<Object?>((_) => _runCancelled),
        ]);
        if (identical(outcome, _runCancelled)) {
          _logger.d('Idle task cancelled while running: ${next.description}');
          _abortCancelledRun(manager, attributionId, taskId, next);
          return;
        }
        result = outcome as Result<void>;
      } else {
        result = await work;
      }
      // The portal may have cancelled the parent between the closure finishing
      // and this continuation resuming (#3846): treat it like the raced
      // cancel, for every result kind, instead of completing/failing a
      // cancelled row (which the manager refuses and logs as an error).
      if (taskId.isNotEmpty && manager != null && manager.isCancelled(taskId)) {
        _abortCancelledRun(manager, attributionId, taskId, next);
        return;
      }
      if (result.isFailure) {
        final reason = result.error ?? 'Idle task failed';
        if (reason.startsWith(IdleTask.deferrableMarker)) {
          // The tool asked to be deferred (e.g. a budget/subject gate hit
          // inside the tool): keep the task queued for a later poll and do
          // NOT record a failed LlmTask — a deferral is not a failure.
          final deferral = IdleTask.parseDeferrable(reason);
          _logger.d(
            'Deferring idle task "${next.description}" (deferrable result: '
            '${deferral.message})',
          );
          deferredThisRun = true;
          next.error = null;
          // Portal-visible pause reason (issue #1684): the tool's own gate
          // reason when it named one, otherwise a generic tool request.
          _markDeferred(
            next,
            deferral.reason ?? PrepDeferralReason.toolRequested,
          );
          // A deferral is a gate, not a failed attempt: hand back only the
          // attempt this run added, so a legitimately deferred task is never
          // killed by the retry cap while its crash history survives
          // (issue #1685).
          if (next.attempts > 0) next.attempts -= 1;
          // Charge whatever this attempt spent before the deferral (#2211):
          // otherwise repeated retries re-spend with nothing attributed and
          // the category cap is silently bypassed.
          _attributeRunSpend(
            manager: manager,
            taskId: taskId,
            attributionId: attributionId,
            task: next,
            completeParent: true,
          );
          unawaited(_persist());
          return;
        }
        next.error = reason;
        // Terminal: a hard failure must never be re-selected on the next
        // poll (previously the task stayed queued with isCompleted=false and
        // every 30s poll re-ran it, re-spending tokens on a fresh LlmTask).
        next.isCompleted = true;
        // Attribute the failed run's spend before marking it failed (#2211):
        // the parent keeps its failed status but carries the children's
        // totals, and the prep category sees the spend.
        _attributeRunSpend(
          manager: manager,
          taskId: taskId,
          attributionId: attributionId,
          task: next,
          completeParent: false,
        );
        if (taskId.isNotEmpty) manager?.failTask(taskId, reason);
        _logger.w('Idle task failed: ${next.description}', reason);
        unawaited(_persist());
        return;
      }
      next.error = null;
      next.isCompleted = true;
      // Aggregate tokens from this run's OWN per-call LLM tasks onto the
      // parent idle task through the shared manager helper (#2211), so the
      // task-manager portal surfaces real per-task token spend (vision
      // Next-Term §4.2 token transparency) without sweeping in concurrent
      // foreground work that merely overlapped the run (issue #575).
      _attributeRunSpend(
        manager: manager,
        taskId: taskId,
        attributionId: attributionId,
        task: next,
        completeParent: true,
      );
      unawaited(_persist());
    } catch (e) {
      next.error = e.toString();
      // Terminal, like the Result.failure path above: an exception must not
      // leave the task queued for an endless 30s retry loop.
      next.isCompleted = true;
      // Same attribution as the hard-failure path (#2211), before the task
      // is marked failed.
      _attributeRunSpend(
        manager: manager,
        taskId: taskId,
        // attributionId is declared inside the try (master moved the
        // declaration with createTask); recompute the same safe fallback so
        // the catch path attributes to this run only.
        attributionId: taskId.isNotEmpty ? taskId : 'idle_${next.id}',
        task: next,
        completeParent: false,
      );
      if (taskId.isNotEmpty) manager?.failTask(taskId, e.toString());
      _logger.w('Idle task failed: ${next.description}', e);
      unawaited(_persist());
    } finally {
      // The task finished (success, failure or deferral): return the budget
      // reservation so later prep can spend the tokens (issue #1933).
      budgetReservation?.release();
      next.isRunning = false;
      _isExecuting = false;
      _notify();
      unawaited(_persist());
      // #2782: drain a runnable backlog instead of waiting for the next 30 s
      // poll tick. _isExecuting already enforces one concurrent run, so the
      // re-armed call runs strictly after this one. A targeted try-now
      // (#2006) never re-arms - it must run only the tapped card - and a
      // deferral (or a gate deferral on the next task) returns without
      // re-arming, so deferred work still waits for the poll instead of
      // busy-looping.
      if (rearm && !deferredThisRun && !_disposed) {
        unawaited(_tryExecuteNext());
      }
    }
  }

  /// Attributes this run's per-call child spend through the shared
  /// [LlmTaskManager.attributeRunSpend] helper and bridges the totals into
  /// the [LlmUsageMeter] - on every outcome: success, deferral, hard failure
  /// and exception (#2211).
  ///
  /// [completeParent] is true for success and deferral (the run's parent task
  /// is finished either way) and false for failure/exception, where the
  /// parent must keep its outcome status while still carrying the totals.
  void _attributeRunSpend({
    required LlmTaskManager? manager,
    required String taskId,
    required String attributionId,
    required IdleTask task,
    required bool completeParent,
  }) {
    if (manager == null || taskId.isEmpty) return;
    final usage = manager.attributeRunSpend(
      taskId,
      attributionSessionId: attributionId,
      completeParent: completeParent,
    );
    final meter = _usageMeter;
    if (meter == null || !usage.hasSpend) return;
    final prepTaskType = task.taskType ?? LlmTaskType.background.name;
    // Bridge the parent task's category onto the LlmUsageMeter so
    // PrepBudgetService attributes the spend to the correct prep category
    // (Vision Next-Term §4.2) by CORRECTING the already recorded physical
    // entries - never by recording the same tokens a second time, which
    // inflated totalPrepTokens() and burned per-category caps at 2x the real
    // rate (#1289). Entries are matched by the id they share with their
    // LlmTask (or by the run's attribution session); entries that already
    // landed in a prep category keep their more specific attribution.
    final meteredTokens = meter.reattributeUsageTaskType(
      taskType: prepTaskType,
      ids: usage.childTaskIds,
      sessionId: attributionId,
      keepTaskTypes: {
        for (final category in PrepCategory.values) category.taskTypeKey,
      },
    );
    final unmeteredTokens = usage.tokensUsed - meteredTokens;
    if (unmeteredTokens > 0) {
      // Tokens that never reached the meter at all are recorded exactly
      // once, with the real input/output split summed from this run's
      // per-call LlmTasks when they carry one - never the fabricated 50/50
      // split (#1289).
      final splitTotal = usage.inputTokens + usage.outputTokens;
      final inputTokens = splitTotal > 0
          ? (usage.inputTokens * unmeteredTokens / splitTotal).round()
          : unmeteredTokens;
      meter.recordUsage(
        id: '${taskId}_aggregate_${DateTime.now().millisecondsSinceEpoch}',
        feature: task.feature ?? 'idle_executor',
        modelId: 'background',
        inputTokens: inputTokens,
        outputTokens: unmeteredTokens - inputTokens,
        taskType: prepTaskType,
      );
    }
  }

  final List<VoidCallback> _listeners = [];

  /// Sentinel that identifies the portal-cancel branch of the race in
  /// [_executeTask] (#3846); a completed [Result] is never this object.
  static final Object _runCancelled = Object();

  /// Error recorded on an [IdleTask] whose run was cancelled from the portal
  /// (#3846).
  static const String _cancelledFromPortal = 'Cancelled from the task portal';

  /// Marks [next] as terminally cancelled from the task portal: notifies the
  /// durable owners registered via [addTaskCancellationHandler], aborts this
  /// run's in-flight child LLM tasks and, when a meter is attached, only
  /// re-attributes spend that was already recorded - never records new usage
  /// (#3846). The parent [LlmTask] is left in the cancelled state the portal
  /// set, so no completion is attempted on it.
  void _abortCancelledRun(
    LlmTaskManager? manager,
    String attributionId,
    String taskId,
    IdleTask next,
  ) {
    next.error = _cancelledFromPortal;
    next.isCompleted = true;
    _notifyOwnersOfCancellation(next);
    if (manager != null && taskId.isNotEmpty) {
      _abortRunChildren(manager, attributionId, taskId);
      _reattributeRunUsage(
        manager,
        attributionId: attributionId,
        parentTaskId: taskId,
        next: next,
        recordUnmetered: false,
      );
    }
    unawaited(_persist());
  }

  /// Invokes the [addTaskCancellationHandler] callbacks for [task], so the
  /// durable owner (e.g. an ingestion job) can mirror a portal cancel onto its
  /// entity. A throwing handler is logged and never blocks the others.
  void _notifyOwnersOfCancellation(IdleTask task) {
    for (final handler in _taskCancellationHandlers) {
      try {
        handler(task);
      } catch (e, stackTrace) {
        _logger.w(
          'Task cancellation handler failed for "${task.description}"',
          e,
          stackTrace,
        );
      }
    }
  }

  /// Cancels the child [LlmTask]s created by this run (matched by the
  /// attribution sessionId), so their in-flight requests throw through the
  /// cancel completers LlmService registered instead of running to completion
  /// (#3846). The parent and already-terminal tasks are skipped.
  void _abortRunChildren(
    LlmTaskManager manager,
    String attributionId,
    String parentTaskId,
  ) {
    for (final child in List<LlmTask>.of(manager.tasks)) {
      if (child.id == parentTaskId) continue;
      if ((child.attributionId ?? child.sessionId) != attributionId) continue;
      if (child.status != LlmTaskStatus.queued &&
          child.status != LlmTaskStatus.running) {
        continue;
      }
      manager.cancelTask(child.id);
    }
  }

  /// Bridges this run's per-call meter entries onto the prep category's task
  /// type (Vision Next-Term §4.2), by CORRECTING the already recorded physical
  /// entries - never by recording the same tokens a second time, which
  /// inflated totalPrepTokens() and burned per-category caps at 2x the real
  /// rate (#1289). Entries are matched by the id they share with their
  /// LlmTask (or by the run's attribution session); entries that already
  /// landed in a prep category keep their more specific attribution.
  ///
  /// [recordUnmetered] is false for a cancelled run: tokens that never
  /// reached the meter are deliberately left unrecorded, because a cancel
  /// must not keep accruing usage (#3846).
  void _reattributeRunUsage(
    LlmTaskManager manager, {
    required String attributionId,
    required String parentTaskId,
    required IdleTask next,
    required bool recordUnmetered,
  }) {
    final meter = _usageMeter;
    if (meter == null) return;
    var totalTokens = 0;
    var childInputTokens = 0;
    var childOutputTokens = 0;
    final childTaskIds = <String>[];
    for (final t in manager.tasks) {
      if (t.id == parentTaskId || (t.attributionId ?? t.sessionId) != attributionId) continue;
      // Nested prep parents summarize calls already counted below (#3585).
      if (t.isAggregatedParent) continue;
      totalTokens += t.tokensUsed;
      childInputTokens += t.inputTokens;
      childOutputTokens += t.outputTokens;
      childTaskIds.add(t.id);
    }
    if (totalTokens <= 0) return;
    final prepTaskType = next.taskType ?? LlmTaskType.background.name;
    final meteredTokens = meter.reattributeUsageTaskType(
      taskType: prepTaskType,
      ids: childTaskIds,
      sessionId: attributionId,
      keepTaskTypes: {
        for (final category in PrepCategory.values) category.taskTypeKey,
      },
    );
    final unmeteredTokens = totalTokens - meteredTokens;
    if (recordUnmetered && unmeteredTokens > 0) {
      // Tokens that never reached the meter at all are recorded exactly once,
      // with the real input/output split summed from this run's per-call
      // LlmTasks when they carry one - never the fabricated 50/50 split
      // (#1289).
      final splitTotal = childInputTokens + childOutputTokens;
      final inputTokens = splitTotal > 0
          ? (childInputTokens * unmeteredTokens / splitTotal).round()
          : unmeteredTokens;
      meter.recordUsage(
        id: '${parentTaskId}_aggregate_${DateTime.now().millisecondsSinceEpoch}',
        feature: next.feature ?? 'idle_executor',
        modelId: 'background',
        inputTokens: inputTokens,
        outputTokens: unmeteredTokens - inputTokens,
        taskType: prepTaskType,
      );
    }
  }

  void addListener(VoidCallback listener) => _listeners.add(listener);
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
  void _notify() {
    // A copy: a listener may remove itself while being notified (#1932).
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  /// Persists the current queue and reports the outcome of the checkpoint.
  ///
  /// Call this from an app-lifecycle observer on
  /// [AppLifecycleState.paused]/detached before the process may be killed:
  /// [dispose] alone can only *schedule* its final save, and an owner that
  /// cannot await (Riverpod `ref.onDispose`, service teardown) has no way to
  /// observe it (issue #2172). When no box is open (e.g. unit tests without
  /// Hive) this completes immediately.
  Future<Result<void>> flush() => _persist();

  /// Stops background work and schedules the final queue save.
  ///
  /// Call [flush] after disposal when an async owner or
  /// a lifecycle-pause handler needs to know when the queue has actually reached
  /// disk. Awaiting is required for the strongest guarantee: the returned
  /// flush covers the saves scheduled up to this call, but a still-running
  /// task's own post-await save is scheduled later and is not covered (its
  /// continuation keeps writing as long as the process lives, and the box is
  /// owned by the app, not closed here). Callers that cannot await (Riverpod
  /// `ref.onDispose`) still get the ordered final save on the chain, but it is
  /// best-effort: use [flush] on lifecycle pause for a durable checkpoint
  /// (Vision Next-Term §4.2, issue #2172).
  ///
  /// Also guards issue #574: a disposed executor never picks up work again.
  /// The in-flight task's post-await continuation still finishes on THIS
  /// instance; combined with the provider keeping one executor per container
  /// lifetime, no second instance restores the same persisted task as
  /// re-runnable mid-flight.
  void dispose() {
    _disposed = true;
    unawaited(_persist());
    stopIdleMonitoring();
    _listeners.clear();
  }
}
