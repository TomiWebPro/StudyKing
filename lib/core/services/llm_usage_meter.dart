import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:studyking/core/data/box_rewrite.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/hive_initializer.dart';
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

  /// Copy with the given fields replaced. A `null` argument keeps the
  /// current value (the record's nullable fields cannot be cleared here).
  LlmUsageRecord copyWith({
    String? id,
    String? feature,
    String? modelId,
    int? inputTokens,
    int? outputTokens,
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
    cost: JsonDecode.toDouble(json['cost'], 'cost'),
    timestamp: JsonDecode.toDateTime(json['timestamp'], 'timestamp'),
    success: JsonDecode.toBool(json['success'], 'success', fallback: true),
    taskType: JsonDecode.nullableString(json['taskType'], 'taskType'),
    sessionId: JsonDecode.nullableString(json['sessionId'], 'sessionId'),
  );
}

/// Usage aggregated for one UTC day.
///
/// Buckets outlive the raw records they were built from, so lifetime totals
/// and prep-budget bookkeeping never shrink when raw history is trimmed
/// (#2422).
class _UsageBucket {
  final Map<String, int> tokensByTaskType = {};
  final Map<String, double> costByTaskType = {};
  final Map<String, int> tokensByFeature = {};
  final Map<String, double> costByFeature = {};

  void add(LlmUsageRecord record) {
    final type = record.taskType ?? 'unknown';
    tokensByTaskType[type] = (tokensByTaskType[type] ?? 0) + record.totalTokens;
    costByTaskType[type] = (costByTaskType[type] ?? 0.0) + record.cost;
    tokensByFeature[record.feature] =
        (tokensByFeature[record.feature] ?? 0) + record.totalTokens;
    costByFeature[record.feature] =
        (costByFeature[record.feature] ?? 0.0) + record.cost;
  }

  /// Moves [tokens]/[cost] from task type [from] to [to] when an existing
  /// record is re-attributed, so the aggregates stay in sync with the raw
  /// records they were built from.
  void retypeTaskType(String from, String to, int tokens, double cost) {
    if (from == to) return;
    final remainingTokens = (tokensByTaskType[from] ?? 0) - tokens;
    final remainingCost = (costByTaskType[from] ?? 0.0) - cost;
    if (remainingTokens > 0) {
      tokensByTaskType[from] = remainingTokens;
    } else {
      tokensByTaskType.remove(from);
    }
    if (remainingCost > 0) {
      costByTaskType[from] = remainingCost;
    } else {
      costByTaskType.remove(from);
    }
    tokensByTaskType[to] = (tokensByTaskType[to] ?? 0) + tokens;
    costByTaskType[to] = (costByTaskType[to] ?? 0.0) + cost;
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
/// Retention contract (single place, for every consumer): raw records are
/// kept for [rawRecordRetention] measured from the newest record, which is
/// longer than the longest preparation-budget window (one week). Windowed
/// queries are therefore exact within that horizon, while older spend lives
/// on in the persisted per-day aggregates ([_buckets]) that back every
/// lifetime total. Nothing evicts spend that is still inside a budget window
/// (#2422).
class LlmUsageMeter extends ChangeNotifier with InitGate {
  static final Logger _logger = const Logger('LlmUsageMeter');

  /// Reserved box key holding the persisted aggregates. Record ids are
  /// generated identifiers, so a `__`-prefixed key never collides with one.
  static const String aggregatesBoxKey = '__usage_aggregates_v1__';

  /// Whether [value] is the persisted aggregates payload written under
  /// [aggregatesBoxKey] rather than a usage record.
  ///
  /// The aggregates share the usage box, so backup/restore must round-trip
  /// this sentinel as opaque data instead of decoding it as a record
  /// ([LlmUsageRecord.fromJson] throws on it and would abort a restore).
  static bool isAggregatesPayload(Object? value) =>
      value is Map && value['buckets'] is Map;

  /// How long raw records are retained, measured from the newest record.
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

  /// Per-UTC-day aggregates keyed by day number. They are persisted with the
  /// raw records and are the source of truth for lifetime totals.
  final Map<int, _UsageBucket> _buckets = {};

  DateTime? _newestTimestamp;

  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();
  // A save is queued but not started: further mutations need no extra save
  // because the queued one snapshots the latest state when it starts.
  bool _saveScheduled = false;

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

  int _dayKey(DateTime timestamp) {
    final utc = timestamp.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day).millisecondsSinceEpoch ~/
        _millisecondsPerDay;
  }

  _UsageBucket _bucketFor(DateTime timestamp) =>
      _buckets.putIfAbsent(_dayKey(timestamp), _UsageBucket.new);

  void _trackNewest(DateTime timestamp) {
    final newest = _newestTimestamp;
    if (newest == null || timestamp.isAfter(newest)) {
      _newestTimestamp = timestamp;
    }
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    final preInit = List<LlmUsageRecord>.from(_records);
    _records.clear();
    _buckets.clear();
    _newestTimestamp = null;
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
          _records
              .add(LlmUsageRecord.fromJson(Map<String, dynamic>.from(entry)));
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
    final existingIds = _records.map((r) => r.id).toSet();
    final merged = preInit.where((r) => !existingIds.contains(r.id)).toList();
    _records.addAll(merged);
    if (!restoredAggregates) {
      // Boxes written before aggregates existed: rebuild them from the
      // surviving raw records (records already evicted by the old cap are
      // unrecoverable).
      _buckets.clear();
      for (final record in _records) {
        _bucketFor(record.timestamp).add(record);
      }
    } else {
      // Records made while init was in flight are not in the persisted
      // aggregates (a save waits for init), so add them exactly once.
      for (final record in merged) {
        _bucketFor(record.timestamp).add(record);
      }
    }
    for (final record in _records) {
      _trackNewest(record.timestamp);
    }
    _notifyListeners();
  }

  bool _restoreAggregates(Object? value) {
    if (value is! Map) return false;
    try {
      final buckets = value['buckets'];
      if (buckets is! Map) return false;
      for (final entry in buckets.entries) {
        final day = int.tryParse(entry.key.toString());
        final bucket = _UsageBucket.fromJson(entry.value);
        if (day != null && bucket != null) _buckets[day] = bucket;
      }
      return true;
    } catch (e) {
      _logger.w('Corrupt usage aggregates; rebuilding from raw records', e);
      _buckets.clear();
      return false;
    }
  }

  /// Cheap append-order prune used on every record: records are added in
  /// order, so expired ones form a prefix. Out-of-order old arrivals are
  /// rejected before being added (see [recordUsage]).
  void _pruneExpiredFront(DateTime cutoff) {
    var firstRetained = 0;
    while (firstRetained < _records.length &&
        _records[firstRetained].timestamp.isBefore(cutoff)) {
      firstRetained++;
    }
    if (firstRetained > 0) _records.removeRange(0, firstRetained);
  }

  Map<String, dynamic> _aggregatesToJson() => {
    'version': 1,
    'buckets': {
      for (final entry in _buckets.entries)
        entry.key.toString(): entry.value.toJson(),
    },
  };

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
    // Snapshot everything before the first await (#2423): each Hive write
    // suspends, and a concurrent recordUsage/clear mutating the live list
    // mid-iteration would throw ConcurrentModificationError after the box
    // was cleared, truncating the persisted history. The mutation's own
    // chained save rewrites the full latest state.
    final records = List<LlmUsageRecord>.of(_records);
    final aggregates = _aggregatesToJson();
    try {
      // rewriteBox writes the new values first and removes stale keys last,
      // so the aggregates sentinel (#2422) and every live record survive a
      // concurrent mutation, and a process killed mid-save keeps the old rows
      // instead of finding an emptied box.
      await rewriteBox(box, {
        aggregatesBoxKey: aggregates,
        for (final record in records) record.id: record.toJson(),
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
    if (_saveScheduled) return;
    _saveScheduled = true;
    _saveChain = _saveChain.then((_) async {
      _saveScheduled = false;
      // A save scheduled while init is in flight waits for it first
      // (#2282), so records made right after hand-out are persisted.
      await ready;
      await _saveToBox();
    });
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
    String? provider,
    DateTime? timestamp,
  }) {
    final recordedAt = timestamp ?? DateTime.now();
    final resolver = TokenPricingResolver.instance;
    final pricing = resolver.isLocal(modelId, provider: provider)
        ? TokenPricingConfig.free
        : resolver.resolve(
            modelId,
            provider: provider,
            fallback: TokenPricingConfig.pricingFor(modelId, recordedAt) ??
                UsageRecord.pricingConfig,
          );
    // Last line of defence: a negative record would raise the remaining
    // preparation budget above its cap (#3865).
    final input = inputTokens < 0 ? 0 : inputTokens;
    final output = outputTokens < 0 ? 0 : outputTokens;
    final rawCost = pricing.calculateTotalCost(input, output, 0);
    // A provider sentinel (-1) or NaN price must never reach the permanent
    // UTC-day aggregates; a poisoned bucket would corrupt lifetime totals
    // even after the raw record ages out.
    final cost = rawCost.isFinite && rawCost >= 0 ? rawCost : 0.0;
    final record = LlmUsageRecord(
      id: id,
      feature: feature,
      modelId: modelId,
      inputTokens: input,
      outputTokens: output,
      cost: cost,
      timestamp: recordedAt,
      success: success,
      taskType: taskType,
      sessionId: sessionId,
    );
    _bucketFor(record.timestamp).add(record);
    _trackNewest(record.timestamp);
    final cutoff = _newestTimestamp!.subtract(rawRecordRetention);
    if (!record.timestamp.isBefore(cutoff)) {
      _records.add(record);
      _pruneExpiredFront(cutoff);
    }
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
      _bucketFor(record.timestamp)
          .retypeTaskType(current ?? 'unknown', taskType, record.totalTokens,
              record.cost);
      _records[i] = record.copyWith(taskType: taskType);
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
      bucket.tokensByFeature.forEach((key, value) {
        totals[key] = (totals[key] ?? 0) + value;
      });
    }
    return totals;
  }

  Map<String, double> getTotalCostPerFeature() {
    final totals = <String, double>{};
    for (final bucket in _buckets.values) {
      bucket.costByFeature.forEach((key, value) {
        totals[key] = (totals[key] ?? 0.0) + value;
      });
    }
    return totals;
  }

  double getTotalCost() {
    var total = 0.0;
    for (final bucket in _buckets.values) {
      total += bucket.costByFeature.values.fold(0.0, (sum, v) => sum + v);
    }
    return total;
  }

  int getTotalTokens() {
    var total = 0;
    for (final bucket in _buckets.values) {
      total += bucket.tokensByFeature.values.fold(0, (sum, v) => sum + v);
    }
    return total;
  }

  /// Whether raw records still cover every record timestamped at or after
  /// [since]: records older than the retention horizon are pruned, and any
  /// record at/after [since] is newer than the horizon when [since] itself is.
  bool _rawCoversSince(DateTime since) {
    final newest = _newestTimestamp;
    // No raw records left: fall back to the aggregates, which still hold
    // spend from pruned records.
    if (newest == null) return _buckets.isEmpty;
    return !since.isBefore(newest.subtract(rawRecordRetention));
  }

  Map<String, int> _sumRawTokensSince(DateTime since) {
    final totals = <String, int>{};
    for (final record in _records) {
      if (record.timestamp.isBefore(since)) continue;
      final key = record.taskType ?? 'unknown';
      totals[key] = (totals[key] ?? 0) + record.totalTokens;
    }
    return totals;
  }

  Map<String, double> _sumRawCostSince(DateTime since) {
    final totals = <String, double>{};
    for (final record in _records) {
      if (record.timestamp.isBefore(since)) continue;
      final key = record.taskType ?? 'unknown';
      totals[key] = (totals[key] ?? 0.0) + record.cost;
    }
    return totals;
  }

  /// Day-granularity fallback for queries reaching further back than the raw
  /// retention horizon. Only whole days starting at/after [since] count, so
  /// the boundary day is excluded (never over-counted).
  Map<String, int> _sumBucketTokensSince(DateTime since) {
    final totals = <String, int>{};
    for (final entry in _buckets.entries) {
      final dayStart = DateTime.fromMillisecondsSinceEpoch(
        entry.key * _millisecondsPerDay,
        isUtc: true,
      );
      if (dayStart.isBefore(DateTime.utc(since.year, since.month, since.day))) {
        continue;
      }
      entry.value.tokensByTaskType.forEach((key, value) {
        totals[key] = (totals[key] ?? 0) + value;
      });
    }
    return totals;
  }

  Map<String, double> _sumBucketCostSince(DateTime since) {
    final totals = <String, double>{};
    for (final entry in _buckets.entries) {
      final dayStart = DateTime.fromMillisecondsSinceEpoch(
        entry.key * _millisecondsPerDay,
        isUtc: true,
      );
      if (dayStart.isBefore(DateTime.utc(since.year, since.month, since.day))) {
        continue;
      }
      entry.value.costByTaskType.forEach((key, value) {
        totals[key] = (totals[key] ?? 0.0) + value;
      });
    }
    return totals;
  }

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]),
  /// counting only records timestamped at or after [since] (inclusive).
  ///
  /// Exact whenever [since] falls inside the raw retention horizon, which
  /// every prep-budget window does; older cutoffs use day-granularity
  /// aggregates.
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) {
    if (_rawCoversSince(since)) return _sumRawCostSince(since);
    return _sumBucketCostSince(since);
  }

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]).
  Map<String, double> getTotalCostPerTaskType() {
    final totals = <String, double>{};
    for (final bucket in _buckets.values) {
      bucket.costByTaskType.forEach((key, value) {
        totals[key] = (totals[key] ?? 0.0) + value;
      });
    }
    return totals;
  }

  /// Total tokens grouped by task type, counting only records timestamped at
  /// or after [since] (inclusive). Used by the rolling preparation budget so
  /// spend older than the budget window no longer counts against the caps.
  ///
  /// Exact whenever [since] falls inside the raw retention horizon, which
  /// every prep-budget window does; older cutoffs use day-granularity
  /// aggregates.
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) {
    if (_rawCoversSince(since)) return _sumRawTokensSince(since);
    return _sumBucketTokensSince(since);
  }

  /// Total tokens grouped by task type.
  Map<String, int> getTotalTokensPerTaskType() {
    final totals = <String, int>{};
    for (final bucket in _buckets.values) {
      bucket.tokensByTaskType.forEach((key, value) {
        totals[key] = (totals[key] ?? 0) + value;
      });
    }
    return totals;
  }

  /// Clears all usage records from memory and persists the clear to
  /// the box via the same ordered save path as [recordUsage], so the
  /// cleared history stays cleared across restarts.
  void clear() {
    _records.clear();
    _buckets.clear();
    _newestTimestamp = null;
    _persist();
    _notifyListeners();
  }
}
