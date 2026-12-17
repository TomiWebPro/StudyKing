import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_usage_aggregation.dart';

LlmTask _child(
  String id, {
  required int tokens,
  required String? taskType,
  String sessionId = 'run-1',
  double cost = 0.001,
}) {
  return LlmTask(
    id: id,
    feature: 'feature',
    modelId: 'test-model',
    startTime: DateTime(2026, 1, 1),
    tokensUsed: tokens,
    estimatedCost: cost,
    taskType: taskType,
    sessionId: sessionId,
  );
}

LlmTask _parent(String id) => LlmTask(
      id: id,
      feature: 'idle_executor',
      modelId: 'background',
      startTime: DateTime(2026, 1, 1),
    );

void main() {
  group('PrepUsageAggregator.isPrepCategoryTaskType', () {
    test('recognises PrepCategory keys only', () {
      expect(PrepUsageAggregator.isPrepCategoryTaskType('pdf_ingestion'), isTrue);
      expect(PrepUsageAggregator.isPrepCategoryTaskType('lesson_prep'), isTrue);
      expect(PrepUsageAggregator.isPrepCategoryTaskType('classification'), isFalse);
      expect(PrepUsageAggregator.isPrepCategoryTaskType('tutor'), isFalse);
      expect(PrepUsageAggregator.isPrepCategoryTaskType(null), isFalse);
    });
  });

  group('PrepUsageAggregator.aggregateAndBridge', () {
    test('all-prep run aggregates without bridging (no double count)', () {
      final meter = LlmUsageMeter();
      final usage = PrepUsageAggregator.aggregateAndBridge(
        tasks: [
          _parent('p1'),
          _child('c1', tokens: 300, taskType: 'lesson_prep'),
          _child('c2', tokens: 200, taskType: 'pdf_ingestion'),
        ],
        parentTaskId: 'p1',
        attributionId: 'run-1',
        meter: meter,
        bridgeFeature: 'pdf_ingestion',
        bridgeTaskType: 'pdf_ingestion',
      );

      expect(usage.totalTokens, 500);
      expect(usage.alreadyMeteredTokens, 500);
      expect(usage.bridgedTokens, 0);
      expect(meter.getTotalTokens(), 0,
          reason: 'prep-keyed children are already on the meter');
    });

    test('no-prep run bridges every child under the run category', () {
      final meter = LlmUsageMeter();
      final usage = PrepUsageAggregator.aggregateAndBridge(
        tasks: [
          _parent('p1'),
          _child('c1', tokens: 300, taskType: 'classification'),
          _child('c2', tokens: 200, taskType: 'generation'),
        ],
        parentTaskId: 'p1',
        attributionId: 'run-1',
        meter: meter,
        bridgeFeature: 'pdf_ingestion',
        bridgeTaskType: 'pdf_ingestion',
      );

      expect(usage.totalTokens, 500);
      expect(usage.bridgedTokens, 500);
      expect(usage.alreadyMeteredTokens, 0);
      expect(meter.getTotalTokensPerTaskType()['pdf_ingestion'], 500);
    });

    test('mixed run bridges only the non-prep children', () {
      final meter = LlmUsageMeter();
      final usage = PrepUsageAggregator.aggregateAndBridge(
        tasks: [
          _parent('p1'),
          _child('c1', tokens: 300, taskType: 'lesson_prep'),
          _child('c2', tokens: 200, taskType: 'classification'),
        ],
        parentTaskId: 'p1',
        attributionId: 'run-1',
        meter: meter,
        bridgeFeature: 'pdf_ingestion',
        bridgeTaskType: 'pdf_ingestion',
      );

      expect(usage.totalTokens, 500);
      expect(usage.bridgedTokens, 200);
      expect(usage.alreadyMeteredTokens, 300);
      expect(meter.getTotalTokensPerTaskType(), {'pdf_ingestion': 200});
    });

    test('ignores the parent and children of other runs', () {
      final meter = LlmUsageMeter();
      final usage = PrepUsageAggregator.aggregateAndBridge(
        tasks: [
          _parent('p1'),
          _child('c1', tokens: 100, taskType: 'classification'),
          _child('foreground', tokens: 9000, taskType: 'tutor',
              sessionId: 'lesson-9'),
        ],
        parentTaskId: 'p1',
        attributionId: 'run-1',
        meter: meter,
        bridgeFeature: 'pdf_ingestion',
        bridgeTaskType: 'pdf_ingestion',
      );

      expect(usage.totalTokens, 100);
      expect(meter.getTotalTokens(), 100);
    });

    test('without a meter it still returns the run totals', () {
      final usage = PrepUsageAggregator.aggregateAndBridge(
        tasks: [
          _parent('p1'),
          _child('c1', tokens: 150, taskType: 'classification', cost: 0.002),
        ],
        parentTaskId: 'p1',
        attributionId: 'run-1',
        bridgeFeature: 'pdf_ingestion',
        bridgeTaskType: 'pdf_ingestion',
      );

      expect(usage.totalTokens, 150);
      expect(usage.totalCost, closeTo(0.002, 1e-9));
      expect(usage.bridgedTokens, 0);
    });
  });
}
