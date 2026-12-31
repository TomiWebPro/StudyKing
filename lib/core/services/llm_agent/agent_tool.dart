import 'dart:async';

import 'package:meta/meta.dart' show protected;

import '../../errors/result.dart';
import '../../utils/logger.dart';
import '../../utils/string_extensions.dart';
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
  /// Thin front door for [LlmNum.intOrNull]; see the shared codec for the
  /// accepted spellings and the logging of rejected values.
  static int? intArg(Map<String, dynamic> args, String key) =>
      LlmNum.intOrNull(args[key], field: key);

  /// Read an optional string tool argument without ever downcasting the
  /// model-supplied value.
  ///
  /// Tool arguments are untrusted LLM output: a model can emit a number or a
  /// bool where the schema says string, and `args[key] as String?` throws a
  /// `TypeError` that aborts the whole agent turn. This reader coerces
  /// numbers (routinely emitted for ids, master #398), normalizes strings
  /// (trimmed, empty treated as absent) and reports a structured tool error
  /// for other types instead of throwing, so the caller can reject the call
  /// and keep the turn alive.
  ///
  /// Returns exactly one non-null field: the normalized [value] or the
  /// [error] payload to hand back to the model.
  static ({String? value, Map<String, dynamic>? error}) optionalStringArg(
    Map<String, dynamic> args,
    String key, {
    required String tool,
  }) {
    final raw = args[key];
    if (raw == null) return (value: null, error: null);
    // Numbers are coerced (LLMs routinely emit numeric ids; master #398
    // enqueues `42` as subject "42" rather than aborting the turn).
    if (raw is num) {
      final normalized = raw.toString().normalized;
      return (value: normalized.isEmpty ? null : normalized, error: null);
    }
    if (raw is String) {
      final normalized = raw.normalized;
      return (value: normalized.isEmpty ? null : normalized, error: null);
    }
    return (
      value: null,
      error: errorPayload(
        tool: tool,
        context: 'reading "$key"',
        error: 'expected a string, got ${raw.runtimeType}',
      ),
    );
  }

  /// Parse an integer tool argument and clamp it to [[min], [max]].
  ///
  /// Thin front door for [LlmNum.boundedInt]; the codec logs any raw value
  /// it replaces with [fallback] instead of silently using the default.
  static int boundedIntArg(
    Map<String, dynamic> args,
    String key, {
    required int fallback,
    required int min,
    required int max,
  }) =>
      LlmNum.boundedInt(
        args[key],
        fallback: fallback,
        min: min,
        max: max,
        field: key,
      );

  /// Tolerantly parse a string tool argument.
  ///
  /// LLMs routinely emit numbers for string ids (e.g. `{"subjectId": 42}`).
  /// Accept a `String` or a `num` (converted via `toString()`); return null
  /// when the argument is absent or of an unexpected type. Untrusted LLM
  /// input must never be downcast with `as String?` - that throws on a num.
  static String? stringArg(Map<String, dynamic> args, String key) {
    final value = args[key];
    if (value == null) return null;
    if (value is String) return value;
    if (value is num) return value.toString();
    return null;
  }

  /// The value of an enum argument, normalized; null unless it is one of
  /// [allowed].
  ///
  /// An unknown value must be refused by the caller, never mapped to a default
  /// (#1734): the answer would name a choice that was not applied.
  static String? enumArg(
    Map<String, dynamic> args,
    String key,
    Set<String> allowed,
  ) {
    final value = stringArg(args, key)?.normalized;
    return allowed.contains(value) ? value : null;
  }

  /// The subject id argument, normalized; empty when absent.
  ///
  /// The one reader of `subjectId` for tools that look a subject up or write
  /// one (#2041): a padded or upper-case spelling from the model must neither
  /// slip past the per-subject preparation switch nor be stored under an id
  /// that no exact lookup finds again.
  static String subjectIdArg(Map<String, dynamic> args) =>
      (stringArg(args, 'subjectId') ?? '').normalized;

  /// Tolerantly parse a boolean tool argument.
  ///
  /// LLMs routinely emit `"false"` (string) or `0`/`1` (number) for boolean
  /// parameters despite the `"type": "boolean"` schema. Accept a `bool`, a
  /// `"true"`/`"false"` string (case-insensitive, trimmed), or a `num`
  /// (`0` -> false, any other number -> true); return null when the argument
  /// is absent or unparseable. Untrusted LLM input must never be downcast
  /// with `as bool?` - that throws on a string.
  static bool? boolArg(Map<String, dynamic> args, String key) {
    final value = args[key];
    if (value == null) return null;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.normalized;
      if (normalized == 'true' || normalized == '1') return true;
      if (normalized == 'false' || normalized == '0') return false;
      return null;
    }
    return null;
  }
}

/// The single decoder for LLM-emitted numeric values.
///
/// Models routinely emit numbers as strings (`"30"`), as integral doubles
/// (`30.0`), with stray whitespace (`" 5 "`) or even `NaN`. Every layer that
/// reads them (tool arguments, model JSON decoders such as
/// `LessonSection.fromJson`) must agree on what counts as a number, otherwise
/// the same value is a number in one layer and a missing value in another
/// (silently replaced by a local default). Do not add local
/// re-implementations; extend this codec instead.
abstract final class LlmNum {
  static final Logger _logger = const Logger('LlmNum');

  /// Decodes [value] to a finite [num], or null.
  ///
  /// Accepts a [num] or a numeric string after trimming. Rejects NaN and
  /// Infinity: they cannot be encoded as JSON and poison arithmetic.
  static num? tryNum(Object? value) {
    if (value == null) return null;
    final num? parsed;
    if (value is num) {
      parsed = value;
    } else {
      parsed = num.tryParse(value.toString().trim());
    }
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }

  /// Decodes an integer argument, or null when it is absent/unparseable.
  ///
  /// A finite number is truncated toward zero (`30.7` -> 30), matching the
  /// historical `num.toInt()` behaviour for JSON numbers. A raw value that
  /// is present but rejected is logged instead of silently becoming null.
  static int? intOrNull(Object? value, {String? field}) {
    final parsed = tryNum(value);
    if (parsed == null) {
      if (value != null) {
        _logger.w('${_label(field)}ignored non-numeric value "$value"');
      }
      return null;
    }
    return parsed.toInt();
  }

  /// Decodes an integer argument and clamps it to [[min], [max]].
  ///
  /// LLM-emitted numbers are untrusted: a negative `limit` makes
  /// `Iterable.take` throw `RangeError`, and a huge one bypasses the intended
  /// cap. Returns [fallback] (also clamped) when the argument is absent or
  /// unparseable; a rejected raw value is logged with the default it was
  /// replaced by, never dropped silently.
  static int boundedInt(
    Object? value, {
    required int fallback,
    required int min,
    required int max,
    String? field,
  }) {
    final clampedFallback =
        fallback < min ? min : (fallback > max ? max : fallback);
    final parsed = tryNum(value);
    if (parsed == null) {
      if (value != null) {
        _logger.w(
          '${_label(field)}ignored non-numeric value "$value"; '
          'using default $clampedFallback',
        );
      }
      return clampedFallback;
    }
    final intValue = parsed.toInt();
    if (intValue < min) {
      _logger.d('${_label(field)}clamped $intValue to minimum $min');
      return min;
    }
    if (intValue > max) {
      _logger.d('${_label(field)}clamped $intValue to maximum $max');
      return max;
    }
    return intValue;
  }

  static String _label(String? field) => field == null ? '' : '$field: ';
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
    // The run's correlation id: the idle executor stamps it as the parent's
    // attributionId (issue #2171 moved it out of sessionId); fall back to
    // sessionId for parents created before that split.
    String? attributionId;
    for (final task in taskManager.tasks) {
      if (task.id == taskId) {
        attributionId = task.attributionId ?? task.sessionId;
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
      // attribution id; direct invocations have none and keep the
      // window-based sum (documented tradeoff in #405).
      if (attributionId != null &&
          (task.attributionId ?? task.sessionId) != attributionId) {
        continue;
      }
      tokens += task.tokensUsed;
      input += task.inputTokens;
      output += task.outputTokens;
      cost += task.estimatedCost;
    }
    return (tokens: tokens, input: input, output: output, cost: cost);
  }
}

/// Zone key carrying the [PrepReservation] the enclosing [IdleExecutor]
/// already holds for the current prep invocation (#3442).
const Symbol prepReservationKey = #studykingPrepReservation;

/// Reserves [tokens] for [category] for one in-flight prep invocation,
/// reusing an enclosing executor lease instead of reserving it twice (#3442).
///
/// The [IdleExecutor] reserves a task's estimate before running its closure
/// and exposes that lease in the zone under [prepReservationKey]. A prep tool
/// invoked inside that run must reuse the lease: taking a second reservation
/// for the same category and estimate doubles `reservedFor(category)` against
/// the one shared [PrepReservationLedger], so `remainingFor`/`canSpend`
/// under-report headroom and a concurrent prep task that would fit is
/// deferred as "budget exhausted".
///
/// When no enclosing lease matches - the tool was invoked directly from
/// mentor chat (no executor zone), or the task's category differs - the
/// tool's own reservation is the only one and is taken here as before.
///
/// Returns null when no lease covers the call and the budget denies it; the
/// caller must then return its deferrable "budget exhausted" payload.
PrepReservation? reservePrepBudget(
  PrepBudgetService? budget,
  PrepCategory category,
  int tokens,
) {
  final enclosing = Zone.current[prepReservationKey] as PrepReservation?;
  if (enclosing != null &&
      !enclosing.isReleased &&
      enclosing.taskTypeKey == category.taskTypeKey) {
    // A non-owning view: the tool's finally-release must not end the
    // executor's lease before the run does.
    return enclosing.view();
  }
  return budget?.tryReserve(category, tokens);
}
