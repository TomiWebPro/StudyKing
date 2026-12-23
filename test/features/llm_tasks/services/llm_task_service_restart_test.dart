import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/features/llm_tasks/services/llm_task_service.dart';

/// Task-portal totals must reconcile with the persisted records after a
/// restart (#2003 acceptance), which needs an isolated Hive box: the shared
/// box of [llm_task_service_test.dart] carries late saves from other tests.
void main() {
  late String hivePath;

  setUp(() async {
    hivePath = (await Directory.systemTemp.createTemp('llm_task_restart_')).path;
    Hive.init(hivePath);
    await Hive.openBox(HiveBoxNames.llmTasks);
    await Hive.box(HiveBoxNames.llmTasks).clear();
  });

  tearDown(() async {
    await Hive.close();
    try {
      await Directory(hivePath).delete(recursive: true);
    } catch (e) {
      debugPrint('Best-effort temp Hive cleanup failed: $e');
    }
  });

  test('totals reconcile with the persisted records after restart', () async {
    final manager = LlmTaskManager();
    await manager.init();
    final service = LlmTaskService(manager: manager);

    final parent = service.createTask(
      feature: 'lesson_prep',
      modelId: 'background',
    );
    service.startTask(parent);
    final child = service.createTask(
      feature: 'lesson_prep',
      modelId: 'm1',
      sessionId: parent,
    );
    service.startTask(child);
    service.completeTask(child, tokensUsed: 400, estimatedCost: 0.001);
    service.completeAggregatedTask(
      parent,
      tokensUsed: 400,
      estimatedCost: 0.001,
      childTaskIds: [child],
    );
    final before = service.totalTokenUsage;
    final beforeCost = service.totalEstimatedCost;
    await manager.persistenceComplete;

    // Fresh process: same Hive box, new manager/service.
    final reopened = LlmTaskManager();
    await reopened.init();
    final reopenedService = LlmTaskService(manager: reopened);

    expect(before, 400);
    expect(reopenedService.totalTokenUsage, before);
    expect(reopenedService.totalEstimatedCost, closeTo(beforeCost, 1e-9));
    final restoredChild = reopened.tasks.firstWhere((t) => t.id == child);
    expect(restoredChild.parentTaskId, parent,
        reason: 'explicit lineage must survive persistence');
  });
}
