import 'dart:async';

import 'package:meta/meta.dart' show protected;

import '../../errors/result.dart';
import '../../utils/logger.dart';
import '../../utils/token_estimator.dart';
import '../llm_task_manager.dart';
import '../prep_budget.dart';

abstract class AgentTool {
  static final Logger _logger = const Logger('AgentTool');

  String get name;
  String get description;
  Map<String, dynamic> get parameters;

  Future<dynamic> execute(Map<String, dynamic> args);

  /// Structured failure payload for an agent tool.
  ///
  /// Agent tools are the model's only view of the repositories, so a failed
  /// read must never look like an empty one. Returns `success: false` plus a
  /// contextual [error] message, and logs it once here so every tool reports
  /// failures the same way instead of hand-rolling a silent `.data ??`
  /// default.
  static Map<String, dynamic> errorPayload({
    required String tool,
    required String context,
    required Object? error,
  }) {
    final message = '$context failed: ${error ?? 'unknown error'}';
    _logger.w('$tool: $message');
    return {'success': false, 'error': message};
  }

  /// Maps a repository [Result] to either its value or a structured tool
  /// error.
  ///
  /// Exactly one field of the returned record is non-null. Callers must return
  /// [error] to the model instead of continuing with an empty value:
  ///
  /// ```dart
  /// final (:value: lessons, :error: lessonError) = AgentTool.readResult(
  ///   await _lessonRepository.getAll(),
  ///   tool: name,
  ///   context: 'loading lessons',
  /// );
  /// if (lessonError != null) return lessonError;
  /// // `lessons` is the real read result here.
  /// ```
  static ({T? value, Map<String, dynamic>? error}) readResult<T>(
    Result<T> result, {
    required String tool,
    required String context,
  }) {
    if (result.isSuccess) return (value: result.data, error: null);
    return (
      value: null,
      error: errorPayload(tool: tool, context: context, error: result.error),
    );
  }

  /// Reads the current student id for a tool call: the id, or a structured
  /// tool error when the read failed or returned an empty id.
  ///
  /// An empty id must never be used as a query id: repositories would answer
  /// for a nonexistent student and the model would present that as truth.
  static ({String? studentId, Map<String, dynamic>? error}) readStudentId(
    Result<String> result, {
    required String tool,
  }) {
    final (value: id, error: readError) = readResult(
      result,
      tool: tool,
      context: 'reading student id',
    );
    if (readError != null) return (studentId: null, error: readError);
    if (id == null || id.trim().isEmpty) {
      return (
        studentId: null,
        error: errorPayload(
          tool: tool,
          context: 'reading student id',
          error: 'student id was empty',
        ),
      );
    }
    return (studentId: id, error: null);
  }

  /// Tolerantly parse an integer tool argument.
  ///
  /// LLMs routinely emit JSON strings for numeric parameters despite the
  /// `"type": "integer"` schema (e.g. `{"days": "30"}`). Accept a `num`
  /// or a numeric string; return null when the argument is absent or
  /// unparseable. Untrusted LLM input must never be downcast with
  /// `as num?` — that throws on a string.
  static int? intArg(Map<String, dynamic> args, String key) {
    final value = args[key];
    if (value == null) return null;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  /// Parse an integer tool argument and clamp it to [[min], [max]].
  ///
  /// LLM-emitted numbers are untrusted: a negative `limit` makes
  /// `Iterable.take` throw `RangeError`, and a huge one bypasses the
  /// intended cap. Returns [fallback] (also clamped) when the argument
  /// is absent or unparseable, so defaults are unchanged.
  static int boundedIntArg(
    Map<String, dynamic> args,
    String key, {
    required int fallback,
    required int min,
    required int max,
  }) {
    final value = intArg(args, key) ?? fallback;
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }
}

class ToolRegistry {
  final Map<String, AgentTool> _tools = {};

  void register(AgentTool tool) {
    _tools[tool.name] = tool;
  }

  AgentTool? get(String name) => _tools[name];

  List<Map<String, dynamic>> get toolDescriptions => _tools.values.map((t) => {
    'name': t.name,
    'description': t.description,
    'parameters': t.parameters,
  }).toList();

  Set<String> get toolNames => _tools.keys.toSet();
}

/// CPU and network intensity classification for prep tools.
///
/// Heavy tasks defer under CPU/battery pressure (Vision Next-Term §4.3);
/// light tasks (e.g. mastery refresh that only reads existing data) proceed
/// immediately.
enum PrepCpuClass { light, medium, heavy }

/// Base class for off-period preparation agent tools.
///
/// Mirrors the existing mentor tools pattern (`AgentTool`) but adds the
/// token estimates and CPU/network classification required by the
/// prep budget scheduler (Vision Next-Term §4.2/§4.3). Each tool also
/// carries a [PrepCategory] so spend can be attributed to the right
/// budget bucket via [PrepBudgetService].
abstract class PrepTool extends AgentTool {
  /// Prices one invocation with [args] through the shared [TokenEstimator].
  ///
  /// This is the only estimate a prep tool exposes: the scheduler stamp,
  /// the in-execute budget reservation and the task accounting all consume
  /// it, so the same payload is never priced two ways. [context] carries
  /// material the tool already holds at execution time (a fetched source
  /// question, the document text) so the estimate describes the real
  /// payload instead of a fixed per-feature constant.
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  });

  /// CPU and network intensity class for the prep scheduler.
  PrepCpuClass get cpuClass;

  /// Whether this prep tool requires network access.
  bool get needsNetwork => cpuClass != PrepCpuClass.light;

  /// The [PrepCategory] this tool belongs to, for budget tracking.
  PrepCategory get prepCategory;

  /// Runs one prep-tool body under a single [LlmTask] lifecycle.
  ///
  /// The shared contract (#405) every prep tool follows:
  /// 1. snapshot the pre-run task ids;
  /// 2. run [body] and settle the task from its outcome: a failure marks the
  ///    task failed with the body's error and is never reported as done; a
  ///    success completes it with the *actual* tokens (and input/output
  ///    split) of the LLM tasks created during the run, not the pre-run
  ///    estimate;
  /// 3. a thrown exception fails the task and is returned as a failure
  ///    [Result] (never rethrown), so the tool translates it like any other
  ///    failure.
  ///
  /// Children are matched by the run's attribution session id when the
  /// idle executor stamped one ([prepAttributionKey], #575), so concurrent
  /// foreground work is never charged to this task. The estimate remains
  /// the scheduler stamp and the pre-run budget reservation only.
  @protected
  Future<Result<T>> runPrepTask<T>({
    required LlmTaskManager? taskManager,
    required String feature,
    required String modelId,
    required Future<Result<T>> Function() body,
  }) async {
    final preRunIds = taskManager != null
        ? Set<String>.from(taskManager.tasks.map((t) => t.id))
        : const <String>{};
    final taskId =
        taskManager?.createTask(
          feature: feature,
          modelId: modelId,
          taskType: prepCategory.taskTypeKey,
        ) ??
        '';
    if (taskId.isNotEmpty) taskManager?.startTask(taskId);

    try {
      final result = await body();
      final manager = taskManager;
      if (taskId.isNotEmpty && manager != null) {
        if (result.isFailure) {
          manager.failTask(taskId, result.error ?? 'Prep task failed');
        } else {
          final settlement = _settleActualUsage(manager, taskId, preRunIds);
          manager.completeTaskWithTokenSplit(
            taskId,
            tokensUsed: settlement.tokens,
            inputTokens: settlement.input,
            outputTokens: settlement.output,
            estimatedCost: settlement.cost,
          );
          // The parent's totals are the sum of the per-call children that
          // remain on the manager, so flag it aggregated (#889) exactly like
          // the idle executor and agent loop do: portal totals then count
          // the children once instead of parent + children (double spend).
          manager.markAggregatedParent(taskId);
        }
      }
      return result;
    } catch (e, st) {
      if (taskId.isNotEmpty) taskManager?.failTask(taskId, e.toString());
      AgentTool._logger.w(
        'Prep task $feature threw; reporting it as a failure',
        e,
        st,
      );
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    }
  }

  /// Sums the tokens, input/output split and cost of the tasks created during
  /// this run, excluding the run's own task and everything that pre-dates it.
  ({int tokens, int input, int output, double cost}) _settleActualUsage(
    LlmTaskManager taskManager,
    String taskId,
    Set<String> preRunIds,
  ) {
    String? sessionId;
    for (final task in taskManager.tasks) {
      if (task.id == taskId) {
        sessionId = task.sessionId;
        break;
      }
    }

    var tokens = 0;
    var input = 0;
    var output = 0;
    var cost = 0.0;
    for (final task in taskManager.tasks) {
      if (task.id == taskId || preRunIds.contains(task.id)) continue;
      // Nested prep parents summarize calls already counted here.
      if (task.isAggregatedParent) continue;
      // Only this run's own children when the executor stamped an
      // attribution id; direct invocations have no session and keep the
      // window-based sum (documented tradeoff in #405).
      if (sessionId != null && task.sessionId != sessionId) continue;
      tokens += task.tokensUsed;
      input += task.inputTokens;
      output += task.outputTokens;
      cost += task.estimatedCost;
    }
    return (tokens: tokens, input: input, output: output, cost: cost);
  }
}
