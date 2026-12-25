import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/features/llm_tasks/services/prep_queue_service.dart';

void main() {
  group('PrepQueueService', () {
    // Vision Next-Term §4.2: deferred prep jobs must be visible in the task
    // portal as queued work with a reason, and the student must be able to
    // cancel or try them now. These tests exercise the bridge that feeds the
    // portal from the real IdleExecutor queue.

    test('exposes a deferred task with its reason', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);
      addTearDown(service.dispose);

      await executor.enqueue('ingest chemistry pdf', () async {});

      expect(service.queuedTasks, hasLength(1));
      expect(service.queuedTasks.single.description, 'ingest chemistry pdf');
      expect(
        service.queuedTasks.single.deferredReason,
        PrepDeferralReason.quietHours,
      );
    });

    test('merges several executors without duplicating a shared queue',
        () async {
      final quiet = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      final loaded = IdleExecutor(systemMonitor: _BlockedMonitor());
      addTearDown(quiet.dispose);
      addTearDown(loaded.dispose);
      final service = PrepQueueService(executors: [quiet, loaded, quiet]);
      addTearDown(service.dispose);

      await quiet.enqueue('quiet-hours job', () async {});
      await loaded.enqueue('heavy job', () async {}, requiresHeavy: true);

      final tasks = service.queuedTasks;
      expect(tasks.map((t) => t.description).toSet(),
          {'quiet-hours job', 'heavy job'});
      expect(tasks, hasLength(2), reason: 'a shared queue must not render twice');
      expect(
        tasks.map((t) => t.deferredReason).toSet(),
        {PrepDeferralReason.quietHours, PrepDeferralReason.systemLoad},
      );
    });

    test('notifies listeners when the queue changes', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);
      addTearDown(service.dispose);

      var notifications = 0;
      service.addListener(() => notifications++);

      await executor.enqueue('prep variants', () async {});
      expect(notifications, greaterThanOrEqualTo(1));

      final queued = service.queuedTasks.single;
      expect(service.cancel(queued), isTrue);
      expect(notifications, greaterThanOrEqualTo(2));
      expect(service.queuedTasks, isEmpty);
    });

    test('cancel removes only waiting work and reports unknown tasks', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);
      addTearDown(service.dispose);

      var ran = false;
      await executor.enqueue('cancel me', () async {
        ran = true;
      });

      final unknown = IdleTask(
        id: 'does-not-exist',
        description: 'never queued',
        createdAt: DateTime.now(),
      );
      expect(service.cancel(unknown), isFalse);
      expect(service.cancel(service.queuedTasks.single), isTrue);
      expect(service.queuedTasks, isEmpty);
      expect(executor.queue, isEmpty);
      expect(ran, isFalse);
    });

    // Issue #2008: ids are only unique per executor, so cancelling by id could
    // remove another executor's task that happens to share the id. Identity
    // matching must remove exactly the task the student pressed cancel on.
    test('cancel removes only the targeted same-id task across executors',
        () async {
      const sharedId = 'idle_1_1700000000000';
      final taskA = IdleTask(
        id: sharedId,
        description: 'executor A task',
        createdAt: DateTime.now(),
      );
      final taskB = IdleTask(
        id: sharedId,
        description: 'executor B task',
        createdAt: DateTime.now(),
      );
      final executorA = _QueueOnlyExecutor([taskA]);
      final executorB = _QueueOnlyExecutor([taskB]);
      addTearDown(executorA.dispose);
      addTearDown(executorB.dispose);
      final service = PrepQueueService(executors: [executorA, executorB]);
      addTearDown(service.dispose);

      expect(service.queuedTasks, hasLength(2));
      expect(service.cancel(taskB), isTrue);

      expect(executorB.cancelledIds, [sharedId]);
      expect(executorB.queuedTasks, isEmpty);
      expect(executorA.cancelledIds, isEmpty,
          reason: 'executor A must keep its own task with the same id');
      expect(executorA.queuedTasks, contains(taskA));
    });

    test('cancel fires owner cancellation handlers through the executor',
        () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);
      addTearDown(service.dispose);

      final cancelled = <IdleTask>[];
      executor.addTaskCancellationHandler(cancelled.add);

      await executor.enqueue('ingest chemistry pdf', () async {});
      final queued = service.queuedTasks.single;
      expect(service.cancel(queued), isTrue);

      expect(cancelled, hasLength(1));
      expect(cancelled.single, same(queued),
          reason: 'the owner handler must receive the cancelled task');
      expect(service.queuedTasks, isEmpty);

      final unknown = IdleTask(
        id: 'does-not-exist',
        description: 'never queued',
        createdAt: DateTime.now(),
      );
      expect(service.cancel(unknown), isFalse);
      expect(cancelled, hasLength(1),
          reason: 'a failed cancel must not notify owners');
    });

    test('try now runs deferred work once the gate clears', () async {
      var quietHours = true;
      var ran = false;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);
      addTearDown(service.dispose);

      await executor.enqueue('pre-generate lesson', () async {
        ran = true;
      });
      expect(service.queuedTasks, hasLength(1));

      quietHours = false;
      await service.retryNow();

      expect(ran, isTrue);
      expect(service.queuedTasks, isEmpty,
          reason: 'a running task leaves the queued section');
    });

    test('retryTask runs only the tapped task, not the oldest', () async {
      var quietHours = true;
      final ran = <String>[];
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);
      addTearDown(service.dispose);

      await executor.enqueue('first prep', () async {
        ran.add('first');
      });
      await executor.enqueue('second prep', () async {
        ran.add('second');
      });
      expect(service.queuedTasks, hasLength(2));

      quietHours = false;
      final second = service.queuedTasks
          .firstWhere((t) => t.description == 'second prep');
      await service.retryTask(second.id);

      expect(ran, ['second'],
          reason: 'the tapped card must run, never the oldest task');
      expect(
        service.queuedTasks.map((t) => t.description),
        ['first prep'],
      );
    });

    test('retryTask targets the executor that owns the id', () async {
      var quietHours = true;
      final ran = <String>[];
      final first = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );
      final second = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final service = PrepQueueService(executors: [first, second]);
      addTearDown(service.dispose);

      await second.enqueue('owned by the second executor', () async {
        ran.add('second executor');
      });

      quietHours = false;
      await service.retryTask(service.queuedTasks.single.id);

      expect(ran, ['second executor']);
      expect(service.queuedTasks, isEmpty);
    });

    test('retryTask ignores an unknown id', () async {
      var quietHours = true;
      var ran = false;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);
      addTearDown(service.dispose);

      await executor.enqueue('waiting prep', () async {
        ran = true;
      });

      quietHours = false;
      await service.retryTask('missing-task');

      expect(ran, isFalse);
      expect(service.queuedTasks, hasLength(1));
    });

    // Issue #576: a task queued behind a running prep job must reach the
    // portal listener at enqueue time, not only when the running job ends.
    test(
      'a task enqueued behind a running one reaches the portal listener',
      () async {
        final executor = IdleExecutor();
        addTearDown(executor.dispose);
        final service = PrepQueueService(executors: [executor]);
        addTearDown(service.dispose);

        final gate = Completer<void>();
        await executor.enqueue('running prep', () async {
          await gate.future;
        });
        await Future<void>.delayed(Duration.zero);
        expect(executor.queue.single.isRunning, isTrue);

        var notifications = 0;
        service.addListener(() => notifications++);

        await executor.enqueue('waiting prep', () async {});

        expect(
          notifications,
          greaterThanOrEqualTo(1),
          reason:
              'the portal must render the waiting task while the first runs',
        );
        expect(
          service.queuedTasks.map((t) => t.description),
          contains('waiting prep'),
        );

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      },
    );

    test('dispose stops listening to the executors', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      addTearDown(executor.dispose);
      final service = PrepQueueService(executors: [executor]);

      var notifications = 0;
      service.addListener(() => notifications++);
      service.dispose();

      // A later queue mutation must not reach the disposed service's listeners.
      await executor.enqueue('after dispose', () async {});
      expect(notifications, 0);
    });
  });
}

/// Hand-written fake device monitor that always reports pressure, so heavy
/// prep is deferred with [PrepDeferralReason.systemLoad].
class _BlockedMonitor extends NoopSystemMonitorService {
  const _BlockedMonitor();

  @override
  bool get canRunHeavyPrepNow => false;
}

/// Hand-written executor fake exposing a fixed queue, so two executors can
/// hold distinct tasks that share the same id (ids are only unique per
/// executor) and a cancel can be traced to the executor that owned the task.
class _QueueOnlyExecutor extends IdleExecutor {
  _QueueOnlyExecutor(this._tasks);

  final List<IdleTask> _tasks;
  final List<String> cancelledIds = [];

  @override
  List<IdleTask> get queuedTasks => List.unmodifiable(_tasks);

  @override
  bool cancelQueuedTask(String taskId) {
    final index = _tasks.indexWhere((task) => task.id == taskId);
    if (index == -1) return false;
    _tasks.removeAt(index);
    cancelledIds.add(taskId);
    return true;
  }
}
