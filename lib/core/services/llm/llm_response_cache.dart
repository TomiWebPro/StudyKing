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
  Box<Map>? _box;
  // In-flight/completed init (#2282). The provider hands this instance
  // out before init finishes, so writes made during that window are
  // deferred until the box is ready instead of being silently dropped.
  Future<void>? _initFuture;

  /// Completes once the in-flight [init] (if any) has finished. Init
  /// failures are logged inside [_doInit] and do not complete this
  /// future with an error (#2282).
  Future<void> get ready => _initFuture ?? Future<void>.value();

  /// Idempotent: only the first call opens the box.
  Future<void> init() => _initFuture ??= _doInit();

  Future<void> _doInit() async {
    if(kIsWeb) return;
    try {
      final box = await HiveInitializer.box<Map>(HiveBoxNames.llmResponseCache);
      final now = DateTime.now().millisecondsSinceEpoch;
      final expired = box.toMap().entries.where((entry) {
        final expiresAt = entry.value['expiresAt'];
        return expiresAt is! int || expiresAt <= now;
      }).map((entry) => entry.key).toList();
      await box.deleteAll(expired);
      _box = box;
    } catch (e, stackTrace) {
      _logger.w('Could not initialize response cache', e, stackTrace);
    }
  }

  /// Runs [action] against the box once init has completed, if the
  /// box actually opened. Used to defer writes made while init was
  /// in flight (#2282) instead of dropping them.
  void _whenReady(FutureOr<void> Function(Box<Map> box) action) {
    final initFuture = _initFuture;
    if (initFuture == null) return;
    unawaited(initFuture.then((_) {
      final box = _box;
      if (box != null && box.isOpen) {
        return _write(() async {
          await action(box);
        });
      }
      return Future<void>.value();
    }));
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
    if (expiresAt is! int ||
        expiresAt <= DateTime.now().millisecondsSinceEpoch ||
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
    final key = buildKey(modelId, systemPrompt, message);
    final expiresAt = DateTime.now().add(ttl).millisecondsSinceEpoch;
    final entry = <String, dynamic>{
      'response': response,
      'expiresAt': expiresAt,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'modelId': modelId,
    };
    final box = _box;
    if (box != null && box.isOpen) {
      unawaited(_write(() => box.put(key, entry)));
      return;
    }
    // Init in flight (provider just handed us out, #2282): defer the
    // write until the box is ready. Never-initialized instances stay
    // no-op, as before; a failed init already logged its failure.
    if (box == null) {
      _whenReady((readyBox) => readyBox.put(key, entry));
    }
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
