import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/utils/json_decode.dart';

void main() {
  group('LlmUsageRecord', () {
    test('creates record with all fields', () {
      final now = DateTime.now();
      final record = LlmUsageRecord(
        id: 'rec1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        cost: 0.001,
        timestamp: now,
        success: true,
      );
      expect(record.id, equals('rec1'));
      expect(record.feature, equals('chat'));
      expect(record.modelId, equals('gpt-4'));
      expect(record.inputTokens, equals(100));
      expect(record.outputTokens, equals(50));
      expect(record.cost, equals(0.001));
      expect(record.timestamp, equals(now));
      expect(record.success, isTrue);
    });

    test('default success is true', () {
      final record = LlmUsageRecord(
        id: 'r1',
        feature: 'test',
        modelId: 'm1',
        inputTokens: 0,
        outputTokens: 0,
        cost: 0,
        timestamp: DateTime.now(),
      );
      expect(record.success, isTrue);
    });

    test('totalTokens sums input and output', () {
      final record = LlmUsageRecord(
        id: 'r1',
        feature: 'test',
        modelId: 'm1',
        inputTokens: 200,
        outputTokens: 80,
        cost: 0.0,
        timestamp: DateTime.now(),
      );
      expect(record.totalTokens, equals(280));
    });

    test('toJson/fromJson round-trip preserves all fields', () {
      final now = DateTime(2026, 5, 19);
      final original = LlmUsageRecord(
        id: 'rt-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 150,
        outputTokens: 75,
        cachedInputTokens: 40,
        cost: 0.002,
        timestamp: now,
        success: true,
      );
      final json = original.toJson();
      final restored = LlmUsageRecord.fromJson(json);
      expect(restored.id, original.id);
      expect(restored.feature, original.feature);
      expect(restored.modelId, original.modelId);
      expect(restored.inputTokens, original.inputTokens);
      expect(restored.outputTokens, original.outputTokens);
      expect(restored.cachedInputTokens, original.cachedInputTokens);
      expect(restored.cost, original.cost);
      expect(restored.timestamp, original.timestamp.toUtc());
      expect(restored.success, original.success);
    });

    test('fromJson defaults cachedInputTokens to 0 for legacy records', () {
      final json = LlmUsageRecord(
        id: 'legacy',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        cost: 0.001,
        timestamp: DateTime(2026, 1, 1),
      ).toJson()..remove('cachedInputTokens');
      expect(LlmUsageRecord.fromJson(json).cachedInputTokens, 0);
    });

    test('toJson/fromJson round-trip with success=false', () {
      final original = LlmUsageRecord(
        id: 'rt-2',
        feature: 'embedding',
        modelId: 'ada',
        inputTokens: 0,
        outputTokens: 0,
        cost: 0.0,
        timestamp: DateTime(2026, 1, 1),
        success: false,
      );
      final json = original.toJson();
      final restored = LlmUsageRecord.fromJson(json);
      expect(restored.success, isFalse);
      expect(restored.cost, 0.0);
    });

    test('toJson/fromJson round-trip preserves sessionId', () {
      final original = LlmUsageRecord(
        id: 'rt-sess',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        cost: 0.002,
        timestamp: DateTime(2026, 6, 1),
        sessionId: 'sess_newton_001',
      );
      final json = original.toJson();
      final restored = LlmUsageRecord.fromJson(json);
      expect(restored.sessionId, equals('sess_newton_001'));
    });

    test('toJson/fromJson round-trip with null sessionId', () {
      final original = LlmUsageRecord(
        id: 'rt-null-sess',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        cost: 0.0,
        timestamp: DateTime(2026, 1, 1),
      );
      final json = original.toJson();
      final restored = LlmUsageRecord.fromJson(json);
      expect(restored.sessionId, isNull);
    });

    test('sessionId defaults to null when not provided', () {
      final record = LlmUsageRecord(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 0,
        outputTokens: 0,
        cost: 0.0,
        timestamp: DateTime.now(),
      );
      expect(record.sessionId, isNull);
    });

    test('fromJson tolerates numeric strings for token and cost fields', () {
      final restored = LlmUsageRecord.fromJson({
        'id': 's1',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'inputTokens': '100',
        'outputTokens': 50.0,
        'cost': '0.002',
        'timestamp': DateTime(2026, 5, 19).toIso8601String(),
      });
      expect(restored.inputTokens, equals(100));
      expect(restored.outputTokens, equals(50));
      expect(restored.cost, closeTo(0.002, 1e-9));
      expect(restored.success, isTrue, reason: 'missing legacy field defaults');
    });

    test('fromJson throws for a malformed timestamp', () {
      expect(
        () => LlmUsageRecord.fromJson({
          'id': 'bad',
          'feature': 'chat',
          'modelId': 'gpt-4',
          'inputTokens': 10,
          'outputTokens': 5,
          'cost': 0.001,
          'timestamp': 'not-a-timestamp',
        }),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('fromJson throws for a missing required field', () {
      expect(
        () => LlmUsageRecord.fromJson({
          'feature': 'chat',
          'modelId': 'gpt-4',
          'inputTokens': 10,
          'outputTokens': 5,
          'cost': 0.001,
          'timestamp': DateTime(2026, 5, 19).toIso8601String(),
        }),
        throwsA(isA<JsonDecodeException>()),
      );
    });
  });

  group('LlmUsageMeter', () {
    late LlmUsageMeter meter;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmUsageRecords);
      await Hive.box(HiveBoxNames.llmUsageRecords).clear();
      meter = LlmUsageMeter();
      await meter.init();
    });

    // Saves are fire-and-forget on an ordered per-instance chain. A save left
    // over from an earlier test can land after the next test's setUp clear and
    // resurrect stale records (the "clear persists to the box" reload then
    // sees them). Closing the shared box makes those leftovers no-op; draining
    // the chain instead would block on the 1000-record cap test's long chain.
    tearDown(() async {
      await Hive.box(HiveBoxNames.llmUsageRecords).close();
    });

    test('a history that cannot be read is never overwritten (#4162)', () async {
      final box = Hive.box(HiveBoxNames.llmUsageRecords);
      final seeded = LlmUsageMeter();
      await seeded.init();
      seeded.recordUsage(id: 'old', feature: 'chat', modelId: 'm', inputTokens: 7, outputTokens: 1);
      await seeded.persistenceComplete;
      await box.put(LlmUsageMeter.lifetimeAggregatesKey, {
        'tokens': {'chat': 'unreadable'},
      });
      final before = Map<dynamic, dynamic>.of(box.toMap());

      final damaged = LlmUsageMeter();
      await damaged.init();
      damaged.recordUsage(id: 'new', feature: 'chat', modelId: 'm', inputTokens: 2, outputTokens: 1);
      await damaged.persistenceComplete;

      expect(box.toMap(), before);
      expect(damaged.getRecords().map((r) => r.id), contains('new'));

      // Once the box is readable again, saving resumes.
      await box.delete(LlmUsageMeter.lifetimeAggregatesKey);
      await damaged.reloadFromBox();
      damaged.recordUsage(id: 'later', feature: 'chat', modelId: 'm', inputTokens: 2, outputTokens: 1);
      await damaged.persistenceComplete;
      expect(box.keys, containsAll(['old', 'new', 'later']));
    });

    test('an explicit cost replaces the token price (#3974)', () {
      LlmUsageRecord record(double cost) => meter.recordUsage(
        id: 'c$cost', feature: 'asr', modelId: 'm',
        inputTokens: 0, outputTokens: 0, cost: cost,
      );
      expect(record(0.25).cost, 0.25);
      expect(record(double.nan).cost, 0);
      expect(record(-1).cost, 0);
      expect(meter.getTotalCost(), 0.25);
    });

    test('starts empty', () {
      expect(meter.getTotalCost(), equals(0.0));
      expect(meter.getTotalTokens(), equals(0));
      expect(meter.getRecords(), isEmpty);
    });

    test('local provider usage meters free but counts tokens (#2424)', () {
      addTearDown(TokenPricingConfig.clearModelPricing);
      final record = meter.recordUsage(
        id: 'local1',
        feature: 'chat',
        modelId: 'llama3.2',
        inputTokens: 100,
        outputTokens: 50,
        provider: 'ollama',
      );
      expect(record.cost, 0.0);
      expect(meter.getTotalCost(), 0.0);
      expect(meter.getTotalTokens(), 150);
    });

    test('sentinel registered price cannot poison totals (#2422/#2424)', () {
      addTearDown(TokenPricingConfig.clearModelPricing);
      TokenPricingConfig.registerModelPricing(
        'sentinel-model',
        (_) => const TokenPricingConfig(inputCostPerToken: -1),
      );
      final record = meter.recordUsage(
        id: 'sent1',
        feature: 'chat',
        modelId: 'sentinel-model',
        inputTokens: 1000,
        outputTokens: 500,
      );
      expect(record.cost.isFinite, isTrue);
      expect(record.cost, greaterThanOrEqualTo(0.0));
      expect(meter.getTotalCost(), greaterThanOrEqualTo(0.0));
    });

    test('local model without provider is free, with hosted provider bills',
        () {
      addTearDown(TokenPricingConfig.clearModelPricing);
      TokenPricingConfig.registerLocalModel('shared-model');
      final local = meter.recordUsage(
        id: 'shared-local',
        feature: 'chat',
        modelId: 'shared-model',
        inputTokens: 100,
        outputTokens: 50,
      );
      final hosted = meter.recordUsage(
        id: 'shared-hosted',
        feature: 'chat',
        modelId: 'shared-model',
        inputTokens: 100,
        outputTokens: 50,
        provider: 'openRouter',
      );
      expect(local.cost, 0.0);
      expect(hosted.cost, greaterThan(0.0));
    });

    test('init skips a corrupt record and keeps the valid one', () async {
      final box = Hive.box(HiveBoxNames.llmUsageRecords);
      await box.put('good', {
        'id': 'good',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'inputTokens': 100,
        'outputTokens': 50,
        'cost': 0.001,
        'timestamp': DateTime(2026, 5, 19).toIso8601String(),
      });
      await box.put('bad', {
        'id': 'bad',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'inputTokens': 'many',
        'outputTokens': 5,
        'cost': 0.001,
        'timestamp': DateTime(2026, 5, 19).toIso8601String(),
      });

      final reloaded = LlmUsageMeter();
      await reloaded.init();

      final ids = reloaded.getRecords().map((r) => r.id);
      expect(ids, contains('good'));
      expect(ids, isNot(contains('bad')));
    });

    test('init skips a non-map entry and keeps the valid record', () async {
      final box = Hive.box(HiveBoxNames.llmUsageRecords);
      await box.put('good', {
        'id': 'good',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'inputTokens': 100,
        'outputTokens': 50,
        'cost': 0.001,
        'timestamp': DateTime(2026, 5, 19).toIso8601String(),
      });
      await box.put('not_a_map', 'garbage');

      final reloaded = LlmUsageMeter();
      await reloaded.init();

      expect(reloaded.getRecords().map((r) => r.id), contains('good'));
      expect(reloaded.getRecords(), hasLength(1));
    });

    test('Jev meters only input and switches prices at the UTC cutoff', () {
      double costAt(DateTime time) => meter.recordUsage(
        id: time.toIso8601String(),
        feature: 'pdf_ingestion',
        modelId: 'jev-1.16.0',
        inputTokens: 1000000,
        outputTokens: 12000,
        timestamp: time,
      ).cost;
      expect(costAt(DateTime.utc(2026, 12, 31, 23, 59, 59)), closeTo(.021, 1e-10));
      expect(costAt(DateTime.utc(2027)), closeTo(.042, 1e-10));
    });

    test('recordUsage prices catalog models differently after registerCatalogPricing', () {
      addTearDown(TokenPricingConfig.clearModelPricing);
      final cheap = AiModel.fromOpenRouter({
        'id': 'vendor/cheap',
        'pricing': {'prompt': '0.000001', 'completion': '0.000002'},
      });
      final flagship = AiModel.fromOpenRouter({
        'id': 'vendor/flagship',
        'pricing': {'prompt': '0.00001', 'completion': '0.00003'},
      });
      registerCatalogPricing([cheap, flagship]);

      final cheapRecord = meter.recordUsage(
        id: 'cheap', feature: 'chat', modelId: 'vendor/cheap',
        inputTokens: 1000, outputTokens: 500,
      );
      final flagshipRecord = meter.recordUsage(
        id: 'flagship', feature: 'chat', modelId: 'vendor/flagship',
        inputTokens: 1000, outputTokens: 500,
      );

      expect(flagshipRecord.cost, greaterThan(cheapRecord.cost));
    });

    test('recordUsage creates and stores a record', () {
      final record = meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
      );
      expect(record.id, equals('r1'));
      expect(record.feature, equals('chat'));
      expect(meter.getRecords(), hasLength(1));
    });

    test('getRecords treats a negative limit as no limit (#2216)', () {
      meter.recordUsage(
        id: 'n1', feature: 'chat', modelId: 'gpt-4',
        inputTokens: 10, outputTokens: 5,
      );
      meter.recordUsage(
        id: 'n2', feature: 'chat', modelId: 'gpt-4',
        inputTokens: 10, outputTokens: 5,
      );
      expect(meter.getRecords(limit: -1), hasLength(2));
      expect(meter.getRecords(limit: -99), hasLength(2));
      expect(meter.getRecords(limit: 0), isEmpty);
      expect(meter.getRecords(limit: 1), hasLength(1));
    });

    test('reusing an id replaces the record instead of double-counting (#2217)',
        () async {
      meter.recordUsage(
        id: 'dup', feature: 'chat', modelId: 'gpt-4',
        inputTokens: 100, outputTokens: 50, taskType: 'tutor',
      );
      final replacement = meter.recordUsage(
        id: 'dup', feature: 'chat', modelId: 'gpt-4',
        inputTokens: 10, outputTokens: 5, taskType: 'mentor',
      );
      expect(meter.getRecords(), hasLength(1));
      expect(meter.getRecords().single.id, 'dup');
      expect(meter.getTotalTokens(), replacement.totalTokens);
      expect(meter.getTotalCost(), closeTo(replacement.cost, 1e-12));
      expect(meter.getTotalTokensPerTaskType(), {'mentor': 15});
      await meter.persistenceComplete;
      final reloaded = LlmUsageMeter();
      await reloaded.init();
      expect(reloaded.getRecords(), hasLength(1));
      expect(reloaded.getTotalTokens(), 15);
      expect(reloaded.getTotalTokensPerTaskType(), {'mentor': 15});
    });

    test('recordUsage stores timestamps in UTC (#2215)', () {
      final record = meter.recordUsage(
        id: 'utc1', feature: 'chat', modelId: 'gpt-4',
        inputTokens: 1, outputTokens: 1,
      );
      expect(record.timestamp.isUtc, isTrue);
      expect(record.toJson()['timestamp'], endsWith('Z'));
      final restored = LlmUsageRecord.fromJson(record.toJson());
      expect(restored.timestamp, record.timestamp);
    });

    test('reload orders records by timestamp, not box key order (#1935)',
        () async {
      final box = Hive.box(HiveBoxNames.llmUsageRecords);
      await box.put('task_10', {
        'id': 'task_10', 'feature': 'chat', 'modelId': 'gpt-4',
        'inputTokens': 10, 'outputTokens': 0, 'cost': 0.0,
        'timestamp': DateTime.utc(2026, 5, 18).toIso8601String(),
      });
      await box.put('task_9', {
        'id': 'task_9', 'feature': 'chat', 'modelId': 'gpt-4',
        'inputTokens': 10, 'outputTokens': 0, 'cost': 0.0,
        'timestamp': DateTime.utc(2026, 5, 19).toIso8601String(),
      });
      final reloaded = LlmUsageMeter();
      await reloaded.init();
      expect(
        reloaded.getRecords().map((r) => r.id).toList(),
        ['task_9', 'task_10'],
      );
    });

    test('rapid successive recordUsage calls all persist for the next session',
        () async {
      for (var i = 0; i < 20; i++) {
        meter.recordUsage(
          id: 'burst-$i',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 1,
          outputTokens: 1,
        );
      }
      // Saves are fire-and-forget; wait for the ordered
      // write chain to finish before reloading from the box.
      await meter.persistenceComplete;

      final reloaded = LlmUsageMeter();
      await reloaded.init();
      expect(reloaded.getRecords().length, 20);
      final ids = reloaded.getRecords().map((r) => r.id).toSet();
      expect(ids, containsAll(['burst-0', 'burst-10', 'burst-19']));
    });

    // #2282: a record made while init is in flight (provider handed
    // the instance out early) must survive the box load — merge, not
    // clear — and must persist for reload.
    test('record made before init completes survives load and persists',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.llmUsageRecords);
      await box.clear();
      final seed = LlmUsageRecord(
        id: 'seed-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 7,
        outputTokens: 3,
        cost: 0.001,
        timestamp: DateTime(2026, 1, 1),
      );
      await box.put(seed.id, seed.toJson());

      final pending = LlmUsageMeter();
      final initFuture = pending.init();
      pending.recordUsage(
        id: 'window-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      await initFuture;
      await pending.persistenceComplete;

      expect(pending.getRecords().map((r) => r.id),
          containsAll(['seed-1', 'window-1']));

      final reloaded = LlmUsageMeter();
      await reloaded.init();
      expect(reloaded.getRecords().map((r) => r.id),
          containsAll(['seed-1', 'window-1']));
    });

    test('recordUsage stores unsuccessful record', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 0,
        outputTokens: 0,
        success: false,
      );
      expect(meter.getRecords().first.success, isFalse);
    });

    test('recordUsage calculates dollar-scale cost for a million tokens',
        () {
      final record = meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 1000000,
        outputTokens: 500000,
      );
      // 1M input ($6.00) + 0.5M output ($1.20) at default per-token prices.
      expect(record.cost, closeTo(7.20, 1e-9));
    });

    // #1674: cached prompt tokens bill at the cached-input rate, and the
    // rest at the input rate, never twice.
    test('prices cached input tokens at the cached rate', () {
      addTearDown(TokenPricingConfig.clearModelPricing);
      TokenPricingConfig.registerModelPricing(
        'cached-model',
        (_) => TokenPricingConfig.fromPerMillionTokens(
          inputPrice: 6,
          outputPrice: 2.4,
          cachedInputPrice: 0.6,
        ),
      );

      final record = meter.recordUsage(
        id: 'cached',
        feature: 'chat',
        modelId: 'cached-model',
        inputTokens: 1000000,
        cachedInputTokens: 500000,
        outputTokens: 0,
      );

      // 0.5M uncached tokens at $6/M + 0.5M cached tokens at $0.6/M.
      expect(record.cost, closeTo(3.3, 1e-9));
      expect(record.cachedInputTokens, 500000);
    });

    test('getRecords returns most recent first', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      meter.recordUsage(id: 'r2', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      final records = meter.getRecords();
      expect(records.first.id, equals('r2'));
      expect(records.last.id, equals('r1'));
    });

    test('getRecords filters by feature', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      meter.recordUsage(id: 'r2', feature: 'embedding', modelId: 'ada', inputTokens: 20, outputTokens: 0);
      meter.recordUsage(id: 'r3', feature: 'chat', modelId: 'gpt-3', inputTokens: 5, outputTokens: 3);

      final chatRecords = meter.getRecords(feature: 'chat');
      expect(chatRecords, hasLength(2));
      expect(chatRecords.every((r) => r.feature == 'chat'), isTrue);
    });

    test('getRecords respects limit', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      meter.recordUsage(id: 'r2', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      meter.recordUsage(id: 'r3', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);

      expect(meter.getRecords(limit: 2), hasLength(2));
    });

    test('getRecords with limit larger than total returns all', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      expect(meter.getRecords(limit: 10), hasLength(1));
    });

    test('getTotalTokensPerFeature aggregates correctly', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50);
      meter.recordUsage(id: 'r2', feature: 'embedding', modelId: 'ada', inputTokens: 30, outputTokens: 0);
      meter.recordUsage(id: 'r3', feature: 'chat', modelId: 'gpt-3', inputTokens: 10, outputTokens: 10);

      final totals = meter.getTotalTokensPerFeature();
      expect(totals['chat'], equals(170));
      expect(totals['embedding'], equals(30));
    });

    test('getTotalCostPerFeature aggregates correctly', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50);
      meter.recordUsage(id: 'r2', feature: 'embedding', modelId: 'ada', inputTokens: 30, outputTokens: 0);

      final costs = meter.getTotalCostPerFeature();
      expect(costs.containsKey('chat'), isTrue);
      expect(costs.containsKey('embedding'), isTrue);
    });

    test('getTotalTokensPerTaskType classifies feature-derived types as tutor/mentor/summarization',
        () {
      // Mirrors LlmChatService._recordCompletion: the task type is derived from
      // the feature string via LlmTaskType.fromFeature. Live teaching and mentor
      // turns (plus memory compression) must classify as 'tutor', 'mentor', and
      // 'summarization' respectively — never falling into the 'unknown'
      // catch-all bucket (Vision Next-Term §0 token principle).
      meter.recordUsage(
        id: 't1',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        taskType: LlmTaskType.fromFeature('teaching')?.name,
      );
      meter.recordUsage(
        id: 'm1',
        feature: 'mentor',
        modelId: 'gpt-4',
        inputTokens: 200,
        outputTokens: 80,
        taskType: LlmTaskType.fromFeature('mentor')?.name,
      );
      meter.recordUsage(
        id: 'mem',
        feature: 'conversation_memory_compression',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 40,
        taskType: LlmTaskType.fromFeature('conversation_memory_compression')?.name,
      );

      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['tutor'], equals(150)); // 100 + 50
      expect(byType['mentor'], equals(280)); // 200 + 80
      expect(byType['summarization'], equals(50)); // 10 + 40
      // No live turn should be hidden under the 'unknown' bucket.
      expect(byType.containsKey('unknown'), isFalse);
      expect(meter.getTotalTokens(), equals(480));
    });

    test("'unknown' catch-all never hides classifiable ingestion work (syllabus extraction)", () {
      // Syllabus topic extraction (ContentPipeline) passes feature:
      // 'syllabus_topic_extraction' to the LLM service, which derives the
      // task type via LlmTaskType.fromFeature. It must classify as
      // 'classification' — never null/'unknown' — so prep-token attribution
      // stays auditable in the task-manager portal (Vision §0: students must
      // see and steer where tokens go).
      meter.recordUsage(
        id: 's1',
        feature: 'syllabus_topic_extraction',
        modelId: 'gpt-4o-mini',
        inputTokens: 200,
        outputTokens: 60,
        taskType: LlmTaskType.fromFeature('syllabus_topic_extraction')?.name,
      );

      final byType = meter.getTotalTokensPerTaskType();
      expect(
        byType['classification'],
        equals(260), // 200 + 60, attributed to classification
      );
      // The 'unknown' catch-all must not swallow syllabus-extraction tokens.
      expect(byType.containsKey('unknown'), isFalse);
      expect(meter.getTotalTokens(), equals(260));
    });

    test("'unknown' catch-all never hides planner-advisor plan-generation tokens", () {
      // Planner advisor calls (PersonalLearningPlanService._buildPlan ->
      // LlmPlannerAdvisorStrategy._callAndParse) pass feature:
      // 'planner_advisor_plan_generation' to the LLM service. LlmTaskType
      // .fromFeature now maps it to mentor, so usage lands in the 'mentor'
      // bucket — never 'unknown' (Vision §0: students must see and steer
      // where tokens go).
      meter.recordUsage(
        id: 'p1',
        feature: 'planner_advisor_plan_generation',
        modelId: 'gpt-4o',
        inputTokens: 300,
        outputTokens: 120,
        taskType: LlmTaskType.fromFeature('planner_advisor_plan_generation')?.name,
      );

      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['mentor'], equals(420)); // 300 + 120
      expect(byType.containsKey('unknown'), isFalse,
          reason: 'planner-advisor tokens must not fall into the unknown catch-all');
      expect(meter.getTotalTokens(), equals(420));
    });

    test('pdf_ingestion feature classifies as background — not unknown', () {
      // Vision §0 token principle: students must see where tokens go. Bulk PDF
      // ingestion passes feature: 'pdf_ingestion' to the LLM service;
      // LlmTaskType.fromFeature('pdf_ingestion') maps to LlmTaskType.background,
      // so usage must land in the 'background' bucket — never 'unknown'.
      meter.recordUsage(
        id: 'pdf1',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4o-mini',
        inputTokens: 300,
        outputTokens: 120,
        taskType: LlmTaskType.fromFeature('pdf_ingestion')?.name,
      );

      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['background'], equals(420)); // 300 + 120
      expect(byType.containsKey('unknown'), isFalse,
          reason: 'pdf_ingestion must not fall into the unknown catch-all');
      expect(byType['pdf_ingestion'], isNull,
          reason: 'taskType is derived from feature, not stored as pdf_ingestion');
    });

    // Issue #893: rolling prep-budget window aggregates.
    test('getTotalTokensPerTaskTypeSince excludes records older than the cutoff', () {
      final cutoff = DateTime(2026, 1, 8, 12);
      meter.recordUsage(
        id: 'old',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 9000,
        outputTokens: 1000,
        taskType: 'embeddings',
        timestamp: cutoff.subtract(const Duration(days: 1)),
      );
      meter.recordUsage(
        id: 'edge',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 2000,
        outputTokens: 0,
        taskType: 'embeddings',
        timestamp: cutoff, // exactly at the cutoff: inclusive
      );
      meter.recordUsage(
        id: 'fresh',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 3000,
        outputTokens: 1000,
        taskType: 'embeddings',
        timestamp: cutoff.add(const Duration(hours: 1)),
      );

      expect(meter.getTotalTokensPerTaskTypeSince(cutoff)['embeddings'], 6000);
      // All-time aggregate is unchanged and still sees the old record.
      expect(meter.getTotalTokensPerTaskType()['embeddings'], 16000);
    });

    test('getTotalCostPerTaskTypeSince excludes records older than the cutoff', () {
      final cutoff = DateTime(2026, 1, 8, 12);
      meter.recordUsage(
        id: 'old',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 100000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
        timestamp: cutoff.subtract(const Duration(days: 30)),
      );
      meter.recordUsage(
        id: 'fresh',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 100000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
        timestamp: cutoff,
      );

      final windowed = meter.getTotalCostPerTaskTypeSince(cutoff);
      final allTime = meter.getTotalCostPerTaskType();
      expect(windowed['pdf_ingestion'], greaterThan(0));
      expect(windowed['pdf_ingestion'], lessThan(allTime['pdf_ingestion']!));
      // Equal token counts → windowed cost is exactly half the all-time cost.
      expect(windowed['pdf_ingestion']! * 2, closeTo(allTime['pdf_ingestion']!, 1e-9));
    });

    test('getTotalCost sums all records', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50);
      meter.recordUsage(id: 'r2', feature: 'chat', modelId: 'gpt-4', inputTokens: 50, outputTokens: 25);

      final expected =
          meter.getRecords().fold<double>(0, (sum, record) => sum + record.cost);
      expect(meter.getRecords(), hasLength(2));
      expect(expected, greaterThan(0));
      expect(meter.getTotalCost(), closeTo(expected, 1e-12));
      expect(meter.getTotalCostPerFeature()['chat'], closeTo(expected, 1e-12));
    });

    test('getTotalTokens sums all records', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50);
      meter.recordUsage(id: 'r2', feature: 'chat', modelId: 'gpt-4', inputTokens: 50, outputTokens: 25);
      expect(meter.getTotalTokens(), equals(225));
    });

    test('recordUsage and clear notify listeners (#992)', () {
      var notifications = 0;
      void listener() => notifications++;
      meter.addListener(listener);
      addTearDown(() => meter.removeListener(listener));

      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50);
      expect(notifications, 1);
      expect(meter.getTotalTokens(), 150);

      meter.recordUsage(id: 'r2', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      expect(notifications, 2);
      expect(meter.getTotalTokens(), 165);

      meter.clear();
      expect(notifications, 3);
      expect(meter.getTotalTokens(), 0);
    });

    test('clear removes all records', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      meter.clear();
      expect(meter.getRecords(), isEmpty);
      expect(meter.getTotalCost(), equals(0.0));
      expect(meter.getTotalTokens(), equals(0));
    });

    test('clear persists to the box so records stay cleared after re-init',
        () async {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      // Let the record's own save finish first, so clear() is the
      // only mutation left to persist.
      await meter.persistenceComplete;
      meter.clear();
      // Saves are fire-and-forget; wait for the ordered write
      // chain to finish before reloading from the box.
      await meter.persistenceComplete;

      final reloaded = LlmUsageMeter();
      await reloaded.init();
      expect(reloaded.getRecords(), isEmpty);
      expect(reloaded.getTotalTokens(), equals(0));
      expect(reloaded.getTotalCost(), equals(0.0));
    });

    test(
        'restored records survive the next persist after reloadFromBox (#557)',
        () async {
      final box = Hive.box(HiveBoxNames.llmUsageRecords);
      // A backup restore writes records straight to the box, behind the
      // meter's back.
      final restored = LlmUsageRecord(
        id: 'restored-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        cost: 0.001,
        timestamp: DateTime(2026, 1, 1),
      );
      await box.put(restored.id, restored.toJson());

      // Without the reload the meter's next save clears the box from its
      // stale in-memory list and permanently drops the restored record.
      await meter.reloadFromBox();
      meter.recordUsage(
        id: 'live-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 1,
        outputTokens: 1,
      );
      await meter.persistenceComplete;

      expect(box.containsKey('restored-1'), isTrue);
      expect(box.containsKey('live-1'), isTrue);
      expect(meter.getRecords().map((r) => r.id), contains('restored-1'));
    });

    test('skips a corrupt persisted entry and keeps the good records (#2145)',
        () async {
      final box = Hive.box(HiveBoxNames.llmUsageRecords);
      final good = LlmUsageRecord(
        id: 'good-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        cost: 0.001,
        timestamp: DateTime(2026, 1, 1),
      );
      await box.put(good.id, good.toJson());
      // Malformed record: inputTokens is not a num, so fromJson throws.
      await box.put('corrupt', {
        'id': 'corrupt',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'inputTokens': 'not-a-number',
        'outputTokens': 0,
        'cost': 0.0,
        'timestamp': '2026-01-01T00:00:00.000',
      });
      // Non-map garbage entry.
      await box.put('garbage', 'not a record');

      final reloaded = LlmUsageMeter();
      await reloaded.init();

      expect(reloaded.getRecords().map((r) => r.id), ['good-1']);
      expect(reloaded.getTotalTokens(), equals(150));
    });

    test('getTotalCostPerFeature returns empty map when no records', () {
      expect(meter.getTotalCostPerFeature(), isEmpty);
    });

    test('getTotalTokensPerFeature returns empty map when no records', () {
      expect(meter.getTotalTokensPerFeature(), isEmpty);
    });

    test('getRecords with non-existent feature returns empty', () {
      expect(meter.getRecords(feature: 'nonexistent'), isEmpty);
    });

    test('getRecords with limit 0 returns empty list', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5);
      expect(meter.getRecords(limit: 0), isEmpty);
    });

    test('enforces 1000 record cap', () {
      for (int i = 0; i < 1005; i++) {
        meter.recordUsage(id: 'r$i', feature: 'chat', modelId: 'gpt-4', inputTokens: 1, outputTokens: 1);
      }
      expect(meter.getRecords().length, lessThanOrEqualTo(1000));
    });

    test('recordUsage stores sessionId on the record', () {
      final record = meter.recordUsage(
        id: 'sess1',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        sessionId: 'sess_newton_001',
      );
      expect(record.sessionId, equals('sess_newton_001'));
    });

    test('recordUsage defaults sessionId to null when not provided', () {
      final record = meter.recordUsage(
        id: 'n1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      expect(record.sessionId, isNull);
    });

    test('getRecords filters by sessionId', () {
      meter.recordUsage(id: 'a1', feature: 'teaching', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50, sessionId: 'sess_001');
      meter.recordUsage(id: 'a2', feature: 'teaching', modelId: 'gpt-4', inputTokens: 200, outputTokens: 80, sessionId: 'sess_002');
      meter.recordUsage(id: 'a3', feature: 'teaching', modelId: 'gpt-4', inputTokens: 50, outputTokens: 20, sessionId: 'sess_001');

      final sess001Records = meter.getRecords(sessionId: 'sess_001');
      expect(sess001Records, hasLength(2));
      expect(sess001Records.every((r) => r.sessionId == 'sess_001'), isTrue);

      final sess002Records = meter.getRecords(sessionId: 'sess_002');
      expect(sess002Records, hasLength(1));
    });

    test('getRecords with non-existent sessionId returns empty', () {
      meter.recordUsage(id: 'a1', feature: 'teaching', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5, sessionId: 'sess_001');

      final result = meter.getRecords(sessionId: 'sess_nonexistent');
      expect(result, isEmpty);
    });

    test('getRecordsBySession returns only records matching the session', () {
      meter.recordUsage(id: 'r1', feature: 'teaching', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50, sessionId: 'sess_newton_001');
      meter.recordUsage(id: 'r2', feature: 'teaching', modelId: 'gpt-4', inputTokens: 200, outputTokens: 80, sessionId: 'sess_other');
      meter.recordUsage(id: 'r3', feature: 'teaching', modelId: 'gpt-4', inputTokens: 50, outputTokens: 20, sessionId: 'sess_newton_001');

      final records = meter.getRecordsBySession('sess_newton_001');
      expect(records, hasLength(2));
      expect(records.every((r) => r.sessionId == 'sess_newton_001'), isTrue);
      // Most recent first
      expect(records.first.id, equals('r3'));
      expect(records.last.id, equals('r1'));
    });

    test('getRecordsBySession returns empty for non-existent session', () {
      meter.recordUsage(id: 'r1', feature: 'chat', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5, sessionId: 'sess_001');
      expect(meter.getRecordsBySession('sess_nonexistent'), isEmpty);
    });

    test('getRecords returns most recent first within a session filter', () {
      meter.recordUsage(id: 'r1', feature: 'teaching', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5, sessionId: 'sess_001');
      meter.recordUsage(id: 'r2', feature: 'teaching', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5, sessionId: 'sess_001');
      meter.recordUsage(id: 'r3', feature: 'teaching', modelId: 'gpt-4', inputTokens: 10, outputTokens: 5, sessionId: 'sess_002');

      final filtered = meter.getRecords(sessionId: 'sess_001');
      expect(filtered.first.id, equals('r2'));
      expect(filtered.last.id, equals('r1'));
    });

    // #1831: _saveToBox must snapshot _records before its awaited puts, so a
    // recordUsage landing mid-save cannot throw ConcurrentModificationError
    // and truncate the box after the clear.
    test('recording usage while a save is in flight persists every record',
        () async {
      final lines = <String?>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => lines.add(message);
      addTearDown(() => debugPrint = originalDebugPrint);

      const baseCount = 50;
      for (var i = 0; i < baseCount; i++) {
        meter.recordUsage(
          id: 'base-$i',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 1,
          outputTokens: 1,
        );
      }
      await meter.persistenceComplete;

      // Trigger one save, capture only its chain link, then mutate while it
      // is writing. Awaiting the captured link waits for that save alone
      // (not the chained repair saves the mutations schedule).
      meter.recordUsage(
        id: 'trigger',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 1,
        outputTokens: 1,
      );
      final firstSave = meter.persistenceComplete;
      final midSaveMutation = Future<void>.delayed(Duration.zero, () {
        meter.recordUsage(
          id: 'mid-save-1',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 1,
          outputTokens: 1,
        );
        meter.recordUsage(
          id: 'mid-save-2',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 1,
          outputTokens: 1,
        );
      });

      await firstSave;
      await midSaveMutation;

      // No persistence failure (in particular no ConcurrentModificationError
      // from iterating the live list) may be logged for the interleaving.
      final failures = lines
          .whereType<String>()
          .where((l) => l.contains('Failed to persist usage records'));
      expect(failures, isEmpty,
          reason: 'mid-save mutation must not abort the in-flight save');

      // Once every scheduled save drains, every record — including the
      // mid-save ones — is present after reload.
      await meter.persistenceComplete;
      final reloaded = LlmUsageMeter();
      await reloaded.init();
      // No exact-length assertion: the box is shared process-wide and the
      // earlier 1000-record-cap test leaves background saves draining into
      // it, so foreign records may legitimately be present too.
      expect(
        reloaded.getRecords().map((r) => r.id),
        containsAll(<String>['base-0', 'base-49', 'trigger', 'mid-save-1', 'mid-save-2']),
      );
    });

    test(
        'reattributeUsageTaskType moves matching entries without duplicating them (#1289)',
        () {
      meter.recordUsage(
        id: 'call_1',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4',
        inputTokens: 200,
        outputTokens: 100,
        taskType: 'classification',
      );
      meter.recordUsage(
        id: 'call_2',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        taskType: 'classification',
      );
      meter.recordUsage(
        id: 'other',
        feature: 'tutor',
        modelId: 'gpt-4',
        inputTokens: 999,
        outputTokens: 1,
        taskType: 'tutor',
      );

      final matched = meter.reattributeUsageTaskType(
        taskType: 'pdf_ingestion',
        ids: ['call_1', 'call_2'],
      );

      // Two physical entries, now under the prep category - nothing added.
      expect(matched, equals(450));
      expect(meter.getRecords(), hasLength(3));
      expect(meter.getTotalTokens(), equals(1450));
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['classification'], isNull);
      expect(byType['pdf_ingestion'], equals(450));
      expect(byType['tutor'], equals(1000));
      // The real input/output split of each entry is preserved.
      final moved = meter.getRecords().where((r) => r.taskType == 'pdf_ingestion');
      expect(moved.map((r) => r.inputTokens).reduce((a, b) => a + b), equals(300));
      expect(moved.map((r) => r.outputTokens).reduce((a, b) => a + b), equals(150));
    });

    test('reattributeUsageTaskType matches entries by attribution session', () {
      meter.recordUsage(
        id: 'a1',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        taskType: 'classification',
        sessionId: 'run_1',
      );
      meter.recordUsage(
        id: 'a2',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4',
        inputTokens: 20,
        outputTokens: 10,
        taskType: 'classification',
        sessionId: 'run_2',
      );

      final matched = meter.reattributeUsageTaskType(
        taskType: 'pdf_ingestion',
        sessionId: 'run_1',
      );

      expect(matched, equals(150));
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['pdf_ingestion'], equals(150));
      expect(byType['classification'], equals(30));
    });

    test('reattributeUsageTaskType keeps more specific prep-category entries', () {
      meter.recordUsage(
        id: 'a1',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        taskType: 'lesson_prep',
      );
      meter.recordUsage(
        id: 'a2',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4',
        inputTokens: 40,
        outputTokens: 10,
        taskType: 'classification',
      );

      final matched = meter.reattributeUsageTaskType(
        taskType: 'pdf_ingestion',
        ids: ['a1', 'a2'],
        keepTaskTypes: {'lesson_prep'},
      );

      // Both entries count as metered, but only the non-prep one moves.
      expect(matched, equals(200));
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['lesson_prep'], equals(150));
      expect(byType['pdf_ingestion'], equals(50));
      expect(byType['classification'], isNull);
    });

    test('reattributeUsageTaskType is a no-op when nothing matches', () {
      meter.recordUsage(
        id: 'a1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        taskType: 'tutor',
      );
      var notified = 0;
      meter.addListener(() => notified++);

      final matched = meter.reattributeUsageTaskType(
        taskType: 'pdf_ingestion',
        ids: ['missing'],
      );

      expect(matched, equals(0));
      expect(notified, equals(0));
      expect(meter.getTotalTokensPerTaskType()['tutor'], equals(15));

    });

    group('per-model cost (#393)', () {
      tearDown(TokenPricingConfig.clearModelPricing);

      test('equal tokens on cheap and expensive models cost differently', () {
        TokenPricingConfig.registerModelPricing(
          'cheap-test-model',
          (_) => const TokenPricingConfig(
            inputCostPerToken: 0.0000005,
            outputCostPerToken: 0.0000005,
            cachedInputCostPerToken: 0,
          ),
        );
        TokenPricingConfig.registerModelPricing(
          'pricey-test-model',
          (_) => const TokenPricingConfig(
            inputCostPerToken: 0.00003,
            outputCostPerToken: 0.00006,
            cachedInputCostPerToken: 0,
          ),
        );

        final cheap = meter.recordUsage(
            id: 'c1', feature: 'chat', modelId: 'cheap-test-model',
            inputTokens: 1000, outputTokens: 1000);
        final pricey = meter.recordUsage(
            id: 'p1', feature: 'chat', modelId: 'pricey-test-model',
            inputTokens: 1000, outputTokens: 1000);

        expect(pricey.cost, greaterThan(cheap.cost));
        expect(cheap.cost, closeTo(0.001, 1e-12));
        expect(pricey.cost, closeTo(0.09, 1e-12));
      });

      test('unknown models fall back to the documented default rate', () {
        expect(
          TokenPricingConfig.pricingFor('never-registered-model', DateTime.now()),
          isNull,
        );

        final record = meter.recordUsage(
            id: 'u1', feature: 'chat', modelId: 'never-registered-model',
            inputTokens: 1000000, outputTokens: 500000);

        // Default: $6.00/1M input + $2.40/1M output.
        expect(record.cost, closeTo(7.20, 1e-9));
      });
    });

    group('aggregates survive eviction (#394)', () {
      test('lifetime aggregates restore from the box across re-init', () async {
        // Reset the box first: bulk tests earlier in this file leave
        // background saves in flight, and closing the box turns those
        // stale writes into no-ops so the seeded state below is exact.
        await Hive.box(HiveBoxNames.llmUsageRecords).close();
        await Hive.deleteBoxFromDisk(HiveBoxNames.llmUsageRecords);
        await Hive.openBox(HiveBoxNames.llmUsageRecords);
        final seeded = LlmUsageMeter();
        await seeded.init();
        seeded.recordUsage(id: 'r1', feature: 'prep', modelId: 'gpt-4', inputTokens: 3, outputTokens: 1, taskType: 'pdf_ingestion');
        await seeded.persistenceComplete;
        // Simulate a box that already evicted raw records: the lifetime entry
        // carries bigger totals than the surviving raw records.
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        await box.put(LlmUsageMeter.lifetimeAggregatesKey, {
          'tokens': {'pdf_ingestion': 4020},
          'cost': {'pdf_ingestion': 0.05},
        });

        final reloaded = LlmUsageMeter();
        await reloaded.init();

        expect(reloaded.getTotalTokensPerTaskType()['pdf_ingestion'], equals(4020));
        expect(reloaded.getTotalCostPerTaskType()['pdf_ingestion'], closeTo(0.05, 1e-12));
        // The reserved entries are bookkeeping, not usage records.
        expect(reloaded.getRecords(), hasLength(1));
      });

      test('clear resets aggregates as well as raw records', () async {
        meter.recordUsage(id: 'c1', feature: 'prep', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50, taskType: 'embeddings');
        await meter.persistenceComplete;
        meter.clear();
        await meter.persistenceComplete;

        expect(meter.getTotalTokensPerTaskType(), isEmpty);
        expect(meter.getTotalCostPerTaskType(), isEmpty);
        expect(meter.getTotalTokensPerTaskTypeSince(DateTime(1970)), isEmpty);

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(reloaded.getTotalTokensPerTaskType(), isEmpty);
        expect(reloaded.getTotalTokensPerTaskTypeSince(DateTime(1970)), isEmpty);
      });

      test('per-category totals keep evicted spend in memory', () {
        for (var i = 0; i < 1005; i++) {
          meter.recordUsage(id: 'evict-$i', feature: 'prep', modelId: 'gpt-4', inputTokens: 1, outputTokens: 1, taskType: 'lesson_prep');
        }

        expect(meter.getRecords().length, lessThanOrEqualTo(1000));
        expect(meter.getTotalTokensPerTaskType()['lesson_prep'], equals(1005 * 2));
      });

      test('rolling-window totals keep evicted spend inside the window', () {
        final now = DateTime.now();
        for (var i = 0; i < 1005; i++) {
          meter.recordUsage(
            id: 'window-$i',
            feature: 'prep',
            modelId: 'gpt-4',
            inputTokens: 1,
            outputTokens: 1,
            taskType: 'lesson_prep',
            timestamp: now,
          );
        }

        expect(meter.getRecords().length, lessThanOrEqualTo(1000));
        // The 5 evicted records still count inside the rolling window.
        expect(
          meter.getTotalTokensPerTaskTypeSince(now.subtract(const Duration(hours: 1)))['lesson_prep'],
          equals(1005 * 2),
        );
        // ...but not once the window has moved past their bucket.
        expect(
          meter.getTotalTokensPerTaskTypeSince(now.add(const Duration(hours: 2))),
          isEmpty,
        );
      });

      // #1673: the overall and per-feature totals used to fold the raw
      // records, so eviction shrank them. They now read the lifetime
      // aggregates, like the per-task-type totals.
      test('per-feature and overall totals keep evicted spend', () {
        final localMeter = LlmUsageMeter();
        final t0 = DateTime(2026, 1, 8, 12);
        for (var i = 0; i < 1005; i++) {
          localMeter.recordUsage(
            id: 'r$i',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 1,
            outputTokens: 1,
            taskType: 'embeddings',
            timestamp: t0.add(Duration(seconds: i)),
          );
        }
        expect(localMeter.getRecords().length, lessThanOrEqualTo(1000));
        expect(localMeter.getTotalTokens(), 2010);
        expect(localMeter.getTotalCost(), greaterThan(0));
        expect(localMeter.getTotalTokensPerFeature()['chat'], 2010);
        expect(localMeter.getTotalCostPerFeature()['chat'], greaterThan(0));
        expect(
          localMeter.getTotalTokensPerTaskTypeSince(t0)['embeddings'],
          2010,
        );
      });

      test('lifetime aggregates survive a reload after eviction', () async {
        // Relative to wall-clock now: loading prunes window buckets older
        // than the retention horizon from the real current time.
        final t0 = DateTime.now();
        meter.recordUsage(
          id: 'old',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 100,
          outputTokens: 50,
          taskType: 'embeddings',
          timestamp: t0.subtract(const Duration(days: 30)),
        );
        meter.recordUsage(
          id: 'fresh',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 10,
          outputTokens: 5,
          taskType: 'embeddings',
          timestamp: t0,
        );
        await meter.persistenceComplete;

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        // Lifetime totals still know the old spend even though its window
        // bucket has been pruned; the rolling window only counts fresh.
        expect(reloaded.getTotalTokensPerTaskType()['embeddings'], 165);
        expect(reloaded.getTotalTokens(), 165);
        expect(reloaded.getTotalTokensPerFeature()['chat'], 165);
        expect(
          reloaded.getTotalTokensPerTaskTypeSince(
            t0.subtract(const Duration(days: 7)),
          )['embeddings'],
          15,
        );
      });

      test('rebuilds aggregates when a legacy box has no aggregate entry',
          () async {
        await Hive.box(HiveBoxNames.llmUsageRecords).close();
        await Hive.deleteBoxFromDisk(HiveBoxNames.llmUsageRecords);
        await Hive.openBox(HiveBoxNames.llmUsageRecords);
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        await box.put(
          'legacy',
          LlmUsageRecord(
            id: 'legacy',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 10,
            outputTokens: 5,
            cost: 0.001,
            timestamp: DateTime(2026, 1, 1),
            taskType: 'embeddings',
          ).toJson(),
        );

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(reloaded.getTotalTokensPerTaskType()['embeddings'], 15);
        expect(reloaded.getTotalTokens(), 15);
        expect(reloaded.getTotalTokensPerFeature()['chat'], 15);
      });

      test('reattributing an entry moves its aggregate too', () {
        meter.recordUsage(id: 'a1', feature: 'pdf_ingestion', modelId: 'gpt-4', inputTokens: 100, outputTokens: 50, taskType: 'classification');

        meter.reattributeUsageTaskType(taskType: 'pdf_ingestion', ids: ['a1']);

        expect(meter.getTotalTokensPerTaskType()['classification'], isNull);
        expect(meter.getTotalTokensPerTaskType()['pdf_ingestion'], equals(150));
        expect(
          meter.getTotalTokensPerTaskTypeSince(DateTime.now().subtract(const Duration(minutes: 1)))['pdf_ingestion'],
          equals(150),
        );
      });
    });
  });
}

