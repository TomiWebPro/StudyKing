import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:studyking/core/data/box_rewrite.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/init_gate.dart';
import 'package:studyking/core/utils/json_decode.dart';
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
  /// cached-input rate instead of the full input rate (#1674).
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

  /// Copy with the given fields replaced. A `null` argument keeps the
  /// current value (the record's nullable fields cannot be cleared here).
  LlmUsageRecord copyWith({
    String? id,
    String? feature,
    String? modelId,
    int? inputTokens,
    int? outputTokens,
    int? cachedInputTokens,
    double? cost,
    DateTime? timestamp,
    bool? success,
    String? taskType,
    String? sessionId,
  }) =>
      LlmUsageRecord(
        id: id ?? this.id,
        feature: feature ?? this.feature,
        modelId: modelId ?? this.modelId,
        inputTokens: inputTokens ?? this.inputTokens,
        outputTokens: outputTokens ?? this.outputTokens,
        cachedInputTokens: cachedInputTokens ?? this.cachedInputTokens,
        cost: cost ?? this.cost,
        timestamp: timestamp ?? this.timestamp,
        success: success ?? this.success,
        taskType: taskType ?? this.taskType,
        sessionId: sessionId ?? this.sessionId,
      );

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

  /// Decodes one persisted usage record through the shared [JsonDecode]
  /// policy.
  ///
  /// Throws [JsonDecodeException] (a [FormatException]) with the offending
  /// field name on corrupt data; `_loadFromBox` catches it per entry so one
  /// bad record never aborts the rest of the restore.
  factory LlmUsageRecord.fromJson(Map<String, dynamic> json) => LlmUsageRecord(
    id: JsonDecode.requireString(json['id'], 'id'),
    feature: JsonDecode.requireString(json['feature'], 'feature'),
    modelId: JsonDecode.requireString(json['modelId'], 'modelId'),
    inputTokens: JsonDecode.toInt(json['inputTokens'], 'inputTokens'),
    outputTokens: JsonDecode.toInt(json['outputTokens'], 'outputTokens'),
    cachedInputTokens: JsonDecode.toInt(
      json['cachedInputTokens'],
      'cachedInputTokens',
      fallback: 0,
    ),
    cost: JsonDecode.toDouble(json['cost'], 'cost'),
    timestamp: JsonDecode.toDateTime(json['timestamp'], 'timestamp'),
    success: JsonDecode.toBool(json['success'], 'success', fallback: true),
    taskType: JsonDecode.nullableString(json['taskType'], 'taskType'),
    sessionId: JsonDecode.nullableString(json['sessionId'], 'sessionId'),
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

  /// Moves one record's contribution from [previousTaskType] to the record's
  /// current task type, keeping the per-task-type aggregates consistent with
  /// [LlmUsageMeter.reattributeUsageTaskType].
  void reattribute(LlmUsageRecord record, String? previousTaskType) {
    final from = previousTaskType ?? 'unknown';
    final to = record.taskType ?? 'unknown';
    if (from == to) return;
    final tokens = record.totalTokens;
    tokensByTaskType[from] = (tokensByTaskType[from] ?? 0) - tokens;
    costByTaskType[from] = (costByTaskType[from] ?? 0.0) - record.cost;
    tokensByTaskType[to] = (tokensByTaskType[to] ?? 0) + tokens;
    costByTaskType[to] = (costByTaskType[to] ?? 0.0) + record.cost;
    if (tokensByTaskType[from] == 0) tokensByTaskType.remove(from);
    if (costByTaskType[from] == 0) costByTaskType.remove(from);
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
class LlmUsageMeter extends ChangeNotifier with InitGate {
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

  @override
  Logger get initLogger => _logger;

  @override
  String get initLabel => 'LlmUsageMeter';

  @override
  String get initFailureMessage =>
      'Failed to initialize LlmUsageMeter; usage records will be kept in '
      'memory only and logged on every save instead of being lost '
      'silently (#2282)';

  /// Idempotent: only the first call opens the box; later calls return
  /// the same future instead of reloading over newer in-memory state.
  Future<void> init() => initOnce(_doInit);

  Future<void> _doInit() async {
    _box = await HiveInitializer.box<dynamic>(HiveBoxNames.llmUsageRecords);
    _loadFromBox();
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    final loaded = <LlmUsageRecord>[];
    var restoredAggregates = false;
    for (final key in box.keys) {
      final entry = box.get(key);
      if (key == aggregatesBoxKey) {
        restoredAggregates = _restoreAggregates(entry);
        continue;
      }
      if (entry is Map) {
        // One malformed persisted record must never abort the whole restore:
        // init() is fire-and-forget, and the next save rewrites the box from
        // the (then partial) list, permanently deleting the remaining
        // history (#2145).
        try {
          loaded.add(LlmUsageRecord.fromJson(Map<String, dynamic>.from(entry)));
        } catch (e) {
          _logger.w('Skipping corrupt usage record', e);
        }
      } else {
        _logger.w('Skipping non-map usage record');
      }
    }
    // Merge rather than clear: records created while init was in
    // flight (#2282) must survive the load; persisted (older)
    // records come first.
    final preInit = List<LlmUsageRecord>.from(_records);
    final existingIds = preInit.map((r) => r.id).toSet();
    _records
      ..clear()
      ..addAll(loaded.where((r) => !existingIds.contains(r.id)))
      ..addAll(preInit);
    if (restoredAggregates) {
      // The restored aggregates predate the init window; only the records
      // created during it still need accounting.
      for (final record in preInit) {
        _bucketFor(record.timestamp).add(record);
      }
    } else {
      // Boxes written before aggregates existed: rebuild them from the
      // surviving raw records (the merged list, so nothing counts twice).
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

  /// Whether [json] is the persisted aggregates payload rather than a usage
  /// record. Backup/restore shares the box, so it must round-trip this entry
  /// instead of decoding it as an [LlmUsageRecord].
  static bool isAggregatesPayload(Map<String, dynamic> json) =>
      json['id'] == null && json['buckets'] is Map;

  Future<void> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) {
      if (initFailed) {
        _logger.w(
          'LlmUsageMeter box unavailable after failed init; '
          '${_records.length} record(s) kept in memory only (#2282)',
        );
      }
      return;
    }
    try {
      // Snapshot: a record added while a write is pending must not change the
      // list being iterated. The aggregates entry rides along in the same
      // atomic rewrite so the box never holds records without their totals.
      await rewriteBox(box, {
        for (final record in List.of(_records)) record.id: record.toJson(),
        aggregatesBoxKey: _aggregatesToJson(),
      });
    } catch (e) {
      _logger.w('Failed to persist usage records to box', e);
    }
  }

  /// Schedules an ordered box save. Saves run one after another, each
  /// writing the full current state, so rapid successive mutations
  /// coalesce without ever interleaving their writes. A save scheduled
  /// while init is still in flight waits for init first (#2282), so a
  /// record made immediately after the provider hands this instance
  /// out is persisted instead of being silently skipped.
  void _persist() {
    _saveChain = _saveChain.then((_) async {
      // A save scheduled while init is in flight waits for it first
      // (#2282), so records made right after hand-out are persisted.
      await ready;
      await _saveToBox();
    });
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
    final recordedAt = timestamp ?? DateTime.now();
    // Cached prompt tokens are a subset of the input tokens: bill them at
    // the cached-input rate and the rest at the input rate, never twice.
    // Negative counts are clamped first: a negative record would raise the
    // remaining preparation budget above its cap (#3865).
    final input = inputTokens < 0 ? 0 : inputTokens;
    final output = outputTokens < 0 ? 0 : outputTokens;
    final cached = cachedInputTokens.clamp(0, input);
    final cost = TokenPricingConfig.costForModel(
      modelId,
      recordedAt,
      inputTokens: input,
      outputTokens: output,
      cachedInputTokens: cached,
      fallback: UsageRecord.pricingConfig,
    );
    final record = LlmUsageRecord(
      id: id,
      feature: feature,
      modelId: modelId,
      inputTokens: input,
      outputTokens: output,
      cachedInputTokens: cached,
      cost: cost,
      timestamp: recordedAt,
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

  /// Re-attributes already-recorded usage to [taskType] and returns the
  /// total tokens now recorded under the re-attributed entries.
  ///
  /// Entries are matched by [ids] (a usage entry shares its id with the
  /// `LlmTask` that produced it) or, when [sessionId] is given, by the
  /// attribution session stamped on the entry. Matching entries whose task
  /// type is in [keepTaskTypes] keep their attribution: a per-call entry that
  /// already landed in a preparation category is more specific than the
  /// run-level category and must not be overwritten.
  ///
  /// Used by the idle-prep aggregate bridge (#1289) so a prep run is
  /// attributed to its preparation category by CORRECTING the physical usage
  /// entries (their real input/output counts and cost are preserved) instead
  /// of adding a second entry for tokens that were already metered.
  int reattributeUsageTaskType({
    required String taskType,
    Iterable<String> ids = const [],
    String? sessionId,
    Set<String> keepTaskTypes = const {},
  }) {
    final idSet = ids.toSet();
    bool matches(LlmUsageRecord record) =>
        idSet.contains(record.id) ||
        (sessionId != null && record.sessionId == sessionId);

    var changed = false;
    for (var i = 0; i < _records.length; i++) {
      final record = _records[i];
      if (!matches(record)) continue;
      final current = record.taskType;
      if (current == taskType) continue;
      if (current != null && keepTaskTypes.contains(current)) continue;
      final updated = record.copyWith(taskType: taskType);
      _bucketFor(record.timestamp).reattribute(updated, current);
      _records[i] = updated;
      changed = true;
    }
    if (changed) {
      _persist();
      _notifyListeners();
    }
    var total = 0;
    for (final record in _records) {
      if (matches(record)) total += record.totalTokens;
    }
    return total;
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


