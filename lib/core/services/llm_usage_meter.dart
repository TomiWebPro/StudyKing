import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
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

/// Mutable LLM usage history.
///
/// Extends [ChangeNotifier] so reactive consumers (the Settings token
/// summary, see `llmUsageRevisionProvider` in `llm_providers.dart`) rebuild
/// when usage is recorded or cleared instead of showing stale totals until
/// an unrelated interaction happens to rebuild them (#992).
class LlmUsageMeter extends ChangeNotifier {
  static final Logger _logger = const Logger('LlmUsageMeter');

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
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  /// [box] is a test seam: production callers leave it null and [init] opens
  /// the encrypted Hive box, while unit tests inject a hand-written fake.
  LlmUsageMeter({@visibleForTesting Box<dynamic>? box}) : _box = box;

  /// Opens the persisted usage box. Extracted as a seam so tests can
  /// exercise the box-open failure path of [init].
  @visibleForTesting
  Future<Box<dynamic>> openBox() =>
      HiveInitializer.box<dynamic>(HiveBoxNames.llmUsageRecords);

  /// Opens the usage box and restores persisted records.
  ///
  /// Returns a [Result] instead of throwing: a box-open failure is the
  /// caller's to surface (`llm_providers.dart` logs it), so the failure is
  /// never silently swallowed here as an "empty start" and the
  /// fire-and-forget `init()` can never become an unhandled async error.
  /// A single malformed record never aborts loading of the rest: each entry
  /// is parsed in its own try/catch and only the bad entry is skipped
  /// (logged at `.w`).
  Future<Result<void>> init() async {
    try {
      final box = _box ?? await openBox();
      if (!box.isOpen) {
        _logger.w('LlmUsageMeter.init could not open the usage box: box is closed');
        return Result.failure('could not open usage box: box is closed');
      }
      _box = box;
    } catch (e) {
      _logger.w('LlmUsageMeter.init could not open the usage box', e);
      return Result.failure('could not open usage box: $e');
    }
    _loadFromBox();
    return Result.success(null);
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
      } else {
        _logger.w('Skipping non-map usage record');
      }
    }
    _notifyListeners();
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
    _records.add(record);
    if (_records.length > 1000) {
      _records.removeAt(0);
    }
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
      getTotalCostPerTaskTypeSince(DateTime(1970));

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
      getTotalTokensPerTaskTypeSince(DateTime(1970));

  /// Clears all usage records from memory and persists the clear to
  /// the box via the same ordered save path as [recordUsage], so the
  /// cleared history stays cleared across restarts.
  void clear() {
    _records.clear();
    _persist();
    _notifyListeners();
  }
}


