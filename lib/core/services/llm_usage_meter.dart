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

  final List<LlmUsageRecord> _records = [];
  Box? _box;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();

  // In-flight init future: lets providers/tests await the fire-and-forget
  // init() instead of racing it blindly (#1767). Never completes with an
  // error — failures are captured in [initError] and logged.
  Future<void>? _initFuture;
  String? _initError;
  bool _initDone = false;

  /// Completes once the in-flight [init()] (box open + restore) has
  /// finished, successfully or not. Resolves immediately if [init()] was
  /// never called.
  Future<void> get initComplete => _initFuture ?? Future.value();

  /// Error from the most recent failed [init()], or null when the last
  /// attempt succeeded (or has not run yet). Surfaced to Riverpod via
  /// `llmUsageMeterInitErrorProvider` (#1767) instead of an unhandled
  /// async error.
  String? get initError => _initError;

  /// Whether an [init()] attempt has finished (successfully or not).
  bool get isInitialized => _initDone;

  Future<void> init() {
    _initFuture ??= _doInit();
    return _initFuture!;
  }

  Future<void> _doInit() async {
    try {
      _box = await HiveInitializer.box<dynamic>(HiveBoxNames.llmUsageRecords);
      final hadLiveRecords = _loadFromBox();
      // Persist only when records created before the box opened were
      // merged in (their _persist was a no-op while _box was null), so
      // they actually reach disk (#1767). When nothing live existed the
      // box already holds exactly the restored state — rewriting it
      // would only race other writers of the same box.
      if (hadLiveRecords) _persist();
    } catch (e) {
      _initError = e.toString();
      _logger.w(
        'Failed to open LLM usage records box; keeping in-memory records',
        e,
      );
    } finally {
      _initDone = true;
    }
  }

  /// Merges persisted records into the live list. Returns true when live
  /// (pre-init) records were already present, i.e. the merged state
  /// differs from what the box holds and needs persisting.
  bool _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return _records.isNotEmpty;
    // Merge restored records by id instead of clearing the live list
    // (#1767): init() is fire-and-forget, so usage may already have been
    // recorded while the box was opening. Those live records must survive
    // the restore; a live record wins over a persisted copy with the
    // same id.
    final hadLiveRecords = _records.isNotEmpty;
    final knownIds = {for (final record in _records) record.id};
    final restored = <LlmUsageRecord>[];
    for (final entry in box.values) {
      if (entry is Map) {
        try {
          final record = LlmUsageRecord.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (!knownIds.contains(record.id)) restored.add(record);
        } catch (e) {
          _logger.w('Skipping malformed persisted LLM usage record', e);
        }
      }
    }
    _records.insertAll(0, restored);
    return hadLiveRecords;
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
  }
}


