import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:studyking/core/data/hive_initializer.dart';

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/constants/app_runtime_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

class LlmResponseCache {
  static final Logger _logger = const Logger('LlmResponseCache');

  LlmResponseCache({
    this.maxEntries = CacheConfig.llmResponseCacheMaxEntries,
    this.maxResponseBytes = CacheConfig.llmResponseCacheMaxResponseBytes,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    assert(maxEntries >= 0, 'maxEntries must not be negative');
    assert(maxResponseBytes >= 0, 'maxResponseBytes must not be negative');
  }

  /// Maximum number of entries retained. Writes evict expired entries
  /// first, then the oldest entries, so the box stays bounded within a
  /// session and not only across app launches.
  final int maxEntries;

  /// Responses encoded as more than this many UTF-8 bytes are skipped.
  final int maxResponseBytes;

  final DateTime Function() _clock;

  Box<Map>? _box;

  Future<void> init() async {
    if (kIsWeb) return;
    try {
      final box = await HiveInitializer.box<Map>(HiveBoxNames.llmResponseCache);
      final now = _clock().millisecondsSinceEpoch;
      final snapshot = box.toMap();
      final keysToDelete = _expiredKeys(snapshot, now);
      final remaining = snapshot.length - keysToDelete.length;
      if (remaining > maxEntries) {
        keysToDelete.addAll(
          _oldestKeys(
            snapshot,
            remaining - maxEntries,
            exclude: keysToDelete.toSet(),
          ),
        );
      }
      await box.deleteAll(keysToDelete);
      _box = box;
    } catch (e, stackTrace) {
      _logger.w('Could not initialize response cache', e, stackTrace);
    }
  }

  static List<dynamic> _expiredKeys(
    Map<dynamic, Map<dynamic, dynamic>> entries,
    int nowMs,
  ) {
    return entries.entries
        .where((entry) {
          final expiresAt = entry.value['expiresAt'];
          return expiresAt is! int || expiresAt <= nowMs;
        })
        .map((entry) => entry.key)
        .toList();
  }

  static int _createdAtMs(Map<dynamic, dynamic> entry) {
    final createdAt = entry['createdAt'];
    if (createdAt is int) return createdAt;
    final expiresAt = entry['expiresAt'];
    return expiresAt is int ? expiresAt : 0;
  }

  /// Ordering timestamp for a write happening at [nowMs]: strictly
  /// greater than every `createdAt` already in the box. Two writes in
  /// the same millisecond (or with a frozen injected clock) therefore
  /// still order by insertion, instead of tying and being evicted by
  /// Hive's arbitrary key iteration order.
  static int _nextCreatedAtMs(
    Map<dynamic, Map<dynamic, dynamic>> entries,
    int nowMs,
  ) {
    var next = nowMs;
    for (final entry in entries.values) {
      final createdAt = _createdAtMs(entry);
      if (createdAt >= next) next = createdAt + 1;
    }
    return next;
  }

  /// Keys of the [count] oldest entries, oldest `createdAt` first.
  /// Entries written by [set] carry strictly increasing `createdAt`
  /// values; box iteration order only breaks ties between legacy
  /// entries and is stable for a given box state.
  static List<dynamic> _oldestKeys(
    Map<dynamic, Map<dynamic, dynamic>> entries,
    int count, {
    Set<dynamic> exclude = const <dynamic>{},
  }) {
    if (count <= 0) return const <dynamic>[];
    final indexed = <({int index, dynamic key, int createdAt})>[];
    var index = 0;
    for (final entry in entries.entries) {
      if (!exclude.contains(entry.key)) {
        indexed.add((
          index: index,
          key: entry.key,
          createdAt: _createdAtMs(entry.value),
        ));
      }
      index++;
    }
    indexed.sort((a, b) {
      final byAge = a.createdAt.compareTo(b.createdAt);
      return byAge != 0 ? byAge : a.index.compareTo(b.index);
    });
    return indexed.take(count).map((entry) => entry.key).toList();
  }

  /// Keys to remove before inserting [insertingKey]: every expired
  /// entry, plus enough oldest live entries to keep the box within
  /// [maxEntries] after the insert. Overwriting an existing key does
  /// not count as a new entry and never evicts itself.
  List<dynamic> _keysToEvictForInsert(
    Map<dynamic, Map<dynamic, dynamic>> snapshot,
    dynamic insertingKey,
    int nowMs,
  ) {
    final keysToDelete = _expiredKeys(
      snapshot,
      nowMs,
    ).where((key) => key != insertingKey).toList();
    final remaining = snapshot.length - keysToDelete.length;
    final projected = remaining + (snapshot.containsKey(insertingKey) ? 0 : 1);
    if (projected > maxEntries) {
      keysToDelete.addAll(
        _oldestKeys(
          snapshot,
          projected - maxEntries,
          exclude: {...keysToDelete.toSet(), insertingKey},
        ),
      );
    }
    return keysToDelete;
  }

  Future<void> _write(Future<void> Function() action) async {
    try {
      await action();
    } catch (e, stackTrace) {
      _logger.w('Could not update response cache', e, stackTrace);
    }
  }

  String buildKey(String modelId, String systemPrompt, String message) {
    final hash = sha256.convert(
      utf8.encode(jsonEncode([modelId, systemPrompt, message])),
    );
    return hash.toString();
  }

  String? get(String modelId, String systemPrompt, String message) {
    if (_box == null || !_box!.isOpen) return null;
    final key = buildKey(modelId, systemPrompt, message);
    final entry = _box!.get(key);
    if (entry == null) return null;

    final expiresAt = entry['expiresAt'];
    final response = entry['response'];
    if (expiresAt is! int ||
        expiresAt <= _clock().millisecondsSinceEpoch ||
        response is! String) {
      unawaited(_write(() => _box!.delete(key)));
      return null;
    }
    return response;
  }

  void set(
    String modelId,
    String systemPrompt,
    String message,
    String response, {
    Duration ttl = const Duration(minutes: 10),
  }) {
    if (_box == null || !_box!.isOpen) return;
    if (maxEntries <= 0) {
      _logger.w('Skipping response cache write: cache is disabled');
      return;
    }
    final responseBytes = utf8.encode(response).length;
    if (responseBytes > maxResponseBytes) {
      _logger.w(
        'Skipping oversized response cache write '
        '($responseBytes > $maxResponseBytes bytes)',
      );
      return;
    }
    final key = buildKey(modelId, systemPrompt, message);
    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    final expiresAt = now.add(ttl).millisecondsSinceEpoch;
    // Prune expired entries and evict the oldest entries on write so
    // the box stays bounded during the session, not only at startup.
    final snapshot = _box!.toMap();
    final createdAt = _nextCreatedAtMs(snapshot, nowMs);
    final keysToDelete = _keysToEvictForInsert(snapshot, key, nowMs);
    unawaited(
      _write(() async {
        // Invoke both operations before awaiting either: Hive applies
        // them to its in-memory map synchronously, so invoking delete
        // and put up front keeps the snapshot taken by the next set()
        // consistent with this write.
        final deleteFuture = keysToDelete.isEmpty
            ? null
            : _box!.deleteAll(keysToDelete);
        final putFuture = _box!.put(key, {
          'response': response,
          'expiresAt': expiresAt,
          'createdAt': createdAt,
          'modelId': modelId,
        });
        await deleteFuture;
        await putFuture;
      }),
    );
  }

  void invalidate(String modelId) {
    if (_box == null || !_box!.isOpen) return;
    final keysToDelete = <dynamic>[];
    for (final key in _box!.keys) {
      final entry = _box!.get(key);
      if (entry != null && entry['modelId'] == modelId) {
        keysToDelete.add(key);
      }
    }
    unawaited(_write(() => _box!.deleteAll(keysToDelete)));
    _logger.w(
      'Invalidated ${keysToDelete.length} cache entries for model $modelId',
    );
  }

  void clear() {
    if (_box == null || !_box!.isOpen) return;
    unawaited(_write(() => _box!.deleteAll(_box!.keys.toList())));
  }

  int get size => _box == null || !_box!.isOpen ? 0 : _box!.length;

  Duration ttlForFeature(String feature) {
    final normalized = feature.normalized;
    return switch (normalized) {
      // Classification results are stable per source document.
      'classification' ||
      'content_classification' => CacheConfig.classificationCacheTtl,
      // Bulk PDF ingestion pipeline calls share the pdf_ingestion feature
      // so they are attributed to the background prep bucket in the meter.
      // Pipeline artifacts (per-chunk classify/summarize/generate) are stable
      // per source document, so cache them like generation work.
      'pdf_ingestion' => CacheConfig.generationCacheTtl,
      // Lesson planning and lesson content generation.
      'lesson_plan' ||
      'lessonplan' ||
      'teaching_lesson_plan' ||
      'lesson_agent' => CacheConfig.lessonPlanCacheTtl,
      // Conversational features.
      'tutor' || 'chat' || 'mentor' => CacheConfig.tutorCacheTtl,
      // Answer evaluation is stable per question and answer.
      'evaluation' || 'teaching_evaluation' => CacheConfig.evaluationCacheTtl,
      // Generated artifacts are deterministic for a given source and prompt.
      // 'question_variants' is the feature string used by
      // QuestionVariantService.generateVariants() (prep-category, §4.1).
      // 'question_variant_generation' is retained for cache-key continuity
      // with entries created before the feature-string alignment fix.
      'generation' ||
      'question_generation' ||
      'question_variants' ||
      'question_variant_generation' ||
      'flashcard_generation' ||
      'concept_map_generation' ||
      'study_guide_generation' ||
      'slide_deck_structure' ||
      'slide_deck_chapter' => CacheConfig.generationCacheTtl,
      // Summaries and compression of stable content.
      'summarization' ||
      'content_summarization' ||
      'teaching_summary' ||
      'teaching_lesson_recap' ||
      'long_term_memory_summary' ||
      'conversation_memory_compression' => CacheConfig.summarizationCacheTtl,
      _ => CacheConfig.defaultCacheTtl,
    };
  }
}
