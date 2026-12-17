import 'dart:async';

import '../../errors/result.dart';
import '../../utils/logger.dart';
import '../../utils/string_extensions.dart';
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

  /// Read an optional string tool argument without ever downcasting the
  /// model-supplied value.
  ///
  /// Tool arguments are untrusted LLM output: a model can emit a number or a
  /// bool where the schema says string, and `args[key] as String?` throws a
  /// `TypeError` that aborts the whole agent turn. This reader type-checks,
  /// normalizes (trimmed, empty treated as absent) and reports a structured
  /// tool error instead of throwing, so the caller can reject the call and
  /// keep the turn alive.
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
  /// Estimated input tokens this prep task will consume.
  int get estimatedInputTokens;

  /// Estimated output tokens this prep task will produce.
  int get estimatedOutputTokens;

  /// Total estimated tokens (input + output).
  int get estimatedTotalTokens => estimatedInputTokens + estimatedOutputTokens;

  /// CPU and network intensity class for the prep scheduler.
  PrepCpuClass get cpuClass;

  /// Whether this prep tool requires network access.
  bool get needsNetwork => cpuClass != PrepCpuClass.light;

  /// The [PrepCategory] this tool belongs to, for budget tracking.
  PrepCategory get prepCategory;
}
