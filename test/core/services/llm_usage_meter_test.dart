import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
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
      expect(restored.cost, original.cost);
      expect(restored.timestamp.isAtSameMomentAs(original.timestamp), isTrue);
      expect(restored.success, original.success);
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

    // Issue #2215: persisted timestamps must carry an explicit zone so a
    // reload after a DST change or travel keeps the same instant.
    test('toJson persists the timestamp in UTC with an explicit marker', () {
      final local = DateTime(2026, 5, 19, 13, 45);
      final record = LlmUsageRecord(
        id: 'tz-1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 1,
        outputTokens: 1,
        cost: 0.0,
        timestamp: local,
      );
      final json = record.toJson();
      expect(json['timestamp'], endsWith('Z'));
      final restored = LlmUsageRecord.fromJson(json);
      expect(restored.timestamp.isUtc, isTrue);
      expect(restored.timestamp.isAtSameMomentAs(local), isTrue);
    });

    test(
      'a record written in one timezone loads as the same instant in another',
      () {
        // The persisted string carries its offset, so the instant does not
        // depend on the timezone of the device that parses it.
        final json = <String, dynamic>{
          'id': 'tz-2',
          'feature': 'chat',
          'modelId': 'gpt-4',
          'inputTokens': 1,
          'outputTokens': 1,
          'cost': 0.0,
          'timestamp': '2026-05-19T13:45:00.000+02:00',
        };
        final restored = LlmUsageRecord.fromJson(json);
        expect(
          restored.timestamp.isAtSameMomentAs(
            DateTime.utc(2026, 5, 19, 11, 45),
          ),
          isTrue,
        );
      },
    );

    test('legacy offsetless timestamps are read as local exactly once', () {
      final json = <String, dynamic>{
        'id': 'tz-legacy',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'inputTokens': 1,
        'outputTokens': 1,
        'cost': 0.0,
        'timestamp': '2026-05-19T13:45:00.000',
      };
      final restored = LlmUsageRecord.fromJson(json);
      expect(restored.timestamp.isUtc, isFalse);
      expect(restored.timestamp, equals(DateTime(2026, 5, 19, 13, 45)));
      // Re-saving migrates the record to an explicit UTC marker.
      expect(restored.toJson()['timestamp'], endsWith('Z'));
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

    // Drain fire-and-forget saves before the next test clears the shared box:
    // a late full rewrite would otherwise repopulate it and leak records into
    // the next test.
    tearDown(() => meter.persistenceComplete);

    test('starts empty', () {
      expect(meter.getTotalCost(), equals(0.0));
      expect(meter.getTotalTokens(), equals(0));
      expect(meter.getRecords(), isEmpty);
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
      double costAt(DateTime time) => meter
          .recordUsage(
            id: time.toIso8601String(),
            feature: 'pdf_ingestion',
            modelId: 'jev-1.16.0',
            inputTokens: 1000000,
            outputTokens: 12000,
            timestamp: time,
          )
          .cost;
      expect(
        costAt(DateTime.utc(2026, 12, 31, 23, 59, 59)),
        closeTo(.021, 1e-10),
      );
      expect(costAt(DateTime.utc(2027)), closeTo(.042, 1e-10));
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

    test(
      'rapid successive recordUsage calls all persist for the next session',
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
      },
    );

    test(
      'reload returns newest-first when ids sort out of timestamp order (#1935)',
      () async {
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        // Hive iterates keys lexicographically: 'task_10' loads before
        // 'task_9', although task_10 was created later and is the newer spend.
        final older = LlmUsageRecord(
          id: 'task_9',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 10,
          outputTokens: 1,
          cost: 0.0,
          timestamp: DateTime(2026, 1, 1, 10),
        );
        final newer = LlmUsageRecord(
          id: 'task_10',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 20,
          outputTokens: 2,
          cost: 0.0,
          timestamp: DateTime(2026, 1, 1, 11),
        );
        await box.put(older.id, older.toJson());
        await box.put(newer.id, newer.toJson());

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(reloaded.getRecords().map((r) => r.id).toList(), [
          'task_10',
          'task_9',
        ]);
      },
    );

    test(
      'a burst of recordUsage calls coalesces into O(N) box puts (#1980)',
      () async {
        final box = _RecordingBox();
        final burstMeter = LlmUsageMeter(box: box);
        await burstMeter.init();
        const count = 100;
        for (var i = 0; i < count; i++) {
          burstMeter.recordUsage(
            id: 'burst-$i',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 1,
            outputTokens: 1,
          );
        }
        await burstMeter.persistenceComplete;

        // At most one running + one pending full rewrite: <= 2 * (count + 1)
        // puts (one aggregates entry per rewrite), versus ~count^2/2 for a
        // save per record.
        expect(box.putCount, lessThanOrEqualTo(2 * (count + 1)));
        expect(box.clearCount, lessThanOrEqualTo(2));
        expect(
          box.store.keys
              .whereType<String>()
              .where((k) => k != LlmUsageMeter.aggregatesBoxKey)
              .toSet(),
          {for (var i = 0; i < count; i++) 'burst-$i'},
        );

        final reloaded = LlmUsageMeter(box: box);
        await reloaded.init();
        expect(reloaded.getRecords(), hasLength(count));
        expect(reloaded.getTotalTokens(), count * 2);
      },
    );

    // #2282: a record made while init is in flight (provider handed
    // the instance out early) must survive the box load — merge, not
    // clear — and must persist for reload.
    test(
      'record made before init completes survives load and persists',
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
          // Inside the raw retention horizon: older raw records are pruned
          // at load (#2422), and #2282 is about the raw merge.
          timestamp: DateTime.now().subtract(const Duration(days: 1)),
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

        expect(
          pending.getRecords().map((r) => r.id),
          containsAll(['seed-1', 'window-1']),
        );

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(
          reloaded.getRecords().map((r) => r.id),
          containsAll(['seed-1', 'window-1']),
        );
      },
    );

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

    test('recordUsage calculates dollar-scale cost for a million tokens', () {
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

    test('getRecords returns most recent first', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      final records = meter.getRecords();
      expect(records.first.id, equals('r2'));
      expect(records.last.id, equals('r1'));
    });

    test('getRecords filters by feature', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'embedding',
        modelId: 'ada',
        inputTokens: 20,
        outputTokens: 0,
      );
      meter.recordUsage(
        id: 'r3',
        feature: 'chat',
        modelId: 'gpt-3',
        inputTokens: 5,
        outputTokens: 3,
      );

      final chatRecords = meter.getRecords(feature: 'chat');
      expect(chatRecords, hasLength(2));
      expect(chatRecords.every((r) => r.feature == 'chat'), isTrue);
    });

    test('getRecords respects limit', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      meter.recordUsage(
        id: 'r3',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );

      expect(meter.getRecords(limit: 2), hasLength(2));
    });

    test('getRecords with limit larger than total returns all', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      expect(meter.getRecords(limit: 10), hasLength(1));
    });

    test('getTotalTokensPerFeature aggregates correctly', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'embedding',
        modelId: 'ada',
        inputTokens: 30,
        outputTokens: 0,
      );
      meter.recordUsage(
        id: 'r3',
        feature: 'chat',
        modelId: 'gpt-3',
        inputTokens: 10,
        outputTokens: 10,
      );

      final totals = meter.getTotalTokensPerFeature();
      expect(totals['chat'], equals(170));
      expect(totals['embedding'], equals(30));
    });

    test('getTotalCostPerFeature aggregates correctly', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'embedding',
        modelId: 'ada',
        inputTokens: 30,
        outputTokens: 0,
      );

      final costs = meter.getTotalCostPerFeature();
      expect(costs.containsKey('chat'), isTrue);
      expect(costs.containsKey('embedding'), isTrue);
    });

    test(
      'getTotalTokensPerTaskType classifies feature-derived types as tutor/mentor/summarization',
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
          taskType: LlmTaskType.fromFeature(
            'conversation_memory_compression',
          )?.name,
        );

        final byType = meter.getTotalTokensPerTaskType();
        expect(byType['tutor'], equals(150)); // 100 + 50
        expect(byType['mentor'], equals(280)); // 200 + 80
        expect(byType['summarization'], equals(50)); // 10 + 40
        // No live turn should be hidden under the 'unknown' bucket.
        expect(byType.containsKey('unknown'), isFalse);
        expect(meter.getTotalTokens(), equals(480));
      },
    );

    test(
      "'unknown' catch-all never hides classifiable ingestion work (syllabus extraction)",
      () {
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
      },
    );

    test(
      "'unknown' catch-all never hides planner-advisor plan-generation tokens",
      () {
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
          taskType: LlmTaskType.fromFeature(
            'planner_advisor_plan_generation',
          )?.name,
        );

        final byType = meter.getTotalTokensPerTaskType();
        expect(byType['mentor'], equals(420)); // 300 + 120
        expect(
          byType.containsKey('unknown'),
          isFalse,
          reason:
              'planner-advisor tokens must not fall into the unknown catch-all',
        );
        expect(meter.getTotalTokens(), equals(420));
      },
    );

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
      expect(
        byType.containsKey('unknown'),
        isFalse,
        reason: 'pdf_ingestion must not fall into the unknown catch-all',
      );
      expect(
        byType['pdf_ingestion'],
        isNull,
        reason: 'taskType is derived from feature, not stored as pdf_ingestion',
      );
    });

    // Issue #893: rolling prep-budget window aggregates.
    test(
      'getTotalTokensPerTaskTypeSince excludes records older than the cutoff',
      () {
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

        expect(
          meter.getTotalTokensPerTaskTypeSince(cutoff)['embeddings'],
          6000,
        );
        // All-time aggregate is unchanged and still sees the old record.
        expect(meter.getTotalTokensPerTaskType()['embeddings'], 16000);
      },
    );

    test(
      'getTotalCostPerTaskTypeSince excludes records older than the cutoff',
      () {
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
        expect(
          windowed['pdf_ingestion']! * 2,
          closeTo(allTime['pdf_ingestion']!, 1e-9),
        );
      },
    );

    test('getTotalCost sums all records', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 50,
        outputTokens: 25,
      );

      final expected =
          meter.getRecords().fold<double>(0, (sum, record) => sum + record.cost);
      expect(meter.getRecords(), hasLength(2));
      expect(expected, greaterThan(0));
      expect(meter.getTotalCost(), closeTo(expected, 1e-12));
      expect(meter.getTotalCostPerFeature()['chat'], closeTo(expected, 1e-12));
    });

    test('getTotalTokens sums all records', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 50,
        outputTokens: 25,
      );
      expect(meter.getTotalTokens(), equals(225));
    });

    test('recordUsage and clear notify listeners (#992)', () {
      var notifications = 0;
      void listener() => notifications++;
      meter.addListener(listener);
      addTearDown(() => meter.removeListener(listener));

      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
      );
      expect(notifications, 1);
      expect(meter.getTotalTokens(), 150);

      meter.recordUsage(
        id: 'r2',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      expect(notifications, 2);
      expect(meter.getTotalTokens(), 165);

      meter.clear();
      expect(notifications, 3);
      expect(meter.getTotalTokens(), 0);
    });

    test('clear removes all records', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      meter.clear();
      expect(meter.getRecords(), isEmpty);
      expect(meter.getTotalCost(), equals(0.0));
      expect(meter.getTotalTokens(), equals(0));
    });

    test(
      'clear persists to the box so records stay cleared after re-init',
      () async {
        meter.recordUsage(
          id: 'r1',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 10,
          outputTokens: 5,
        );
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
      },
    );

    test(
      'skips a corrupt persisted entry and keeps the good records (#2145)',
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
      },
    );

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
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      expect(meter.getRecords(limit: 0), isEmpty);
    });

    test('getRecords treats a negative limit as no limit (#2216)', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );
      meter.recordUsage(
        id: 'r3',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
      );

      // `-1` is the common "unlimited" sentinel and must not reach
      // Iterable.take, which asserts a non-negative count.
      expect(meter.getRecords(limit: -1), hasLength(3));
      expect(meter.getRecords(limit: 1), hasLength(1));
      expect(meter.getRecords(limit: 0), isEmpty);
    });

    test(
      'never evicts in-window records at the old 1000-record cap (#2422)',
      () {
        // The old count cap dropped spend still inside the prep-budget window,
        // silently raising the caps. Records inside the retention horizon are
        // all kept; only records older than it are folded into aggregates.
        for (int i = 0; i < 1005; i++) {
          meter.recordUsage(
            id: 'r$i',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 1,
            outputTokens: 1,
          );
        }
        expect(meter.getRecords().length, 1005);
        expect(meter.getTotalTokens(), 2010);
      },
    );

    test(
      'reload returns newest-first for out-of-order ids and keeps in-window records (#1935)',
      () async {
        final box = _RecordingBox();
        // Ids descend while timestamps ascend, so Hive's lexicographic key order
        // is newest-first: only restoring the timestamp order makes the reload
        // newest-first.
        final base = DateTime.now().subtract(const Duration(hours: 3));
        final seeded = <String, LlmUsageRecord>{};
        for (var i = 0; i < 1000; i++) {
          final id = 'task_${999 - i}';
          seeded[id] = LlmUsageRecord(
            id: id,
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 1,
            outputTokens: 1,
            cost: 0.0,
            timestamp: base.add(Duration(seconds: i)),
          );
        }
        final boxOrder = seeded.keys.toList()..sort();
        for (final id in boxOrder) {
          box.store[id] = seeded[id]!.toJson();
        }

        final reloaded = LlmUsageMeter(box: box);
        await reloaded.init();
        // No count cap any more: everything inside the retention horizon stays,
        // ordered by timestamp rather than by Hive's key order.
        expect(reloaded.getRecords(), hasLength(1000));
        expect(reloaded.getRecords().first.id, 'task_0');
        expect(reloaded.getRecords().last.id, 'task_999');

        reloaded.recordUsage(
          id: 'fresh',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 1,
          outputTokens: 1,
        );
        final ids = reloaded.getRecords().map((r) => r.id).toList();
        expect(ids.first, 'fresh');
        expect(ids, contains('task_0'));
        expect(ids, contains('task_999'));
        expect(ids, hasLength(1001));
      },
    );

    test(
      'duplicate ids replace instead of double-counting and survive reload (#2217)',
      () async {
        meter.recordUsage(
          id: 'dup',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 100,
          outputTokens: 50,
        );
        meter.recordUsage(
          id: 'dup',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 10,
          outputTokens: 5,
        );

        expect(meter.getRecords(), hasLength(1));
        expect(meter.getTotalTokens(), 15);
        await meter.persistenceComplete;

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(reloaded.getRecords(), hasLength(1));
        expect(reloaded.getTotalTokens(), meter.getTotalTokens());
      },
    );

    test(
      'duplicate id replacement subtracts only its own bucket share (#2217)',
      () {
        meter.recordUsage(
          id: 'keep',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 10,
          outputTokens: 0,
        );
        meter.recordUsage(
          id: 'dup',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 100,
          outputTokens: 0,
        );
        expect(meter.getTotalTokens(), 110);

        // The day bucket still holds 'keep', so replacing 'dup' must leave a
        // positive remainder instead of deleting the whole bucket.
        meter.recordUsage(
          id: 'dup',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 5,
          outputTokens: 0,
        );

        expect(meter.getRecords(), hasLength(2));
        expect(meter.getTotalTokens(), 15);
        expect(meter.getTotalTokensPerFeature()['chat'], 15);
      },
    );

    test(
      'an out-of-order older record is inserted before newer ones (#1935)',
      () {
        meter.recordUsage(
          id: 'newer',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 1,
          outputTokens: 0,
          timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
        );
        meter.recordUsage(
          id: 'older',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 1,
          outputTokens: 0,
          timestamp: DateTime.now().subtract(const Duration(hours: 1)),
        );

        final ids = meter.getRecords().map((r) => r.id).toList();
        expect(ids, ['newer', 'older'], reason: 'newest first');
      },
    );

    test(
      'a throwing aggregates payload is caught and rebuilt from raw records',
      () async {
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        final good = LlmUsageRecord(
          id: 'good-2',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 10,
          outputTokens: 5,
          cost: 0.0,
          timestamp: DateTime.now(),
        );
        await box.put(good.id, good.toJson());
        await box.put(LlmUsageMeter.aggregatesBoxKey, <String, dynamic>{
          'version': 1,
          'buckets': <String, dynamic>{
            '1': <String, dynamic>{
              'tokensByTaskType': <String, dynamic>{'tutor': 'not-a-number'},
            },
          },
        });

        final reloaded = LlmUsageMeter();
        await reloaded.init();

        // The corrupt aggregates are discarded and the totals fall back to the
        // surviving raw records instead of aborting the restore.
        expect(reloaded.getTotalTokens(), 15);
      },
    );

    test(
      'windowed queries fall back to day aggregates when raw records are gone',
      () async {
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        final now = DateTime.now().toUtc();
        final today =
            DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/
            Duration.millisecondsPerDay;
        final oldDay = today - 30;
        await box.put(LlmUsageMeter.aggregatesBoxKey, <String, dynamic>{
          'version': 1,
          'buckets': <String, dynamic>{
            '$oldDay': <String, dynamic>{
              'tokensByTaskType': <String, dynamic>{'tutor': 100},
              'costByTaskType': <String, dynamic>{'tutor': 1.0},
              'tokensByFeature': <String, dynamic>{'chat': 100},
              'costByFeature': <String, dynamic>{'chat': 1.0},
            },
            '$today': <String, dynamic>{
              'tokensByTaskType': <String, dynamic>{'tutor': 7},
              'costByTaskType': <String, dynamic>{'tutor': 0.5},
              'tokensByFeature': <String, dynamic>{'chat': 7},
              'costByFeature': <String, dynamic>{'chat': 0.5},
            },
          },
        });

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(reloaded.getRecords(), isEmpty);

        final since = now.subtract(const Duration(days: 1));
        // The old day is excluded (day granularity), today's bucket is summed.
        expect(reloaded.getTotalTokensPerTaskTypeSince(since)['tutor'], 7);
        expect(
          reloaded.getTotalCostPerTaskTypeSince(since)['tutor'],
          closeTo(0.5, 1e-9),
        );
        // All-time totals still include both days.
        expect(reloaded.getTotalTokensPerTaskType()['tutor'], 107);
      },
    );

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
      meter.recordUsage(
        id: 'a1',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        sessionId: 'sess_001',
      );
      meter.recordUsage(
        id: 'a2',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 200,
        outputTokens: 80,
        sessionId: 'sess_002',
      );
      meter.recordUsage(
        id: 'a3',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 50,
        outputTokens: 20,
        sessionId: 'sess_001',
      );

      final sess001Records = meter.getRecords(sessionId: 'sess_001');
      expect(sess001Records, hasLength(2));
      expect(sess001Records.every((r) => r.sessionId == 'sess_001'), isTrue);

      final sess002Records = meter.getRecords(sessionId: 'sess_002');
      expect(sess002Records, hasLength(1));
    });

    test('getRecords with non-existent sessionId returns empty', () {
      meter.recordUsage(
        id: 'a1',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        sessionId: 'sess_001',
      );

      final result = meter.getRecords(sessionId: 'sess_nonexistent');
      expect(result, isEmpty);
    });

    test('getRecordsBySession returns only records matching the session', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 100,
        outputTokens: 50,
        sessionId: 'sess_newton_001',
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 200,
        outputTokens: 80,
        sessionId: 'sess_other',
      );
      meter.recordUsage(
        id: 'r3',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 50,
        outputTokens: 20,
        sessionId: 'sess_newton_001',
      );

      final records = meter.getRecordsBySession('sess_newton_001');
      expect(records, hasLength(2));
      expect(records.every((r) => r.sessionId == 'sess_newton_001'), isTrue);
      // Most recent first
      expect(records.first.id, equals('r3'));
      expect(records.last.id, equals('r1'));
    });

    test('getRecordsBySession returns empty for non-existent session', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'chat',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        sessionId: 'sess_001',
      );
      expect(meter.getRecordsBySession('sess_nonexistent'), isEmpty);
    });

    test('getRecords returns most recent first within a session filter', () {
      meter.recordUsage(
        id: 'r1',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        sessionId: 'sess_001',
      );
      meter.recordUsage(
        id: 'r2',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        sessionId: 'sess_001',
      );
      meter.recordUsage(
        id: 'r3',
        feature: 'teaching',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        sessionId: 'sess_002',
      );

      final filtered = meter.getRecords(sessionId: 'sess_001');
      expect(filtered.first.id, equals('r2'));
      expect(filtered.last.id, equals('r1'));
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
        final moved = meter.getRecords().where(
          (r) => r.taskType == 'pdf_ingestion',
        );
        expect(
          moved.map((r) => r.inputTokens).reduce((a, b) => a + b),
          equals(300),
        );
        expect(
          moved.map((r) => r.outputTokens).reduce((a, b) => a + b),
          equals(150),
        );
      },
    );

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

    test(
      'reattributeUsageTaskType keeps more specific prep-category entries',
      () {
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
      },
    );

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
  });

  group('LlmUsageMeter retention and aggregates (#2422)', () {
    late LlmUsageMeter meter;
    final now = DateTime(2026, 12, 17, 12);

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmUsageRecords);
      await Hive.box(HiveBoxNames.llmUsageRecords).clear();
      meter = LlmUsageMeter();
      await meter.init();
    });

    // Drain fire-and-forget saves before the next test clears the shared box.
    tearDown(() => meter.persistenceComplete);

    test(
      'windowed spend and prep caps are unchanged after >1000 in-window records',
      () {
        final windowStart = now.subtract(const Duration(days: 7));
        for (var i = 0; i < 1001; i++) {
          meter.recordUsage(
            id: 'w$i',
            feature: 'prep',
            modelId: 'gpt-4',
            inputTokens: 10,
            outputTokens: 5,
            taskType: 'lesson_prep',
            timestamp: now,
          );
        }

        // Every record is inside the rolling window: none may be evicted.
        expect(
          meter.getTotalTokensPerTaskTypeSince(windowStart)['lesson_prep'],
          1001 * 15,
        );
        final budget = PrepBudgetService(
          meter: meter,
          budget: PrepBudget.defaults,
          now: () => now,
        );
        final lessonCap = PrepBudget.defaults.caps[PrepCategory.lessonPrep]!;
        expect(budget.remainingFor(PrepCategory.lessonPrep), lessonCap - 15015);
        expect(
          budget.canSpend(PrepCategory.lessonPrep, lessonCap - 15015),
          isTrue,
        );
        expect(
          budget.canSpend(PrepCategory.lessonPrep, lessonCap - 15015 + 1),
          isFalse,
        );
      },
    );

    test(
      'records older than retention are pruned but their spend stays in totals',
      () {
        meter.recordUsage(
          id: 'old',
          feature: 'prep',
          modelId: 'gpt-4',
          inputTokens: 1000,
          outputTokens: 0,
          taskType: 'pdf_ingestion',
          timestamp: now.subtract(const Duration(days: 30)),
        );
        meter.recordUsage(
          id: 'new',
          feature: 'tutor',
          modelId: 'gpt-4',
          inputTokens: 10,
          outputTokens: 5,
          taskType: 'teaching',
          timestamp: now,
        );

        // Raw history only keeps the record inside the retention horizon…
        expect(meter.getRecords().map((r) => r.id), ['new']);
        // …but the evicted spend stays in the lifetime aggregates.
        expect(meter.getTotalTokens(), 1015);
        expect(meter.getTotalTokensPerTaskType()['pdf_ingestion'], 1000);
        expect(meter.getTotalTokensPerFeature()['prep'], 1000);
        // The rolling window only sees in-window spend.
        expect(
          meter.getTotalTokensPerTaskTypeSince(
            now.subtract(const Duration(days: 7)),
          )['pdf_ingestion'],
          isNull,
        );
      },
    );

    test('aggregates survive re-init after raw records were pruned', () async {
      meter.recordUsage(
        id: 'old',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 1000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
        timestamp: now.subtract(const Duration(days: 30)),
      );
      meter.recordUsage(
        id: 'new',
        feature: 'tutor',
        modelId: 'gpt-4',
        inputTokens: 10,
        outputTokens: 5,
        taskType: 'teaching',
        timestamp: now,
      );
      await meter.persistenceComplete;

      final reloaded = LlmUsageMeter();
      await reloaded.init();
      expect(reloaded.getRecords().map((r) => r.id), ['new']);
      expect(reloaded.getTotalTokens(), 1015);
      expect(reloaded.getTotalTokensPerTaskType()['pdf_ingestion'], 1000);
      expect(reloaded.getTotalTokensPerFeature()['prep'], 1000);
    });

    test(
      'a legacy box without aggregates rebuilds totals from raw records',
      () async {
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        final legacy = LlmUsageRecord(
          id: 'legacy',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 100,
          outputTokens: 50,
          cost: 0.5,
          timestamp: now,
          taskType: 'tutor',
        );
        await box.put(legacy.id, legacy.toJson());

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(reloaded.getTotalTokens(), 150);
        expect(reloaded.getTotalCost(), 0.5);
        expect(reloaded.getTotalTokensPerTaskType()['tutor'], 150);
      },
    );

    test(
      'a corrupt aggregates entry is ignored and rebuilt from raw records',
      () async {
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        await box.put(LlmUsageMeter.aggregatesBoxKey, {'buckets': 'not-a-map'});
        final legacy = LlmUsageRecord(
          id: 'legacy',
          feature: 'chat',
          modelId: 'gpt-4',
          inputTokens: 100,
          outputTokens: 50,
          cost: 0.5,
          timestamp: now,
        );
        await box.put(legacy.id, legacy.toJson());

        final reloaded = LlmUsageMeter();
        await reloaded.init();
        expect(reloaded.getTotalTokens(), 150);
        expect(reloaded.getTotalCost(), 0.5);
      },
    );
  });

  group('LlmUsageMeter save snapshot (#2423)', () {
    late LlmUsageMeter meter;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmUsageRecords);
      await Hive.box(HiveBoxNames.llmUsageRecords).clear();
      meter = LlmUsageMeter();
      await meter.init();
    });

    // Drain fire-and-forget saves before the next test clears the shared box.
    tearDown(() => meter.persistenceComplete);

    test(
      'a record added during a save cannot abort or truncate the box',
      () async {
        final box = Hive.box(HiveBoxNames.llmUsageRecords);
        final logs = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() => debugPrint = originalDebugPrint);

        for (var i = 0; i < 60; i++) {
          meter.recordUsage(
            id: 'seed-$i',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 1,
            outputTokens: 1,
          );
        }

        var mutated = false;
        final subscription = box.watch().listen((_) {
          // Wait until the save is inside its record loop (the aggregates
          // entry is written first): mutating between puts is the race.
          if (mutated || box.length < 5) return;
          mutated = true;
          // Mutates the live list while the save is iterating it.
          meter.recordUsage(
            id: 'late',
            feature: 'chat',
            modelId: 'gpt-4',
            inputTokens: 1,
            outputTokens: 1,
          );
        });

        await meter.persistenceComplete;
        // The mid-save mutation queued another save after the one we waited
        // on; drain it too.
        await meter.persistenceComplete;
        await subscription.cancel();

        expect(
          mutated,
          isTrue,
          reason: 'the mutation must land while a save is in flight',
        );
        // Pre-fix the in-flight save threw ConcurrentModificationError after
        // clearing the box (only the written prefix survived until the next
        // save). The save must never abort.
        expect(
          logs.where(
            (line) => line.contains('Failed to persist usage records'),
          ),
          isEmpty,
        );
        // Every record, including the one added mid-save, is persisted.
        expect(box.length, 61 + 1); // 61 records + the aggregates entry
      },
    );
  });

  group('LlmUsageMeter model pricing (#2424)', () {
    late LlmUsageMeter meter;

    setUp(() async {
      TokenPricingResolver.instance.reset();
      await Hive.openBox(HiveBoxNames.llmUsageRecords);
      await Hive.box(HiveBoxNames.llmUsageRecords).clear();
      meter = LlmUsageMeter();
      await meter.init();
    });

    tearDown(TokenPricingResolver.instance.reset);

    test('a local Ollama call costs nothing', () {
      final record = meter.recordUsage(
        id: 'local',
        feature: 'chat',
        modelId: 'llama3',
        inputTokens: 1000000,
        outputTokens: 500000,
        provider: 'Ollama',
      );
      expect(record.cost, 0);
    });

    test('two models with different known prices cost differently', () {
      TokenPricingResolver.instance.registerModel(
        'cheap',
        TokenPricingConfig.fromPerMillionTokens(inputPrice: 1, outputPrice: 2),
      );
      TokenPricingResolver.instance.registerModel(
        'pricey',
        TokenPricingConfig.fromPerMillionTokens(
          inputPrice: 10,
          outputPrice: 20,
        ),
      );

      final cheap = meter.recordUsage(
        id: 'cheap',
        feature: 'chat',
        modelId: 'cheap',
        inputTokens: 1000000,
        outputTokens: 1000000,
      );
      final pricey = meter.recordUsage(
        id: 'pricey',
        feature: 'chat',
        modelId: 'pricey',
        inputTokens: 1000000,
        outputTokens: 1000000,
      );

      expect(cheap.cost, closeTo(3, 1e-9));
      expect(pricey.cost, closeTo(30, 1e-9));
      expect(pricey.cost, greaterThan(cheap.cost));
    });

    test('an unknown model falls back to the global pricing config', () {
      final record = meter.recordUsage(
        id: 'unknown',
        feature: 'chat',
        modelId: 'never-heard-of-it',
        inputTokens: 1000000,
        outputTokens: 0,
      );
      expect(record.cost, closeTo(6.0, 1e-9));
    });

    test('a recorded cost stays stable when the model price changes', () {
      TokenPricingResolver.instance.registerModel(
        'm',
        TokenPricingConfig.fromPerMillionTokens(inputPrice: 1, outputPrice: 0),
      );
      final before = meter.recordUsage(
        id: 'before',
        feature: 'chat',
        modelId: 'm',
        inputTokens: 1000000,
        outputTokens: 0,
      );

      TokenPricingResolver.instance.registerModel(
        'm',
        TokenPricingConfig.fromPerMillionTokens(
          inputPrice: 100,
          outputPrice: 0,
        ),
      );
      final after = meter.recordUsage(
        id: 'after',
        feature: 'chat',
        modelId: 'm',
        inputTokens: 1000000,
        outputTokens: 0,
      );

      expect(before.cost, closeTo(1, 1e-9));
      expect(after.cost, closeTo(100, 1e-9));
    });
  });
}

/// Hand-written Hive box fake: counts writes so the save-coalescing test can
/// assert a burst stays linear, and keeps contents in memory so reloads can be
/// verified without touching real storage.
class _RecordingBox implements Box<dynamic> {
  final Map<dynamic, dynamic> store = {};
  int putCount = 0;
  int clearCount = 0;

  @override
  String get name => 'recording-box';

  @override
  bool get isOpen => true;

  @override
  String? get path => null;

  @override
  bool get lazy => false;

  @override
  Iterable<dynamic> get keys => store.keys;

  @override
  int get length => store.length;

  @override
  bool get isEmpty => store.isEmpty;

  @override
  bool get isNotEmpty => store.isNotEmpty;

  @override
  dynamic keyAt(int index) => store.keys.elementAt(index);

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream<BoxEvent>.empty();

  @override
  bool containsKey(dynamic key) => store.containsKey(key);

  @override
  Future<void> put(dynamic key, dynamic value) async {
    putCount++;
    store[key] = value;
  }

  @override
  Future<int> clear() async {
    clearCount++;
    final removed = store.length;
    store.clear();
    return removed;
  }

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      store[key] ?? defaultValue;

  @override
  dynamic getAt(int index) => store.values.elementAt(index);

  @override
  Iterable<dynamic> get values => store.values;

  @override
  Iterable<dynamic> valuesBetween({dynamic startKey, dynamic endKey}) =>
      const [];

  @override
  Map<dynamic, dynamic> toMap() => Map<dynamic, dynamic>.of(store);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
