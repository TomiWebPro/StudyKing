import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart' show PrepCategory;

/// Outcome of aggregating one prep run's per-call LLM tasks.
class PrepRunUsage {
  const PrepRunUsage({
    this.totalTokens = 0,
    this.totalCost = 0.0,
    this.bridgedTokens = 0,
    this.alreadyMeteredTokens = 0,
  });

  /// Sum of every child task's tokens, for the parent aggregate task.
  final int totalTokens;

  /// Sum of every child task's estimated cost, for the parent aggregate task.
  final double totalCost;

  /// Tokens this aggregation recorded on the meter (non-prep children).
  final int bridgedTokens;

  /// Tokens that were already on the meter under a [PrepCategory] key (the
  /// prep-keyed children), so they must never be bridged again.
  final int alreadyMeteredTokens;
}

/// Shared per-child token attribution for a prep run.
///
/// Aggregation and meter bridging used to be hand-rolled per loop with
/// run-level booleans, which made one child's task type decide the metering
/// of the whole run (issue #2435). This helper attributes each child
/// individually so every aggregation loop can share one correct rule.
class PrepUsageAggregator {
  const PrepUsageAggregator._();

  /// Whether [taskType] is one of [PrepCategory]'s meter keys, i.e. spend
  /// under it is already attributed to a prep category.
  static bool isPrepCategoryTaskType(String? taskType) =>
      taskType != null &&
      PrepCategory.values.any((category) => category.taskTypeKey == taskType);

  /// Aggregates the [tasks] belonging to one prep run and bridges exactly the
  /// non-prep children to [meter].
  ///
  /// A child belongs to the run when it is not [parentTaskId] and its
  /// [LlmTask.sessionId] equals [attributionId] (issue #575: concurrent
  /// foreground work is never charged to the prep run). Children are
  /// attributed one by one instead of with a run-level boolean:
  ///
  /// - prep-keyed children were already recorded on the meter under their
  ///   own [PrepCategory] key by the per-call completion path, so they are
  ///   summed for the parent but never bridged again (no double count);
  /// - non-prep children (e.g. `classification` inside a `pdf_ingestion`
  ///   pipeline) are bridged per child under [bridgeTaskType], so a single
  ///   prep-keyed sibling can no longer suppress the metering of the rest of
  ///   the run.
  ///
  /// Returns the run totals for the parent aggregate task.
  static PrepRunUsage aggregateAndBridge({
    required Iterable<LlmTask> tasks,
    required String parentTaskId,
    required String attributionId,
    LlmUsageMeter? meter,
    required String bridgeFeature,
    required String bridgeTaskType,
    String bridgeModelId = 'background',
  }) {
    var totalTokens = 0;
    var totalCost = 0.0;
    var bridgedTokens = 0;
    var alreadyMeteredTokens = 0;
    for (final task in tasks) {
      if (task.id == parentTaskId || task.sessionId != attributionId) continue;
      totalTokens += task.tokensUsed;
      totalCost += task.estimatedCost;
      if (isPrepCategoryTaskType(task.taskType)) {
        alreadyMeteredTokens += task.tokensUsed;
        continue;
      }
      if (meter == null || task.tokensUsed <= 0) continue;
      // LlmTask only carries a total, so the input/output split stays the
      // same approximation the aggregate bridge used before.
      final inputTokens = task.tokensUsed ~/ 2;
      meter.recordUsage(
        id: '${parentTaskId}_bridge_${task.id}',
        feature: bridgeFeature,
        modelId: bridgeModelId,
        inputTokens: inputTokens,
        outputTokens: task.tokensUsed - inputTokens,
        taskType: bridgeTaskType,
      );
      bridgedTokens += task.tokensUsed;
    }
    return PrepRunUsage(
      totalTokens: totalTokens,
      totalCost: totalCost,
      bridgedTokens: bridgedTokens,
      alreadyMeteredTokens: alreadyMeteredTokens,
    );
  }
}
