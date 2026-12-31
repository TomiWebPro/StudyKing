import 'dart:async' show Completer;

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:studyking/core/data/box_memory_owner.dart';
import 'package:studyking/core/data/box_rewrite.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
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

/// One task type's spend inside a time bucket.
class _TaskSpend {
  final int tokens;
  final double cost;

  const _TaskSpend(this.tokens, this.cost);

  _TaskSpend add(LlmUsageRecord record) =>
      _TaskSpend(tokens + record.totalTokens, cost + record.cost);

  _TaskSpend subtract(LlmUsageRecord record) =>
      _TaskSpend(tokens - record.totalTokens, cost - record.cost);

  bool get isEmpty => tokens == 0 && cost == 0;
}

/// Mutable LLM usage history.
///
/// Extends [ChangeNotifier] so reactive consumers (the Settings token
/// summary, see `llmUsageRevisionProvider` in `llm_providers.dart`) rebuild
/// when usage is recorded or cleared instead of showing stale totals until
/// an unrelated interaction happens to rebuild them (#992).
class LlmUsageMeter extends ChangeNotifier with InitGate implements BoxMemoryOwner {
  static final Logger _logger = const Logger('LlmUsageMeter');

  /// Reserved box key holding the lifetime aggregates. Raw records are capped
  /// at 1000 entries, but the totals that enforce prep-budget caps must never
  /// forget spend just because its raw record was evicted (#394).
  static const String lifetimeAggregatesKey = '__lifetime_aggregates_v1__';

  /// Reserved box key holding the hourly spend buckets. The lifetime
  /// aggregates cannot answer rolling-window sums, so the buckets keep
  /// per-task-type spend for as long as any prep window can still ask
  /// (#394, architect `canonical-token-meter`).
  static const String windowAggregatesKey = '__window_aggregates_v1__';

  /// One bucket per hour: fine enough for the rolling windows and cheap
  /// enough to persist.
  static const Duration _bucketWidth = Duration(hours: 1);

  /// Retention of the window buckets: the longest prep window
  /// ([PrepBudgetWindow.week], 7 days) plus the boundary hour and a margin.
  static const Duration _windowRetention = Duration(days: 8);

  /// Cap on retained raw records. Spend evicted here still counts in the
  /// persisted lifetime/window aggregates (#394).
  static const int _maxRawRecords = 1000;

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
  final Map<String, int> _lifetimeTokensByTaskType = {};
  final Map<String, double> _lifetimeCostByTaskType = {};
  final Map<String, int> _lifetimeTokensByFeature = {};
  final Map<String, double> _lifetimeCostByFeature = {};

  /// Hour bucket (epoch hour) → task type → spend. Pruned to
  /// [_windowRetention]; answers every `...Since` sum without depending on
  /// the evictable raw records (#394).
  final Map<int, Map<String, _TaskSpend>> _windowBuckets = {};

  Box? _box;

  /// The box holds history that this instance could not read. A save rewrites
  /// the whole box, so it would delete that history (#4162).
  bool _restoreIncomplete = false;
  // Trailing save future: serializes box writes so overlapping
  // mutations cannot interleave their clear/put sequences.
  Future<void> _saveChain = Future<void>.value();
  // True while a scheduled save has not started yet. Every save writes the
  // full current state, so mutations arriving before it starts share that
  // write instead of queueing one full-box rewrite each (a burst of 1000
  // recordUsage calls used to queue 1000 rewrites of a 1000-record box).
  bool _savePending = false;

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

  int _bucketOf(DateTime timestamp) =>
      timestamp.millisecondsSinceEpoch ~/ _bucketWidth.inMilliseconds;

  void _accumulateLifetime(LlmUsageRecord record) {
    final key = record.taskType ?? 'unknown';
    _lifetimeTokensByTaskType[key] =
        (_lifetimeTokensByTaskType[key] ?? 0) + record.totalTokens;
    _lifetimeCostByTaskType[key] =
        (_lifetimeCostByTaskType[key] ?? 0.0) + record.cost;
    _lifetimeTokensByFeature[record.feature] =
        (_lifetimeTokensByFeature[record.feature] ?? 0) + record.totalTokens;
    _lifetimeCostByFeature[record.feature] =
        (_lifetimeCostByFeature[record.feature] ?? 0.0) + record.cost;
  }

  void _accumulateBucket(LlmUsageRecord record) {
    final key = record.taskType ?? 'unknown';
    final bucket = _windowBuckets.putIfAbsent(_bucketOf(record.timestamp), () => {});
    bucket[key] = (bucket[key] ?? const _TaskSpend(0, 0)).add(record);
  }

  void _accumulateRecord(LlmUsageRecord record) {
    _accumulateLifetime(record);
    _accumulateBucket(record);
  }

  /// Removes one record's contribution from both aggregate stores. Used when
  /// a re-used id replaces its record (#2217): aggregates back the totals,
  /// so the replaced spend must be subtracted, not left behind.
  void _deaccumulateRecord(LlmUsageRecord record) {
    final key = record.taskType ?? 'unknown';
    final tokens = (_lifetimeTokensByTaskType[key] ?? 0) - record.totalTokens;
    final cost = (_lifetimeCostByTaskType[key] ?? 0.0) - record.cost;
    if (tokens <= 0 && cost.abs() < 1e-9) {
      _lifetimeTokensByTaskType.remove(key);
      _lifetimeCostByTaskType.remove(key);
    } else {
      _lifetimeTokensByTaskType[key] = tokens;
      _lifetimeCostByTaskType[key] = cost;
    }
    final bucketId = _bucketOf(record.timestamp);
    final bucket = _windowBuckets[bucketId];
    if (bucket != null) {
      final spend = bucket[key];
      if (spend != null) {
        final left = spend.subtract(record);
        if (left.isEmpty) {
          bucket.remove(key);
        } else {
          bucket[key] = left;
        }
        if (bucket.isEmpty) _windowBuckets.remove(bucketId);
      }
    }
  }

  /// Inserts [record] after every record with an equal or earlier timestamp,
  /// keeping [_records] ordered oldest-first so the raw-record cap evicts
  /// the oldest spend by time, not by insertion order (#1935).
  void _insertOldestFirst(LlmUsageRecord record) {
    var index = _records.length;
    for (var i = 0; i < _records.length; i++) {
      if (_records[i].timestamp.compareTo(record.timestamp) > 0) {
        index = i;
        break;
      }
    }
    _records.insert(index, record);
  }

  /// Moves one already recorded entry from its old task type to [taskType]
  /// in both aggregate stores (called by [reattributeUsageTaskType]).
  void _reattributeAggregates(LlmUsageRecord record, String? oldType) {
    final from = oldType ?? 'unknown';
    final to = record.taskType ?? 'unknown';
    if (from == to) return;
    _lifetimeTokensByTaskType[from] =
        (_lifetimeTokensByTaskType[from] ?? 0) - record.totalTokens;
    _lifetimeCostByTaskType[from] =
        (_lifetimeCostByTaskType[from] ?? 0.0) - record.cost;
    _lifetimeTokensByTaskType[to] =
        (_lifetimeTokensByTaskType[to] ?? 0) + record.totalTokens;
    _lifetimeCostByTaskType[to] =
        (_lifetimeCostByTaskType[to] ?? 0.0) + record.cost;
    final emptiedTokens = _lifetimeTokensByTaskType[from] ?? 0;
    final emptiedCost = _lifetimeCostByTaskType[from] ?? 0.0;
    if (emptiedTokens <= 0 && emptiedCost.abs() < 1e-9) {
      _lifetimeTokensByTaskType.remove(from);
      _lifetimeCostByTaskType.remove(from);
    }
    final bucket = _windowBuckets[_bucketOf(record.timestamp)];
    if (bucket != null) {
      final fromSpend = bucket[from];
      if (fromSpend != null) {
        final left = fromSpend.subtract(record);
        if (left.isEmpty) {
          bucket.remove(from);
        } else {
          bucket[from] = left;
        }
      }
      bucket[to] = (bucket[to] ?? const _TaskSpend(0, 0)).add(record);
    }
  }

  void _pruneBuckets(DateTime now) {
    final cutoff = _bucketOf(now.subtract(_windowRetention));
    _windowBuckets.removeWhere((bucket, _) => bucket < cutoff);
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _restoreIncomplete = true;
    final loaded = <LlmUsageRecord>[];
    Object? lifetimeValue;
    Object? windowValue;
    for (final key in box.keys) {
      final entry = box.get(key);
      if (key == lifetimeAggregatesKey) {
        lifetimeValue = entry;
        continue;
      }
      if (key == windowAggregatesKey) {
        windowValue = entry;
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
    // Dedupe by id (#2217): a reused id persisted under two keys must not
    // double-count. Keep the newest entry per id.
    final byId = <String, LlmUsageRecord>{};
    for (final record in loaded) {
      final previous = byId[record.id];
      if (previous == null ||
          !record.timestamp.isBefore(previous.timestamp)) {
        byId[record.id] = record;
      }
    }
    loaded
      ..clear()
      ..addAll(byId.values);
    // Hive iterates box keys in comparator order (plain lexicographic ids),
    // so `task_10` loads before `task_9` even though it is newer. Restore
    // one timestamp ordering (#1935), then drop the oldest raw records past
    // the cap: their spend still counts in the persisted aggregates.
    loaded.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    while (loaded.length > _maxRawRecords) {
      loaded.removeAt(0);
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
    // Stable oldest-first restore (#1935): pre-init records may interleave
    // with the loaded ones by timestamp.
    final order = List<int>.generate(_records.length, (i) => i);
    order.sort((a, b) {
      final byTimestamp = _records[a].timestamp.compareTo(_records[b].timestamp);
      return byTimestamp != 0 ? byTimestamp : a.compareTo(b);
    });
    final sortedRecords = [for (final index in order) _records[index]];
    _records
      ..clear()
      ..addAll(sortedRecords);
    while (_records.length > _maxRawRecords) {
      _records.removeAt(0);
    }

    _lifetimeTokensByTaskType.clear();
    _lifetimeCostByTaskType.clear();
    _lifetimeTokensByFeature.clear();
    _lifetimeCostByFeature.clear();
    _windowBuckets.clear();
    final (restoredLifetime, restoredFeature) =
        _restoreLifetimeAggregates(lifetimeValue);
    final restoredWindow = _restoreWindowAggregates(windowValue);
    if (!restoredLifetime) {
      // Boxes written before the aggregates existed: rebuild from the
      // surviving raw records (_records already merged the pre-init ones).
      for (final record in _records) {
        _accumulateLifetime(record);
      }
    } else {
      // Aggregates describe the persisted records; entries created while
      // init was in flight are not in the box yet and must still count.
      for (final record in preInit) {
        _accumulateLifetime(record);
      }
      if (!restoredFeature) {
        // Payload predates the per-feature maps: rebuild them from the
        // surviving persisted records (preInit entries were just added).
        _lifetimeTokensByFeature.clear();
        _lifetimeCostByFeature.clear();
        for (final record in _records) {
          _lifetimeTokensByFeature[record.feature] =
              (_lifetimeTokensByFeature[record.feature] ?? 0) +
                  record.totalTokens;
          _lifetimeCostByFeature[record.feature] =
              (_lifetimeCostByFeature[record.feature] ?? 0.0) + record.cost;
        }
      }
    }
    if (!restoredWindow) {
      for (final record in _records) {
        _accumulateBucket(record);
      }
    } else {
      for (final record in preInit) {
        _accumulateBucket(record);
      }
    }
    _pruneBuckets(DateTime.now());
    _restoreIncomplete = false;
    _notifyListeners();
  }

  /// Restores the lifetime totals; returns `(restored, featureRestored)`:
  /// whether a valid entry existed, and whether it carried the per-feature
  /// maps (absent in payloads written before they existed).
  (bool, bool) _restoreLifetimeAggregates(Object? value) {
    if (value is! Map) return (false, false);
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
    final featureTokens = map['tokensByFeature'];
    if (featureTokens is Map) {
      for (final entry in featureTokens.entries) {
        final amount = (entry.value as num?)?.toInt();
        if (amount != null) {
          _lifetimeTokensByFeature[entry.key.toString()] = amount;
        }
      }
    }
    final featureCost = map['costByFeature'];
    if (featureCost is Map) {
      for (final entry in featureCost.entries) {
        final amount = (entry.value as num?)?.toDouble();
        if (amount != null) {
          _lifetimeCostByFeature[entry.key.toString()] = amount;
        }
      }
    }
    return (true, map['tokensByFeature'] is Map && map['costByFeature'] is Map);
  }

  /// Restores the hourly window buckets; returns whether a valid entry
  /// existed.
  bool _restoreWindowAggregates(Object? value) {
    if (value is! Map) return false;
    for (final bucketEntry in value.entries) {
      final bucket = int.tryParse(bucketEntry.key.toString());
      final byType = bucketEntry.value;
      if (bucket == null || byType is! Map) continue;
      final restored = <String, _TaskSpend>{};
      for (final typeEntry in byType.entries) {
        final spend = typeEntry.value;
        if (spend is! Map) continue;
        final tokens = (spend['tokens'] as num?)?.toInt() ?? 0;
        final cost = (spend['cost'] as num?)?.toDouble() ?? 0.0;
        if (tokens != 0 || cost != 0) {
          restored[typeEntry.key.toString()] = _TaskSpend(tokens, cost);
        }
      }
      if (restored.isNotEmpty) _windowBuckets[bucket] = restored;
    }
    return true;
  }

  /// Drops the in-memory records (and aggregates) and reloads them from
  /// the box.
  ///
  /// Used after an external mutation of the box (sign-out clear, backup
  /// restore) so the next save can neither resurrect cleared records nor
  /// overwrite restored ones (#3773). Clearing the mirrors first makes
  /// [_loadFromBox]'s merge a pure replace, and lets it restore (or
  /// rebuild) the lifetime/window aggregates from the mutated box.
  void _replaceFromBox() {
    _records.clear();
    _lifetimeTokensByTaskType.clear();
    _lifetimeCostByTaskType.clear();
    _windowBuckets.clear();
    final box = _box;
    if (box != null && box.isOpen) {
      _tryLoadFromBox();
    } else {
      _notifyListeners();
    }
  }

  /// Reloads without breaking the save chain; an unreadable box is left alone.
  void _tryLoadFromBox() {
    try {
      _loadFromBox();
    } catch (e) {
      _logger.w('Could not reload the usage history', e);
      _notifyListeners();
    }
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
    if (_restoreIncomplete) {
      _logger.w(
        'LlmUsageMeter did not restore its history; '
        '${_records.length} record(s) kept in memory only',
      );
      return;
    }
    try {
      // Snapshot: a record added while a write is pending must not change the
      // list being iterated. rewriteBox writes new values first and removes
      // stale keys last, so saves never interleave a clear with their puts
      // and a killed process keeps the old rows (#1831); it also drops keys
      // that no longer exist, and it keeps the reserved aggregate keys
      // because they are in the map.
      await rewriteBox(box, {
        for (final record in List.of(_records)) record.id: record.toJson(),
        lifetimeAggregatesKey: {
          'tokens': Map<String, int>.of(_lifetimeTokensByTaskType),
          'cost': Map<String, double>.of(_lifetimeCostByTaskType),
          'tokensByFeature': Map<String, int>.of(_lifetimeTokensByFeature),
          'costByFeature': Map<String, double>.of(_lifetimeCostByFeature),
        },
        windowAggregatesKey: {
          for (final bucket in _windowBuckets.entries)
            '${bucket.key}': {
              for (final type in bucket.value.entries)
                type.key: {
                  'tokens': type.value.tokens,
                  'cost': type.value.cost,
                },
            },
        },
      });
    } catch (e) {
      _logger.w('Failed to persist usage records to box', e);
    }
  }

  /// Re-reads the persisted records after an external writer (e.g. a backup
  /// restore) replaced the box, so the next save cannot rewrite it from a
  /// stale in-memory list and drop the restored history (#557).
  ///
  /// Queued on the save chain so it cannot interleave with the clear/put
  /// sequence of an in-flight save.
  Future<void> reloadFromBox() {
    _saveChain = _saveChain.then((_) async => _tryLoadFromBox());
    return _saveChain;
  }

  /// Schedules an ordered box save. Saves run one after another, each
  /// writing the full current state, so rapid successive mutations
  /// coalesce without ever interleaving their writes. A save scheduled
  /// while init is still in flight waits for init first (#2282), so a
  /// record made immediately after the provider hands this instance
  /// out is persisted instead of being silently skipped.
  void _persist() {
    if (_savePending) return;
    _savePending = true;
    _saveChain = _saveChain.then((_) async {
      // This link now owns the pending write; a mutation from here on
      // schedules a follow-up link with the newest state.
      _savePending = false;
      // A save scheduled while init is in flight waits for it first
      // (#2282), so records made right after hand-out are persisted.
      await ready;
      await _saveToBox();
    });
  }

  /// Completes once every save scheduled so far has finished.
  Future<void> get persistenceComplete => _saveChain;

  /// Retire this instance after a successful study-data wipe (#607).
  /// Late callbacks on old services must not rewrite the cleared box.
  Result<void> detachAfterClear() {
    _box = null;
    _records.clear();
    _lifetimeTokensByTaskType.clear();
    _lifetimeCostByTaskType.clear();
    _lifetimeTokensByFeature.clear();
    _lifetimeCostByFeature.clear();
    _windowBuckets.clear();
    _notifyListeners();
    return Result.success(null);
  }

  /// Records one call. [cost] is for what is not billed by tokens, such as
  /// transcription by the minute (#3974); otherwise the price table decides.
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
    String? provider,
    DateTime? timestamp,
    double? cost,
  }) {
    // Normalize to UTC (#2215) so bucketing, ordering and persistence all
    // agree on one instant regardless of the device timezone.
    final recordedAt = (timestamp ?? DateTime.now()).toUtc();
    // Last line of defence: a negative record would raise the remaining
    // preparation budget above its cap (#3865). Cached prompt tokens are a
    // subset of the input tokens: bill them at the cached-input rate and
    // the rest at the input rate, never twice (#1674).
    final input = inputTokens < 0 ? 0 : inputTokens;
    final output = outputTokens < 0 ? 0 : outputTokens;
    final cached = cachedInputTokens.clamp(0, input);
    final rawCost = cost ?? TokenPricingConfig.costForModel(
      modelId,
      recordedAt,
      inputTokens: input,
      outputTokens: output,
      cachedInputTokens: cached,
      provider: provider,
    );
    // A sentinel/NaN price must never reach the permanent aggregates
    // (#2422/#2424); registration already rejects these, this is the guard.
    final billed = rawCost.isFinite && rawCost >= 0 ? rawCost : 0.0;
    final record = LlmUsageRecord(
      id: id,
      feature: feature,
      modelId: modelId,
      inputTokens: input,
      outputTokens: output,
      cachedInputTokens: cached,
      cost: billed,
      timestamp: recordedAt,
      success: success,
      taskType: taskType,
      sessionId: sessionId,
    );
    // Ids key the persisted box and the aggregates back the totals, so a
    // re-used id must replace its previous contribution instead of adding
    // to it: otherwise in-memory totals double-count what a restart
    // collapses to one record (#2217).
    final previousIndex = _records.indexWhere((r) => r.id == id);
    if (previousIndex >= 0) {
      final previous = _records.removeAt(previousIndex);
      _deaccumulateRecord(previous);
    }
    _insertOldestFirst(record);
    _accumulateRecord(record);
    _pruneBuckets(recordedAt);
    if (_records.length > _maxRawRecords) {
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
      final updated = record.copyWith(taskType: taskType);
      _reattributeAggregates(updated, current);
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

  /// Lifetime totals per feature: they include spend from records already
  /// evicted by the 1000-record cap (#1673), like the task-type totals.
  Map<String, int> getTotalTokensPerFeature() =>
      Map<String, int>.of(_lifetimeTokensByFeature);

  Map<String, double> getTotalCostPerFeature() =>
      Map<String, double>.of(_lifetimeCostByFeature);

  double getTotalCost() => _lifetimeCostByTaskType.values.fold(
    0.0,
    (sum, cost) => sum + cost,
  );

  int getTotalTokens() => _lifetimeTokensByTaskType.values.fold(
    0,
    (sum, tokens) => sum + tokens,
  );

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]).
  ///
  /// Lifetime totals: they include spend from records already evicted by the
  /// 1000-record cap, so prep-budget totals are never under-enforced by
  /// eviction (#394).
  Map<String, double> getTotalCostPerTaskType() =>
      Map<String, double>.of(_lifetimeCostByTaskType);

  /// Total tokens grouped by task type.
  ///
  /// Lifetime totals, see [getTotalCostPerTaskType] (#394).
  Map<String, int> getTotalTokensPerTaskType() =>
      Map<String, int>.of(_lifetimeTokensByTaskType);

  /// Visits every window-bucket entry overlapping [since].
  ///
  /// The bucket straddling [since] is corrected by the raw records still
  /// held: exact for every retained record. Entries evicted from the
  /// 1000-record cap inside that boundary hour stay counted, which keeps
  /// prep caps conservative (over-counted by at most one hour) instead of
  /// under-enforced (#394).
  void _forEachWindowSpend(
    DateTime since,
    void Function(String taskType, int tokens, double cost) visit,
  ) {
    final sinceMs = since.millisecondsSinceEpoch;
    final bucketMs = _bucketWidth.inMilliseconds;
    final boundary = _bucketOf(since);
    final corrections = <String, _TaskSpend>{};
    if (_windowBuckets.containsKey(boundary)) {
      for (final record in _records) {
        if (!record.timestamp.isBefore(since)) continue;
        if (_bucketOf(record.timestamp) != boundary) continue;
        final key = record.taskType ?? 'unknown';
        corrections[key] =
            (corrections[key] ?? const _TaskSpend(0, 0)).add(record);
      }
    }
    for (final entry in _windowBuckets.entries) {
      if (entry.key * bucketMs + bucketMs <= sinceMs) continue;
      final correction = entry.key == boundary
          ? corrections
          : const <String, _TaskSpend>{};
      for (final type in entry.value.entries) {
        final fix = correction[type.key] ?? const _TaskSpend(0, 0);
        final tokens = type.value.tokens - fix.tokens;
        final cost = type.value.cost - fix.cost;
        if (tokens == 0 && cost == 0) continue;
        visit(type.key, tokens, cost);
      }
    }
  }

  /// Total estimated cost grouped by task type (see [LlmUsageRecord.taskType]),
  /// counting only records timestamped at or after [since] (inclusive).
  ///
  /// Served from the persisted hourly buckets, so spend whose raw record was
  /// evicted by the 1000-record cap still counts inside the window (#394).
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) {
    final totals = <String, double>{};
    _forEachWindowSpend(since, (type, tokens, cost) {
      totals[type] = (totals[type] ?? 0.0) + cost;
    });
    return totals;
  }

  /// Total tokens grouped by task type, counting only records timestamped at
  /// or after [since] (inclusive). Used by the rolling preparation budget so
  /// spend older than the budget window no longer counts against the caps.
  ///
  /// Served from the persisted hourly buckets, so spend whose raw record was
  /// evicted by the 1000-record cap still counts inside the window (#394).
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) {
    final totals = <String, int>{};
    _forEachWindowSpend(since, (type, tokens, cost) {
      totals[type] = (totals[type] ?? 0) + tokens;
    });
    return totals;
  }

  /// Clears all usage records and aggregate stores from memory and persists
  /// the clear to the box via the same ordered save path as [recordUsage], so
  /// the cleared history stays cleared across restarts.
  void clear() {
    _records.clear();
    _lifetimeTokensByTaskType.clear();
    _lifetimeCostByTaskType.clear();
    _lifetimeTokensByFeature.clear();
    _lifetimeCostByFeature.clear();
    _windowBuckets.clear();
    _persist();
    _notifyListeners();
  }
}
