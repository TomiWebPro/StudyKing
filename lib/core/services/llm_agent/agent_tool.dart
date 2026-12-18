import 'dart:async';

import '../../errors/result.dart';
import '../../utils/logger.dart';
import '../../utils/token_estimator.dart';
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
}

/// The single decoder for LLM-emitted numeric values.
///
/// Models routinely emit numbers as strings (`"30"`), as integral doubles
/// (`30.0`), with stray whitespace (`" 5 "`) or even `NaN`. Every layer that
/// reads them (tool arguments, `ConfirmationGate` fingerprints, model JSON
/// decoders such as `LessonSection.fromJson`) must agree on what counts as a
/// number, otherwise the same value is a number in one layer and a missing
/// value in another (silently replaced by a local default). Do not add local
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
}
