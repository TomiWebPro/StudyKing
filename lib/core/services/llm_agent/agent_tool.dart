import 'dart:async';

import '../prep_budget.dart';
import '../../utils/string_extensions.dart';

abstract class AgentTool {
  String get name;
  String get description;
  Map<String, dynamic> get parameters;

  Future<dynamic> execute(Map<String, dynamic> args);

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

  /// Tolerantly parse a string tool argument.
  ///
  /// LLMs routinely emit numbers for string ids (e.g. `{"subjectId": 42}`).
  /// Accept a `String` or a `num` (converted via `toString()`); return null
  /// when the argument is absent or of an unexpected type. Untrusted LLM
  /// input must never be downcast with `as String?` — that throws on a num.
  static String? stringArg(Map<String, dynamic> args, String key) {
    final value = args[key];
    if (value == null) return null;
    if (value is String) return value;
    if (value is num) return value.toString();
    return null;
  }

  /// Tolerantly parse a boolean tool argument.
  ///
  /// LLMs routinely emit `"false"` (string) or `0`/`1` (number) for boolean
  /// parameters despite the `"type": "boolean"` schema. Accept a `bool`, a
  /// `"true"`/`"false"` string (case-insensitive, trimmed), or a `num`
  /// (`0` → false, any other number → true); return null when the argument
  /// is absent or unparseable. Untrusted LLM input must never be downcast
  /// with `as bool?` — that throws on a string.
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
