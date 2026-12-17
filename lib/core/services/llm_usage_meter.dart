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
    // Persist the instant with an explicit UTC marker (#2215). An offsetless
    // local string is reinterpreted in whatever timezone loads it, so every
    // record would shift across a DST change or travel.
    'timestamp': timestamp.toUtc().toIso8601String(),
    'success': success,
    'taskType': taskType,
    'sessionId': sessionId,
  };

  /// Parses a persisted record.
  ///
  /// Records written since #2215 carry a `Z`/offset marker and therefore load
  /// as the same instant on every device. Legacy records stored an offsetless
  /// local ISO string: [DateTime.parse] reads those in the device's current
  /// timezone exactly once, and the next save rewrites them as UTC.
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

/// Mutable LLM usage history.
///
/// Extends [ChangeNotifier] so reactive consumers (the Settings token
/// summary, see `llmUsageRevisionProvider` in `llm_providers.dart`) rebuild
/// when usage is recorded or cleared instead of showing stale totals until
/// an unrelated interaction happens to rebuild them (#992).
class LlmUsageMeter extends ChangeNotifier {
  static final Logger _logger = const Logger('LlmUsageMeter');

  /// Maximum retained records: past this the timestamp-oldest spend is
  /// evicted so a long-lived ledger stays bounded.
  static const int _maxRecords = 1000;

  final List<LlmUsageRecord> _records = [];
  Box? _box;

  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  // Save coalescing (#1980): at most one save runs and at most one more is
  // pending behind it, so a burst of N mutations costs at most two full
  // rewrites instead of N.
  bool _saveRunning = false;
  bool _savePending = false;

  /// [box] is a test seam: production callers leave it null and [init] opens
  /// the encrypted Hive box, while unit tests inject a hand-written fake.
  LlmUsageMeter({@visibleForTesting Box<dynamic>? box}) : _box = box;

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

  Future<void> init() async {
    _box ??= await HiveInitializer.box<dynamic>(HiveBoxNames.llmUsageRecords);
    _loadFromBox();
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _records.clear();
    for (final entry in box.values) {
      if (entry is Map) {
        // One malformed persisted record must never abort the whole restore:
        // init() is fire-and-forget, and the next save rewrites the box from
        // the (then partial) list, permanently deleting the remaining
        // history (#2145).
        try {
          _records.add(LlmUsageRecord.fromJson(Map<String, dynamic>.from(entry)));
        } catch (e) {
          _logger.w('Skipping corrupt usage record', e);
        }
      }
    }
    // Hive iterates box keys in comparator order (plain lexicographic ids),
    // so `task_10` loads before `task_9` even though it is newer. Restore the
    // oldest-first invariant by timestamp, otherwise [getRecords] is not
    // newest-first after a restart and the cap evicts the wrong spend (#1935).
    _sortOldestFirst();
    _notifyListeners();
  }

  /// Stable sort of [_records] by timestamp, oldest first: equal timestamps
  /// keep their previous relative order.
  void _sortOldestFirst() {
    final order = List<int>.generate(_records.length, (i) => i);
    order.sort((a, b) {
      final byTimestamp = _records[a].timestamp.compareTo(_records[b].timestamp);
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

  Future<void> _saveToBox() async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    // Snapshot before the first await: a mutation during the save schedules a
    // follow-up save, so writing this snapshot can never lose state.
    final snapshot = List<LlmUsageRecord>.of(_records);
    try {
      // The clear must fully complete before the puts start. Firing
      // both unawaited lets Hive's async keystore updates interleave,
      // which nondeterministically either drops the just-written
      // records or leaves stale ones behind for the next init().
      await box.clear();
      for (final record in snapshot) {
        await box.put(record.id, record.toJson());
      }
    } catch (e) {
      _logger.w('Failed to persist usage records to box', e);
    }
  }

  /// Schedules a box save, coalescing bursts: at most one save runs and at
  /// most one more is queued behind it, so N rapid mutations cost at most two
  /// full rewrites instead of one per record (#1980). Every save writes the
  /// full current state, so coalescing never loses a mutation.
  void _persist() {
    if (_saveRunning) {
      _savePending = true;
      return;
    }
    _saveRunning = true;
    _saveChain = _drainSaveQueue();
  }

  Future<void> _drainSaveQueue() async {
    try {
      do {
        _savePending = false;
        await _saveToBox();
      } while (_savePending);
    } finally {
      _saveRunning = false;
    }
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
    DateTime? timestamp,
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
      timestamp: timestamp ?? DateTime.now(),
      success: success,
      taskType: taskType,
      sessionId: sessionId,
    );
    // Ids key the persisted box: keeping two in-memory records with the same
    // id would count the spend twice until the next launch, after which only
    // the last survives and totals silently drop (#2217). Replace instead.
    _records.removeWhere((r) => r.id == id);
    _insertOldestFirst(record);
    if (_records.length > _maxRecords) {
      // Oldest-first: the first record is the timestamp-oldest spend.
      _records.removeAt(0);
    }
    _persist();
    _notifyListeners();
    return record;
  }

  /// Records, most recent first.
  ///
  /// [limit] caps the result: `null` or a negative value means no limit
  /// (the common `-1` sentinel), `0` returns an empty list (#2216).
  List<LlmUsageRecord> getRecords({String? feature, int? limit, String? sessionId}) {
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

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]),
  /// counting only records timestamped at or after [since] (inclusive).
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) {
    final totals = <String, double>{};
    for (final record in _records) {
      if (record.timestamp.isBefore(since)) continue;
      final key = record.taskType ?? 'unknown';
      totals[key] = (totals[key] ?? 0.0) + record.cost;
    }
    return totals;
  }

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]).
  Map<String, double> getTotalCostPerTaskType() =>
      getTotalCostPerTaskTypeSince(DateTime.utc(1970));

  /// Total tokens grouped by task type, counting only records timestamped at
  /// or after [since] (inclusive). Used by the rolling preparation budget so
  /// spend older than the budget window no longer counts against the caps.
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) {
    final totals = <String, int>{};
    for (final record in _records) {
      if (record.timestamp.isBefore(since)) continue;
      final key = record.taskType ?? 'unknown';
      totals[key] = (totals[key] ?? 0) + record.totalTokens;
    }
    return totals;
  }

  /// Total tokens grouped by task type.
  Map<String, int> getTotalTokensPerTaskType() =>
      getTotalTokensPerTaskTypeSince(DateTime.utc(1970));

  /// Clears all usage records from memory and persists the clear to
  /// the box via the same ordered save path as [recordUsage], so the
  /// cleared history stays cleared across restarts.
  void clear() {
    _records.clear();
    _persist();
    _notifyListeners();
  }
}


