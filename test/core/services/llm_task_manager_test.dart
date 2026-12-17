import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_task_manager.dart';

void main() {
  group('LlmTask', () {
    test('creates task with default status queued', () {
      final task = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2024, 1, 1),
      );

      expect(task.status, LlmTaskStatus.queued);
      expect(task.tokensUsed, 0);
      expect(task.estimatedCost, 0.0);
      expect(task.error, isNull);
    });

    test('copyWith overrides specified fields', () {
      final task = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2024, 1, 1),
      );

      final updated = task.copyWith(
        status: LlmTaskStatus.running,
        tokensUsed: 100,
      );

      expect(updated.status, LlmTaskStatus.running);
      expect(updated.tokensUsed, 100);
      expect(updated.feature, 'chat');
      expect(updated.id, 'task_1');
    });

    test('copyWith sets a new cancelCompleter', () {
      final task = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2024, 1, 1),
      );
      final completer = Completer<void>();

      final updated = task.copyWith(cancelCompleter: completer);

      expect(updated.cancelCompleter, same(completer));
      expect(updated.id, 'task_1');
      expect(updated.status, LlmTaskStatus.queued);
    });

    test('copyWith preserves the existing cancelCompleter by default', () {
      final completer = Completer<void>();
      final task = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2024, 1, 1),
        cancelCompleter: completer,
      );

      final updated = task.copyWith(status: LlmTaskStatus.running);

      expect(updated.cancelCompleter, same(completer));
      expect(updated.status, LlmTaskStatus.running);
    });

    test('toJson/fromJson round-trip preserves all fields', () {
      final original = LlmTask(
        id: 'rt-1',
        feature: 'chat',
        modelId: 'gpt-4',
        status: LlmTaskStatus.running,
        startTime: DateTime(2026, 5, 19, 10, 0, 0),
        endTime: DateTime(2026, 5, 19, 10, 0, 30),
        tokensUsed: 500,
        estimatedCost: 0.01,
        error: null,
        taskType: 'tutor',
        parentTaskId: 'rt-parent',
      );
      final json = original.toJson();
      final restored = LlmTask.fromJson(json);
      expect(restored.id, original.id);
      expect(restored.feature, original.feature);
      expect(restored.modelId, original.modelId);
      expect(restored.status, original.status);
      expect(restored.startTime, original.startTime);
      expect(restored.endTime, original.endTime);
      expect(restored.tokensUsed, original.tokensUsed);
      expect(restored.estimatedCost, original.estimatedCost);
      expect(restored.error, original.error);
      expect(restored.taskType, 'tutor');
      expect(restored.parentTaskId, 'rt-parent');
    });

    test('toJson/fromJson round-trip with null endTime and error', () {
      final original = LlmTask(
        id: 'rt-2',
        feature: 'ingestion',
        modelId: 'claude-3',
        status: LlmTaskStatus.failed,
        startTime: DateTime(2026, 1, 1),
        tokensUsed: 0,
        estimatedCost: 0.0,
        error: 'Connection timeout',
        taskType: 'classification',
      );
      final json = original.toJson();
      final restored = LlmTask.fromJson(json);
      expect(restored.endTime, isNull);
      expect(restored.error, 'Connection timeout');
      expect(restored.status, LlmTaskStatus.failed);
      expect(restored.taskType, 'classification');
    });

    test('toJson/fromJson round-trip with null taskType', () {
      final original = LlmTask(
        id: 'rt-null',
        feature: 'general',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 6, 1),
        taskType: null,
      );
      final json = original.toJson();
      final restored = LlmTask.fromJson(json);
      expect(restored.taskType, isNull);
    });

    test('toJson/fromJson round-trip for cancelled status', () {
      final original = LlmTask(
        id: 'rt-3',
        feature: 'tutor',
        modelId: 'gpt-4',
        status: LlmTaskStatus.cancelled,
        startTime: DateTime(2026, 3, 15),
        endTime: DateTime(2026, 3, 15, 0, 0, 5),
      );
      final json = original.toJson();
      final restored = LlmTask.fromJson(json);
      expect(restored.status, LlmTaskStatus.cancelled);
    });

    test('toJson/fromJson round-trip preserves sessionId', () {
      final original = LlmTask(
        id: 'rt-sess',
        feature: 'teaching',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 6, 1),
        taskType: 'tutor',
        sessionId: 'sess_newton_001',
      );
      final json = original.toJson();
      final restored = LlmTask.fromJson(json);
      expect(restored.sessionId, equals('sess_newton_001'));
    });

    test('toJson/fromJson round-trip with null sessionId', () {
      final original = LlmTask(
        id: 'rt-null',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 1, 1),
      );
      final json = original.toJson();
      final restored = LlmTask.fromJson(json);
      expect(restored.sessionId, isNull);
    });

    test('isAggregatedParent defaults false and round-trips (#889)', () {
      final original = LlmTask(
        id: 'agg-1',
        feature: 'mentor',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 6, 1),
        tokensUsed: 300,
        isAggregatedParent: true,
      );
      final restored = LlmTask.fromJson(original.toJson());
      expect(restored.isAggregatedParent, isTrue);

      final plain = LlmTask(
        id: 'plain-1',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 6, 1),
      );
      expect(plain.isAggregatedParent, isFalse);
      expect(
        LlmTask.fromJson(plain.toJson()).isAggregatedParent,
        isFalse,
      );
      // Legacy JSON without the key defaults to false.
      final legacy = LlmTask.fromJson(<String, dynamic>{
        'id': 'legacy-1',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'status': 'done',
        'startTime': DateTime(2026, 6, 1).toIso8601String(),
        'tokensUsed': 10,
      });
      expect(legacy.isAggregatedParent, isFalse);
    });

    test('copyWith can set sessionId', () {
      final task = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 1, 1),
      );
      final updated = task.copyWith(sessionId: 'sess_001');
      expect(updated.sessionId, equals('sess_001'));
    });

    test('copyWith preserves existing sessionId when not overridden', () {
      final task = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 1, 1),
        sessionId: 'sess_001',
      );
      final updated = task.copyWith(status: LlmTaskStatus.done);
      expect(updated.sessionId, equals('sess_001'));
    });
  });

  group('LlmTaskManager', () {
    late LlmTaskManager manager;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      manager = LlmTaskManager();
      await manager.init();
    });

    test('starts with empty task list', () {
      expect(manager.tasks, isEmpty);
      expect(manager.activeTasks, isEmpty);
    });

    test('creates a task and adds to list', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');

      expect(taskId, startsWith('task_'));
      expect(manager.tasks.length, 1);
      expect(manager.tasks.first.status, LlmTaskStatus.queued);
    });

    test('rapid successive mutations persist the final task set', () async {
      for (var i = 0; i < 20; i++) {
        final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
        manager.startTask(taskId);
        manager.completeTask(taskId, tokensUsed: i + 1);
      }
      // Saves are fire-and-forget; wait for the ordered
      // write chain to finish before reloading from the box.
      await manager.persistenceComplete;

      final reloaded = LlmTaskManager();
      await reloaded.init();
      expect(reloaded.tasks.length, 20);
      expect(
        reloaded.tasks.where((t) => t.status == LlmTaskStatus.done).length,
        20,
      );
    });

    test('startTask updates status to running', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);

      final task = manager.tasks.first;
      expect(task.status, LlmTaskStatus.running);
    });

    test('completeTask updates status to done with token info', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      manager.completeTask(taskId, tokensUsed: 500, estimatedCost: 0.01);

      final task = manager.tasks.first;
      expect(task.status, LlmTaskStatus.done);
      expect(task.tokensUsed, 500);
      expect(task.estimatedCost, 0.01);
      expect(task.endTime, isNotNull);
    });

    test('activeTasks returns only queued and running tasks', () {
      final task1 = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final task2 = manager.createTask(feature: 'embed', modelId: 'text-embedding');

      manager.startTask(task1);
      manager.completeTask(task1, tokensUsed: 100);

      expect(manager.activeTasks.length, 1);
      expect(manager.activeTasks.first.id, task2);
    });

    test('cancelTask updates status to cancelled', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.cancelTask(taskId);

      final task = manager.tasks.first;
      expect(task.status, LlmTaskStatus.cancelled);
      expect(task.endTime, isNotNull);
    });

    test('failTask updates status to failed with error', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.failTask(taskId, 'Connection timeout');

      final task = manager.tasks.first;
      expect(task.status, LlmTaskStatus.failed);
      expect(task.error, 'Connection timeout');
    });

    test('createTask returns unique ids', () {
      final id1 = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final id2 = manager.createTask(feature: 'chat', modelId: 'gpt-4');

      expect(id1, isNot(id2));
    });

    test('createTask stores taskType on the created task', () {
      final taskId = manager.createTask(
        feature: 'mentor',
        modelId: 'gpt-4',
        taskType: 'mentor',
      );

      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.taskType, 'mentor');
    });

    test('createTask with null taskType stores null', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.taskType, isNull);
    });

    test('retryTask propagates taskType from the original task', () {
      final taskId = manager.createTask(
        feature: 'mentor',
        modelId: 'gpt-4',
        taskType: 'mentor',
      );
      manager.failTask(taskId, 'error');

      final retryId = manager.retryTask(taskId);
      final retried = manager.tasks.firstWhere((t) => t.id == retryId);
      expect(retried.taskType, 'mentor');
      expect(retried.feature, 'mentor');
    });

    test('startTask does nothing for non-existent task', () {
      manager.startTask('nonexistent');
      expect(manager.tasks, isEmpty);
    });

    test('completeTask does nothing for non-existent task', () {
      manager.completeTask('nonexistent');
      expect(manager.tasks, isEmpty);
    });

    test('failTask does nothing for non-existent task', () {
      manager.failTask('nonexistent', 'error');
      expect(manager.tasks, isEmpty);
    });

    test('cancelTask does nothing for non-existent task', () {
      manager.cancelTask('nonexistent');
      expect(manager.tasks, isEmpty);
    });

    test('cancelTask on a done task does not change status', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.completeTask(taskId);
      manager.cancelTask(taskId);

      final task = manager.tasks.first;
      expect(task.status, LlmTaskStatus.done);
    });

    test('registerCancelCompleter returns a completer for existing task', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final completer = manager.registerCancelCompleter(taskId);
      expect(completer, isNotNull);
      expect(completer, isA<Completer<void>>());
    });

    test('registerCancelCompleter preserves usage, cost, description and status', () {
      final taskId = manager.createTask(
        feature: 'chat',
        modelId: 'gpt-4',
        description: 'Explain photosynthesis',
      );
      manager.startTask(taskId);
      manager.completeTask(taskId, tokensUsed: 123, estimatedCost: 0.01);

      final completer = manager.registerCancelCompleter(taskId);

      expect(completer, isNotNull);
      final task = manager.tasks.first;
      expect(task.tokensUsed, 123);
      expect(task.estimatedCost, 0.01);
      expect(task.description, 'Explain photosynthesis');
      expect(task.endTime, isNotNull);
      expect(task.status, LlmTaskStatus.done);
      expect(task.feature, 'chat');
      expect(task.modelId, 'gpt-4');
    });

    test('registerCancelCompleter preserves error on a failed task', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.failTask(taskId, 'Connection timeout');

      manager.registerCancelCompleter(taskId);

      final task = manager.tasks.first;
      expect(task.error, 'Connection timeout');
      expect(task.status, LlmTaskStatus.failed);
      expect(task.endTime, isNotNull);
    });

    test('registerCancelCompleter returns null for non-existent task', () {
      final completer = manager.registerCancelCompleter('nonexistent');
      expect(completer, isNull);
    });

    test('cancelTask triggers the registered cancelCompleter', () async {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      final completer = manager.registerCancelCompleter(taskId);

      manager.cancelTask(taskId);

      expect(completer!.isCompleted, isTrue);
      final task = manager.tasks.first;
      expect(task.status, LlmTaskStatus.cancelled);
    });

    // #728: a late completion after a portal cancel must never flip
    // the task to done, but usage spent before cancellation is kept.
    test('completeTask on a cancelled task keeps cancelled and records usage', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      manager.cancelTask(taskId);

      manager.completeTask(taskId, tokensUsed: 321, estimatedCost: 0.007);

      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.status, LlmTaskStatus.cancelled);
      expect(task.tokensUsed, 321);
      expect(task.estimatedCost, 0.007);
    });

    test('failTask on a cancelled task keeps cancelled and skips failure hook', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      var failureHookCalls = 0;
      manager.onTaskFailed = (_, _) => failureHookCalls++;
      manager.cancelTask(taskId);

      manager.failTask(taskId, 'LLM task cancelled by user');

      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.status, LlmTaskStatus.cancelled);
      expect(failureHookCalls, 0);
    });

    test('startTask does not revive a cancelled task', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.cancelTask(taskId);

      manager.startTask(taskId);

      expect(manager.tasks.first.status, LlmTaskStatus.cancelled);
      expect(manager.isCancelled(taskId), isTrue);
    });

    test('registerCancelCompleter on a cancelled task is already completed', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.cancelTask(taskId);

      final completer = manager.registerCancelCompleter(taskId);

      expect(completer, isNotNull);
      expect(completer!.isCompleted, isTrue);
    });

    test('double cancelTask does not throw and stays cancelled', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      manager.registerCancelCompleter(taskId);

      manager.cancelTask(taskId);
      manager.cancelTask(taskId);

      expect(manager.tasks.first.status, LlmTaskStatus.cancelled);
    });

    test('addListener is notified when task is created', () {
      int notificationCount = 0;
      manager.addListener(() {
        notificationCount++;
      });

      manager.createTask(feature: 'chat', modelId: 'gpt-4');

      expect(notificationCount, greaterThan(0));
    });

    test('addListener is notified on startTask', () {
      int notificationCount = 0;
      manager.addListener(() {
        notificationCount++;
      });

      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final initialCount = notificationCount;
      manager.startTask(taskId);

      expect(notificationCount, greaterThan(initialCount));
    });

    test('addListener is notified on completeTask', () {
      int notificationCount = 0;
      manager.addListener(() {
        notificationCount++;
      });

      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final initialCount = notificationCount;
      manager.completeTask(taskId);

      expect(notificationCount, greaterThan(initialCount));
    });

    test('addListener is notified on failTask', () {
      int notificationCount = 0;
      manager.addListener(() {
        notificationCount++;
      });

      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final initialCount = notificationCount;
      manager.failTask(taskId, 'error');

      expect(notificationCount, greaterThan(initialCount));
    });

    test('addListener is notified on cancelTask', () {
      int notificationCount = 0;
      manager.addListener(() {
        notificationCount++;
      });

      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final initialCount = notificationCount;
      manager.cancelTask(taskId);

      expect(notificationCount, greaterThan(initialCount));
    });

    test('removeListener stops notifications', () {
      int notificationCount = 0;
      void listener() {
        notificationCount++;
      }
      manager.addListener(listener);
      manager.removeListener(listener);

      manager.createTask(feature: 'chat', modelId: 'gpt-4');

      expect(notificationCount, equals(0));
    });

    test('activeTasks returns empty when all tasks are done', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.completeTask(taskId);
      expect(manager.activeTasks, isEmpty);
    });

    test('createTask stores sessionId on the created task', () {
      final taskId = manager.createTask(
        feature: 'teaching',
        modelId: 'gpt-4',
        sessionId: 'sess_newton_001',
      );
      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.sessionId, equals('sess_newton_001'));
    });

    test('createTask defaults sessionId to null when not provided', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.sessionId, isNull);
    });

    test('retryTask propagates sessionId from the original task', () {
      final taskId = manager.createTask(
        feature: 'teaching',
        modelId: 'gpt-4',
        sessionId: 'sess_newton_001',
      );
      manager.failTask(taskId, 'error');

      final retryId = manager.retryTask(taskId);
      final retried = manager.tasks.firstWhere((t) => t.id == retryId);
      expect(retried.sessionId, equals('sess_newton_001'));
      expect(retried.feature, 'teaching');
    });

    test('rapid successive recordUsage calls persist sessionId across re-init',
        () async {
      for (var i = 0; i < 5; i++) {
        manager.createTask(
          feature: 'teaching',
          modelId: 'gpt-4',
          sessionId: 'sess_burst_$i',
        );
      }
      await manager.persistenceComplete;

      final reloaded = LlmTaskManager();
      await reloaded.init();
      expect(reloaded.tasks.length, 5);
      for (var i = 0; i < 5; i++) {
        expect(
          reloaded.tasks.any((t) => t.sessionId == 'sess_burst_$i'),
          isTrue,
        );
      }
    });

    // #1040: cold start — a listener registered before init() completes
    // must be notified once the persisted tasks have loaded, so the
    // portal does not stay on the empty state until the next mutation.
    test('init notifies listener exactly once after loading persisted tasks',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.llmTasks);
      await box.clear();
      final seed = LlmTask(
        id: 'task_7_123',
        feature: 'chat',
        modelId: 'gpt-4',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1),
        tokensUsed: 42,
      );
      await box.put(seed.id, seed.toJson());

      final reloaded = LlmTaskManager();
      var notifications = 0;
      reloaded.addListener(() => notifications++);
      await reloaded.init();

      expect(notifications, 1);
      expect(reloaded.tasks.length, 1);
      expect(reloaded.tasks.single.id, seed.id);
      expect(reloaded.tasks.single.tokensUsed, 42);
    });

    test('init notifies listener exactly once when no tasks are persisted',
        () async {
      final reloaded = LlmTaskManager();
      var notifications = 0;
      reloaded.addListener(() => notifications++);

      await reloaded.init();

      expect(notifications, 1);
      expect(reloaded.tasks, isEmpty);
    });

    // #2003/#2004: lineage is explicit, never re-derived from overlapping
    // time windows or identical sums.
    test('completeAggregatedTask links child tasks to their parent', () {
      final parent = manager.createTask(feature: 'mentor', modelId: 'm');
      final c1 = manager.createTask(feature: 'mentor', modelId: 'm');
      final c2 = manager.createTask(feature: 'mentor', modelId: 'm');
      manager.completeTask(c1, tokensUsed: 100);
      manager.completeTask(c2, tokensUsed: 200);

      manager.completeAggregatedTask(
        parent,
        tokensUsed: 300,
        childTaskIds: [c1, c2],
      );

      final tasks = {for (final t in manager.tasks) t.id: t};
      expect(tasks[parent]!.isAggregatedParent, isTrue);
      expect(tasks[c1]!.parentTaskId, parent);
      expect(tasks[c2]!.parentTaskId, parent);
    });

    test('restored prep-attribution children are migrated to explicit lineage',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.llmTasks);
      await box.clear();
      final parent = LlmTask(
        id: 'task_1_100',
        feature: 'lesson_prep',
        modelId: 'background',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1, 10),
        endTime: DateTime(2026, 1, 1, 10, 1),
        tokensUsed: 400,
      );
      final child = LlmTask(
        id: 'task_2_200',
        feature: 'lesson_prep',
        modelId: 'm1',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1, 10, 0, 10),
        endTime: DateTime(2026, 1, 1, 10, 0, 20),
        tokensUsed: 400,
        // Legacy prep attribution stamp recorded before parentTaskId existed.
        sessionId: parent.id,
      );
      await box.put(parent.id, parent.toJson());
      await box.put(child.id, child.toJson());

      final reloaded = LlmTaskManager();
      await reloaded.init();

      final restoredChild = reloaded.tasks.firstWhere((t) => t.id == child.id);
      expect(restoredChild.parentTaskId, parent.id,
          reason: 'the prep attribution stamp is real lineage and migrates');
      await reloaded.persistenceComplete;
      final persisted = Map<String, dynamic>.from(
        Hive.box<dynamic>(HiveBoxNames.llmTasks).get(child.id) as Map,
      );
      expect(persisted['parentTaskId'], parent.id,
          reason: 'migration must be persisted once, not re-guessed each start');
    });

    test('migration never links a task to itself or to unknown sessions',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.llmTasks);
      await box.clear();
      final self = LlmTask(
        id: 'task_3_300',
        feature: 'teaching',
        modelId: 'm',
        startTime: DateTime(2026, 1, 1),
        sessionId: 'task_3_300',
      );
      final lesson = LlmTask(
        id: 'task_4_400',
        feature: 'teaching',
        modelId: 'm',
        startTime: DateTime(2026, 1, 1),
        // A teaching session id, not a task id: must not be treated as lineage.
        sessionId: 'sess_newton_001',
      );
      await box.put(self.id, self.toJson());
      await box.put(lesson.id, lesson.toJson());

      final reloaded = LlmTaskManager();
      await reloaded.init();

      for (final id in [self.id, lesson.id]) {
        expect(reloaded.tasks.firstWhere((t) => t.id == id).parentTaskId, isNull);
      }
    });

    // #1039: the 1000-task cap must prune only terminal tasks. An
    // uninitialized manager has no box, so _persist is a no-op and
    // creating >1000 tasks stays cheap (no full-list Hive writes).
    test('task cap never evicts running or queued tasks', () {
      final local = LlmTaskManager();
      final runningId = local.createTask(feature: 'long', modelId: 'm');
      local.startTask(runningId);
      final queuedId = local.createTask(feature: 'waiting', modelId: 'm');

      String? firstTerminalId;
      for (var i = 0; i < 1005; i++) {
        final id = local.createTask(feature: 'f$i', modelId: 'm');
        firstTerminalId ??= id;
        local.completeTask(id, tokensUsed: 1);
      }

      // In-flight tasks survive the cap and their lifecycle events land.
      expect(local.tasks.any((t) => t.id == runningId), isTrue);
      expect(local.tasks.any((t) => t.id == queuedId), isTrue);
      // The cap still bounds the list once terminal tasks are available.
      expect(local.tasks.length, lessThanOrEqualTo(1000));
      expect(local.tasks.any((t) => t.id == firstTerminalId), isFalse);

      local.completeTask(runningId, tokensUsed: 42, estimatedCost: 0.01);
      final running =
          local.tasks.firstWhere((t) => t.id == runningId);
      expect(running.status, LlmTaskStatus.done);
      expect(running.tokensUsed, 42);

      local.cancelTask(queuedId);
      expect(
        local.tasks.firstWhere((t) => t.id == queuedId).status,
        LlmTaskStatus.cancelled,
      );
    });

    test('task cap leaves list over cap when no terminal task can be pruned',
        () {
      final local = LlmTaskManager();
      final ids = <String>[
        for (var i = 0; i < 1003; i++)
          local.createTask(feature: 'f$i', modelId: 'm'),
      ];

      expect(local.tasks.length, 1003);
      for (final id in ids) {
        expect(local.tasks.any((t) => t.id == id), isTrue);
      }
    });

    // #1039: lifecycle calls for an unknown id must log a warning
    // instead of returning silently (logger output goes to debugPrint).
    test('lifecycle calls for unknown task id log a warning', () {
      final lines = <String?>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => lines.add(message);
      addTearDown(() => debugPrint = originalDebugPrint);

      manager.startTask('missing');
      manager.completeTask('missing');
      manager.failTask('missing', 'err');
      manager.cancelTask('missing');
      expect(manager.registerCancelCompleter('missing'), isNull);
      expect(manager.retryTask('missing'), '');

      final warnings = lines
          .where((l) => l != null && l.contains('[W][LlmTaskManager]'))
          .toList();
      expect(warnings.length, greaterThanOrEqualTo(6));
      expect(manager.tasks, isEmpty);
    });
  });
}
