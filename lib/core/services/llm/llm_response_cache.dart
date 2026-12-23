import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/constants/app_runtime_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/init_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/utils/string_extensions.dart';

class LlmResponseCache with InitGate {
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

  @override
  Logger get initLogger => _logger;

  @override
  String get initLabel => 'LlmResponseCache';

  @override
  String get initFailureMessage =>
      'Could not open the response cache box; caching disabled for this '
      'instance (#2282)';

  /// Opens the backing box and purges expired entries. Idempotent: only
  /// the first call opens the box; later calls return the same future.
  ///
  /// [box] is a test seam: production always opens the shared Hive box.
  ///
  /// The purge is best-effort and never disables the cache: once the box is
  /// open, a failure while reading or deleting expired entries is logged and
  /// the cache keeps serving the session (#1947).
  Future<void> init({@visibleForTesting Box<Map>? box}) =>
      initOnce(() => _doInit(box));

  Future<void> _doInit(Box<Map>? box) async {
    if (kIsWeb) return;
    _box = box ?? await HiveInitializer.box<Map>(HiveBoxNames.llmResponseCache);
    try {
      final now = _clock().millisecondsSinceEpoch;
      final snapshot = _box!.toMap();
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
      await _box!.deleteAll(keysToDelete);
    } catch (e, stackTrace) {
      _logger.w(
        'Could not purge expired response cache entries',
        e,
        stackTrace,
      );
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

  /// Runs [action] against the box once init has completed, if the
  /// box actually opened. Used to defer writes made while init was
  /// in flight (#2282) instead of dropping them.
  void _whenReady(FutureOr<void> Function(Box<Map> box) action) {
    // Never-initialized instances stay no-op; only a started init defers.
    if (!initStarted) return;
    unawaited(
      ready.then((_) {
        final box = _box;
        if (box != null && box.isOpen) {
          return _write(() async {
            await action(box);
          });
        }
        return Future<void>.value();
      }),
    );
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
    // Synchronous lookup cannot await init (#2282): a miss while init
    // is in flight is safe because callers recompute on a miss,
    // unlike writes, which are deferred via [_whenReady].
    if (_box == null || !_box!.isOpen) return null;
    final key = buildKey(modelId, systemPrompt, message);
    final entry = _box!.get(key);
    if (entry == null) return null;

    final expiresAt = entry['expiresAt'];
    final response = entry['response'];
    // An empty response is never a usable answer (#580): treat it as a miss
    // (and evict it) so one empty 200 reply cannot be replayed for the TTL.
    if (expiresAt is! int ||
        expiresAt <= _clock().millisecondsSinceEpoch ||
        response is! String ||
        response.isEmpty) {
      unawaited(_write(() => _box!.delete(key)));
      return null;
    }
    if (!isSafeToCacheLlmResponse(response)) {
      // Legacy entry written before secret-bearing responses were refused
      // at write time: never replay it, and purge it from the box.
      _logger.w(
        'Discarded cached LLM response containing a tool-call marker '
        'or secret material',
      );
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
    // Never store an empty answer (#580): it would be replayed as the
    // canonical reply for the whole TTL.
    if (response.isEmpty) return;
    if (!isSafeToCacheLlmResponse(response)) {
      // Never persist agent tool-call turns or secret-shaped values (e.g. a
      // switch_provider API key) in the general-purpose Hive cache, where
      // they would sit outside secure storage until expiry. The response is
      // still returned to the caller; it is simply not cached/replayed.
      _logger.w(
        'Refused to cache LLM response containing a tool-call marker '
        'or secret material',
      );
      return;
    }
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
    final box = _box;
    if (box != null && box.isOpen) {
      unawaited(
        _write(
          () => _putBounded(box, key, response, expiresAt, modelId, nowMs),
        ),
      );
      return;
    }
    // Init in flight (provider just handed us out, #2282): defer the
    // write until the box is ready. Never-initialized instances stay
    // no-op, as before; a failed init already logged its failure.
    if (box == null) {
      _whenReady(
        (readyBox) =>
            _putBounded(readyBox, key, response, expiresAt, modelId, nowMs),
      );
    }
  }

  /// Writes one entry while keeping the box bounded: prunes expired
  /// entries and evicts the oldest live entries first, so capacity is a
  /// property of the store during the session, not only at launch.
  Future<void> _putBounded(
    Box<Map> box,
    String key,
    String response,
    int expiresAt,
    String modelId,
    int nowMs,
  ) async {
    final snapshot = box.toMap();
    final createdAt = _nextCreatedAtMs(snapshot, nowMs);
    final keysToDelete = _keysToEvictForInsert(snapshot, key, nowMs);
    // Invoke both operations before awaiting either: Hive applies them
    // to its in-memory map synchronously, so the snapshot taken by the
    // next set() stays consistent with this write.
    final deleteFuture = keysToDelete.isEmpty
        ? null
        : box.deleteAll(keysToDelete);
    final putFuture = box.put(key, {
      'response': response,
      'expiresAt': expiresAt,
      'createdAt': createdAt,
      'modelId': modelId,
    });
    await deleteFuture;
    await putFuture;
  }

  void invalidate(String modelId) {
    final box = _box;
    if (box != null && box.isOpen) {
      _invalidateIn(box, modelId);
      return;
    }
    if (box == null) {
      _whenReady((readyBox) => _invalidateIn(readyBox, modelId));
    }
  }

  void _invalidateIn(Box<Map> box, String modelId) {
    final keysToDelete = <dynamic>[];
    for (final key in box.keys) {
      final entry = box.get(key);
      if (entry != null && entry['modelId'] == modelId) {
        keysToDelete.add(key);
      }
    }
    unawaited(_write(() => box.deleteAll(keysToDelete)));
    _logger.w(
      'Invalidated ${keysToDelete.length} cache entries for model $modelId',
    );
  }

  void clear() {
    final box = _box;
    if (box != null && box.isOpen) {
      unawaited(_write(() => box.deleteAll(box.keys.toList())));
      return;
    }
    if (box == null) {
      _whenReady((readyBox) => readyBox.deleteAll(readyBox.keys.toList()));
    }
  }

  int get size => _box == null || !_box!.isOpen ? 0 : _box!.length;

  /// Exact-match registry from declared `feature` ids to cache TTLs (#1948).
  ///
  /// Matching is exact equality after normalization, never substrings:
  /// `'teaching_summary'` must not inherit the tutor TTL merely because it
  /// starts with `'teaching'`, and the live tutor ids must not miss the tutor
  /// TTL because only `'tutor'` was listed. Every feature id emitted by a
  /// call site is either declared here or intentionally falls through to
  /// [CacheConfig.defaultCacheTtl]; the source-scanning test in
  /// llm_response_cache_test.dart fails when a new id appears unregistered.
  static const Map<String, Duration> _featureTtls = {
    // Classification results are stable per source document.
    'classification': CacheConfig.classificationCacheTtl,
    'content_classification': CacheConfig.classificationCacheTtl,
    // Bulk PDF ingestion pipeline calls share the pdf_ingestion feature
    // so they are attributed to the background prep bucket in the meter.
    // Pipeline artifacts (per-chunk classify/summarize/generate) are stable
    // per source document, so cache them like generation work.
    'pdf_ingestion': CacheConfig.generationCacheTtl,
    // Lesson planning and lesson content generation.
    'lesson_plan': CacheConfig.lessonPlanCacheTtl,
    'lessonplan': CacheConfig.lessonPlanCacheTtl,
    'teaching_lesson_plan': CacheConfig.lessonPlanCacheTtl,
    'lesson_agent': CacheConfig.lessonPlanCacheTtl,
    // Conversational features, including every live tutor feature id
    // emitted by ConversationManager, QuickGuide and the mentor tools.
    'tutor': CacheConfig.tutorCacheTtl,
    'chat': CacheConfig.tutorCacheTtl,
    'mentor': CacheConfig.tutorCacheTtl,
    'teaching': CacheConfig.tutorCacheTtl,
    'teaching_image_analysis': CacheConfig.tutorCacheTtl,
    'teaching_explanation': CacheConfig.tutorCacheTtl,
    'tutor_quick_guide': CacheConfig.tutorCacheTtl,
    // Structured intent decision for a tutor turn (#2792); context-dependent
    // like the tutor replies it drives.
    'conversation_intent': CacheConfig.tutorCacheTtl,
    // Answer evaluation is stable per question and answer.
    'evaluation': CacheConfig.evaluationCacheTtl,
    'teaching_evaluation': CacheConfig.evaluationCacheTtl,
    // Generated artifacts are deterministic for a given source and prompt.
    // 'question_variants' is the feature string used by
    // QuestionVariantService.generateVariants() (prep-category, §4.1).
    // 'question_variant_generation' is retained for cache-key continuity
    // with entries created before the feature-string alignment fix.
    'generation': CacheConfig.generationCacheTtl,
    'question_generation': CacheConfig.generationCacheTtl,
    'question_variants': CacheConfig.generationCacheTtl,
    'question_variant_generation': CacheConfig.generationCacheTtl,
    'flashcard_generation': CacheConfig.generationCacheTtl,
    'concept_map_generation': CacheConfig.generationCacheTtl,
    'study_guide_generation': CacheConfig.generationCacheTtl,
    'slide_deck_structure': CacheConfig.generationCacheTtl,
    'slide_deck_chapter': CacheConfig.generationCacheTtl,
    // Summaries and compression of stable content.
    'summarization': CacheConfig.summarizationCacheTtl,
    'content_summarization': CacheConfig.summarizationCacheTtl,
    'teaching_summary': CacheConfig.summarizationCacheTtl,
    'teaching_lesson_recap': CacheConfig.summarizationCacheTtl,
    'long_term_memory_summary': CacheConfig.summarizationCacheTtl,
    'conversation_memory_compression': CacheConfig.summarizationCacheTtl,
  };

  Duration ttlForFeature(String feature) {
    return _featureTtls[feature.normalized] ?? CacheConfig.defaultCacheTtl;
  }
}
