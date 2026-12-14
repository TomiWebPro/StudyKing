import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/settings/data/models/settings_model.dart';

class LlmUsageRecord {
  final String id;
  final String feature;
  final String modelId;
  final int inputTokens;
  final int outputTokens;
  final double cost;
  final DateTime timestamp;
  final bool success;

  /// Coarse task category this usage belongs to (tutor, mentor, evaluation,
  /// generation, summarization, classification, transcription, background),
  /// or `null` when it could not be classified. Enables cost-per-task tracking.
  final String? taskType;

  /// Identifier of the teaching session (`TutorSession.id`) that triggered this
  /// LLM call, or `null` when the usage is not attributable to a specific
  /// lesson (e.g. mentor turns, background prep). Enables per-lesson
  /// token/cost drill-down in the LLM task-manager portal
  /// (Vision Next-Term §0 steerability / §4.4 prep-vs-live).
  final String? sessionId;

  LlmUsageRecord({
    required this.id,
    required this.feature,
    required this.modelId,
    required this.inputTokens,
    required this.outputTokens,
    required this.cost,
    required this.timestamp,
    this.success = true,
    this.taskType,
    this.sessionId,
  });

  int get totalTokens => inputTokens + outputTokens;

  Map<String, dynamic> toJson() => {
    'id': id,
    'feature': feature,
    'modelId': modelId,
    'inputTokens': inputTokens,
    'outputTokens': outputTokens,
    'cost': cost,
    'timestamp': timestamp.toIso8601String(),
    'success': success,
    'taskType': taskType,
    'sessionId': sessionId,
  };

  factory LlmUsageRecord.fromJson(Map<String, dynamic> json) => LlmUsageRecord(
    id: _requireString(json['id'], 'id'),
    feature: _requireString(json['feature'], 'feature'),
    modelId: _requireString(json['modelId'], 'modelId'),
    inputTokens: _toInt(json['inputTokens'], 'inputTokens'),
    outputTokens: _toInt(json['outputTokens'], 'outputTokens'),
    cost: _toDouble(json['cost'], 'cost'),
    timestamp: _toDateTime(json['timestamp']),
    success: json['success'] is bool ? json['success'] as bool : true,
    taskType: json['taskType'] as String?,
    sessionId: json['sessionId'] as String?,
  );
}

/// Requires a non-null [String] for load-bearing identity fields. Throws
/// [FormatException] (caught per-entry by the caller) so one renamed or
/// mistyped field cannot abort loading of every other record.
String _requireString(Object? value, String field) {
  if (value is String) return value;
  throw FormatException('LlmUsageRecord has invalid $field: $value');
}

/// Tolerates `num` values and numeric strings (e.g. `"100"` from a schema
/// migration); throws [FormatException] on anything unparseable.
int _toInt(Object? value, String field) {
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value) ?? double.tryParse(value)?.toInt();
    if (parsed != null) return parsed;
  }
  throw FormatException('LlmUsageRecord has invalid $field: $value');
}

/// Tolerates `num` values and numeric strings; throws on unparseable input.
double _toDouble(Object? value, String field) {
  if (value is num) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('LlmUsageRecord has invalid $field: $value');
}

/// Accepts [DateTime] instances and ISO-8601 strings; throws
/// [FormatException] on malformed timestamps instead of the bare
/// [FormatException] from [DateTime.parse], so the caller can skip just
/// the bad entry with the field context in the message.
DateTime _toDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('LlmUsageRecord has invalid timestamp: $value');
}

class LlmUsageMeter {
  static final Logger _logger = const Logger('LlmUsageMeter');

  final List<LlmUsageRecord> _records = [];
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  /// Opens the usage box and restores persisted records. A single malformed
  /// record must not abort loading of the rest: each entry is parsed in its
  /// own try/catch and only the bad entry is skipped (logged at `.w` with
  /// its box key). Box-open failures are likewise logged and leave the
  /// meter starting empty, so the fire-and-forget `init()` call in
  /// `llm_providers.dart` can never surface as an unhandled async error.
  Future<void> init() async {
    try {
      _box = await HiveInitializer.box<dynamic>(HiveBoxNames.llmUsageRecords);
      _loadFromBox();
    } catch (e) {
      _logger.w(
        'LlmUsageMeter.init could not open the usage box; starting empty',
        e,
      );
    }
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _records.clear();
    for (final key in box.keys) {
      try {
        final entry = box.get(key);
        if (entry is Map) {
          _records.add(LlmUsageRecord.fromJson(Map<String, dynamic>.from(entry)));
        } else {
          _logger.w('Skipping non-map usage record for key=$key');
        }
      } catch (e) {
        _logger.w('Skipping malformed usage record for key=$key', e);
      }
    }
  }

  Future<void> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    try {
      // The clear must fully complete before the puts start. Firing
      // both unawaited lets Hive's async keystore updates interleave,
      // which nondeterministically either drops the just-written
      // records or leaves stale ones behind for the next init().
      await box.clear();
      for (final record in _records) {
        await box.put(record.id, record.toJson());
      }
    } catch (e) {
      _logger.w('Failed to persist usage records to box', e);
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

  LlmUsageRecord recordUsage({
    required String id,
    required String feature,
    required String modelId,
    required int inputTokens,
    required int outputTokens,
    bool success = true,
    String? taskType,
    String? sessionId,
  }) {
    final pricing = UsageRecord.pricingConfig;
    final cost = pricing.calculateTotalCost(inputTokens, outputTokens, 0);
    final record = LlmUsageRecord(
      id: id,
      feature: feature,
      modelId: modelId,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      cost: cost,
      timestamp: DateTime.now(),
      success: success,
      taskType: taskType,
      sessionId: sessionId,
    );
    _records.add(record);
    if (_records.length > 1000) {
      _records.removeAt(0);
    }
    _persist();
    return record;
  }

  List<LlmUsageRecord> getRecords({String? feature, int? limit, String? sessionId}) {
    var result = _records.reversed.toList();
    if (feature != null) {
      result = result.where((r) => r.feature == feature).toList();
    }
    if (sessionId != null) {
      result = result.where((r) => r.sessionId == sessionId).toList();
    }
    if (limit != null && limit < result.length) {
      result = result.take(limit).toList();
    }
    return result;
  }

  /// Returns usage records attributed to [sessionId], most recent first.
  /// Used by the LLM task-manager portal to show per-lesson token/cost
  /// drill-down (Vision Next-Term §0 steerability).
  List<LlmUsageRecord> getRecordsBySession(String sessionId) {
    return _records.reversed.where((r) => r.sessionId == sessionId).toList();
  }

  Map<String, int> getTotalTokensPerFeature() {
    final totals = <String, int>{};
    for (final record in _records) {
      totals[record.feature] = (totals[record.feature] ?? 0) + record.totalTokens;
    }
    return totals;
  }

  Map<String, double> getTotalCostPerFeature() {
    final totals = <String, double>{};
    for (final record in _records) {
      totals[record.feature] = (totals[record.feature] ?? 0.0) + record.cost;
    }
    return totals;
  }

  double getTotalCost() {
    return _records.fold(0.0, (sum, r) => sum + r.cost);
  }

  int getTotalTokens() {
    return _records.fold(0, (sum, r) => sum + r.totalTokens);
  }

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]).
  Map<String, double> getTotalCostPerTaskType() {
    final totals = <String, double>{};
    for (final record in _records) {
      final key = record.taskType ?? 'unknown';
      totals[key] = (totals[key] ?? 0.0) + record.cost;
    }
    return totals;
  }

  /// Total tokens grouped by task type.
  Map<String, int> getTotalTokensPerTaskType() {
    final totals = <String, int>{};
    for (final record in _records) {
      final key = record.taskType ?? 'unknown';
      totals[key] = (totals[key] ?? 0) + record.totalTokens;
    }
    return totals;
  }

  /// Clears all usage records from memory and persists the clear to
  /// the box via the same ordered save path as [recordUsage], so the
  /// cleared history stays cleared across restarts.
  void clear() {
    _records.clear();
    _persist();
  }
}


