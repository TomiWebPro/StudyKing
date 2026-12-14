import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/logger.dart';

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
    id: json['id'] as String,
    feature: json['feature'] as String,
    modelId: json['modelId'] as String,
    inputTokens: (json['inputTokens'] as num).toInt(),
    outputTokens: (json['outputTokens'] as num).toInt(),
    cost: (json['cost'] as num).toDouble(),
    timestamp: DateTime.parse(json['timestamp'] as String),
    success: json['success'] as bool? ?? true,
    taskType: json['taskType'] as String?,
    sessionId: json['sessionId'] as String?,
  );
}

class LlmUsageMeter {
  static final Logger _logger = const Logger('LlmUsageMeter');

  /// Reserved box key holding the lifetime aggregates. Raw records are capped
  /// at 1000 entries, but the totals that enforce prep-budget caps must never
  /// forget evicted spend, so they are accumulated here and persisted
  /// alongside the records.
  static const String lifetimeAggregatesKey = '__lifetime_aggregates_v1__';

  final List<LlmUsageRecord> _records = [];

  /// Lifetime tokens per task type, including records already evicted from
  /// [_records] by the 1000-record cap. This is the source of truth for
  /// prep-budget enforcement ([PrepBudgetService]).
  final Map<String, int> _lifetimeTokensByTaskType = {};

  /// Lifetime cost per task type, accumulated alongside
  /// [_lifetimeTokensByTaskType].
  final Map<String, double> _lifetimeCostByTaskType = {};
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  Future<void> init() async {
    _box = await HiveInitializer.box<dynamic>(HiveBoxNames.llmUsageRecords);
    _loadFromBox();
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _records.clear();
    _lifetimeTokensByTaskType.clear();
    _lifetimeCostByTaskType.clear();
    var restoredLifetime = false;
    for (final key in box.keys) {
      if (key == lifetimeAggregatesKey) {
        _restoreLifetimeAggregates(box.get(key));
        restoredLifetime = true;
        continue;
      }
      final entry = box.get(key);
      if (entry is Map) {
        _records.add(LlmUsageRecord.fromJson(Map<String, dynamic>.from(entry)));
      }
    }
    if (!restoredLifetime) {
      // Boxes written before lifetime aggregates existed: rebuild the
      // lifetime totals from the surviving raw records.
      for (final record in _records) {
        _accumulateLifetime(record);
      }
    }
  }

  void _restoreLifetimeAggregates(Object? value) {
    if (value is! Map) {
      _logger.w('Ignoring malformed lifetime aggregates in usage box');
      return;
    }
    final map = Map<String, dynamic>.from(value);
    final tokens = map['tokens'];
    if (tokens is Map) {
      for (final entry in tokens.entries) {
        final amount = (entry.value as num?)?.toInt();
        if (amount != null) {
          _lifetimeTokensByTaskType[entry.key.toString()] = amount;
        }
      }
    }
    final cost = map['cost'];
    if (cost is Map) {
      for (final entry in cost.entries) {
        final amount = (entry.value as num?)?.toDouble();
        if (amount != null) {
          _lifetimeCostByTaskType[entry.key.toString()] = amount;
        }
      }
    }
  }

  void _accumulateLifetime(LlmUsageRecord record) {
    final key = record.taskType ?? 'unknown';
    _lifetimeTokensByTaskType[key] = (_lifetimeTokensByTaskType[key] ?? 0) + record.totalTokens;
    _lifetimeCostByTaskType[key] = (_lifetimeCostByTaskType[key] ?? 0.0) + record.cost;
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
      await box.put(lifetimeAggregatesKey, {
        'tokens': Map<String, int>.of(_lifetimeTokensByTaskType),
        'cost': Map<String, double>.of(_lifetimeCostByTaskType),
      });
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
    final cost = ModelCostResolver.costFor(modelId, inputTokens, outputTokens);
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
    _accumulateLifetime(record);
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
  ///
  /// Lifetime totals: they include spend from records already evicted by the
  /// 1000-record cap, so prep-budget caps enforced off these aggregates are
  /// never under-enforced by eviction.
  Map<String, double> getTotalCostPerTaskType() {
    return Map<String, double>.of(_lifetimeCostByTaskType);
  }

  /// Total tokens grouped by task type.
  ///
  /// Lifetime totals: they include tokens from records already evicted by the
  /// 1000-record cap, so prep-budget caps enforced off these aggregates are
  /// never under-enforced by eviction.
  Map<String, int> getTotalTokensPerTaskType() {
    return Map<String, int>.of(_lifetimeTokensByTaskType);
  }

  /// Clears all usage records and lifetime aggregates from memory and persists
  /// the clear to the box via the same ordered save path as [recordUsage], so
  /// the cleared history stays cleared across restarts.
  void clear() {
    _records.clear();
    _lifetimeTokensByTaskType.clear();
    _lifetimeCostByTaskType.clear();
    _persist();
  }
}


