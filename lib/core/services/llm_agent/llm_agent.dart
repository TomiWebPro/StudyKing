import 'dart:async';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart' show LlmUsageMeter;
import 'package:studyking/core/services/prep_budget.dart' show PrepBudgetService;
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/errors/result.dart';

class LlmAgent {
  final AgentLoop _loop;
  final ToolRegistry _toolRegistry;
  final AgentMemoryStore _memoryStore;
  final IdleExecutor _idleExecutor;
  final String _studentId;

  /// Whether [dispose] should tear down [_idleExecutor]. False when the agent
  /// was handed a shared off-period queue (e.g. the app-wide
  /// `idleExecutorProvider`, Vision Next-Term §4.2) that outlives this agent.
  final bool _ownsIdleExecutor;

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

  Future<void> enqueueBackgroundTask(String description, Future<void> Function() task) {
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
  Future<void> enqueuePrepTask(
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

  /// Opens the agent's memory store. Await this before [rememberFact]:
  /// writes before initialization fail loudly via [Result.failure] instead
  /// of silently vanishing (issue #384). Intentionally explicit rather than
  /// fire-and-forget inside [AgentFactory.create], so owners (and tests)
  /// control exactly when the Hive open happens.
  Future<void> initMemory() => _memoryStore.init();

  bool _disposed = false;

  /// Whether [dispose] has run. Exposed so provider tests can prove a
  /// superseded agent is disposed on rebuild instead of retained (#1764).
  @visibleForTesting
  bool get isDisposed => _disposed;

  Future<void> dispose() async {
    _disposed = true;
    // A shared queue belongs to whoever provided it (the app-wide provider);
    // disposing it here would kill prep for every other owner.
    if (_ownsIdleExecutor) {
      _idleExecutor.dispose();
    }
  }
}

class AgentFactory {
  static LlmAgent create({
    required LlmService llmService,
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
          studentId: studentId,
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
      executor.init();
      executor.startIdleMonitoring();
    }

    final loop = AgentLoop(
      llmService: llmService,
      modelId: modelId,
      toolRegistry: toolRegistry,
      taskManager: taskManager,
      idleExecutor: executor,
    );

    return LlmAgent(
      loop: loop,
      toolRegistry: toolRegistry,
      memoryStore: memoryStore,
      idleExecutor: executor,
      studentId: studentId,
      ownsIdleExecutor: ownsExecutor,
    );
  }
}
