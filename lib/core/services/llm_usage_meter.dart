import 'package:flutter/foundation.dart' show ChangeNotifier;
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

  /// Prompt tokens served from the provider's prompt cache. A subset of
  /// [inputTokens] (OpenAI-style usage reporting), so they are billed at the
  /// cached-input rate instead of the full input rate.
  final int cachedInputTokens;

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
    this.cachedInputTokens = 0,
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
    'cachedInputTokens': cachedInputTokens,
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
    cachedInputTokens: (json['cachedInputTokens'] as num?)?.toInt() ?? 0,
    cost: (json['cost'] as num).toDouble(),
    timestamp: DateTime.parse(json['timestamp'] as String),
    success: json['success'] as bool? ?? true,
    taskType: json['taskType'] as String?,
    sessionId: json['sessionId'] as String?,
  );
}

/// Aggregated usage for one UTC day, kept independently of the raw records so
/// lifetime totals and rolling-window sums survive raw-record eviction.
class _UsageBucket {
  final Map<String, int> tokensByTaskType = <String, int>{};
  final Map<String, double> costByTaskType = <String, double>{};
  final Map<String, int> tokensByFeature = <String, int>{};
  final Map<String, double> costByFeature = <String, double>{};

  int get totalTokens =>
      tokensByFeature.values.fold(0, (sum, value) => sum + value);

  double get totalCost =>
      costByFeature.values.fold(0.0, (sum, value) => sum + value);

  void add(LlmUsageRecord record) {
    final type = record.taskType ?? 'unknown';
    tokensByTaskType[type] =
        (tokensByTaskType[type] ?? 0) + record.totalTokens;
    costByTaskType[type] = (costByTaskType[type] ?? 0.0) + record.cost;
    tokensByFeature[record.feature] =
        (tokensByFeature[record.feature] ?? 0) + record.totalTokens;
    costByFeature[record.feature] =
        (costByFeature[record.feature] ?? 0.0) + record.cost;
  }

  Map<String, dynamic> toJson() => {
    'tokensByTaskType': Map<String, int>.of(tokensByTaskType),
    'costByTaskType': Map<String, double>.of(costByTaskType),
    'tokensByFeature': Map<String, int>.of(tokensByFeature),
    'costByFeature': Map<String, double>.of(costByFeature),
  };

  static _UsageBucket? fromJson(Object? value) {
    if (value is! Map) return null;
    final json = Map<String, dynamic>.from(value);
    final bucket = _UsageBucket();
    _readIntMap(json['tokensByTaskType'], bucket.tokensByTaskType);
    _readDoubleMap(json['costByTaskType'], bucket.costByTaskType);
    _readIntMap(json['tokensByFeature'], bucket.tokensByFeature);
    _readDoubleMap(json['costByFeature'], bucket.costByFeature);
    return bucket;
  }

  static void _readIntMap(Object? value, Map<String, int> target) {
    if (value is! Map) return;
    for (final entry in value.entries) {
      final amount = (entry.value as num?)?.toInt();
      if (amount != null) target[entry.key.toString()] = amount;
    }
  }

  static void _readDoubleMap(Object? value, Map<String, double> target) {
    if (value is! Map) return;
    for (final entry in value.entries) {
      final amount = (entry.value as num?)?.toDouble();
      if (amount != null) target[entry.key.toString()] = amount;
    }
  }
}

/// Mutable LLM usage history.
///
/// Extends [ChangeNotifier] so reactive consumers (the Settings token
/// summary, see `llmUsageRevisionProvider` in `llm_providers.dart`) rebuild
/// when usage is recorded or cleared instead of showing stale totals until
/// an unrelated interaction happens to rebuild them (#992).
///
/// Accounting is canonical: every record feeds day-bucketed aggregates
/// ([_buckets]) that are persisted with the raw records and never evicted.
/// Raw records are only kept for [rawRecordRetention] (from the newest
/// record) so every rolling budget window still has exact per-record data;
/// older records collapse into the aggregates. Lifetime totals and prep-cap
/// enforcement therefore do not shrink when raw history is trimmed
/// (#1673/#394/#2422), and costs are resolved per model id (#1674/#393).
class LlmUsageMeter extends ChangeNotifier {
  static final Logger _logger = const Logger('LlmUsageMeter');

  /// Reserved box key holding the persisted aggregates. Record ids never
  /// collide with it because it is not a valid record id.
  static const String aggregatesBoxKey = '__usage_aggregates_v1__';

  /// How long raw records are kept, measured from the newest record. Longer
  /// than the largest budget window ([PrepBudgetWindow] maxes at one week) by
  /// one day so the partial leading day of any window still has raw records.
  static const Duration rawRecordRetention = Duration(days: 8);

  static const int _millisecondsPerDay = Duration.millisecondsPerDay;

  bool _isDisposed = false;

  void _notifyListeners() {
    if (_isDisposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  final List<LlmUsageRecord> _records = [];

  /// Per-UTC-day aggregates keyed by `millisecondsSinceEpoch ~/ day`. They
  /// outlive [_records] and are the source of truth for every total.
  final Map<int, _UsageBucket> _buckets = <int, _UsageBucket>{};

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
    _buckets.clear();
    var restoredAggregates = false;
    for (final key in box.keys) {
      final entry = box.get(key);
      if (key == aggregatesBoxKey) {
        restoredAggregates = _restoreAggregates(entry);
        continue;
      }
      if (entry is Map) {
        try {
          _records.add(
            LlmUsageRecord.fromJson(Map<String, dynamic>.from(entry)),
          );
        } catch (e) {
          _logger.w('Skipping malformed usage record "$key"', e);
        }
      }
    }
    if (!restoredAggregates) {
      // Boxes written before aggregates existed: rebuild them from the
      // surviving raw records.
      for (final record in _records) {
        _bucketFor(record.timestamp).add(record);
      }
    }
    _notifyListeners();
  }

  bool _restoreAggregates(Object? value) {
    if (value is! Map) {
      _logger.w('Ignoring malformed usage aggregates in the usage box');
      return false;
    }
    try {
      final json = Map<String, dynamic>.from(value);
      final buckets = json['buckets'];
      if (buckets is! Map) return false;
      final restored = <int, _UsageBucket>{};
      for (final entry in buckets.entries) {
        final day = int.tryParse(entry.key.toString());
        if (day == null) continue;
        final bucket = _UsageBucket.fromJson(entry.value);
        if (bucket != null) restored[day] = bucket;
      }
      _buckets.addAll(restored);
      return true;
    } catch (e) {
      _logger.w('Failed to restore usage aggregates', e);
      return false;
    }
  }

  Map<String, dynamic> _aggregatesToJson() => {
    'buckets': {
      for (final entry in _buckets.entries)
        entry.key.toString(): entry.value.toJson(),
    },
  };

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
      await box.put(aggregatesBoxKey, _aggregatesToJson());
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

  _UsageBucket _bucketFor(DateTime timestamp) {
    final day = timestamp.millisecondsSinceEpoch ~/ _millisecondsPerDay;
    return _buckets.putIfAbsent(day, _UsageBucket.new);
  }

  /// Drops raw records older than [rawRecordRetention] relative to [newest].
  /// Their spend already lives on in [_buckets], so totals are unaffected.
  void _pruneRawRecords(DateTime newest) {
    final cutoff = newest.subtract(rawRecordRetention);
    _records.removeWhere((record) => record.timestamp.isBefore(cutoff));
  }

  LlmUsageRecord recordUsage({
    required String id,
    required String feature,
    required String modelId,
    required int inputTokens,
    required int outputTokens,
    int cachedInputTokens = 0,
    bool success = true,
    String? taskType,
    String? sessionId,
    DateTime? timestamp,
  }) {
    final cost = UsageRecord.calculateTotalCostForModel(
      modelId,
      inputTokens,
      outputTokens,
      cachedInputTokens,
    );
    final record = LlmUsageRecord(
      id: id,
      feature: feature,
      modelId: modelId,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      cachedInputTokens: cachedInputTokens.clamp(0, inputTokens),
      cost: cost,
      timestamp: timestamp ?? DateTime.now(),
      success: success,
      taskType: taskType,
      sessionId: sessionId,
    );
    _records.add(record);
    _bucketFor(record.timestamp).add(record);
    _pruneRawRecords(record.timestamp);
    _persist();
    _notifyListeners();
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
    for (final bucket in _buckets.values) {
      for (final entry in bucket.tokensByFeature.entries) {
        totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
      }
    }
    return totals;
  }

  Map<String, double> getTotalCostPerFeature() {
    final totals = <String, double>{};
    for (final bucket in _buckets.values) {
      for (final entry in bucket.costByFeature.entries) {
        totals[entry.key] = (totals[entry.key] ?? 0.0) + entry.value;
      }
    }
    return totals;
  }

  double getTotalCost() =>
      _buckets.values.fold(0.0, (sum, bucket) => sum + bucket.totalCost);

  int getTotalTokens() =>
      _buckets.values.fold(0, (sum, bucket) => sum + bucket.totalTokens);

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]),
  /// counting only records timestamped at or after [since] (inclusive).
  ///
  /// Exact for any window covered by [rawRecordRetention] (all budget
  /// windows); for older cutoffs the partial leading day can no longer be
  /// reconstructed from raw records and is omitted.
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) {
    return _sumSince(
      since,
      (bucket) => bucket.costByTaskType,
      (record) => record.cost,
    ).map((key, value) => MapEntry(key, value.toDouble()));
  }

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]).
  /// Lifetime total: includes records already evicted from raw history.
  Map<String, double> getTotalCostPerTaskType() {
    final totals = <String, double>{};
    for (final bucket in _buckets.values) {
      for (final entry in bucket.costByTaskType.entries) {
        totals[entry.key] = (totals[entry.key] ?? 0.0) + entry.value;
      }
    }
    return totals;
  }

  /// Total tokens grouped by task type, counting only records timestamped at
  /// or after [since] (inclusive). Used by the rolling preparation budget so
  /// spend older than the budget window no longer counts against the caps.
  ///
  /// Exact for any window covered by [rawRecordRetention] (all budget
  /// windows); for older cutoffs the partial leading day can no longer be
  /// reconstructed from raw records and is omitted.
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) {
    return _sumSince(
      since,
      (bucket) => bucket.tokensByTaskType,
      (record) => record.totalTokens,
    ).map((key, value) => MapEntry(key, value.toInt()));
  }

  /// Total tokens grouped by task type. Lifetime total: includes records
  /// already evicted from raw history.
  Map<String, int> getTotalTokensPerTaskType() {
    final totals = <String, int>{};
    for (final bucket in _buckets.values) {
      for (final entry in bucket.tokensByTaskType.entries) {
        totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
      }
    }
    return totals;
  }

  /// Sums day buckets from the first fully-covered day after [since], plus
  /// the raw records of the partial leading day.
  Map<String, num> _sumSince(
    DateTime since,
    Map<String, num> Function(_UsageBucket) bucketValues,
    num Function(LlmUsageRecord) recordValue,
  ) {
    final sinceMs = since.millisecondsSinceEpoch;
    final firstDay = sinceMs ~/ _millisecondsPerDay;
    final aligned = sinceMs == firstDay * _millisecondsPerDay;
    final firstFullDay = aligned ? firstDay : firstDay + 1;
    final partialEndMs = firstFullDay * _millisecondsPerDay;

    final totals = <String, num>{};
    _buckets.forEach((day, bucket) {
      if (day < firstFullDay) return;
      for (final entry in bucketValues(bucket).entries) {
        totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
      }
    });
    for (final record in _records) {
      final ms = record.timestamp.millisecondsSinceEpoch;
      if (ms < sinceMs || ms >= partialEndMs) continue;
      final key = record.taskType ?? 'unknown';
      totals[key] = (totals[key] ?? 0) + recordValue(record);
    }
    return totals;
  }

  /// Clears all usage records and aggregates from memory and persists the
  /// clear to the box via the same ordered save path as [recordUsage], so
  /// the cleared history stays cleared across restarts.
  void clear() {
    _records.clear();
    _buckets.clear();
    _persist();
    _notifyListeners();
  }
}
