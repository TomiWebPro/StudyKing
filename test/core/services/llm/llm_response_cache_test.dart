import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm/llm_response_cache.dart';

void main() {
  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('llm_cache_test_').path;
    Hive.init(hivePath);
  });

  tearDownAll(() async {
    await Hive.close();
    Directory(hivePath).deleteSync(recursive: true);
  });

  group('LlmResponseCache', () {
    late LlmResponseCache cache;

    setUp(() async {
      cache = LlmResponseCache();
      await cache.init();
    });

    tearDown(() async {
      cache.clear();
    });

    test('returns null for cache miss', () {
      final result = cache.get('model-a', 'system prompt', 'user message');
      expect(result, isNull);
    });

    test('stores and retrieves cached response', () {
      cache.set('model-a', 'system prompt', 'user message', 'cached response');
      final result = cache.get('model-a', 'system prompt', 'user message');
      expect(result, equals('cached response'));
    });

    test('never stores an empty response (#580)', () {
      cache.set('model-a', 'system prompt', 'user message', '');
      expect(cache.size, equals(0));
      expect(cache.get('model-a', 'system prompt', 'user message'), isNull);
    });

    test('treats a pre-existing empty entry as a miss (#580)', () async {
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      final key = cache.buildKey('model-a', 'system prompt', 'user message');
      await box.put(key, {
        'response': '',
        'expiresAt': DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'modelId': 'model-a',
      });

      expect(cache.get('model-a', 'system prompt', 'user message'), isNull);
    });

    test('generates deterministic keys for same inputs', () {
      final key1 = cache.buildKey('model-a', 'system prompt', 'user message');
      final key2 = cache.buildKey('model-a', 'system prompt', 'user message');
      expect(key1, equals(key2));
    });

    test('generates different keys for different inputs', () {
      final key1 = cache.buildKey('model-a', 'system prompt', 'message 1');
      final key2 = cache.buildKey('model-a', 'system prompt', 'message 2');
      expect(key1, isNot(equals(key2)));
    });

    test('separates cache fields without delimiter collisions', () {
      expect(
        cache.buildKey('m', 'a|b', 'c'),
        isNot(cache.buildKey('m', 'a', 'b|c')),
      );
    });

    test('different modelId produces different key', () {
      final key1 = cache.buildKey('model-a', 'system prompt', 'message');
      final key2 = cache.buildKey('model-b', 'system prompt', 'message');
      expect(key1, isNot(equals(key2)));
    });

    test('different systemPrompt produces different key', () {
      final key1 = cache.buildKey('model-a', 'prompt-1', 'message');
      final key2 = cache.buildKey('model-a', 'prompt-2', 'message');
      expect(key1, isNot(equals(key2)));
    });

    test('returns expired entry as null', () async {
      cache.set(
        'model-a',
        'system prompt',
        'user message',
        'cached response',
        ttl: const Duration(milliseconds: 1),
      );
      await Future.delayed(const Duration(milliseconds: 10));
      final result = cache.get('model-a', 'system prompt', 'user message');
      expect(result, isNull);
    });

    test('invalidate removes entries for specific model', () {
      cache.set('model-a', 'sp', 'msg', 'resp-a');
      cache.set('model-b', 'sp', 'msg', 'resp-b');
      expect(cache.size, equals(2));

      cache.invalidate('model-a');
      expect(cache.size, equals(1));
      expect(cache.get('model-b', 'sp', 'msg'), equals('resp-b'));
      expect(cache.get('model-a', 'sp', 'msg'), isNull);
    });

    test('clear removes all entries', () {
      cache.set('model-a', 'sp', 'msg1', 'resp1');
      cache.set('model-b', 'sp', 'msg2', 'resp2');
      expect(cache.size, equals(2));

      cache.clear();
      expect(cache.size, equals(0));
    });

    test('size returns 0 when box is not initialized', () {
      final uninitCache = LlmResponseCache();
      expect(uninitCache.size, equals(0));
    });

    test('get returns null when box is not initialized', () {
      final uninitCache = LlmResponseCache();
      expect(uninitCache.get('m', 's', 'msg'), isNull);
    });

    test('set is no-op when box is not initialized', () {
      final uninitCache = LlmResponseCache();
      uninitCache.set('m', 's', 'msg', 'resp');
      expect(uninitCache.size, equals(0));
    });

    // #2282: a set made while init is in flight (the provider handed
    // the cache out before init completed) is deferred until the box
    // is ready instead of being silently dropped.
    test('set while init is in flight is applied once ready', () async {
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      await box.clear();

      final pending = LlmResponseCache();
      final initFuture = pending.init();
      pending.set('model-x', 'sp', 'msg', 'resp-x');
      await initFuture;
      await Future<void>.delayed(Duration.zero);

      expect(pending.get('model-x', 'sp', 'msg'), equals('resp-x'));
    });

    // #2282: invalidate/clear issued while init is in flight must run
    // against the box once it is ready, exactly like set().
    test('invalidate and clear while init is in flight are deferred', () async {
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      await box.clear();
      await box.put('k1', {
        'response': 'r',
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
      });

      final pending = LlmResponseCache();
      final initFuture = pending.init();
      pending.invalidate('model-x');
      pending.clear();
      await initFuture;
      await Future<void>.delayed(Duration.zero);

      expect(box.length, 0);
    });

    test('get and size are safe after the underlying box is closed', () async {
      cache.set('model-a', 'sp', 'msg', 'resp');
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      await box.close();

      expect(cache.get('model-a', 'sp', 'msg'), isNull);
      expect(cache.size, equals(0));
      cache.set('model-a', 'sp', 'msg', 'resp');
      cache.clear();
      cache.invalidate('model-a');
    });

    test('ttlForFeature returns correct TTLs', () {
      expect(
        cache.ttlForFeature('classification'),
        equals(const Duration(hours: 24)),
      );
      expect(
        cache.ttlForFeature('lesson_plan'),
        equals(const Duration(hours: 1)),
      );
      expect(cache.ttlForFeature('tutor'), equals(const Duration(minutes: 5)));
      expect(cache.ttlForFeature('chat'), equals(const Duration(minutes: 5)));
      expect(
        cache.ttlForFeature('evaluation'),
        equals(const Duration(hours: 1)),
      );
      expect(
        cache.ttlForFeature('generation'),
        equals(const Duration(hours: 24)),
      );
      expect(
        cache.ttlForFeature('summarization'),
        equals(const Duration(hours: 1)),
      );
      // Bulk PDF ingestion pipeline calls share the 'pdf_ingestion' feature,
      // so cached pipeline artifacts (per-chunk classify/summarize/generate)
      // use the generation TTL.
      expect(
        cache.ttlForFeature('pdf_ingestion'),
        equals(const Duration(hours: 24)),
      );
      expect(
        cache.ttlForFeature('general'),
        equals(const Duration(minutes: 10)),
      );
      expect(
        cache.ttlForFeature('unknown_feature'),
        equals(const Duration(minutes: 10)),
      );
    });

    test('ttlForFeature maps real call-site feature strings to their TTLs', () {
      // Classification call sites.
      expect(
        cache.ttlForFeature('content_classification'),
        equals(const Duration(hours: 24)),
      );
      // Lesson planning / lesson content call sites.
      expect(
        cache.ttlForFeature('teaching_lesson_plan'),
        equals(const Duration(hours: 1)),
      );
      expect(
        cache.ttlForFeature('lesson_agent'),
        equals(const Duration(hours: 1)),
      );
      // Conversational call sites.
      expect(cache.ttlForFeature('mentor'), equals(const Duration(minutes: 5)));
      expect(
        cache.ttlForFeature('conversation_intent'),
        equals(const Duration(minutes: 5)),
      );
      // Evaluation call sites.
      expect(
        cache.ttlForFeature('teaching_evaluation'),
        equals(const Duration(hours: 1)),
      );
      // Generation call sites.
      for (final feature in [
        'question_generation',
        'question_variants',
        'question_variant_generation',
        'flashcard_generation',
        'concept_map_generation',
        'study_guide_generation',
        'slide_deck_structure',
        'slide_deck_chapter',
      ]) {
        expect(
          cache.ttlForFeature(feature),
          equals(const Duration(hours: 24)),
          reason: feature,
        );
      }
      // Summarization call sites.
      for (final feature in [
        'content_summarization',
        'teaching_summary',
        'teaching_lesson_recap',
        'long_term_memory_summary',
        'conversation_memory_compression',
      ]) {
        expect(
          cache.ttlForFeature(feature),
          equals(const Duration(hours: 1)),
          reason: feature,
        );
      }
    });

    test('ttlForFeature normalizes case and surrounding whitespace', () {
      expect(
        cache.ttlForFeature('  Content_Classification '),
        equals(const Duration(hours: 24)),
      );
      expect(
        cache.ttlForFeature('LESSON_PLAN'),
        equals(const Duration(hours: 1)),
      );
      expect(cache.ttlForFeature('Tutor'), equals(const Duration(minutes: 5)));
    });

    test('ttlForFeature falls back to default TTL for unmapped features', () {
      for (final feature in [
        'transcription',
        'ocr_extraction',
        'idle_executor',
        'planner_advisor_plan_generation',
        'planner_advisor_plan_adaptation',
        'general',
        'agent',
      ]) {
        expect(
          cache.ttlForFeature(feature),
          equals(const Duration(minutes: 10)),
          reason: feature,
        );
      }
    });

    test(
      'ttlForFeature maps every live tutor feature to the tutor TTL (#1948)',
      () {
        for (final feature in [
          'teaching',
          'teaching_image_analysis',
          'teaching_explanation',
          'tutor_quick_guide',
        ]) {
          expect(
            cache.ttlForFeature(feature),
            equals(const Duration(minutes: 5)),
            reason: feature,
          );
        }
        // Summaries of teaching content keep the summarization TTL instead of
        // inheriting the tutor TTL from the shared 'teaching' prefix.
        expect(
          cache.ttlForFeature('teaching_summary'),
          equals(const Duration(hours: 1)),
        );
      },
    );

    test(
      'every feature id emitted in lib/ is registered or explicitly default',
      () {
        // Drift guard for the exact-match TTL registry (#1948): a new feature
        // string must be registered in LlmResponseCache (or added to the
        // intentionally-default list below) instead of silently getting the
        // default TTL. Best effort: only literal `feature: '...'` arguments on
        // a single line are scanned; interpolated ids are skipped by the
        // quoted-token pattern.
        const intentionallyDefaultFeatures = {
          'agent',
          'chart_reconstruction',
          // Metering-only label for the settings connection probe (raw HTTP,
          // never routed through the response cache) - #3382.
          'connection_test',
          // Non-completion calls: model catalog discovery and embedding
          // requests never produce a cached chat completion.
          'embeddings',
          'general',
          'idle_executor',
          'lesson_prep',
          'mastery_refresh',
          'mentor_planning_intent',
          'models',
          'ocr_extraction',
          'planner_advisor_plan_generation',
          'planner_advisor_plan_adaptation',
          'transcription',
          // Metering-only label for speech recognition requests; audio is never
          // answered from the chat completion cache (#3974).
          'transcription_asr',
        };
        final featureArg = RegExp(r'feature:\s*(.+)$');
        final quotedId = RegExp(r"'([a-z][a-z0-9_]*)'");
        final unregistered = <String>[];
        final libDir = Directory('lib');
        final dartFiles = libDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'));
        for (final file in dartFiles) {
          for (final line in file.readAsLinesSync()) {
            final arg = featureArg.firstMatch(line);
            if (arg == null) continue;
            final rest = arg.group(1)!;
            // `feature: json['feature']` reads a response field, not an id.
            if (rest.contains('json[')) continue;
            for (final match in quotedId.allMatches(rest)) {
              final id = match.group(1)!;
              if (cache.ttlForFeature(id) != const Duration(minutes: 10)) {
                continue;
              }
              if (intentionallyDefaultFeatures.contains(id)) continue;
              unregistered.add('$id (${file.path})');
            }
          }
        }
        expect(
          unregistered,
          isEmpty,
          reason:
              'Register new feature ids in LlmResponseCache._featureTtls '
              'or in intentionallyDefaultFeatures',
        );
      },
    );

    test(
      'a purge failure during init leaves the cache usable (#1947)',
      () async {
        final purgeFailingCache = LlmResponseCache();
        // The fake box throws from deleteAll, exactly like a disk/keystore
        // failure while purging expired entries.
        await purgeFailingCache.init(box: _PurgeFailingBox());

        purgeFailingCache.set('model-a', 'sp', 'msg', 'resp');
        expect(purgeFailingCache.get('model-a', 'sp', 'msg'), equals('resp'));
        // clear() also goes through deleteAll; the failure must stay contained.
        purgeFailingCache.clear();
      },
    );

    test('expired entries are still purged when deletion works', () async {
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      final now = DateTime.now().millisecondsSinceEpoch;
      await box.put('expired-entry', {'response': 'old', 'expiresAt': 1});
      await box.put('live-entry', {
        'response': 'new',
        'expiresAt': now + const Duration(minutes: 5).inMilliseconds,
      });

      final purgingCache = LlmResponseCache();
      await purgingCache.init();

      expect(box.containsKey('expired-entry'), isFalse);
      expect(box.containsKey('live-entry'), isTrue);
      await box.delete('live-entry');
    });

    test('overwrites existing entry for same key', () {
      cache.set('model-a', 'sp', 'msg', 'original');
      cache.set('model-a', 'sp', 'msg', 'updated');
      final result = cache.get('model-a', 'sp', 'msg');
      expect(result, equals('updated'));
    });

    test('entries are independent', () {
      cache.set('model-a', 'sp', 'msg1', 'resp1');
      cache.set('model-a', 'sp', 'msg2', 'resp2');
      expect(cache.get('model-a', 'sp', 'msg1'), equals('resp1'));
      expect(cache.get('model-a', 'sp', 'msg2'), equals('resp2'));
      expect(cache.size, equals(2));
    });

    test('size stays bounded after many set calls', () async {
      final bounded = LlmResponseCache(maxEntries: 3);
      await bounded.init();
      bounded.clear();

      for (var i = 0; i < 10; i++) {
        bounded.set('model-a', 'sp', 'msg-$i', 'resp-$i');
      }

      expect(bounded.size, equals(3));
      // Oldest entries are evicted; the newest ones survive.
      expect(bounded.get('model-a', 'sp', 'msg-0'), isNull);
      expect(bounded.get('model-a', 'sp', 'msg-6'), isNull);
      expect(bounded.get('model-a', 'sp', 'msg-7'), equals('resp-7'));
      expect(bounded.get('model-a', 'sp', 'msg-9'), equals('resp-9'));
    });

    test('evicts the oldest live entry when over capacity', () async {
      var now = DateTime(2026, 1, 1, 12);
      final bounded = LlmResponseCache(maxEntries: 2, clock: () => now);
      await bounded.init();
      bounded.clear();

      bounded.set('model-a', 'sp', 'oldest', 'resp-oldest');
      now = now.add(const Duration(seconds: 1));
      bounded.set('model-a', 'sp', 'middle', 'resp-middle');
      now = now.add(const Duration(seconds: 1));
      bounded.set('model-a', 'sp', 'newest', 'resp-newest');

      expect(bounded.size, equals(2));
      expect(bounded.get('model-a', 'sp', 'oldest'), isNull);
      expect(bounded.get('model-a', 'sp', 'middle'), equals('resp-middle'));
      expect(bounded.get('model-a', 'sp', 'newest'), equals('resp-newest'));
    });

    test('evicts oldest writes even when the clock does not advance', () async {
      // A frozen clock puts every write in the same millisecond:
      // insertion order must still decide eviction, not Hive key order.
      final frozen = DateTime(2026, 1, 1, 12);
      final bounded = LlmResponseCache(maxEntries: 2, clock: () => frozen);
      await bounded.init();
      bounded.clear();

      for (var i = 0; i < 5; i++) {
        bounded.set('model-a', 'sp', 'same-ms-$i', 'resp-$i');
      }

      expect(bounded.size, equals(2));
      expect(bounded.get('model-a', 'sp', 'same-ms-3'), equals('resp-3'));
      expect(bounded.get('model-a', 'sp', 'same-ms-4'), equals('resp-4'));
    });

    test('prunes expired entries on set without a restart', () async {
      var now = DateTime(2026, 1, 1, 12);
      final bounded = LlmResponseCache(maxEntries: 10, clock: () => now);
      await bounded.init();
      bounded.clear();

      bounded.set(
        'model-a',
        'sp',
        'short-lived',
        'resp-short',
        ttl: const Duration(minutes: 5),
      );
      bounded.set(
        'model-a',
        'sp',
        'long-lived',
        'resp-long',
        ttl: const Duration(hours: 24),
      );
      expect(bounded.size, equals(2));

      now = now.add(const Duration(minutes: 10));
      bounded.set(
        'model-a',
        'sp',
        'fresh',
        'resp-fresh',
        ttl: const Duration(hours: 24),
      );

      // The expired entry is gone even though capacity was not reached
      // and get() was never called for it in between.
      expect(bounded.size, equals(2));
      expect(bounded.get('model-a', 'sp', 'long-lived'), equals('resp-long'));
      expect(bounded.get('model-a', 'sp', 'fresh'), equals('resp-fresh'));
      expect(bounded.size, equals(2));
      expect(bounded.get('model-a', 'sp', 'short-lived'), isNull);
    });

    test('evicts expired entries before live entries', () async {
      var now = DateTime(2026, 1, 1, 12);
      final bounded = LlmResponseCache(maxEntries: 2, clock: () => now);
      await bounded.init();
      bounded.clear();

      bounded.set(
        'model-a',
        'sp',
        'expiring',
        'resp-expiring',
        ttl: const Duration(minutes: 5),
      );
      now = now.add(const Duration(seconds: 1));
      bounded.set(
        'model-a',
        'sp',
        'live',
        'resp-live',
        ttl: const Duration(hours: 24),
      );

      now = now.add(const Duration(minutes: 10));
      bounded.set(
        'model-a',
        'sp',
        'newest',
        'resp-newest',
        ttl: const Duration(hours: 24),
      );

      expect(bounded.size, equals(2));
      expect(bounded.get('model-a', 'sp', 'live'), equals('resp-live'));
      expect(bounded.get('model-a', 'sp', 'newest'), equals('resp-newest'));
      expect(bounded.get('model-a', 'sp', 'expiring'), isNull);
    });

    test('overwriting an existing key does not evict other entries', () async {
      final bounded = LlmResponseCache(maxEntries: 2);
      await bounded.init();
      bounded.clear();

      bounded.set('model-a', 'sp', 'msg-a', 'resp-a');
      bounded.set('model-a', 'sp', 'msg-b', 'resp-b');
      bounded.set('model-a', 'sp', 'msg-a', 'resp-a-updated');

      expect(bounded.size, equals(2));
      expect(bounded.get('model-a', 'sp', 'msg-a'), equals('resp-a-updated'));
      expect(bounded.get('model-a', 'sp', 'msg-b'), equals('resp-b'));
    });

    test('skips responses larger than the byte cap', () async {
      final bounded = LlmResponseCache(maxResponseBytes: 4);
      await bounded.init();
      bounded.clear();

      bounded.set('model-a', 'sp', 'too-big', '12345');
      expect(bounded.size, equals(0));
      expect(bounded.get('model-a', 'sp', 'too-big'), isNull);

      bounded.set('model-a', 'sp', 'fits', '1234');
      expect(bounded.get('model-a', 'sp', 'fits'), equals('1234'));
    });

    test('init bounds a pre-existing oversized box', () async {
      for (var i = 0; i < 5; i++) {
        cache.set('model-a', 'sp', 'pre-$i', 'resp-$i');
      }
      expect(cache.size, equals(5));

      final bounded = LlmResponseCache(maxEntries: 2);
      await bounded.init();

      expect(bounded.size, equals(2));
      expect(bounded.get('model-a', 'sp', 'pre-4'), equals('resp-4'));
    });

    test('rejects tool calls regardless of marker case (#4193)', () {
      for (final marker in ['tool_call:', 'Tool_Call:', 'TOOL_CALL:']) {
        cache.set('model-a', 'sp', marker, '$marker get_topics\nARGUMENTS: {}');
        expect(cache.size, 0, reason: marker);
      }
    });

    test('evicts previously cached lowercase tool calls (#4193)', () async {
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      final key = cache.buildKey('model-a', 'sp', 'topics');
      await box.put(key, {
        'response': 'tool_call: get_topics\nARGUMENTS: {}',
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'modelId': 'model-a',
      });

      expect(cache.get('model-a', 'sp', 'topics'), isNull);
      expect(box.get(key), isNull);
    });

    test('does not persist a switch_provider response carrying an API key '
        '(#2749)', () async {
      const secretResponse =
          'TOOL_CALL: switch_provider\n'
          'ARGUMENTS: {"provider":"openAI","apiKey":"sk-live-secret-381"}';
      cache.set('model-a', 'sp', 'switch please', secretResponse);

      expect(cache.get('model-a', 'sp', 'switch please'), isNull);
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      final persisted = box.values
          .map((entry) => entry['response'].toString())
          .join('\n');
      expect(persisted, isNot(contains('sk-live-secret-381')));
      expect(persisted, isNot(contains('TOOL_CALL:')));
    });

    test('does not persist a bare secret-shaped response (#2749)', () async {
      cache.set('model-a', 'sp', 'leak', '{"apiKey":"sk-live-secret-381"}');
      cache.set('model-a', 'sp', 'leak2', 'here is sk-live-secret-381 ok');

      expect(cache.get('model-a', 'sp', 'leak'), isNull);
      expect(cache.get('model-a', 'sp', 'leak2'), isNull);
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      final persisted = box.values
          .map((entry) => entry['response'].toString())
          .join('\n');
      expect(persisted, isNot(contains('sk-live-secret-381')));
    });

    test('still caches ordinary non-tool responses (#2749)', () {
      cache.set('model-a', 'sp', 'ordinary', 'plain lesson summary');
      expect(cache.get('model-a', 'sp', 'ordinary'), 'plain lesson summary');
    });

    test('discards a legacy secret-bearing entry instead of replaying it '
        '(#2749)', () async {
      final box = await Hive.openBox<Map>(HiveBoxNames.llmResponseCache);
      final key = cache.buildKey('model-a', 'sp', 'legacy switch');
      await box.put(key, {
        'response':
            'TOOL_CALL: switch_provider\n'
            'ARGUMENTS: {"provider":"openAI","apiKey":"sk-live-secret-381"}',
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'modelId': 'model-a',
      });

      expect(cache.get('model-a', 'sp', 'legacy switch'), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(box.get(key), isNull);
    });
  });
}

/// Hand-written Hive box whose [deleteAll] always throws, standing in for a
/// disk/keystore failure while `LlmResponseCache.init` purges expired entries.
class _PurgeFailingBox implements Box<Map> {
  final Map<dynamic, Map> _store = {};

  @override
  bool get isOpen => true;

  @override
  int get length => _store.length;

  @override
  Iterable<dynamic> get keys => _store.keys;

  @override
  Map? get(dynamic key, {Map? defaultValue}) => _store[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, Map value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _store.remove(key);
  }

  @override
  Future<int> deleteAll(Iterable<dynamic> keys) async {
    throw HiveError('simulated purge failure');
  }

  @override
  Map<dynamic, Map> toMap() => Map<dynamic, Map>.of(_store);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
