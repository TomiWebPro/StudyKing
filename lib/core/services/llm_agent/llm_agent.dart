// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/llm_usage_meter.dart' show LlmUsageMeter;
import 'package:studyking/core/services/prep_budget.dart' show PrepBudgetService;
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class LlmAgent {
  static final Logger _logger = const Logger('LlmAgent');
  final AgentLoop _loop;
  final ToolRegistry _toolRegistry;
  final AgentMemoryStore _memoryStore;
  final IdleExecutor _idleExecutor;
  final String _studentId;

  /// Whether [dispose] should tear down [_idleExecutor]. False when the agent
  /// was handed a shared off-period queue (e.g. the app-wide
  /// `idleExecutorProvider`, Vision Next-Term §4.2) that outlives this agent.
  final bool _ownsIdleExecutor;

  bool _disposed = false;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  ToolRegistry get toolRegistry => _toolRegistry;
  AgentMemoryStore get memory => _memoryStore;
  IdleExecutor get idleExecutor => _idleExecutor;
  AgentLoop get loop => _loop;

  LlmAgent({
    required AgentLoop loop,
    required ToolRegistry toolRegistry,
    required AgentMemoryStore memoryStore,
    required IdleExecutor idleExecutor,
    required String studentId,
    bool ownsIdleExecutor = true,
  })  : _loop = loop,
        _toolRegistry = toolRegistry,
        _memoryStore = memoryStore,
        _idleExecutor = idleExecutor,
        _studentId = studentId,
        _ownsIdleExecutor = ownsIdleExecutor;

  Future<AgentResponse> chat({
    required String message,
    required String systemPrompt,
    String feature = 'agent',
    List<Map<String, String>>? history,
    String? sessionId,
  }) {
    return _loop.run(
      userMessage: message,
      studentId: _studentId,
      systemPrompt: systemPrompt,
      feature: feature,
      history: history,
      sessionId: sessionId,
    );
  }

  /// Streaming variant of [chat].
  ///
  /// Yields text chunks progressively so the UI can render a live reply while
  /// the agent loop executes tool calls. Tool-call markers are buffered
  /// internally by [AgentLoop.runStream]; the [onToolCall] callback is invoked
  /// once per executed tool for side-effect recording.
  Stream<String> chatStream({
    required String message,
    required String systemPrompt,
    String feature = 'agent',
    List<Map<String, String>>? history,
    Future<void> Function(AgentToolCall call)? onToolCall,
    String? sessionId,
  }) {
    return _loop.runStream(
      userMessage: message,
      studentId: _studentId,
      systemPrompt: systemPrompt,
      feature: feature,
      history: history,
      onToolCall: onToolCall,
      sessionId: sessionId,
    );
  }

  /// Enqueues a background task. The returned [Result] reports whether the
  /// task was persisted to the off-period queue (issue #1643).
  Future<Result<void>> enqueueBackgroundTask(String description, Future<void> Function() task) {
    // Post-lesson adherence, weak-topic reanalysis and next-topic prep are
    // off-period, LLM-heat prep: mark them heavy so the SystemMonitorService
    // can defer them under CPU/battery pressure (Vision Next-Term §4.3).
    return _idleExecutor.enqueue(description, task, requiresHeavy: true);
  }

  /// Enqueues an off-period prep task via [IdleExecutor.enqueuePrepTool],
  /// attributing it to the correct `feature`/`taskType` so that
  /// [LlmTaskManager] categorises prep spend under the right prep bucket
  /// (Vision Next-Term §4.1–§4.3) instead of the generic `background`
  /// bucket used by [enqueueBackgroundTask].
  ///
  /// The [task] closure must return a result map with a `success` boolean
  /// (and optionally an `error` string), matching the prep-tool contract
  /// ([PrepTool.execute] / [IdleExecutor.enqueuePrepTool]) so the executor
  /// can record success/failure against the correct prep category.
  Future<Result<void>> enqueuePrepTask(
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
    return _idleExecutor.enqueuePrepTool(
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

  String? recallFact(String key) => _memoryStore.recallFact(_studentId, key);

  Future<Result<void>> rememberFact(String key, String value) =>
      _memoryStore.rememberFact(_studentId, key, value);

  // In-flight (or completed) memory-init future: concurrent/retry calls
  // share it, mirroring IdleExecutor.init(), so the factory's fire-and-
  // forget open and an owner's awaited initMemory() join the same open
  // instead of racing two Hive opens. Cleared on failure so a later call
  // can retry once Hive is ready.
  Future<void>? _memoryInitFuture;

  /// Completes once the in-flight [initMemory] has finished. Lets tests and
  /// owners deterministically await the fire-and-forget init that
  /// [AgentFactory.create] starts, proving the store is opened by
  /// production wiring rather than by an explicit test-side call. Resolves
  /// immediately if init was never started.
  @visibleForTesting
  Future<void> get memoryInitComplete => _memoryInitFuture ?? Future.value();

  /// Opens the agent's memory store. Never throws: failures are logged and
  /// persistence stays unavailable for this instance (writes then fail
  /// loudly via [Result.failure] instead of silently vanishing, issue
  /// #384), so [AgentFactory.create] can safely fire this unawaited the
  /// same way it fires `IdleExecutor.init()` — production callers
  /// previously never invoked it at all, leaving every
  /// [recallFact]/[rememberFact] dead (issue #1038). Owners that need the
  /// store ready before tools run (e.g. `MentorService.initialize`) await
  /// this to join the factory-started open.
  Future<void> initMemory() {
    _memoryInitFuture ??= _doInitMemory();
    return _memoryInitFuture!;
  }

  Future<void> _doInitMemory() async {
    try {
      await _memoryStore.init();
    } catch (e) {
      _logger.w(
        'Agent memory init failed; memory disabled for this agent instance',
        e,
      );
      // Allow a later initMemory() call to retry once Hive is ready.
      _memoryInitFuture = null;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    // A shared queue belongs to whoever provided it (the app-wide provider);
    // disposing it here would kill prep for every other owner.
    if (_ownsIdleExecutor) {
      // Await the final checkpoint before the owner goes away (#2172).
      _idleExecutor.dispose();
      await _idleExecutor.flush();
    }
  }
}

class AgentFactory {
  static LlmAgent create({
    required LlmService llmService,
    LlmRuntime Function()? llmRuntimeResolver,
    required String modelId,
    required String studentId,
    LlmTaskManager? taskManager,
    List<AgentTool>? tools,
    SystemMonitorService? systemMonitor,
    bool Function(DateTime now)? shouldDeferForQuietHours,
    bool Function(String subjectId)? isPrepEnabledForSubject,
    LlmUsageMeter? usageMeter,
    PrepBudgetService? prepBudgetService,
    IdleExecutor? idleExecutor,
    ConfirmationGate? confirmationGate,
    AppLocalizations? l10n,
  }) {
    final toolRegistry = ToolRegistry();
    if (tools != null) {
      for (final tool in tools) {
        toolRegistry.register(tool);
      }
    }

    final memoryStore = AgentMemoryStore();
    // Vision Next-Term §4.2: prefer the app-wide off-period queue so prep the
    // mentor defers through AgentLoop is the SAME queue the task-manager portal
    // renders (queued → running → done/failed). Without a shared queue the
    // mentor's prep lived in a private executor the portal could not see.
    // Only self-construct (and own) a queue when nothing was injected.
    final ownsExecutor = idleExecutor == null;
    final executor = idleExecutor ??
        IdleExecutor(
          llmTaskManager: taskManager,
          systemMonitor: systemMonitor,
          shouldDeferForQuietHours: shouldDeferForQuietHours,
          isPrepEnabledForSubject: isPrepEnabledForSubject,
          usageMeter: usageMeter,
          prepBudgetService: prepBudgetService,
        );
    if (ownsExecutor) {
      // Vision Next-Term §4.2: open the idle-tasks box and restore any queued
      // prep tasks before starting the polling monitor, so post-lesson work
      // enqueued by TutorService.endLesson() survives process termination.
      // Mirrors ingestion_providers.dart (init() before startIdleMonitoring).
      // init() is fire-and-forget and non-throwing (see IdleExecutor.init).
      unawaited(executor.init());
      executor.startIdleMonitoring();
    }

    final loop = AgentLoop(
      llmService: llmService,
      llmRuntimeResolver: llmRuntimeResolver,
      modelId: modelId,
      toolRegistry: toolRegistry,
      taskManager: taskManager,
      idleExecutor: executor,
      confirmationGate: confirmationGate,
      l10n: l10n,
    );

    final agent = LlmAgent(
      loop: loop,
      toolRegistry: toolRegistry,
      memoryStore: memoryStore,
      idleExecutor: executor,
      studentId: studentId,
      ownsIdleExecutor: ownsExecutor,
    );
    // Issue #1038: open agent memory here, in production wiring, mirroring
    // executor.init() above. Nothing in lib/ called initMemory() before,
    // so recallFact always returned null and rememberFact always failed.
    // initMemory() is non-throwing and deduped, so firing it unawaited is
    // safe; MentorService.initialize awaits it before mentor tools run.
    unawaited(agent.initMemory());
    return agent;
  }
}
