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
  }) => LlmUsageRecord(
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
    // Persist the instant with an explicit UTC marker (#2215). An offsetless
    // local string is reinterpreted in whatever timezone loads it, so every
    // record would shift across a DST change or travel.
    'timestamp': timestamp.toUtc().toIso8601String(),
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
  ///
  /// Records written since #2215 carry a `Z`/offset marker and therefore load
  /// as the same instant on every device. Legacy records stored an offsetless
  /// local ISO string: [DateTime.parse] reads those in the device's current
  /// timezone exactly once, and the next save rewrites them as UTC.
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

  /// Removes a previously added record's contribution. Used when a re-used id
  /// replaces its record (#2217): aggregates are the source of truth for
  /// totals, so the replaced spend must be subtracted, not left behind.
  void remove(LlmUsageRecord record) {
    final type = record.taskType ?? 'unknown';
    _subtractInt(tokensByTaskType, type, record.totalTokens);
    _subtractDouble(costByTaskType, type, record.cost);
    _subtractInt(tokensByFeature, record.feature, record.totalTokens);
    _subtractDouble(costByFeature, record.feature, record.cost);
  }

  /// Moves a record's task-type contribution from [from] to [to] (#1289
  /// re-attribution): aggregates are the source of truth for totals, so a
  /// relabelled record must not keep counting under its old type.
  void moveTaskType(String from, String to, int tokens, double cost) {
    if (from == to) return;
    _subtractInt(tokensByTaskType, from, tokens);
    _subtractDouble(costByTaskType, from, cost);
    tokensByTaskType[to] = (tokensByTaskType[to] ?? 0) + tokens;
    costByTaskType[to] = (costByTaskType[to] ?? 0.0) + cost;
  }

  static void _subtractInt(Map<String, int> target, String key, int amount) {
    final remaining = (target[key] ?? 0) - amount;
    if (remaining > 0) {
      target[key] = remaining;
    } else {
      target.remove(key);
    }
  }

  static void _subtractDouble(
    Map<String, double> target,
    String key,
    double amount,
  ) {
    final remaining = (target[key] ?? 0.0) - amount;
    // Costs are tiny IEEE doubles: treat float residue as fully removed.
    if (remaining > 1e-12) {
      target[key] = remaining;
    } else {
      target.remove(key);
    }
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

  /// [box] is a test seam: production callers leave it null and [init] opens
  /// the encrypted Hive box, while unit tests inject a hand-written fake.
  LlmUsageMeter({@visibleForTesting Box<dynamic>? box}) : _box = box;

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
    _box ??= await HiveInitializer.box<dynamic>(HiveBoxNames.llmUsageRecords);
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
    for (final record in loaded) {
      _trackNewest(record.timestamp);
    }
    if (!restoredAggregates) {
      // Boxes written before aggregates existed: rebuild them from the
      // surviving raw records (records already evicted by the old cap are
      // unrecoverable). Records made before init completed already
      // contributed at record time, so rebuild from scratch to avoid
      // counting them twice.
      _buckets.clear();
      for (final record in _records) {
        _bucketFor(record.timestamp).add(record);
      }
    }
    // Hive iterates box keys in comparator order (plain lexicographic ids),
    // so `task_10` loads before `task_9` even though it is newer. Restore the
    // single timestamp ordering that [getRecords] and the retention prune
    // assume, otherwise newest-first is wrong after a restart (#1935).
    _sortOldestFirst();
    _pruneExpiredRecords();
    _notifyListeners();
  }

  /// Stable sort of [_records] by timestamp, oldest first: equal timestamps
  /// keep their previous relative order. Timestamp is the single ordering key
  /// shared by the raw list, the per-day aggregates and retention eviction.
  void _sortOldestFirst() {
    final order = List<int>.generate(_records.length, (i) => i);
    order.sort((a, b) {
      final byTimestamp = _records[a].timestamp.compareTo(
        _records[b].timestamp,
      );
      return byTimestamp != 0 ? byTimestamp : a.compareTo(b);
    });
    final sorted = [for (final index in order) _records[index]];
    _records
      ..clear()
      ..addAll(sorted);
  }

  /// Inserts [record] after every record with an equal or earlier timestamp,
  /// keeping [_records] ordered oldest-first (stable for equal timestamps).
  void _insertOldestFirst(LlmUsageRecord record) {
    var index = _records.length;
    while (index > 0 &&
        _records[index - 1].timestamp.isAfter(record.timestamp)) {
      index--;
    }
    _records.insert(index, record);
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

  /// Drops raw records older than [rawRecordRetention] from the newest
  /// record. Their spend is already in [_buckets].
  void _pruneExpiredRecords() {
    final newest = _newestTimestamp;
    if (newest == null) return;
    _records.removeWhere(
      (record) =>
          record.timestamp.isBefore(newest.subtract(rawRecordRetention)),
    );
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
      // rewriteBox writes the new rows before deleting stale keys, so an
      // interrupted save keeps the old rows instead of an emptied box. The
      // aggregates entry rides along: buckets back the totals, so they must
      // persist with the raw records they summarize.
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
    // Last line of defence: a negative record would raise the remaining
    // preparation budget above its cap (#3865).
    final input = inputTokens < 0 ? 0 : inputTokens;
    final output = outputTokens < 0 ? 0 : outputTokens;
    final cost = TokenPricingResolver.instance.calculateCost(
      modelId,
      input,
      output,
      provider: provider,
      at: recordedAt,
    );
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
    // Ids key the persisted box and the aggregates back the totals, so a
    // re-used id must replace its previous contribution instead of adding to
    // it: otherwise in-memory totals double-count what a restart collapses to
    // one record (#2217).
    final previousIndex = _records.indexWhere((r) => r.id == id);
    if (previousIndex >= 0) {
      final previous = _records.removeAt(previousIndex);
      _bucketFor(previous.timestamp).remove(previous);
    }
    _bucketFor(record.timestamp).add(record);
    _trackNewest(record.timestamp);
    final cutoff = _newestTimestamp!.subtract(rawRecordRetention);
    if (!record.timestamp.isBefore(cutoff)) {
      _insertOldestFirst(record);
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
      _bucketFor(record.timestamp).moveTaskType(
        current ?? 'unknown',
        taskType,
        record.totalTokens,
        record.cost,
      );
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

  /// Records, most recent first.
  ///
  /// [limit] caps the result: `null` or a negative value means no limit
  /// (the common `-1` sentinel), `0` returns an empty list (#2216).
  List<LlmUsageRecord> getRecords({
    String? feature,
    int? limit,
    String? sessionId,
  }) {
    var result = _records.reversed.toList();
    if (feature != null) {
      result = result.where((r) => r.feature == feature).toList();
    }
    if (sessionId != null) {
      result = result.where((r) => r.sessionId == sessionId).toList();
    }
    if (limit != null && limit >= 0 && limit < result.length) {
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
