import 'dart:async' show Completer;

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:studyking/core/data/box_memory_owner.dart';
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

/// Mutable LLM usage history.
///
/// Extends [ChangeNotifier] so reactive consumers (the Settings token
/// summary, see `llmUsageRevisionProvider` in `llm_providers.dart`) rebuild
/// when usage is recorded or cleared instead of showing stale totals until
/// an unrelated interaction happens to rebuild them (#992).
class LlmUsageMeter extends ChangeNotifier with InitGate implements BoxMemoryOwner {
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
    for (final entry in box.values) {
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
    _notifyListeners();
  }

  /// Reads every usable record from [box].
  ///
  /// One malformed persisted record must never abort the whole restore:
  /// init() is fire-and-forget, and the next save rewrites the box from
  /// the (then partial) list, permanently deleting the remaining
  /// history (#2145).
  List<LlmUsageRecord> _readBoxRecords(Box box) {
    final loaded = <LlmUsageRecord>[];
    for (final entry in box.values) {
      if (entry is Map) {
        try {
          loaded.add(LlmUsageRecord.fromJson(Map<String, dynamic>.from(entry)));
        } catch (e) {
          _logger.w('Skipping corrupt usage record', e);
        }
      }
    }
    return loaded;
  }

  /// Drops the in-memory records and reloads them from the box.
  ///
  /// Used after an external mutation of the box (sign-out clear, backup
  /// restore) so the next save can neither resurrect cleared records nor
  /// overwrite restored ones (#3773).
  void _replaceFromBox() {
    _records.clear();
    final box = _box;
    if (box != null && box.isOpen) {
      _records.addAll(_readBoxRecords(box));
    }
    _notifyListeners();
  }

  @override
  Set<String> get ownedBoxNames => {HiveBoxNames.llmUsageRecords};

  @override
  Future<T> runWithBoxQuiesced<T>(Future<T> Function() action) {
    final result = Completer<T>();
    _saveChain = _saveChain.then((_) async {
      T? value;
      Object? error;
      StackTrace? stackTrace;
      try {
        value = await action();
      } catch (e, st) {
        error = e;
        stackTrace = st;
      }
      await ready;
      _replaceFromBox();
      if (error != null) {
        result.completeError(error, stackTrace);
      } else {
        result.complete(value as T);
      }
    });
    return result.future;
  }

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
      // list being iterated.
      await rewriteBox(box, {
        for (final record in List.of(_records)) record.id: record.toJson(),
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
    final recordedAt = timestamp ?? DateTime.now();
    final pricing =
        TokenPricingConfig.pricingFor(modelId, recordedAt) ??
        UsageRecord.pricingConfig;
    // Last line of defence: a negative record would raise the remaining
    // preparation budget above its cap (#3865).
    final input = inputTokens < 0 ? 0 : inputTokens;
    final output = outputTokens < 0 ? 0 : outputTokens;
    final cost = pricing.calculateTotalCost(input, output, 0);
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
    _records.add(record);
    if (_records.length > 1000) {
      _records.removeAt(0);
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


