import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import '../data/hive_box_names.dart';
import '../theme/llm_task_status.dart';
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
  };

  factory LlmTask.fromJson(Map<String, dynamic> json) => LlmTask(
    id: _requireTaskString(json['id'], 'id'),
    feature: _requireTaskString(json['feature'], 'feature'),
    modelId: _requireTaskString(json['modelId'], 'modelId'),
    status: LlmTaskStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => LlmTaskStatus.queued,
    ),
    startTime: _toTaskDateTime(json['startTime']),
    endTime: _toNullableTaskDateTime(json['endTime']),
    tokensUsed: _toTaskInt(json['tokensUsed'], 'tokensUsed'),
    estimatedCost: _toTaskDouble(json['estimatedCost'], 'estimatedCost'),
    error: json['error'] as String?,
    description: json['description'] as String?,
    taskType: json['taskType'] as String?,
    sessionId: json['sessionId'] as String?,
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
    );
  }
}

/// Requires a non-null [String] for load-bearing identity fields. Throws
/// [FormatException] (caught per-entry by the caller) so one renamed or
/// mistyped field cannot abort loading of every other task.
String _requireTaskString(Object? value, String field) {
  if (value is String) return value;
  throw FormatException('LlmTask has invalid $field: $value');
}

/// Tolerates missing values (legacy records predate the field), `num`
/// values and numeric strings; throws [FormatException] on anything
/// unparseable so the bad entry is skipped instead of silently zeroed.
int _toTaskInt(Object? value, String field) {
  if (value == null) return 0;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value) ?? double.tryParse(value)?.toInt();
    if (parsed != null) return parsed;
  }
  throw FormatException('LlmTask has invalid $field: $value');
}

/// Tolerates missing values, `num` values and numeric strings; throws
/// [FormatException] on unparseable input.
double _toTaskDouble(Object? value, String field) {
  if (value == null) return 0.0;
  if (value is num) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('LlmTask has invalid $field: $value');
}

/// Accepts [DateTime] instances and ISO-8601 strings; throws
/// [FormatException] on malformed input so the caller skips just the bad
/// entry instead of aborting the whole restore.
DateTime _toTaskDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('LlmTask has invalid startTime: $value');
}

/// The end time is supplementary: missing or malformed values fall back to
/// `null` so one bad optional field never dooms the whole task.
DateTime? _toNullableTaskDateTime(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

class LlmTaskManager {
  static final Logger _logger = const Logger('LlmTaskManager');

  final List<LlmTask> _tasks = [];
  int _counter = 0;
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  List<LlmTask> get tasks => List.unmodifiable(_tasks);

  List<LlmTask> get activeTasks =>
      _tasks.where((t) => t.status == LlmTaskStatus.running || t.status == LlmTaskStatus.queued).toList();

  /// Opens the tasks box and restores persisted tasks. A single malformed
  /// record must not abort loading of the rest: each entry is parsed in its
  /// own try/catch and only the bad entry is skipped (logged at `.w` with
  /// its box key). Box-open failures are likewise logged and leave the
  /// manager starting empty, so the fire-and-forget `init()` call in
  /// `llm_providers.dart` can never surface as an unhandled async error.
  Future<void> init() async {
    try {
      _box = await HiveInitializer.box<dynamic>(HiveBoxNames.llmTasks);
      _loadFromBox();
    } catch (e) {
      _logger.w(
        'LlmTaskManager.init could not open the tasks box; starting empty',
        e,
      );
    }
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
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
    if (_tasks.isNotEmpty) {
      final maxId = _tasks.map((t) {
        final parts = t.id.split('_');
        return parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      }).fold(0, (a, b) => a > b ? a : b);
      _counter = maxId;
    }
  }

  Future<void> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    try {
      // The clear must fully complete before the puts start. Firing
      // both unawaited lets Hive's async keystore updates interleave,
      // which nondeterministically either drops the just-written
      // tasks or leaves stale ones behind for the next init().
      await box.clear();
      for (final task in _tasks) {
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
  }) {
    final id = 'task_${++_counter}_${DateTime.now().millisecondsSinceEpoch}';
    _tasks.add(LlmTask(
      id: id,
      feature: feature,
      modelId: modelId,
      startTime: DateTime.now(),
      description: description,
      taskType: taskType,
      sessionId: sessionId,
    ));
    if (_tasks.length > 1000) {
      _tasks.removeRange(0, _tasks.length - 1000);
    }
    _persist();
    _notify();
    return id;
  }

  void startTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(
      status: LlmTaskStatus.running,
    );
    _persist();
    _notify();
  }

  void completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0}) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(
      status: LlmTaskStatus.done,
      endTime: DateTime.now(),
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
    );
    _persist();
    _notify();
  }

  void failTask(String taskId, String error) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(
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
    if (idx == -1) return;
    final task = _tasks[idx];
    if (task.status == LlmTaskStatus.running || task.status == LlmTaskStatus.queued) {
      task.cancelCompleter?.complete();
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
    if (idx == -1) return null;
    final completer = Completer<void>();
    _tasks[idx] = _tasks[idx].copyWith(cancelCompleter: completer);
    return completer;
  }

  String retryTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return '';
    final oldTask = _tasks[idx];
    return createTask(
      feature: oldTask.feature,
      modelId: oldTask.modelId,
      description: oldTask.description,
      taskType: oldTask.taskType,
      sessionId: oldTask.sessionId,
    );
  }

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
