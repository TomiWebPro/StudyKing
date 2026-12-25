import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/features/llm_tasks/services/llm_task_service.dart';

/// Serves fixed tasks, so timestamps can be chosen instead of measured.
class _FixedTaskManager extends LlmTaskManager {
  _FixedTaskManager(this.tasks);

  @override
  final List<LlmTask> tasks;
}

void main() {
  group('LlmTaskService', () {
    late LlmTaskManager manager;
    late LlmTaskService service;

    setUp(() async {
      if (!Hive.isBoxOpen(HiveBoxNames.llmTasks)) {
        await Hive.openBox(HiveBoxNames.llmTasks);
      }
      await Hive.box(HiveBoxNames.llmTasks).clear();
      manager = LlmTaskManager();
      await manager.init();
      service = LlmTaskService(manager: manager);
    });

    test('getAllTasks returns all tasks', () {

      expect(service.getAllTasks(), isEmpty);
    });

    test('getActiveTasks returns empty when no active tasks', () {

      expect(service.getActiveTasks(), isEmpty);
    });

    test('totalTokenUsage is 0 with no tasks', () {

      expect(service.totalTokenUsage, 0);
    });

    test('totalEstimatedCost is 0 with no tasks', () {

      expect(service.totalEstimatedCost, 0.0);
    });

    test('getTasksByFeature returns empty for unknown feature', () {

      expect(service.getTasksByFeature('unknown'), isEmpty);
    });

    test('getTasksByStatus returns empty for unknown status', () {

      expect(service.getTasksByStatus(LlmTaskStatus.done), isEmpty);
    });

    test('getFilteredTasks with no filter returns all', () {

      expect(service.getFilteredTasks(), isEmpty);
    });

    test('tokenUsageByFeature returns empty map', () {

      expect(service.tokenUsageByFeature, isEmpty);
    });

    test('costByFeature returns empty map', () {

      expect(service.costByFeature, isEmpty);
    });

    test('listeners can be added and removed', () {

      void listener() {}
      service.addListener(listener);
      service.removeListener(listener);
    });

    group('task lifecycle', () {
      test('creates a task and returns its id', () {

        final taskId = service.createTask(feature: 'chat', modelId: 'gpt-4');
        expect(taskId, isNotEmpty);
        expect(service.getAllTasks(), hasLength(1));
        expect(service.getTasksByFeature('chat'), hasLength(1));
      });

      test('starts a created task', () {

        final taskId = service.createTask(feature: 'chat', modelId: 'gpt-4');

        service.startTask(taskId);
        final active = service.getActiveTasks();
        expect(active, hasLength(1));
        expect(active.first.status, LlmTaskStatus.running);
      });

      test('completes a started task with token usage', () {

        final taskId = service.createTask(feature: 'chat', modelId: 'gpt-4');
        service.startTask(taskId);
        service.completeTask(taskId, tokensUsed: 100, estimatedCost: 0.002);

        final tasks = service.getAllTasks();
        expect(tasks.first.status, LlmTaskStatus.done);
        expect(tasks.first.tokensUsed, 100);
        expect(tasks.first.estimatedCost, 0.002);
        expect(tasks.first.endTime, isNotNull);
      });

      test('fails a running task with error message', () {

        final taskId = service.createTask(feature: 'practice', modelId: 'gpt-4');
        service.startTask(taskId);
        service.failTask(taskId, 'API timeout');

        final tasks = service.getAllTasks();
        expect(tasks.first.status, LlmTaskStatus.failed);
        expect(tasks.first.error, 'API timeout');
        expect(tasks.first.endTime, isNotNull);
      });

      test('cancels a queued task', () {

        final taskId = service.createTask(feature: 'teaching', modelId: 'gpt-4');
        service.cancelTask(taskId);

        final all = service.getAllTasks();
        expect(all.first.status, LlmTaskStatus.cancelled);
        expect(service.getActiveTasks(), isEmpty);
      });

      test('retryTask hands the failed task to the registered handler', () {

        final taskId = service.createTask(feature: 'chat', modelId: 'gpt-4');
        service.failTask(taskId, 'error');

        LlmTask? retried;
        manager.onRetry = (task) => retried = task;
        expect(service.canRetry, isTrue);

        expect(service.retryTask(taskId), taskId);
        expect(retried?.id, taskId);

        // No dead queued record is created: the handler owns re-running.
        final all = service.getAllTasks();
        expect(all, hasLength(1));
        expect(all.where((t) => t.status == LlmTaskStatus.failed), hasLength(1));
        expect(all.where((t) => t.status == LlmTaskStatus.queued), isEmpty);
      });

      test('retryTask creates no task when no handler is registered', () {

        final taskId = service.createTask(feature: 'chat', modelId: 'gpt-4');
        service.failTask(taskId, 'error');

        expect(service.canRetry, isFalse);
        expect(service.retryTask(taskId), '');
        expect(service.getAllTasks(), hasLength(1));
      });

      test('does not start a non-existent task', () {

        service.startTask('nonexistent');
        expect(service.getAllTasks(), isEmpty);
      });

      test('does not cancel a done task', () {

        final taskId = service.createTask(feature: 'chat', modelId: 'gpt-4');
        service.startTask(taskId);
        service.completeTask(taskId);
        service.cancelTask(taskId);

        final tasks = service.getAllTasks();
        expect(tasks.first.status, LlmTaskStatus.done);
      });
    });

    group('aggregation queries', () {
      test('totalTokenUsage sums across all tasks', () {


        final t1 = service.createTask(feature: 'chat', modelId: 'm1');
        service.startTask(t1);
        service.completeTask(t1, tokensUsed: 100, estimatedCost: 0.002);

        final t2 = service.createTask(feature: 'teaching', modelId: 'm2');
        service.startTask(t2);
        service.completeTask(t2, tokensUsed: 200, estimatedCost: 0.004);

        expect(service.totalTokenUsage, 300);
        expect(service.totalEstimatedCost, closeTo(0.006, 0.0001));
      });

      test('tokenUsageByFeature groups correctly', () {


        final t1 = service.createTask(feature: 'chat', modelId: 'm1');
        service.startTask(t1);
        service.completeTask(t1, tokensUsed: 100);

        final t2 = service.createTask(feature: 'chat', modelId: 'm2');
        service.startTask(t2);
        service.completeTask(t2, tokensUsed: 200);

        final t3 = service.createTask(feature: 'teaching', modelId: 'm3');
        service.startTask(t3);
        service.completeTask(t3, tokensUsed: 500);

        expect(service.tokenUsageByFeature['chat'], 300);
        expect(service.tokenUsageByFeature['teaching'], 500);
      });

      test('costByFeature groups correctly', () {


        final t1 = service.createTask(feature: 'chat', modelId: 'm1');
        service.startTask(t1);
        service.completeTask(t1, estimatedCost: 0.002);

        final t2 = service.createTask(feature: 'practice', modelId: 'm2');
        service.startTask(t2);
        service.completeTask(t2, estimatedCost: 0.005);

        expect(service.costByFeature['chat'], closeTo(0.002, 0.0001));
        expect(service.costByFeature['practice'], closeTo(0.005, 0.0001));
      });
    });

    group('aggregated parent tasks (#889)', () {
      test('flagged parent equal to sum(children) is counted once', () {
        final parent = service.createTask(
          feature: 'mentor',
          modelId: 'm1',
          taskType: 'mentor',
        );
        service.startTask(parent);

        // Children created inside the parent's run are linked to it
        // (#2780): their spend rolls up into the parent as they complete.
        final c1 = manager.createTask(
          feature: 'mentor',
          modelId: 'm1',
          taskType: 'mentor',
          parentTaskId: parent,
        );
        service.startTask(c1);
        service.completeTask(c1, tokensUsed: 100, estimatedCost: 0.002);

        final c2 = manager.createTask(
          feature: 'mentor',
          modelId: 'm1',
          taskType: 'mentor',
          parentTaskId: parent,
        );
        service.startTask(c2);
        service.completeTask(c2, tokensUsed: 200, estimatedCost: 0.003);

        service.completeAggregatedTask(parent);

        expect(service.totalTokenUsage, 300);
        expect(service.totalEstimatedCost, closeTo(0.005, 0.0001));
        expect(service.tokenUsageByFeature['mentor'], 300);
        expect(service.costByFeature['mentor'], closeTo(0.005, 0.0001));
        expect(service.tokenUsageByTaskType['mentor'], 300);
        // The parent keeps its summed spend for per-task display.
        final parentTask =
            service.getAllTasks().firstWhere((t) => t.id == parent);
        expect(parentTask.tokensUsed, 300);
        expect(parentTask.isAggregatedParent, isTrue);
      });

      test('legacy unflagged parent is no longer guessed from its window (#2003/#2004)', () {
        final parent = service.createTask(feature: 'mentor', modelId: 'm1');
        service.startTask(parent);

        final c1 = service.createTask(feature: 'mentor', modelId: 'm1');
        service.startTask(c1);
        service.completeTask(c1, tokensUsed: 100, estimatedCost: 0.002);

        final c2 = service.createTask(feature: 'mentor', modelId: 'm1');
        service.startTask(c2);
        service.completeTask(c2, tokensUsed: 200, estimatedCost: 0.003);

        // Pre-#889 parent persisted without the aggregate flag or lineage.
        // The identical-sum time-window heuristic is deleted: without
        // explicit lineage every task counts as its own spend.
        service.completeTask(parent, tokensUsed: 300, estimatedCost: 0.005);

        expect(service.totalTokenUsage, 600);
        expect(service.totalEstimatedCost, closeTo(0.010, 0.0001));
      });

      test('overlapping identical-spend leaves are both counted (#2004)', () {
        // Two concurrent identical LLM calls: same tokens and cost, the
        // second starting inside the first's window. The old heuristic
        // dropped the first from totals; explicit lineage never guesses.
        final leaf1 = service.createTask(feature: 'summary', modelId: 'm1');
        service.startTask(leaf1);

        final leaf2 = service.createTask(feature: 'summary', modelId: 'm1');
        service.startTask(leaf2);
        service.completeTask(leaf2, tokensUsed: 500, estimatedCost: 0.002);

        service.completeTask(leaf1, tokensUsed: 500, estimatedCost: 0.002);

        expect(service.totalTokenUsage, 1000);
        expect(service.totalEstimatedCost, closeTo(0.004, 0.0001));
      });

      test('explicit child lineage excludes the parent from totals (#2003)', () {
        final parent = service.createTask(feature: 'mentor', modelId: 'm1');
        service.startTask(parent);

        final child = service.createTask(
          feature: 'mentor',
          modelId: 'm1',
          parentTaskId: parent,
        );
        service.startTask(child);
        service.completeTask(child, tokensUsed: 100, estimatedCost: 0.002);

        // Parent is not flagged, but it is named as the child's parent, so
        // its own (here: zero) spend must not be added on top of the child.
        service.completeTask(parent, tokensUsed: 100, estimatedCost: 0.002);

        expect(service.totalTokenUsage, 100);
        expect(service.totalEstimatedCost, closeTo(0.002, 0.0001));
      });

      test('idle-style parent with attribution children is counted once', () {
        final parent = service.createTask(
          feature: 'lesson_prep',
          modelId: 'background',
          taskType: 'lesson_prep',
        );
        service.startTask(parent);

        final child = service.createTask(
          feature: 'lesson_prep',
          modelId: 'm1',
          taskType: 'lesson_prep',
          sessionId: parent,
          // Explicit lineage recorded at creation (#2003): the prep run owns
          // the per-call task.
          parentTaskId: parent,
        );
        service.startTask(child);
        service.completeTask(child, tokensUsed: 400, estimatedCost: 0.001);

        service.completeTask(parent, tokensUsed: 400, estimatedCost: 0.001);

        expect(service.totalTokenUsage, 400);
        expect(service.tokenUsageByFeature['lesson_prep'], 400);
      });

      test(
        'settled session counts its aggregated parent once, not each sibling',
        () {
          final parent = service.createTask(
            feature: 'test_prep',
            modelId: 'm1',
            taskType: 'lesson_prep',
            sessionId: 'prep-run-1',
          );
          service.startTask(parent);
          // Same attribution session, but no explicit parent link: a direct
          // runPrepTask call outside the idle/agent zone.
          final child = service.createTask(
            feature: 'llm_call',
            modelId: 'gpt-4o',
            sessionId: 'prep-run-1',
          );
          service.startTask(child);
          service.completeTask(child, tokensUsed: 42, estimatedCost: 0.5);
          // Concurrent foreground work keeps its own session and spend.
          final foreground = service.createTask(
            feature: 'tutor',
            modelId: 'gpt-4o',
            sessionId: 'lesson-9',
          );
          service.startTask(foreground);
          service.completeTask(foreground, tokensUsed: 90, estimatedCost: 0.9);
          service.completeTask(parent, tokensUsed: 42, estimatedCost: 0.5);
          service.completeAggregatedTask(parent);

          expect(service.totalTokenUsage, 132);
          expect(service.totalEstimatedCost, closeTo(1.4, 1e-9));
        },
      );

      test(
          'totals are invariant when the cap evicts a completed child mid-run (#2780)',
          () {
        // Uninitialized manager: no box, so cap-filling stays cheap.
        final localManager = LlmTaskManager();
        final localService = LlmTaskService(manager: localManager);

        final parent = localManager.createTask(
          feature: 'lesson_prep',
          modelId: 'background',
          taskType: 'lesson_prep',
        );
        localManager.startTask(parent);
        final child = localManager.createTask(
          feature: 'lesson_prep',
          modelId: 'm1',
          taskType: 'lesson_prep',
          parentTaskId: parent,
        );
        localManager.startTask(child);
        localManager.completeTask(child, tokensUsed: 400, estimatedCost: 0.001);

        expect(localService.totalTokenUsage, 400);
        expect(localService.totalEstimatedCost, closeTo(0.001, 1e-9));

        // Fill past the 1000-task cap with zero-spend terminal tasks: the
        // completed child is the oldest terminal task and is evicted while
        // the parent is still running.
        for (var i = 0; i < 1005; i++) {
          final id = localManager.createTask(feature: 'noise', modelId: 'm');
          localManager.completeTask(id);
        }

        expect(localManager.tasks.any((t) => t.id == child), isFalse,
            reason: 'the completed child was evicted by the cap');
        expect(localService.totalTokenUsage, 400,
            reason: 'the parent still owns the evicted child spend');
        expect(localService.totalEstimatedCost, closeTo(0.001, 1e-9));

        localService.completeAggregatedTask(parent);
        expect(localService.totalTokenUsage, 400);
        expect(localService.totalEstimatedCost, closeTo(0.001, 1e-9));
      });
      // Windows clocks are coarse enough to stamp a parent and its only
      // child with identical times; both used to be dropped from the totals.
      // Explicit lineage (#2003/#2004) replaced the identical-sum heuristic:
      // an "attributed" child now carries parentTaskId. The legacy unflagged
      // shape is covered by the no-guess pin above and by the init migration.
      for (final (shape, flagged, attributed) in [
        ('flagged', true, false),
        ('attributed', false, true),
      ]) {
        for (final parentFirst in [true, false]) {
          test('$shape parent and only child sharing one clock tick count once '
              '(${parentFirst ? 'parent' : 'child'} listed first)', () {
            final tick = DateTime(2026, 1, 15, 12);
            LlmTask task(
              String id, {
              bool parent = false,
              String? sessionId,
              String? parentTaskId,
            }) =>
                LlmTask(
                  id: id,
                  feature: 'mentor',
                  modelId: 'm1',
                  status: LlmTaskStatus.done,
                  startTime: tick,
                  endTime: tick,
                  tokensUsed: 400,
                  estimatedCost: 0.001,
                  isAggregatedParent: parent,
                  sessionId: sessionId,
                  parentTaskId: parentTaskId,
                );
            final parent = task('parent', parent: flagged);
            final child = task(
              'child',
              sessionId: attributed ? 'parent' : null,
              parentTaskId: attributed ? 'parent' : null,
            );
            final fixed = LlmTaskService(
              manager: _FixedTaskManager(
                parentFirst ? [parent, child] : [child, parent],
              ),
            );

            expect(fixed.totalTokenUsage, 400);
            expect(fixed.totalEstimatedCost, closeTo(0.001, 1e-9));
          });
        }
      }
    });

    group('totals scaling and persistence (#2003)', () {
      test('totals scan runs once per task-list revision, not per accessor', () {
        // A local manager with no Hive box keeps the seeding synchronous and
        // I/O-free; the scan-count assertion is about service behaviour.
        final perfManager = LlmTaskManager();
        final perfService = LlmTaskService(manager: perfManager);
        for (var i = 0; i < 1000; i++) {
          final id = perfManager.createTask(feature: 'f${i % 5}', modelId: 'm');
          perfManager.startTask(id);
          perfManager.completeTask(id, tokensUsed: 10, estimatedCost: 0.001);
        }

        expect(perfService.totalTokenUsage, 10000);
        expect(perfService.totalEstimatedCost, closeTo(1.0, 1e-6));
        // Every other accessor reuses the cached view of the same revision.
        expect(perfService.tokenUsageByFeature.values.fold<int>(0, (a, b) => a + b), 10000);
        expect(perfService.tokenUsageByTaskType, isNotEmpty);
        expect(perfService.costByFeature, isNotEmpty);
        expect(perfService.totalsScanCount, 1,
            reason: 'one O(n) scan per list revision, not one per accessor');

        // Any list mutation bumps the revision and triggers exactly one
        // rescan on the next accessor. (Completing an already-done task is a
        // terminal no-op on master and does not bump the revision, so add a
        // fresh task; the 1000-task cap may evict a terminal one, so the sum
        // itself is not asserted here.)
        final freshId = perfManager.createTask(feature: 'f0', modelId: 'm');
        perfManager.startTask(freshId);
        perfManager.completeTask(freshId, tokensUsed: 10);
        expect(perfService.tokenUsageByFeature, isNotEmpty);
        expect(perfService.totalsScanCount, 2);
      });

    });

    group('filtered queries', () {
      test('getTasksByFeature filters correctly', () {

        service.createTask(feature: 'chat', modelId: 'm1');
        service.createTask(feature: 'teaching', modelId: 'm2');
        service.createTask(feature: 'chat', modelId: 'm3');

        expect(service.getTasksByFeature('chat'), hasLength(2));
        expect(service.getTasksByFeature('teaching'), hasLength(1));
        expect(service.getTasksByFeature('unknown'), isEmpty);
      });

      test('getTasksByStatus filters correctly', () {


        final t1 = service.createTask(feature: 'chat', modelId: 'm1');
        service.startTask(t1);
        service.completeTask(t1);

        final t2 = service.createTask(feature: 'chat', modelId: 'm2');
        service.startTask(t2);

        expect(service.getTasksByStatus(LlmTaskStatus.done), hasLength(1));
        expect(service.getTasksByStatus(LlmTaskStatus.running), hasLength(1));
        expect(service.getTasksByStatus(LlmTaskStatus.queued), isEmpty);
      });

      test('getFilteredTasks combines feature and status filters', () {


        final t1 = service.createTask(feature: 'chat', modelId: 'm1');
        service.startTask(t1);
        service.completeTask(t1);

        service.createTask(feature: 'chat', modelId: 'm2');

        final t3 = service.createTask(feature: 'teaching', modelId: 'm3');
        service.startTask(t3);
        service.completeTask(t3);

        final chatQueued = service.getFilteredTasks(
          feature: 'chat',
          status: LlmTaskStatus.queued,
        );
        expect(chatQueued, hasLength(1));

        final chatDone = service.getFilteredTasks(
          feature: 'chat',
          status: LlmTaskStatus.done,
        );
        expect(chatDone, hasLength(1));

        final teachingDone = service.getFilteredTasks(
          feature: 'teaching',
          status: LlmTaskStatus.done,
        );
        expect(teachingDone, hasLength(1));

        final allChat = service.getFilteredTasks(feature: 'chat');
        expect(allChat, hasLength(2));
      });

      test('getTasksBySession returns only matching session tasks', () {
        service.createTask(feature: 'teaching', modelId: 'm1', sessionId: 'sess_001');
        service.createTask(feature: 'teaching', modelId: 'm2', sessionId: 'sess_002');
        service.createTask(feature: 'teaching', modelId: 'm3', sessionId: 'sess_001');

        expect(service.getTasksBySession('sess_001'), hasLength(2));
        expect(service.getTasksBySession('sess_002'), hasLength(1));
      });

      test('getTasksBySession returns empty for non-existent session', () {
        service.createTask(feature: 'teaching', modelId: 'm1', sessionId: 'sess_001');
        expect(service.getTasksBySession('sess_nonexistent'), isEmpty);
      });

      test('getTasksBySession returns empty when no tasks have sessions', () {
        service.createTask(feature: 'chat', modelId: 'm1');
        expect(service.getTasksBySession('sess_001'), isEmpty);
      });

      test('getFilteredTasks with sessionId filter', () {
        service.createTask(feature: 'teaching', modelId: 'm1', sessionId: 'sess_001', taskType: 'tutor');
        service.createTask(feature: 'teaching', modelId: 'm2', sessionId: 'sess_002', taskType: 'tutor');
        service.createTask(feature: 'chat', modelId: 'm3', sessionId: 'sess_001', taskType: 'mentor');

        final sess001Tasks = service.getFilteredTasks(sessionId: 'sess_001');
        expect(sess001Tasks, hasLength(2));
        expect(sess001Tasks.every((t) => t.sessionId == 'sess_001'), isTrue);

        final combined = service.getFilteredTasks(
          sessionId: 'sess_001',
          taskType: 'tutor',
        );
        expect(combined, hasLength(1));
        expect(combined.first.taskType, 'tutor');
      });

      test('getFilteredTasks with non-existent sessionId returns empty', () {
        service.createTask(feature: 'teaching', modelId: 'm1', sessionId: 'sess_001');
        expect(service.getFilteredTasks(sessionId: 'sess_nonexistent'), isEmpty);
      });
    });

    group('taskType queries', () {
      test('createTask stores taskType', () {
        final id = service.createTask(
          feature: 'mentor',
          modelId: 'gpt-4',
          taskType: 'mentor',
        );
        final task = service.getAllTasks().firstWhere((t) => t.id == id);
        expect(task.taskType, 'mentor');
      });

      test('getTasksByTaskType returns only matching taskType', () {
        service.createTask(feature: 'mentor', modelId: 'gpt-4', taskType: 'mentor');
        service.createTask(feature: 'tutor', modelId: 'gpt-4', taskType: 'tutor');
        service.createTask(feature: 'chat', modelId: 'gpt-4');

        expect(service.getTasksByTaskType('mentor'), hasLength(1));
        expect(service.getTasksByTaskType('tutor'), hasLength(1));
        expect(service.getTasksByTaskType(null), hasLength(3));
      });

      test('getFilteredTasks with taskType filter', () {
        service.createTask(feature: 'mentor', modelId: 'gpt-4', taskType: 'mentor');
        service.createTask(feature: 'tutor', modelId: 'gpt-4', taskType: 'tutor');
        service.createTask(feature: 'embed', modelId: 'gpt-4', taskType: 'mentor');

        final mentorTasks = service.getFilteredTasks(taskType: 'mentor');
        expect(mentorTasks, hasLength(2));
      });

      test('tokenUsageByTaskType groups by taskType', () {
        final t1 = service.createTask(feature: 'mentor', modelId: 'gpt-4', taskType: 'mentor');
        service.startTask(t1);
        service.completeTask(t1, tokensUsed: 100);

        final t2 = service.createTask(feature: 'tutor', modelId: 'gpt-4', taskType: 'tutor');
        service.startTask(t2);
        service.completeTask(t2, tokensUsed: 200);

        final t3 = service.createTask(feature: 'embed', modelId: 'gpt-4', taskType: 'mentor');
        service.startTask(t3);
        service.completeTask(t3, tokensUsed: 50);

        expect(service.tokenUsageByTaskType['mentor'], 150);
        expect(service.tokenUsageByTaskType['tutor'], 200);
      });

      test('retryTask propagates taskType to the handler', () {
        final id = service.createTask(
          feature: 'mentor',
          modelId: 'gpt-4',
          taskType: 'mentor',
        );
        service.failTask(id, 'error');

        LlmTask? retried;
        manager.onRetry = (task) => retried = task;
        service.retryTask(id);

        expect(retried?.taskType, 'mentor');
      });
    });

    group('listener notification', () {
      test('listener is called when task is created', () {

        int callCount = 0;
        void listener() => callCount++;

        service.addListener(listener);
        service.createTask(feature: 'chat', modelId: 'm1');
        expect(callCount, 1);
        service.removeListener(listener);
      });

      test('listener is called on task state change', () {

        int callCount = 0;
        void listener() => callCount++;

        final taskId = service.createTask(feature: 'chat', modelId: 'm1');
        service.addListener(listener);
        service.startTask(taskId);
        expect(callCount, 1);

        service.completeTask(taskId);
        expect(callCount, 2);

        service.removeListener(listener);
      });

      test('removed listener is no longer called', () {

        int callCount = 0;
        void listener() => callCount++;

        service.addListener(listener);
        service.removeListener(listener);
        service.createTask(feature: 'chat', modelId: 'm1');
        expect(callCount, 0);
      });
    });

    group('active tasks', () {
      test('getActiveTasks returns running and queued tasks', () {


        final t1 = service.createTask(feature: 'chat', modelId: 'm1');
        service.startTask(t1);

        service.createTask(feature: 'teaching', modelId: 'm2');

        final t3 = service.createTask(feature: 'practice', modelId: 'm3');
        service.startTask(t3);
        service.completeTask(t3);

        final active = service.getActiveTasks();
        expect(active, hasLength(2));
        expect(active.where((t) => t.status == LlmTaskStatus.running), hasLength(1));
        expect(active.where((t) => t.status == LlmTaskStatus.queued), hasLength(1));
      });

      test('no active tasks when all are done or failed', () {


        final t1 = service.createTask(feature: 'chat', modelId: 'm1');
        service.startTask(t1);
        service.completeTask(t1);

        final t2 = service.createTask(feature: 'chat', modelId: 'm2');
        service.startTask(t2);
        service.failTask(t2, 'error');

        expect(service.getActiveTasks(), isEmpty);
      });
    });

    group('edge cases', () {
      test('retry on non-existent task returns empty string', () {

        expect(service.retryTask('nonexistent'), '');
      });

      test('completeTask on non-existent task does nothing', () {

        service.completeTask('nonexistent', tokensUsed: 100);
        expect(service.getAllTasks(), isEmpty);
      });

      test('failTask on non-existent task does nothing', () {

        service.failTask('nonexistent', 'error');
        expect(service.getAllTasks(), isEmpty);
      });

      test('cancelTask on non-existent task does nothing', () {

        service.cancelTask('nonexistent');
        expect(service.getAllTasks(), isEmpty);
      });

      test('handles many tasks without performance issues', () {


        for (var i = 0; i < 50; i++) {
          final id = service.createTask(feature: 'f$i', modelId: 'm');
          service.startTask(id);
          service.completeTask(id, tokensUsed: i * 10);
        }

        expect(service.getAllTasks(), hasLength(50));
        expect(service.totalTokenUsage, 12250);
      });
    });
  });
}
