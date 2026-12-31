import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/utils/json_decode.dart';

void main() {
  group('LlmTaskManager.init without usable storage', () {
    // #2429: init() is called fire-and-forget by the provider, so a failed
    // box open must be logged and swallowed instead of escaping as an
    // unhandled async error.
    test('Retry is offered only for tasks the handler can re-run (#3845)', () {
      final manager = LlmTaskManager()
        ..onRetry = ((_) {})
        ..retryableTask = (task) => task.sourceId != null;
      final owned = manager.createTask(
          feature: 'prep', modelId: 'm', sourceId: 'idle-1');
      final foreground = manager.createTask(feature: 'chat', modelId: 'm');
      LlmTask byId(String id) => manager.tasks.firstWhere((t) => t.id == id);

      expect(manager.canRetryTask(byId(owned)), isTrue);
      expect(manager.canRetryTask(byId(foreground)), isFalse);
    });

    test('init never throws when the task box cannot be opened (#2429)',
        () async {
      final lines = <String?>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => lines.add(message);
      addTearDown(() => debugPrint = originalDebugPrint);

      // A Hive path below a regular file can never be created, so opening
      // the box fails deterministically. Restore the shared test path after.
      final blocker = File(
        '${Directory.systemTemp.path}/studyking_hive_blocker_'
        '${DateTime.now().microsecondsSinceEpoch}',
      );
      await blocker.writeAsString('not a directory');
      addTearDown(() async {
        if (await blocker.exists()) await blocker.delete();
      });
      final originalPath = (Hive as dynamic).homePath as String?;
      // The path is isolated under systemTemp (the blocker file lives there);
      // only the last segment makes it unopenable.
      final unopenablePath = '${blocker.path}/unopenable';
      Hive.init(unopenablePath);
      addTearDown(() => Hive.init(originalPath));

      final manager = LlmTaskManager();
      await expectLater(manager.init(), completes);

      expect(manager.tasks, isEmpty);
      expect(
        lines.where((l) =>
            l != null &&
            l.contains('[W][LlmTaskManager]') &&
            l.contains('Failed to open the LLM tasks box')),
        isNotEmpty,
        reason: 'the open failure must be logged, not thrown',
      );
    });
  });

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
      expect(restored.startTime, original.startTime.toUtc());
      expect(restored.endTime, original.endTime?.toUtc());
      expect(restored.tokensUsed, original.tokensUsed);
      expect(restored.estimatedCost, original.estimatedCost);
      expect(restored.error, original.error);
      expect(restored.taskType, 'tutor');
      expect(restored.parentTaskId, 'rt-parent');
    });

    test('toJson persists UTC timestamps (#2215)', () {
      final original = LlmTask(
        id: 'utc-1',
        feature: 'chat',
        modelId: 'gpt-4',
        status: LlmTaskStatus.running,
        startTime: DateTime(2026, 6, 1, 12),
        endTime: DateTime(2026, 6, 1, 12, 1),
      );
      final json = original.toJson();
      expect(json['startTime'], endsWith('Z'));
      expect(json['endTime'], endsWith('Z'));
      final restored = LlmTask.fromJson(json);
      expect(restored.startTime, original.startTime.toUtc());
      expect(restored.endTime, original.endTime!.toUtc());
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

    test('fromJson tolerates numeric strings and missing legacy fields', () {
      final restored = LlmTask.fromJson({
        'id': 'task_1',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'startTime': DateTime(2026, 5, 19).toIso8601String(),
        'tokensUsed': '500',
        'estimatedCost': '0.01',
      });
      expect(restored.tokensUsed, equals(500));
      expect(restored.estimatedCost, closeTo(0.01, 1e-9));
      // Missing status keeps the legacy default instead of throwing.
      expect(restored.status, equals(LlmTaskStatus.queued));
      expect(restored.endTime, isNull);
      expect(restored.isAggregatedParent, isFalse);
    });

    test('fromJson throws for an unknown status instead of resetting', () {
      expect(
        () => LlmTask.fromJson({
          'id': 'task_1',
          'feature': 'chat',
          'modelId': 'gpt-4',
          'status': 'no-such-status',
          'startTime': DateTime(2026, 5, 19).toIso8601String(),
        }),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('fromJson throws for a malformed optional endTime', () {
      expect(
        () => LlmTask.fromJson({
          'id': 'task_1',
          'feature': 'chat',
          'modelId': 'gpt-4',
          'startTime': DateTime(2026, 5, 19).toIso8601String(),
          'endTime': 'not-a-timestamp',
        }),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    test('fromJson throws for a missing required field', () {
      expect(
        () => LlmTask.fromJson({
          'id': 'task_1',
          'startTime': DateTime(2026, 5, 19).toIso8601String(),
        }),
        throwsA(isA<JsonDecodeException>()),
      );
    });

    // #2171: prep-run correlation ids are not teaching sessions.
    test('toJson/fromJson round-trip preserves attributionId', () {
      final original = LlmTask(
        id: 'rt-attr',
        feature: 'lesson_prep',
        modelId: 'background',
        startTime: DateTime(2026, 6, 1),
        attributionId: 'task_17_1699999999999',
      );
      final restored = LlmTask.fromJson(original.toJson());
      expect(restored.attributionId, equals('task_17_1699999999999'));
      expect(restored.sessionId, isNull);
      expect(restored.teachingSessionId, isNull);
    });

    test('fromJson migrates a legacy prep-attribution sessionId', () {
      final legacy = LlmTask.fromJson(<String, dynamic>{
        'id': 'child-1',
        'feature': 'pdf_ingestion',
        'modelId': 'background',
        'status': 'done',
        'startTime': DateTime(2026, 6, 1).toIso8601String(),
        'sessionId': 'task_17_1699999999999',
      });
      expect(legacy.attributionId, equals('task_17_1699999999999'));
      expect(legacy.sessionId, isNull);
      expect(legacy.teachingSessionId, isNull);
    });

    test('fromJson keeps a real teaching sessionId', () {
      final restored = LlmTask.fromJson(<String, dynamic>{
        'id': 'tutor-task',
        'feature': 'teaching',
        'modelId': 'gpt-4',
        'status': 'done',
        'startTime': DateTime(2026, 6, 1).toIso8601String(),
        'sessionId': 'tutor_1700000000000',
      });
      expect(restored.sessionId, equals('tutor_1700000000000'));
      expect(restored.attributionId, isNull);
      expect(restored.teachingSessionId, equals('tutor_1700000000000'));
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

    test('init skips a malformed task and loads the valid one', () async {
      final box = Hive.box(HiveBoxNames.llmTasks);
      await box.put('task_good', {
        'id': 'task_good',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'status': 'done',
        'startTime': DateTime(2026, 5, 19).toIso8601String(),
        'tokensUsed': 10,
        'estimatedCost': 0.001,
      });
      // Missing modelId plus malformed timestamp: must not abort loading
      // of the valid task above.
      await box.put('task_bad', {
        'id': 'task_bad',
        'feature': 'chat',
        'startTime': 'not-a-timestamp',
      });

      final reloaded = LlmTaskManager();
      await reloaded.init();

      final ids = reloaded.tasks.map((t) => t.id);
      expect(ids, contains('task_good'));
      expect(ids, isNot(contains('task_bad')));
    });

    test('init skips a non-map entry and loads the valid task', () async {
      final box = Hive.box(HiveBoxNames.llmTasks);
      await box.put('task_good', {
        'id': 'task_good',
        'feature': 'chat',
        'modelId': 'gpt-4',
        'status': 'done',
        'startTime': DateTime(2026, 5, 19).toIso8601String(),
        'tokensUsed': 10,
        'estimatedCost': 0.001,
      });
      await box.put('task_not_a_map', 'garbage');

      final reloaded = LlmTaskManager();
      await reloaded.init();

      expect(reloaded.tasks.map((t) => t.id), contains('task_good'));
      expect(reloaded.tasks, hasLength(1));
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

    // Issue #1037: a save must write the snapshot taken before its first
    // await. Creating a task while a put is gated mid-save used to throw
    // ConcurrentModificationError and leave the box partially written; the
    // snapshot save writes every entry, and the chained follow-up save then
    // persists the new task.
    test('mutation during an in-flight save cannot abort the save', () async {
      final fakeBox = _GatedFakeBox();
      final gated = LlmTaskManager();
      gated.boxForTesting = fakeBox;

      final idA = gated.createTask(feature: 'chat', modelId: 'gpt-4');
      final idB = gated.createTask(feature: 'chat', modelId: 'gpt-4');
      final idC = gated.createTask(feature: 'chat', modelId: 'gpt-4');
      await gated.persistenceComplete;

      fakeBox.ops.clear();
      fakeBox.armGate();
      // Trigger a save without adding a task, then wait until the save is
      // suspended inside its first put.
      gated.startTask(idA);
      await fakeBox.putStarted.future.timeout(const Duration(seconds: 5));

      // Mutate the live list mid-save: create task D. This also chains a
      // follow-up save, which must run only after the in-flight save.
      final idD = gated.createTask(feature: 'chat', modelId: 'gpt-4');
      fakeBox.releaseGate();
      await gated.persistenceComplete;

      // First save segment (up to the follow-up save's clear) must contain
      // a put for every snapshot entry — the mutation did not abort it.
      final secondClear = fakeBox.ops.indexOf('clear', 1);
      final firstSegment = secondClear == -1
          ? fakeBox.ops
          : fakeBox.ops.sublist(0, secondClear);
      for (final id in [idA, idB, idC]) {
        expect(firstSegment, contains('put:$id'),
            reason: 'in-flight save must write snapshot entry $id');
      }
      // Final persisted state reflects the follow-up save: A, B, C and D.
      expect(fakeBox.storage.keys,
          containsAll(<String>[idA, idB, idC, idD]));
    });

    test('restored tasks survive the next persist after reloadFromBox (#557)',
        () async {
      final box = Hive.box(HiveBoxNames.llmTasks);
      final restored = LlmTask(
        id: 'task_999',
        feature: 'prep',
        modelId: 'gpt-4',
        startTime: DateTime(2026, 1, 1),
      );
      // A backup restore writes tasks straight to the box, behind the
      // manager's back.
      await box.put(restored.id, restored.toJson());

      // Without the reload the next save clears the box from the stale
      // in-memory list and permanently drops the restored task.
      await manager.reloadFromBox();

      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      await manager.persistenceComplete;

      expect(box.containsKey('task_999'), isTrue);
      expect(manager.tasks.map((t) => t.id), contains('task_999'));
      // A restored queued task cannot still be executing: it is reconciled
      // to failed like on a cold start instead of staying active forever.
      expect(
        manager.tasks.firstWhere((t) => t.id == 'task_999').status,
        LlmTaskStatus.failed,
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

    test('completeTaskWithTokenSplit stores the real input/output split (#1289)',
        () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      manager.completeTaskWithTokenSplit(
        taskId,
        tokensUsed: 500,
        inputTokens: 300,
        outputTokens: 200,
        estimatedCost: 0.01,
      );

      final task = manager.tasks.first;
      expect(task.status, LlmTaskStatus.done);
      expect(task.tokensUsed, 500);
      expect(task.inputTokens, 300);
      expect(task.outputTokens, 200);
      expect(task.estimatedCost, 0.01);
    });

    test('completeTaskWithTokenSplit on an unknown task does not throw', () {
      expect(
        () => manager.completeTaskWithTokenSplit('missing',
            tokensUsed: 1, inputTokens: 1),
        returnsNormally,
      );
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

    test('retryTask hands the original task (with taskType) to the handler',
        () {
      final taskId = manager.createTask(
        feature: 'mentor',
        modelId: 'gpt-4',
        taskType: 'mentor',
      );
      manager.failTask(taskId, 'error');

      LlmTask? retried;
      manager.onRetry = (task) => retried = task;

      expect(manager.canRetry, isTrue);
      expect(manager.retryTask(taskId), taskId);
      expect(retried, isNotNull);
      expect(retried!.taskType, 'mentor');
      expect(retried!.feature, 'mentor');
      expect(manager.tasks, hasLength(1),
          reason: 'retry must not queue a dead task of its own');
    });

    test('retryTask creates no task when no retry handler is registered', () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.failTask(taskId, 'error');

      expect(manager.canRetry, isFalse);
      expect(manager.retryTask(taskId), '');
      expect(manager.tasks, hasLength(1));
      expect(
        manager.tasks.where((t) => t.status == LlmTaskStatus.queued),
        isEmpty,
        reason: 'a queued task without an owner to start it is a dead record',
      );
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

    test('a listener that removes itself does not skip the next (#1932)', () {
      var later = 0;
      late void Function() once;
      once = () => manager.removeListener(once);
      manager.addListener(once);
      manager.addListener(() => later++);

      manager.createTask(feature: 'chat', modelId: 'gpt-4');

      expect(later, greaterThan(0));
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

    // #2171: the ambient prep attribution is an internal aggregation key and
    // must never be stored as the teaching session id.
    test('createTask stamps prep attribution as attributionId, not sessionId',
        () {
      late String taskId;
      runZoned(() {
        taskId = manager.createTask(
          feature: 'pdf_ingestion',
          modelId: 'background',
        );
      }, zoneValues: {prepAttributionKey: 'task_17_1699999999999'});
      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.attributionId, equals('task_17_1699999999999'));
      expect(task.sessionId, isNull);
    });

    test('createTask keeps an explicit teaching sessionId inside a prep zone',
        () {
      late String taskId;
      runZoned(() {
        taskId = manager.createTask(
          feature: 'teaching',
          modelId: 'gpt-4',
          sessionId: 'tutor_1700000000000',
        );
      }, zoneValues: {prepAttributionKey: 'task_17_1699999999999'});
      final task = manager.tasks.firstWhere((t) => t.id == taskId);
      expect(task.sessionId, equals('tutor_1700000000000'));
      expect(task.attributionId, isNull);
    });

    test('retryTask hands the original task (with sessionId) to the handler',
        () {
      final taskId = manager.createTask(
        feature: 'teaching',
        modelId: 'gpt-4',
        sessionId: 'sess_newton_001',
      );
      manager.failTask(taskId, 'error');

      LlmTask? retried;
      manager.onRetry = (task) => retried = task;

      expect(manager.retryTask(taskId), taskId);
      expect(retried, isNotNull);
      expect(retried!.sessionId, equals('sess_newton_001'));
      expect(retried!.feature, 'teaching');
      expect(manager.tasks, hasLength(1));
    });

    test('sourceId survives the JSON round-trip', () {
      final task = LlmTask(
        id: 'task_1',
        feature: 'background',
        modelId: 'background',
        startTime: DateTime(2024, 1, 1),
        sourceId: 'idle_7',
      );

      expect(LlmTask.fromJson(task.toJson()).sourceId, 'idle_7');
      expect(
        LlmTask.fromJson(
          LlmTask(
            id: 'task_2',
            feature: 'chat',
            modelId: 'm',
            startTime: DateTime(2024, 1, 1),
          ).toJson(),
        ).sourceId,
        isNull,
      );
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
    test('completeAggregatedTask links child tasks to their parent', () async {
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
      // Drain the box writes before the next test clears the shared box,
      // otherwise a late save repopulates it mid-test.
      await manager.persistenceComplete;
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

    // #2282: a task created while init is in flight (the provider
    // hands the instance out before init completes) must survive the
    // box load — merge, not clear — and must persist for reload.
    test('task created before init completes survives load and persists',
        () async {
      final box = Hive.box<dynamic>(HiveBoxNames.llmTasks);
      await box.clear();
      final seed = LlmTask(
        id: 'task_9_111',
        feature: 'chat',
        modelId: 'gpt-4',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1),
        tokensUsed: 10,
      );
      await box.put(seed.id, seed.toJson());

      final pending = LlmTaskManager();
      final initFuture = pending.init();
      final newId = pending.createTask(feature: 'chat', modelId: 'gpt-4');
      await initFuture;
      await pending.persistenceComplete;

      expect(pending.tasks.map((t) => t.id),
          containsAll([seed.id, newId]));

      final reloaded = LlmTaskManager();
      await reloaded.init();
      expect(reloaded.tasks.map((t) => t.id),
          containsAll([seed.id, newId]));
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

    // #2780: cap pruning must not evict a terminal child of a still-running
    // aggregated parent - portal totals count the children mid-run, so an
    // evicted child would silently drop its spend. Ownership is explicit
    // (parentTaskId) or the attribution stamp (sessionId == parent id).
    test('task cap protects children of a running parent (#2780)', () {
      final local = LlmTaskManager();
      final parent = local.createTask(feature: 'prep', modelId: 'm');
      local.startTask(parent);
      final explicitChild = local.createTask(
        feature: 'prep',
        modelId: 'm',
        parentTaskId: parent,
      );
      local.completeTask(explicitChild, tokensUsed: 120, estimatedCost: 0.02);
      final attributedChild = local.createTask(
        feature: 'prep',
        modelId: 'm',
        sessionId: parent,
      );
      local.completeTask(attributedChild, tokensUsed: 30, estimatedCost: 0.005);

      for (var i = 0; i < 1005; i++) {
        final id = local.createTask(feature: 'f$i', modelId: 'm');
        local.completeTask(id);
      }

      // Both children survive while the parent runs; unrelated terminal
      // tasks still prune so the list returns to the cap.
      expect(local.tasks.any((t) => t.id == explicitChild), isTrue,
          reason: 'explicitly linked child must survive mid-run pruning');
      expect(local.tasks.any((t) => t.id == attributedChild), isTrue,
          reason: 'attribution-stamped child must survive mid-run pruning');
      expect(local.tasks.length, lessThanOrEqualTo(1000));

      // Once the parent is terminal the protection lapses and the cap
      // bounds the list again.
      local.completeTask(parent, tokensUsed: 150, estimatedCost: 0.025);
      for (var i = 0; i < 10; i++) {
        final id = local.createTask(feature: 'g$i', modelId: 'm');
        local.completeTask(id);
      }
      expect(local.tasks.length, lessThanOrEqualTo(1000));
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

    // #1678: a task persisted as running/queued can never still be
    // executing after a restart, so init() must reconcile it instead of
    // keeping it active forever.
    test('restored running/queued tasks are reconciled on init (#1678)',
        () async {
      final box = _RecordingBox();
      box.store['task_1'] = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'm',
        status: LlmTaskStatus.running,
        startTime: DateTime(2026, 1, 1),
        tokensUsed: 480,
        estimatedCost: 0.012,
      ).toJson();
      box.store['task_2'] = LlmTask(
        id: 'task_2',
        feature: 'chat',
        modelId: 'm',
        status: LlmTaskStatus.queued,
        startTime: DateTime(2026, 1, 1),
      ).toJson();
      box.store['task_3'] = LlmTask(
        id: 'task_3',
        feature: 'chat',
        modelId: 'm',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1),
      ).toJson();

      final restored = LlmTaskManager(box: box);
      await restored.init();

      expect(restored.activeTasks, isEmpty,
          reason: 'ghost running/queued tasks must not survive a restart');
      final interrupted = restored.tasks
          .where((t) => t.status == LlmTaskStatus.failed)
          .toList();
      expect(interrupted.map((t) => t.id).toSet(), {'task_1', 'task_2'});
      expect(
        interrupted.every((t) => t.error == 'Interrupted by app restart'),
        isTrue,
      );
      // #2428: settling the interrupted task must keep the usage it
      // already recorded instead of discarding it.
      final interruptedTask1 =
          interrupted.firstWhere((t) => t.id == 'task_1');
      expect(interruptedTask1.tokensUsed, 480);
      expect(interruptedTask1.estimatedCost, 0.012);
      expect(interruptedTask1.endTime, isNotNull);
      // The reconciliation is persisted: a second restart must not see the
      // ghosts again.
      expect((box.store['task_1'] as Map)['status'], 'failed');
      expect((box.store['task_1'] as Map)['tokensUsed'], 480);
      expect((box.store['task_1'] as Map)['estimatedCost'], 0.012);
      expect((box.store['task_2'] as Map)['status'], 'failed');
      expect((box.store['task_3'] as Map)['status'], 'done');

      final secondRestart = LlmTaskManager(box: box);
      await secondRestart.init();
      expect(secondRestart.activeTasks, isEmpty);
      expect(
        secondRestart.tasks.where((t) => t.status == LlmTaskStatus.failed),
        hasLength(2),
      );
    });

    // #2429: one malformed persisted entry must not abort the restore of
    // the others, and the next save must not rewrite a truncated history.
    test(
        'malformed persisted entry is skipped and valid history survives the next save (#2429)',
        () async {
      final lines = <String?>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => lines.add(message);
      addTearDown(() => debugPrint = originalDebugPrint);

      final box = _RecordingBox();
      box.store['task_1'] = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'm',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1),
        tokensUsed: 10,
      ).toJson();
      // Partial write from an aborted save: no modelId/startTime.
      box.store['task_2'] = <String, dynamic>{
        'id': 'task_2',
        'feature': 'chat',
      };
      box.store['task_3'] = LlmTask(
        id: 'task_3',
        feature: 'chat',
        modelId: 'm',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1),
        tokensUsed: 20,
      ).toJson();

      final manager = LlmTaskManager(box: box);
      await manager.init();

      expect(
        manager.tasks.map((t) => t.id),
        containsAll(<String>['task_1', 'task_3']),
      );
      expect(manager.tasks.any((t) => t.id == 'task_2'), isFalse);
      expect(
        lines.where((l) =>
            l != null &&
            l.contains('[W][LlmTaskManager]') &&
            l.contains('malformed')),
        isNotEmpty,
        reason: 'a skipped entry must be logged',
      );

      final newId = manager.createTask(feature: 'chat', modelId: 'm');
      await manager.persistenceComplete;

      expect(
        box.store.keys,
        containsAll(<String>['task_1', 'task_3', newId]),
      );
      expect(box.store.length, 3,
          reason: 'the next save must keep every restored task');
    });

    // #2429: a box that fails mid-read must leave the persisted history
    // untouched instead of being overwritten by the partial restore.
    test(
        'init never throws on an unreadable box and never persists a partial restore (#2429)',
        () async {
      final box = _RecordingBox()..failOnValues = true;
      box.store['task_1'] = LlmTask(
        id: 'task_1',
        feature: 'chat',
        modelId: 'm',
        status: LlmTaskStatus.done,
        startTime: DateTime(2026, 1, 1),
      ).toJson();

      final manager = LlmTaskManager(box: box);
      await expectLater(manager.init(), completes);
      expect(manager.tasks, isEmpty);

      manager.createTask(feature: 'chat', modelId: 'm');
      await manager.persistenceComplete;

      expect(box.store.keys, <dynamic>['task_1'],
          reason: 'the unread history must not be cleared by a later save');
    });

    // #2170: _saveToBox must iterate a snapshot, not the live list, so a
    // create+prune during one of its awaits cannot skip a surviving task.
    test('a mutation during an in-progress save cannot skip a task (#2170)',
        () async {
      final box = _RecordingBox();
      // Seed over the retention cap so the mid-save createTask prunes.
      for (var i = 1; i <= 1001; i++) {
        box.store['task_$i'] = LlmTask(
          id: 'task_$i',
          feature: 'seed',
          modelId: 'm',
          status: LlmTaskStatus.done,
          startTime: DateTime(2026, 1, 1),
        ).toJson();
      }
      final racing = LlmTaskManager(box: box);
      await racing.init();
      expect(racing.tasks, hasLength(1001));

      var mutated = false;
      String? lateTaskId;
      box.onPut = (_) {
        if (mutated) return;
        mutated = true;
        // Runs between two `await box.put(...)` calls of the save loop:
        // appending makes the list grow, pruning removes index 0, so an
        // iterator over the live list skips the element shifted into 0.
        lateTaskId = racing.createTask(feature: 'late', modelId: 'm');
      };

      // createTask prunes (1002 -> 1001) and schedules the save.
      racing.createTask(feature: 'trigger', modelId: 'm');
      // First await covers the save that was scheduled before it; the mid-save
      // mutation scheduled a second one, so await the chain again to let the
      // repair save start (and capture the first save's box contents).
      await racing.persistenceComplete;
      await racing.persistenceComplete;

      final writtenByFirstSave = box.storeAtFirstDelete;
      expect(writtenByFirstSave, isNotNull,
          reason: 'the first save must have finished writing');
      // The task created mid-save is legitimately written by the repair save,
      // not the first one; every task that existed when the first save started
      // and survived its mutation must already be on disk.
      final expectedInFirstSave =
          racing.tasks.where((t) => t.id != lateTaskId).toList();
      expect(expectedInFirstSave, isNotEmpty);
      for (final task in expectedInFirstSave) {
        expect(
          writtenByFirstSave!.containsKey(task.id),
          isTrue,
          reason: 'task ${task.id} survived in memory but was skipped '
              'by the in-progress save',
        );
      }
    });

    // #2401: Hive iterates string keys lexicographically, so a restored list
    // comes back as task_10 < task_1000 < task_11 < task_2 < task_9 instead of
    // append order. The portal renders newest-first from the END of the list
    // and the cap pruner treats the HEAD as oldest, so restore must sort.
    test('restore sorts tasks chronologically, not by lexicographic id',
        () async {
      final box = _RecordingBox();
      final tasks = [
        LlmTask(
          id: 'task_10_4000',
          feature: 'f',
          modelId: 'm',
          status: LlmTaskStatus.done,
          startTime: DateTime(2026, 1, 4),
        ),
        LlmTask(
          id: 'task_1000_1000',
          feature: 'f',
          modelId: 'm',
          status: LlmTaskStatus.done,
          startTime: DateTime(2026, 1, 1),
        ),
        LlmTask(
          id: 'task_2_2000',
          feature: 'f',
          modelId: 'm',
          status: LlmTaskStatus.done,
          startTime: DateTime(2026, 1, 2),
        ),
        LlmTask(
          id: 'task_9_3000',
          feature: 'f',
          modelId: 'm',
          status: LlmTaskStatus.done,
          startTime: DateTime(2026, 1, 3),
        ),
      ];
      // Insert in Hive's lexicographic key order to simulate a real box.
      final lexicographic = tasks.map((t) => t.id).toList()..sort();
      for (final id in lexicographic) {
        box.store[id] = tasks.firstWhere((t) => t.id == id).toJson();
      }

      final restored = LlmTaskManager(box: box);
      await restored.init();

      expect(
        restored.tasks.map((t) => t.id).toList(),
        ['task_1000_1000', 'task_2_2000', 'task_9_3000', 'task_10_4000'],
        reason: 'restored tasks must be chronological so the portal\'s '
            'newest-first rendering is correct',
      );
    });

    test('restore ordering keeps cap pruning on the oldest terminal task',
        () async {
      final box = _RecordingBox();
      final seeded = [
        for (var i = 1; i <= 1001; i++)
          LlmTask(
            id: 'task_${i}_${i * 10}',
            feature: 'seed',
            modelId: 'm',
            status: LlmTaskStatus.done,
            startTime: DateTime(2026, 1, 1).add(Duration(minutes: i)),
          ),
      ];
      // Lexicographic key order: task_1000 lands first even though it is one
      // of the NEWEST tasks by startTime.
      final lexicographic = seeded.map((t) => t.id).toList()..sort();
      for (final id in lexicographic) {
        box.store[id] = seeded.firstWhere((t) => t.id == id).toJson();
      }

      final manager = LlmTaskManager(box: box);
      await manager.init();
      expect(manager.tasks.length, 1001);
      expect(manager.tasks.first.id, 'task_1_10',
          reason: 'the oldest task must be at the head');

      // Creating one more task prunes two terminal tasks (1002 -> 1000).
      manager.createTask(feature: 'late', modelId: 'm');

      expect(manager.tasks.any((t) => t.id == 'task_1_10'), isFalse,
          reason: 'the OLDEST terminal task must be evicted');
      expect(manager.tasks.any((t) => t.id == 'task_1000_10000'), isTrue,
          reason: 'a lexicographic accident must not evict a newer task');
    });
  });

  group('LlmTaskManager.attributeRunSpend (#2211)', () {
    late LlmTaskManager manager;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      manager = LlmTaskManager();
      await manager.init();
    });

    // Drain the ordered save chain started by each mutation so a late save
    // from this test cannot overwrite the next test's box contents.
    tearDown(() async {
      await manager.persistenceComplete;
    });

    String addChild(
      String attributionId, {
      int tokens = 0,
      double cost = 0.0,
      int input = 0,
      int output = 0,
    }) {
      final id = manager.createTask(
        feature: 'lesson_agent',
        modelId: 'gpt-4',
        sessionId: attributionId,
      );
      manager.startTask(id);
      manager.completeTaskWithTokenSplit(
        id,
        tokensUsed: tokens,
        inputTokens: input,
        outputTokens: output,
        estimatedCost: cost,
      );
      return id;
    }

    test('sums only the children matching the attribution predicate', () {
      final parent = manager.createTask(feature: 'idle', modelId: 'background');
      manager.startTask(parent);
      final own1 = addChild(parent, tokens: 100, cost: 0.001, input: 60, output: 40);
      final own2 = addChild(parent, tokens: 50, cost: 0.0005, input: 30, output: 20);
      // Excluded: a foreground task with its own session id.
      addChild('lesson_other', tokens: 999, cost: 1.0);

      final usage = manager.attributeRunSpend(
        parent,
        attributionSessionId: parent,
      );

      expect(usage.tokensUsed, 150);
      expect(usage.estimatedCost, closeTo(0.0015, 1e-9));
      expect(usage.inputTokens, 90);
      expect(usage.outputTokens, 60);
      expect(usage.childTaskIds, containsAll(<String>[own1, own2]));
      expect(usage.childTaskIds, hasLength(2));
      final parentTask = manager.tasks.firstWhere((t) => t.id == parent);
      expect(parentTask.status, LlmTaskStatus.done);
      expect(parentTask.tokensUsed, 150);
      expect(parentTask.estimatedCost, closeTo(0.0015, 1e-9));
      expect(parentTask.isAggregatedParent, isTrue);
    });

    test('no children: completes the parent with zero totals', () {
      final parent = manager.createTask(feature: 'idle', modelId: 'background');
      manager.startTask(parent);

      final usage = manager.attributeRunSpend(
        parent,
        attributionSessionId: parent,
      );

      expect(usage.tokensUsed, 0);
      expect(usage.childTaskIds, isEmpty);
      final parentTask = manager.tasks.firstWhere((t) => t.id == parent);
      expect(parentTask.status, LlmTaskStatus.done);
      expect(parentTask.isAggregatedParent, isTrue);
    });

    test('cancelled parent keeps its status but records the spend', () {
      final parent = manager.createTask(feature: 'idle', modelId: 'background');
      manager.startTask(parent);
      addChild(parent, tokens: 70);
      manager.cancelTask(parent);

      final usage = manager.attributeRunSpend(
        parent,
        attributionSessionId: parent,
      );

      expect(usage.tokensUsed, 70);
      final parentTask = manager.tasks.firstWhere((t) => t.id == parent);
      expect(parentTask.status, LlmTaskStatus.cancelled);
      expect(parentTask.tokensUsed, 70);
      expect(parentTask.isAggregatedParent, isTrue);
    });

    test('completeParent false records totals without changing status', () {
      final parent = manager.createTask(feature: 'idle', modelId: 'background');
      manager.startTask(parent);
      addChild(parent, tokens: 25, input: 10, output: 15);

      final usage = manager.attributeRunSpend(
        parent,
        attributionSessionId: parent,
        completeParent: false,
      );

      expect(usage.tokensUsed, 25);
      final parentTask = manager.tasks.firstWhere((t) => t.id == parent);
      expect(parentTask.status, LlmTaskStatus.running);
      expect(parentTask.tokensUsed, 25);
      expect(parentTask.inputTokens, 10);
      expect(parentTask.outputTokens, 15);
      expect(parentTask.isAggregatedParent, isTrue);
      // A later failure keeps the recorded usage and aggregated flag.
      manager.failTask(parent, 'kaput');
      final failed = manager.tasks.firstWhere((t) => t.id == parent);
      expect(failed.status, LlmTaskStatus.failed);
      expect(failed.tokensUsed, 25);
      expect(failed.isAggregatedParent, isTrue);
    });
  });

  group('restart reconciliation (#391) and retry guard (#392)', () {
    late LlmTaskManager manager;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      manager = LlmTaskManager();
      await manager.init();
    });

    test('a persisted running task is failed, not active, after init', () async {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      await manager.persistenceComplete;

      final reloaded = LlmTaskManager();
      await reloaded.init();

      expect(reloaded.activeTasks, isEmpty);
      final task = reloaded.tasks.firstWhere((t) => t.id == taskId);
      expect(task.status, LlmTaskStatus.failed);
      expect(task.error, 'Interrupted by app restart');
      expect(task.endTime, isNotNull);
    });

    test('reconciliation is persisted: running stays failed across re-init', () async {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(taskId);
      await manager.persistenceComplete;

      final reloaded = LlmTaskManager();
      await reloaded.init();
      await reloaded.persistenceComplete;

      final reread = LlmTaskManager();
      await reread.init();
      expect(reread.activeTasks, isEmpty);
      expect(reread.tasks.firstWhere((t) => t.id == taskId).status, LlmTaskStatus.failed);
    });

    test('persisted queued tasks are failed on init (#1678)', () async {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      await manager.persistenceComplete;

      final reloaded = LlmTaskManager();
      await reloaded.init();

      final task = reloaded.tasks.firstWhere((t) => t.id == taskId);
      expect(task.status, LlmTaskStatus.failed);
      expect(task.error, 'Interrupted by app restart');
    });

    test('retryTask refuses non-failed tasks without creating work', () {
      final queuedId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final runningId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.startTask(runningId);
      final doneId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.completeTask(doneId);
      final cancelledId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.cancelTask(cancelledId);

      expect(manager.retryTask(queuedId), isEmpty);
      expect(manager.retryTask(runningId), isEmpty);
      expect(manager.retryTask(doneId), isEmpty);
      expect(manager.retryTask(cancelledId), isEmpty);
      expect(manager.tasks, hasLength(4));
    });

    test('retryTask on a failed task hands it to the handler without queuing a copy',
        () {
      final taskId = manager.createTask(feature: 'chat', modelId: 'gpt-4');
      manager.failTask(taskId, 'boom');

      LlmTask? retried;
      manager.onRetry = (task) => retried = task;
      final retryId = manager.retryTask(taskId);

      expect(retryId, taskId);
      expect(retried?.id, taskId);
      expect(manager.tasks, hasLength(1),
          reason: 'the manager is a ledger; the handler owns re-queueing');
    });
  });

  group('terminal status guards', () {
    late LlmTaskManager guardManager;

    setUp(() async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      guardManager = LlmTaskManager();
      await guardManager.init();
    });

    test('completeTask on a cancelled task keeps it cancelled', () {
      final taskId = guardManager.createTask(feature: 'chat', modelId: 'gpt-4');
      guardManager.startTask(taskId);
      guardManager.cancelTask(taskId);
      guardManager.completeTask(taskId, tokensUsed: 500, estimatedCost: 0.01);

      final task = guardManager.tasks.first;
      // Master's #728 behaviour: the row stays cancelled, but the usage
      // actually spent is still metered onto it.
      expect(task.status, LlmTaskStatus.cancelled);
      expect(task.tokensUsed, 500);
      expect(task.endTime, isNotNull);
    });

    test('failTask on a cancelled task keeps it cancelled', () {
      final taskId = guardManager.createTask(feature: 'chat', modelId: 'gpt-4');
      guardManager.startTask(taskId);
      guardManager.cancelTask(taskId);
      guardManager.failTask(taskId, 'late failure');

      final task = guardManager.tasks.first;
      // Master's #728 behaviour: never flips to failed; the abort reason is
      // retained for diagnostics.
      expect(task.status, LlmTaskStatus.cancelled);
      expect(task.error, 'late failure');
    });

    test('completeTask on a done task is a no-op', () {
      final taskId = guardManager.createTask(feature: 'chat', modelId: 'gpt-4');
      guardManager.startTask(taskId);
      guardManager.completeTask(taskId, tokensUsed: 100);

      guardManager.completeTask(taskId, tokensUsed: 999);

      final task = guardManager.tasks.first;
      expect(task.status, LlmTaskStatus.done);
      expect(task.tokensUsed, 100);
    });

    test('failTask after a metered completion still marks the stream failed',
        () {
      // The streaming catch meters partial usage (which completes the row)
      // and only then reports the failure; this pins that order.
      var failedCallbackCount = 0;
      guardManager.onTaskFailed = (_, _) {
        failedCallbackCount++;
      };
      final taskId = guardManager.createTask(feature: 'chat', modelId: 'gpt-4');
      guardManager.startTask(taskId);
      guardManager.completeTask(taskId, tokensUsed: 100);

      guardManager.failTask(taskId, 'late failure');

      final task = guardManager.tasks.first;
      expect(task.status, LlmTaskStatus.failed);
      expect(task.error, 'late failure');
      expect(failedCallbackCount, 1);
    });

    test('failTask on a failed task keeps the original error', () {
      final taskId = guardManager.createTask(feature: 'chat', modelId: 'gpt-4');
      guardManager.startTask(taskId);
      guardManager.failTask(taskId, 'first failure');

      guardManager.failTask(taskId, 'second failure');

      final task = guardManager.tasks.first;
      expect(task.status, LlmTaskStatus.failed);
      expect(task.error, 'first failure');
    });

    test('cancelTask on a failed task keeps it failed', () {
      final taskId = guardManager.createTask(feature: 'chat', modelId: 'gpt-4');
      guardManager.startTask(taskId);
      guardManager.failTask(taskId, 'boom');

      guardManager.cancelTask(taskId);

      final task = guardManager.tasks.first;
      expect(task.status, LlmTaskStatus.failed);
    });

    test('cancelTask with an already-completed completer still cancels', () {
      final taskId = guardManager.createTask(feature: 'chat', modelId: 'gpt-4');
      guardManager.startTask(taskId);
      final completer = guardManager.registerCancelCompleter(taskId)!;
      completer.complete();

      expect(() => guardManager.cancelTask(taskId), returnsNormally);
      expect(guardManager.tasks.first.status, LlmTaskStatus.cancelled);
    });
  });
}

class _GatedFakeBox implements Box<dynamic> {
  final Map<dynamic, dynamic> storage = {};
  final List<String> ops = [];

  @override
  Iterable<dynamic> get keys => storage.keys;

  @override
  Future<void> delete(dynamic key) async {
    storage.remove(key);
  }


  bool _gateArmed = false;
  Completer<void> _putGate = Completer<void>();
  final Completer<void> putStarted = Completer<void>();

  void armGate() {
    _gateArmed = true;
    _putGate = Completer<void>();
  }

  void releaseGate() {
    if (!_putGate.isCompleted) _putGate.complete();
  }

  @override
  bool get isOpen => true;

  @override
  Iterable<dynamic> get values => storage.values;

  @override
  Future<int> clear() async {
    ops.add('clear');
    final count = storage.length;
    storage.clear();
    return count;
  }

  @override
  Future<void> put(dynamic key, dynamic value) async {
    ops.add('put:$key');
    if (_gateArmed) {
      _gateArmed = false;
      if (!putStarted.isCompleted) putStarted.complete();
      await _putGate.future;
    }
    storage[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingBox implements Box<dynamic> {
  final Map<dynamic, dynamic> store = {};
  void Function(int putNumber)? onPut;
  /// The box as it was when a save first removed a stale key, which happens
  /// only after that save wrote every row.
  Map<dynamic, dynamic>? storeAtFirstDelete;
  int _puts = 0;

  /// When true, reading [values] (as `_loadFromBox` does) throws, simulating
  /// a box whose stored frames cannot be read.
  bool failOnValues = false;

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
    _puts++;
    store[key] = value;
    onPut?.call(_puts);
  }

  @override
  Future<int> clear() async {
    final removed = store.length;
    store.clear();
    return removed;
  }

  @override
  Future<void> delete(dynamic key) async {
    storeAtFirstDelete ??= Map<dynamic, dynamic>.of(store);
    store.remove(key);
  }

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      store[key] ?? defaultValue;

  @override
  dynamic getAt(int index) => store.values.elementAt(index);

  @override
  Iterable<dynamic> get values {
    if (failOnValues) throw StateError('box frames are unreadable');
    return store.values;
  }

  @override
  Iterable<dynamic> valuesBetween({dynamic startKey, dynamic endKey}) =>
      const [];

  @override
  Map<dynamic, dynamic> toMap() => Map<dynamic, dynamic>.of(store);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
