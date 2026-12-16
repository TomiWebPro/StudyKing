import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/features/settings/data/models/llm_models.dart';
import 'package:studyking/features/settings/data/models/settings_model.dart';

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
      expect(restored.timestamp, original.timestamp);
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
  });

  group('LlmUsageMeter', () {
    late LlmUsageMeter meter;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmUsageRecords);
      await Hive.box(HiveBoxNames.llmUsageRecords).clear();
      meter = LlmUsageMeter();
      await meter.init();
      // Saves are fire-and-forget; drain them before the next test clears
      // the shared box so a late write can never repopulate it.
      addTearDown(() => meter.persistenceComplete);
    });

    test('starts empty', () {
      expect(meter.getTotalCost(), equals(0.0));
      expect(meter.getTotalTokens(), equals(0));
      expect(meter.getRecords(), isEmpty);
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

    // #1674: cost must follow the model that produced the tokens instead of
    // one global price table.
    test('prices each model from its registered ModelPrice', () {
      addTearDown(UsageRecord.clearModelPricing);
      UsageRecord.registerModelPricing(
        'cheap-model',
        const ModelPrice(
          modelId: 'cheap-model',
          inputPrice: 1,
          outputPrice: 3,
          cacheReadPrice: 0.1,
          contextWindow: 4096,
        ),
      );
      UsageRecord.registerModelPricing(
        'pricey-model',
        const ModelPrice(
          modelId: 'pricey-model',
          inputPrice: 10,
          outputPrice: 30,
          cacheReadPrice: 1,
          contextWindow: 4096,
        ),
      );

      final cheap = meter.recordUsage(
        id: 'cheap',
        feature: 'chat',
        modelId: 'cheap-model',
        inputTokens: 1000000,
        outputTokens: 1000000,
      );
      final pricey = meter.recordUsage(
        id: 'pricey',
        feature: 'chat',
        modelId: 'pricey-model',
        inputTokens: 1000000,
        outputTokens: 1000000,
      );

      expect(cheap.cost, closeTo(4, 1e-9)); // $1 input + $3 output
      expect(pricey.cost, closeTo(40, 1e-9)); // $10 input + $30 output
      expect(pricey.cost, greaterThan(cheap.cost));
    });

    test('unknown models fall back to the default pricing table', () {
      final record = meter.recordUsage(
        id: 'unknown',
        feature: 'chat',
        modelId: 'never-registered',
        inputTokens: 1000000,
        outputTokens: 0,
      );
      expect(record.cost, closeTo(6.0, 1e-9));
    });

    test('prices cached input tokens at the cached rate', () {
      addTearDown(UsageRecord.clearModelPricing);
      UsageRecord.registerModelPricing(
        'cached-model',
        const ModelPrice(
          modelId: 'cached-model',
          inputPrice: 6,
          outputPrice: 2.4,
          cacheReadPrice: 0.6,
          contextWindow: 4096,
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

      final total = meter.getTotalCost();
      expect(total, greaterThan(meter.getTotalCostPerFeature()['chat']! - total));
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

    // #1673/#2422: the old 1000-record count cap dropped in-window records
    // and let prep caps be exceeded. In-window records are now all retained;
    // only records older than the retention horizon are collapsed into the
    // persisted aggregates.
    test('keeps in-window records past 1000 so prep caps stay enforceable',
        () {
      // Unpersisted meter: the point is retention in memory, and 1005
      // full-box rewrites would only slow the test down.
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
      expect(localMeter.getRecords(), hasLength(1005));
      expect(
        localMeter.getTotalTokensPerTaskTypeSince(t0)['embeddings'],
        2010, // 1005 * (1 + 1)
      );
    });

    test('evicts raw records outside retention but keeps lifetime totals', () {
      final t0 = DateTime(2026, 1, 8, 12);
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

      final ids = meter.getRecords().map((r) => r.id);
      expect(ids, isNot(contains('old')));
      expect(ids, contains('fresh'));

      // Lifetime aggregates still know the evicted spend...
      expect(meter.getTotalTokensPerTaskType()['embeddings'], 165);
      expect(meter.getTotalTokens(), 165);
      expect(meter.getTotalCost(), greaterThan(0));
      // ...while the rolling window only counts the fresh spend.
      expect(
        meter.getTotalTokensPerTaskTypeSince(
          t0.subtract(const Duration(days: 7)),
        )['embeddings'],
        15,
      );
    });

    test('aggregates are persisted and survive a reload after eviction',
        () async {
      final t0 = DateTime(2026, 1, 8, 12);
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
      expect(reloaded.getRecords().map((r) => r.id), isNot(contains('old')));
      expect(reloaded.getTotalTokensPerTaskType()['embeddings'], 165);
      expect(reloaded.getTotalTokens(), 165);
    });

    test('rebuilds aggregates when a legacy box has no aggregate entry',
        () async {
      final box = Hive.box(HiveBoxNames.llmUsageRecords);
      await box.clear();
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
  });
}
