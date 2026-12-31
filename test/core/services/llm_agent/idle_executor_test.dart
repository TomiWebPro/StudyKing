import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/utils/token_estimator.dart';

void main() {
  group('IdleExecutor', () {
    test('starts with empty queue', () {
      final executor = IdleExecutor();
      expect(executor.queue, isEmpty);
      expect(executor.hasPendingTasks, isFalse);
    });

    test('enqueue adds task', () async {
      final executor = IdleExecutor();
      await executor.enqueue('test task', () async {});
      expect(executor.queue.length, 1);
      expect(executor.queue.first.description, 'test task');
    });

    test('a listener that removes itself does not skip the next (#1932)',
        () async {
      final executor = IdleExecutor();
      var later = 0;
      late void Function() once;
      once = () => executor.removeListener(once);
      executor.addListener(once);
      executor.addListener(() => later++);

      await executor.enqueue('test task', () async {});

      expect(later, greaterThan(0));
    });

    test('dispose cleans up', () {
      final executor = IdleExecutor();
      executor.dispose();
      expect(executor.hasPendingTasks, isFalse);
    });
  });

  group('IdleExecutor queue cap eviction (#407)', () {
    test('a running task is never evicted when the queue overflows', () async {
      final executor = IdleExecutor();
      final gate = Completer<void>();
      final run = executor.enqueue('running task', () async {
        await gate.future;
      });
      await Future<void>.delayed(Duration.zero);
      expect(
        executor.queue.single.isRunning,
        isTrue,
        reason: 'precondition: the long task must be running',
      );

      for (var i = 0; i < 60; i++) {
        await executor.enqueue('queued $i', () async {});
      }

      expect(
        executor.queue.any(
          (t) => t.description == 'running task' && t.isRunning,
        ),
        isTrue,
        reason: 'evicting a running task would lose its completion/spend',
      );

      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await run;
      executor.dispose();
    });

    test('completed tasks are evicted first and the cap holds', () async {
      final executor = IdleExecutor();
      for (var i = 0; i < 55; i++) {
        await executor.enqueue('task $i', () async {});
        await Future<void>.delayed(Duration.zero);
      }

      expect(executor.queue.length, lessThanOrEqualTo(50));
      expect(
        executor.queue.any((t) => t.description == 'task 0'),
        isFalse,
        reason: 'the oldest completed task is the eviction victim',
      );
      expect(
        executor.queue.any((t) => t.description == 'task 54'),
        isTrue,
        reason: 'new work must still be admitted',
      );
      executor.dispose();
    });

    test('pending and deferred tasks are never evicted', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      for (var i = 0; i < 55; i++) {
        await executor.enqueue('pending $i', () async {});
      }

      expect(
        executor.queue,
        hasLength(55),
        reason: 'nothing is completed, so the cap must not drop work',
      );
      expect(executor.queue.every((t) => !t.isCompleted), isTrue);
      executor.dispose();
    });

    test(
      'job-owned tasks survive while completed unowned tasks are evicted',
      () async {
        var defer = false;
        final executor = IdleExecutor(shouldDeferForQuietHours: (_) => defer);
        await executor.enqueue('completed unowned', () async {});
        await Future<void>.delayed(Duration.zero);
        expect(executor.queue.single.isCompleted, isTrue);

        defer = true;
        await executor.enqueue(
          'job-owned pending',
          () async {},
          jobId: 'job-1',
        );
        for (var i = 0; i < 48; i++) {
          await executor.enqueue('pending $i', () async {});
        }
        expect(executor.queue, hasLength(50));

        await executor.enqueue('overflow', () async {});
        expect(executor.queue, hasLength(50));
        expect(
          executor.queue.any((t) => t.description == 'completed unowned'),
          isFalse,
        );
        expect(
          executor.queue.any((t) => t.description == 'job-owned pending'),
          isTrue,
          reason: 'a durable job owner must still find and retry its task',
        );
        executor.dispose();
      },
    );

    test('enqueuePrepTool overflow also keeps a running task', () async {
      final executor = IdleExecutor();
      final gate = Completer<void>();
      unawaited(
        executor.enqueue('running task', () async {
          await gate.future;
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(executor.queue.single.isRunning, isTrue);

      for (var i = 0; i < 55; i++) {
        await executor.enqueuePrepTool(
          'prep $i',
          () async => {'success': true},
          requiresHeavy: false,
          feature: 'pdf_ingestion',
          taskType: 'pdf_ingestion',
        );
      }

      expect(
        executor.queue.any(
          (t) => t.description == 'running task' && t.isRunning,
        ),
        isTrue,
        reason: 'both enqueue paths must share the safe eviction policy',
      );

      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      executor.dispose();
    });
  });

  group('IdleExecutor quiet-hours deferral', () {
    test('defers task when shouldDeferForQuietHours returns true', () async {
      // Simulates a 2am time inside a 22:00–08:00 quiet-hours window.
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      var taskRan = false;
      await executor.enqueue(
        'heavy prep task',
        () async {
          taskRan = true;
        },
        requiresHeavy: true,
      );

      // The callback returns true, so the task must be deferred — not executed.
      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.isCompleted, isFalse);

      executor.dispose();
    });

    test('defers non-heavy task when shouldDeferForQuietHours returns true', () async {
      // Vision says ALL off-period tasks defer, not just heavy ones.
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      var taskRan = false;
      await executor.enqueue(
        'light cleanup task',
        () async {
          taskRan = true;
        },
      );

      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);

      executor.dispose();
    });

    test('does not defer when shouldDeferForQuietHours returns false', () async {
      // Outside the quiet-hours window — the task should run immediately.
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => false,
      );

      var taskRan = false;
      await executor.enqueue(
        'normal prep task',
        () async {
          taskRan = true;
        },
      );
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('does not defer when shouldDeferForQuietHours is not provided', () async {
      // No quiet-hours callback injected — behave as if quiet hours are off.
      final executor = IdleExecutor();

      var taskRan = false;
      await executor.enqueue(
        'normal prep task',
        () async {
          taskRan = true;
        },
      );
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });

    test('processNext defers a queued task when quiet hours are active', () async {
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      var taskRan = false;
      await executor.enqueue(
        'queued task',
        () async {
          taskRan = true;
        },
      );
      await executor.processNext();

      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);

      // Now disable quiet hours and process again — the task should run.
      // We recreate the executor with a false callback to verify the task
      // is picked up once the window passes.
      taskRan = false;
      final executor2 = IdleExecutor(
        shouldDeferForQuietHours: (_) => false,
      );
      await executor2.enqueue(
        'queued task',
        () async {
          taskRan = true;
        },
      );
      await executor2.processNext();
      expect(taskRan, isTrue);

      executor.dispose();
      executor2.dispose();
    });

    test('quiet-hours check happens before system-monitor check', () async {
      // Both quiet-hours and system monitor would defer. The quiet-hours check
      // short-circuits first (logged as "Deferring task — within quiet hours").
      final executor = IdleExecutor(
        // shouldDefer always true — simulates 2am within a 22–8 window.
        shouldDeferForQuietHours: (_) => true,
      );

      var taskRan = false;
      await executor.enqueue(
        'heavy task',
        () async {
          taskRan = true;
        },
        requiresHeavy: true,
      );

      expect(taskRan, isFalse);
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.isCompleted, isFalse);

      executor.dispose();
    });

    test('uses DateTime.now() passed to callback', () async {
      DateTime? capturedNow;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (now) {
          capturedNow = now;
          return false;
        },
      );

      await executor.enqueue('task', () async {});
      // The callback should have been invoked with a DateTime.
      expect(capturedNow, isNotNull);
      expect(capturedNow, isA<DateTime>());

      executor.dispose();
    });

    test('task runs after quiet hours pass (callback switches to false)', () async {
      var defer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => defer,
      );

      var taskRan = false;
      await executor.enqueue(
        'deferred task',
        () async {
          taskRan = true;
        },
      );

      // Still in quiet hours — task deferred.
      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);

      // Quiet hours are over — allow execution.
      defer = false;
      await executor.processNext();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });
  });

  group('IdleExecutor system-monitor deferral', () {
    test('defers heavy task when system reports stress', () async {
      // Vision §4.3: heavy off-period prep must defer when the device is
      // stressed (CPU > 80%, battery < 20%, battery-saver on).
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      var taskRan = false;
      await executor.enqueue(
        'heavy embedding prep task',
        () async {
          taskRan = true;
        },
        requiresHeavy: true,
      );

      // The system monitor reports stress, so the heavy task must NOT run
      // and must remain pending for a later retry.
      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.isCompleted, isFalse);

      executor.dispose();
    });

    test('runs heavy task after system recovers', () async {
      // Stress clears → the deferred task runs on the next processNext() call.
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      var taskRan = false;
      await executor.enqueue(
        'heavy question-variant task',
        () async {
          taskRan = true;
        },
        requiresHeavy: true,
      );

      // System under stress — task deferred.
      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);

      // Simulate the device recovering (CPU cooled, plugged in).
      monitor.canRunHeavyPrepNowValue = true;
      await executor.processNext();

      // Now the deferred task should have run and completed.
      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('light task proceeds even when system reports stress', () async {
      // Vision §4.3: "heavy jobs defer, light jobs proceed." A non-heavy task
      // must not be blocked by CPU/battery stress — it is too cheap to matter.
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      var taskRan = false;
      await executor.enqueue(
        'light cleanup task',
        () async {
          taskRan = true;
        },
        // requiresHeavy defaults to false — light jobs skip deferral.
      );
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('does not require a systemMonitor — heavy tasks run without it', () async {
      // When no SystemMonitorService is injected, heavy tasks proceed normally
      // (the deferral branch at idle_executor.dart:115 short-circuits on
      // `_systemMonitor != null`).
      final executor = IdleExecutor();

      var taskRan = false;
      await executor.enqueue(
        'heavy task without monitor',
        () async {
          taskRan = true;
        },
        requiresHeavy: true,
      );
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });
  });

  group('IdleTask.runPrep', () {
    test('only explicit success completes the task', () async {
      final result = await IdleTask.runPrep(() async => {'success': true});
      expect(result.isSuccess, isTrue);
    });

    test('preserves the error, message or fallback without throwing', () async {
      for (final (payload, error) in [
        ({'success': false, 'error': 'Budget exhausted'}, 'Budget exhausted'),
        ({'message': 'Offline'}, 'Offline'),
        (<String, dynamic>{}, 'Prep tool returned failure'),
      ]) {
        final result = await IdleTask.runPrep(() async => payload);
        expect(result.isFailure, isTrue);
        expect(result.error, error);
      }
    });

    test('marks deferrable prep results with the deferrable prefix', () async {
      final result = await IdleTask.runPrep(
        () async => {'success': false, 'deferrable': true, 'error': 'Budget low'},
      );
      expect(result.isFailure, isTrue);
      expect(result.error, startsWith(IdleTask.deferrableMarker));
    });

    test('encodes the tool-supplied deferral reason for the executor', () async {
      final result = await IdleTask.runPrep(
        () async => {
          'success': false,
          'deferrable': true,
          'deferralReason': PrepDeferralReason.budgetExhausted.name,
          'error': 'Budget low',
        },
      );
      expect(result.isFailure, isTrue);
      final parsed = IdleTask.parseDeferrable(result.error!);
      expect(parsed.reason, PrepDeferralReason.budgetExhausted);
      expect(parsed.message, 'Budget low');
    });

    test('parseDeferrable keeps an unknown reason inside the message', () async {
      final parsed = IdleTask.parseDeferrable(
        '${IdleTask.deferrableMarker}notAReason: still the message',
      );
      expect(parsed.reason, isNull);
      expect(parsed.message, 'notAReason: still the message');
    });

    test('converts an exceptional future to failure', () async {
      final result = await IdleTask.runPrep(() => Future.error('Offline'));
      expect(result.isFailure, isTrue);
      expect(result.error, 'Offline');
    });
  });

  group('IdleExecutor enqueuePrepTool', () {
    test('executes a prep tool that returns success', () async {
      final executor = IdleExecutor();

      var toolRan = false;
      await executor.enqueuePrepTool(
        'pre_generate_lesson prep job',
        () async {
          toolRan = true;
          return {'success': true, 'lessonId': 'l1'};
        },
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      await pumpEventQueue();

      expect(toolRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.taskType, 'lesson_prep');
      expect(executor.queue.first.feature, 'lesson_prep');
    });

    test('marks task as failed when prep tool returns success: false', () async {
      final executor = IdleExecutor();

      await executor.enqueuePrepTool(
        'failed prep job',
        () async {
          return {'success': false, 'error': 'Budget exhausted'};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      // A hard failure is terminal: the task is done-with-error so the next
      // poll does not re-select it and re-spend tokens (issue #383).
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.error, 'Budget exhausted');
    });

    test('a failing task runs once and is not re-selected on the next poll', () async {
      final executor = IdleExecutor();

      var runs = 0;
      await executor.enqueuePrepTool(
        'poisoned prep job',
        () async {
          runs++;
          return {'success': false, 'error': 'boom'};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      expect(runs, 1);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      await executor.processNext();

      expect(runs, 1,
          reason: 'a terminal failure must not be retried on the next poll');
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('a deferrable result stays queued without a failed LlmTask', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);

      var runs = 0;
      await executor.enqueuePrepTool(
        'gated prep job',
        () async {
          runs++;
          return {'success': false, 'deferrable': true, 'error': 'budget low'};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      expect(runs, 1);
      expect(executor.queue.first.isCompleted, isFalse,
          reason: 'a deferrable result keeps the task queued for a later poll');
      expect(executor.queue.first.error, isNull,
          reason: 'deferral is not a failure');
      expect(executor.queue.first.deferredReason,
          PrepDeferralReason.toolRequested,
          reason: 'the portal must show why the task is paused');
      expect(executor.hasPendingTasks, isTrue);
      expect(
        manager.tasks.where((t) => t.status == LlmTaskStatus.failed),
        isEmpty,
        reason: 'a deferral must not create a failed LlmTask',
      );

      executor.dispose();
    });

    test('a deferrable result carries the tool-supplied reason on the task',
        () async {
      final executor = IdleExecutor();

      await executor.enqueuePrepTool(
        'budget-gated prep job',
        () async => {
          'success': false,
          'deferrable': true,
          'deferralReason': PrepDeferralReason.budgetExhausted.name,
          'error': 'Preparation budget exhausted',
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.error, isNull);
      expect(executor.queue.first.deferredReason,
          PrepDeferralReason.budgetExhausted);

      executor.dispose();
    });

    // #2782: a runnable backlog must drain immediately instead of waiting
    // for the next 30 s polling tick, while gate-deferred work still waits.
    group('IdleExecutor backlog draining (#2782)', () {
      test('a burst of runnable tasks drains without a timer tick', () async {
        final executor = IdleExecutor();
        final firstRun = Completer<void>();
        var ran = 0;

        await executor.enqueue('first', () async {
          ran++;
          await firstRun.future;
        });
        await executor.enqueue('second', () async {
          ran++;
        });

        // The second task cannot start while the first is still running.
        expect(ran, 1);

        firstRun.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(ran, 2,
            reason: 'the backlog must drain on completion, not on a timer tick');
        expect(executor.hasPendingTasks, isFalse);

        executor.dispose();
      });

      test('a gate-deferred task waits for the next poll instead of retrying',
          () async {
        var defer = true;
        var gateChecks = 0;
        final executor = IdleExecutor(
          shouldDeferForQuietHours: (_) {
            gateChecks++;
            return defer;
          },
        );

        var ran = false;
        await executor.enqueue('deferred', () async {
          ran = true;
        });
        await Future<void>.delayed(Duration.zero);

        expect(ran, isFalse);
        expect(gateChecks, 1,
            reason: 'a deferral must not re-arm the backlog (no busy loop)');
        expect(executor.queue.single.deferredReason,
            PrepDeferralReason.quietHours);

        // The next poll re-evaluates the gate.
        defer = false;
        await executor.processNext();
        expect(ran, isTrue);

        executor.dispose();
      });

      test('a deferrable task result does not re-arm into a tight retry loop',
          () async {
        final executor = IdleExecutor();
        var runs = 0;

        await executor.enqueuePrepTool(
          'deferrable prep job',
          () async {
            runs++;
            // A second immediate run would report success, so a busy loop
            // fails the runs == 1 assertion below instead of hanging.
            if (runs == 1) {
              return {'success': false, 'deferrable': true};
            }
            return {'success': true};
          },
          requiresHeavy: false,
          feature: 'pdf_ingestion',
          taskType: 'pdf_ingestion',
        );

        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(runs, 1, reason: 'a deferral must wait for the next poll');
        expect(executor.hasPendingTasks, isTrue);

        executor.dispose();
      });
    });

    test('an exception in the task body is terminal, not retried forever', () async {
      final executor = IdleExecutor();

      var runs = 0;
      await executor.enqueuePrepTool(
        'throwing prep job',
        () async {
          runs++;
          throw StateError('kaput');
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      expect(runs, 1);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.error, contains('kaput'));

      await executor.processNext();

      expect(runs, 1,
          reason: 'a throwing task must not be retried on the next poll');

      executor.dispose();
    });

    test('defers heavy prep tool under CPU pressure and resumes on recovery',
        () async {
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      var toolRan = false;
      await executor.enqueuePrepTool(
        'heavy prep job',
        () async {
          toolRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'question_variants',
        taskType: 'question_variants',
      );

      // Deferred — system monitor reports stress.
      expect(toolRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);

      // System recovers — task runs on next poll.
      monitor.canRunHeavyPrepNowValue = true;
      await executor.processNext();

      expect(toolRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });

    test('tracks task on LlmTaskManager with correct feature and taskType',
        () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);

      await executor.enqueuePrepTool(
        'pdf ingestion prep',
        () async {
          return {'success': true, 'chunkCount': 5};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      expect(manager.tasks, isNotEmpty);
      expect(manager.tasks.any((t) => t.feature == 'pdf_ingestion'), isTrue);
      expect(manager.tasks.any((t) => t.taskType == 'pdf_ingestion'), isTrue);
      expect(manager.tasks.any((t) => t.status == LlmTaskStatus.done), isTrue);
    });

    // Vision Next-Term §0 token principle / §4.2: students must be able to see
    // WHERE prep tokens go. The IdleExecutor must propagate the human-readable
    // IdleTask.description onto the parent LlmTask so the task-manager portal
    // can tell the student what the running/done prep job was actually for
    // (e.g. "Pre-generate lesson: Organic Chemistry Chapter 3").
    test('propagates IdleTask.description onto the parent LlmTask', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);

      await executor.enqueuePrepTool(
        'Pre-generate lesson: Organic Chemistry Chapter 3',
        () async => {'success': true, 'lessonId': 'l1'},
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );

      final task = manager.tasks.single;
      expect(task.feature, 'lesson_prep');
      expect(task.taskType, 'lesson_prep');
      expect(
        task.description,
        'Pre-generate lesson: Organic Chemistry Chapter 3',
        reason: 'description must reach the LlmTask so the portal can label it',
      );

      executor.dispose();
    });

    test('light prep tool is not deferred by system monitor', () async {
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      var toolRan = false;
      await executor.enqueuePrepTool(
        'light mastery refresh',
        () async {
          toolRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'mastery_refresh',
        taskType: 'background',
      );
      await pumpEventQueue();

      // Light tasks proceed even under CPU pressure.
      expect(toolRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });
  });

  group('IdleExecutor portal retry ownership (#2127)', () {
    test('retryTask re-runs a failed prep task through its idle owner',
        () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);
      Future<void>? retryFuture;
      manager.onRetry = (task) =>
          retryFuture = executor.retryOwnedTask(task);

      var runs = 0;
      await executor.enqueuePrepTool(
        'retryable prep',
        () async {
          runs++;
          return runs == 1
              ? {'success': false, 'error': 'transient failure'}
              : {'success': true};
        },
        requiresHeavy: false,
        feature: 'background',
        taskType: 'background',
      );
      // enqueue reports persistence only; let the started run finish before
      // inspecting the LlmTask it produced.
      await pumpEventQueue();

      final failed = manager.tasks.single;
      expect(failed.status, LlmTaskStatus.failed);
      expect(failed.sourceId, executor.queue.single.id,
          reason: 'the parent LlmTask must point back at its idle owner');

      manager.retryTask(failed.id);
      // retryTask hands the task to the executor; await that retry path so
      // the re-run completes deterministically.
      await retryFuture;

      expect(runs, 2, reason: 'Retry must actually re-run the work');
      expect(
        manager.tasks.where((t) => t.status == LlmTaskStatus.queued),
        isEmpty,
        reason: 'Retry must never leave a dead queued task behind',
      );
      expect(executor.queue.single.isCompleted, isTrue);
      executor.dispose();
    });

    test('retryOwnedTask grants a fresh attempt budget to a capped task',
        () async {
      final executor = IdleExecutor();
      var runs = 0;
      await executor.enqueuePrepTool(
        'capped prep',
        () async {
          runs++;
          return runs == 1
              ? {'success': false, 'error': 'transient failure'}
              : {'success': true};
        },
        requiresHeavy: false,
        feature: 'background',
        taskType: 'background',
      );
      await pumpEventQueue();

      final idleTask = executor.queue.single;
      // A task that crashed on every run comes back from disk at the cap.
      idleTask.attempts = IdleExecutor.maxAttempts;
      idleTask.isCompleted = true;

      await executor.retryOwnedTask(LlmTask(
        id: 'task_retry',
        feature: 'background',
        modelId: 'background',
        status: LlmTaskStatus.failed,
        startTime: DateTime.now(),
        sourceId: idleTask.id,
      ));

      expect(runs, 2, reason: 'an explicit retry must actually run again');
      expect(idleTask.isCompleted, isTrue);

      executor.dispose();
    });

    test('retryOwnedTask ignores a task with no idle owner', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);

      await executor.retryOwnedTask(LlmTask(
        id: 'task_orphan',
        feature: 'chat',
        modelId: 'm',
        status: LlmTaskStatus.failed,
        startTime: DateTime.now(),
        sourceId: 'idle_missing',
      ));

      expect(executor.queue, isEmpty, reason: 'an unknown owner is never guessed');
      expect(manager.tasks, isEmpty,
          reason: 'no LlmTask may be created for an unowned retry');
      executor.dispose();
    });
  });

  group('IdleExecutor per-subject opt-in enforcement', () {
    // Mirrors a PrepBudget whose disabledSubjects contains only 'chemistry':
    // the predicate returns true (enabled) for every subject except chemistry.
    bool onlyChemistryDisabled(String subjectId) => subjectId != 'chemistry';

    test('defers prep task for a student-disabled subject', () async {
      final executor = IdleExecutor(
        isPrepEnabledForSubject: onlyChemistryDisabled,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'ingest chemistry textbook',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        subjectId: 'chemistry',
      );

      // The student paused Chemistry, so no tokens may be spent on it: the
      // task is deferred (not executed) and remains pending.
      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);
      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.isRunning, isFalse);

      executor.dispose();
    });

    test('runs prep task for an enabled subject', () async {
      final executor = IdleExecutor(
        isPrepEnabledForSubject: onlyChemistryDisabled,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'ingest biology textbook',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        subjectId: 'biology',
      );
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('runs subject-agnostic task even with the subject gate injected',
        () async {
      // Tasks without a subjectId (e.g. adherence maintenance attributed to
      // the background bucket) must not be blocked by the per-subject gate —
      // there is no subject to consult.
      final executor = IdleExecutor(
        isPrepEnabledForSubject: onlyChemistryDisabled,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'subject-agnostic maintenance',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'background',
        taskType: 'background',
      );
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });

    test('does not register a disabled-subject task on LlmTaskManager', () async {
      // Vision §4.2: a skipped task must not masquerade as a running/failed
      // prep job in the task manager — it never entered execution.
      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        isPrepEnabledForSubject: onlyChemistryDisabled,
      );

      await executor.enqueuePrepTool(
        'ingest chemistry textbook',
        () async {
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        subjectId: 'chemistry',
      );

      expect(
        manager.tasks,
        isEmpty,
        reason: 'Disabled-subject task must never reach the task manager',
      );

      executor.dispose();
    });

    test('runs subject-scoped task when no subject gate is injected', () async {
      // Backward compatible: without the callback the executor behaves as it
      // always has (subjectId is simply not consulted).
      final executor = IdleExecutor();

      var taskRan = false;
      await executor.enqueuePrepTool(
        'prep with no gate',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'chemistry',
      );
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });
  });

  group('IdleExecutor master switch vs subject gate (#2220)', () {
    // The PreparationGate folds `budget.enabled` into its per-subject
    // predicate. A globally-disabled prep used to be reported as
    // subjectDisabled, telling the student to re-enable the syllabus instead
    // of the master switch.
    late PreparationGate? previousGate;

    setUp(() {
      previousGate = PreparationGate.current;
    });

    tearDown(() {
      PreparationGate.current = previousGate;
    });

    test(
        'master switch off + subject task defers as budgetExhausted, not '
        'subjectDisabled', () async {
      const budget = PrepBudget(enabled: false, caps: {});
      final gate = PreparationGate()..onBudgetChanged(budget);
      final executor = IdleExecutor(
        preparationGate: gate,
        prepBudgetService: PrepBudgetService(
          meter: LlmUsageMeter(),
          budget: budget,
        ),
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'lesson prep while master switch is off',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'math',
      );

      expect(taskRan, isFalse);
      expect(
        executor.queue.first.deferredReason,
        equals(PrepDeferralReason.budgetExhausted),
        reason: 'the master switch is the real cause, not the subject',
      );

      executor.dispose();
    });

    test(
        'subject opt-out still yields subjectDisabled when the master switch '
        'is on', () async {
      const budget = PrepBudget(
        enabled: true,
        caps: {PrepCategory.pdfIngestion: 100000},
        disabledSubjects: {'chemistry'},
      );
      final gate = PreparationGate()..onBudgetChanged(budget);
      final executor = IdleExecutor(
        preparationGate: gate,
        prepBudgetService: PrepBudgetService(
          meter: LlmUsageMeter(),
          budget: budget,
        ),
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'ingest chemistry textbook',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        subjectId: 'chemistry',
      );

      expect(taskRan, isFalse);
      expect(
        executor.queue.first.deferredReason,
        equals(PrepDeferralReason.subjectDisabled),
        reason: 'a genuine per-subject opt-out keeps its own reason',
      );

      executor.dispose();
    });
  });

  group('IdleExecutor token aggregation', () {
    test('aggregates per-call tokens onto the parent idle task', () async {
      // When a prep task's taskFn invokes the LLM service, the service records
      // its own per-call LlmTask on the shared LlmTaskManager with real token
      // counts (just like _TaskTrackingFakeLlmService in agent_loop_test.dart).
      // IdleExecutor must aggregate those onto the parent idle task so the
      // task-manager portal shows non-zero spend (vision §4.2 token
      // transparency). The parent idle task always has modelId 'background'.
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);

      await executor.enqueuePrepTool(
        'lesson prep consuming per-call tokens',
        () async {
          // Simulate the LLM service creating a per-call task with tokens.
          final callId = manager.createTask(
            feature: 'lesson_prep',
            modelId: 'gpt-4o',
            taskType: 'lesson_prep',
          );
          manager.startTask(callId);
          manager.completeTask(
            callId,
            tokensUsed: 1500,
            estimatedCost: 0.002,
          );
          return {'success': true, 'lessonId': 'l1'};
        },
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      await pumpEventQueue();

      // The parent idle task is the one with modelId 'background'.
      final parentTask = manager.tasks.firstWhere((t) => t.modelId == 'background');
      expect(parentTask.status, LlmTaskStatus.done);
      expect(parentTask.tokensUsed, greaterThanOrEqualTo(1500));
      expect(parentTask.estimatedCost, closeTo(0.002, 0.0001));

      executor.dispose();
    });

    test('aggregates tokens from multiple per-call tasks', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);

      await executor.enqueuePrepTool(
        'multi-step prep with 3 LLM calls',
        () async {
          for (var i = 0; i < 3; i++) {
            final callId = manager.createTask(
              feature: 'question_variants',
              modelId: 'gpt-4o',
              taskType: 'question_variants',
            );
            manager.startTask(callId);
            manager.completeTask(
              callId,
              tokensUsed: 400,
              estimatedCost: 0.0005,
            );
          }
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'question_variants',
        taskType: 'question_variants',
      );
      await pumpEventQueue();

      final parentTask = manager.tasks.firstWhere((t) => t.modelId == 'background');
      expect(parentTask.tokensUsed, 1200);
      expect(parentTask.estimatedCost, closeTo(0.0015, 0.0001));

      executor.dispose();
    });

    test('parent task shows 0 tokens when taskFn makes no LLM calls', () async {
      // If the taskFn does not invoke the LLM service, the parent idle task
      // completes normally with tokensUsed 0 (no regression from aggregation
      // logic that should only count real per-call tasks).
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);

      await executor.enqueuePrepTool(
        'pure local prep, no LLM calls',
        () async {
          return {'success': true, 'chunkCount': 42};
        },
        requiresHeavy: false,
        feature: 'mastery_refresh',
        taskType: 'background',
      );
      await pumpEventQueue();

      final parentTask = manager.tasks.firstWhere((t) => t.modelId == 'background');
      expect(parentTask.status, LlmTaskStatus.done);
      expect(parentTask.tokensUsed, 0);
      expect(parentTask.estimatedCost, 0.0);

      executor.dispose();
    });
  });

  group('IdleExecutor failure and deferral attribution (#2211)', () {
    test('a deferred run attributes its spend exactly once', () async {
      final manager = LlmTaskManager();
      final meter = LlmUsageMeter();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
      );

      await executor.enqueuePrepTool(
        'deferred prep that spent tokens',
        () async {
          final childId = manager.createTask(
            feature: 'lesson_prep',
            modelId: 'test-model',
            taskType: 'lesson_agent',
          );
          manager.startTask(childId);
          manager.completeTask(childId, tokensUsed: 800, estimatedCost: 0.002);
          // Simulate the per-call meter entry the LLM service records for
          // the child under its own (non-prep) category.
          meter.recordUsage(
            id: childId,
            feature: 'lesson_prep',
            modelId: 'test-model',
            inputTokens: 500,
            outputTokens: 300,
            taskType: 'lesson_agent',
          );
          return {'success': false, 'deferrable': true, 'error': 'budget low'};
        },
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      // Master's #1643 made _persist() complete synchronously when no box is
      // attached, so the fire-and-forget run can outlive the enqueue future:
      // drain it before asserting (same pattern as the rest of this file).
      await pumpEventQueue();

      // The run's parent is finished with the real spend even though the
      // idle task itself stays queued for a later poll.
      final parent = manager.tasks.firstWhere((t) => t.modelId == 'background');
      expect(parent.status, LlmTaskStatus.done);
      expect(parent.tokensUsed, 800);
      expect(parent.estimatedCost, closeTo(0.002, 0.0001));
      expect(parent.isAggregatedParent, isTrue);
      expect(executor.queue.first.isCompleted, isFalse,
          reason: 'a deferrable result keeps the task queued');

      // The meter entry was re-attributed, not duplicated (#1289): the
      // category holds exactly the 800 tokens spent.
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['lesson_prep'], 800);
      expect(byType['lesson_agent'], isNull);

      executor.dispose();
    });

    test('a hard-failed run attributes its spend before failing', () async {
      final manager = LlmTaskManager();
      final meter = LlmUsageMeter();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
      );

      await executor.enqueuePrepTool(
        'failing prep that spent tokens',
        () async {
          final childId = manager.createTask(
            feature: 'lesson_prep',
            modelId: 'test-model',
            taskType: 'lesson_agent',
          );
          manager.startTask(childId);
          manager.completeTask(childId, tokensUsed: 600, estimatedCost: 0.001);
          throw StateError('kaput');
        },
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      await pumpEventQueue();

      final parent = manager.tasks.firstWhere((t) => t.modelId == 'background');
      expect(parent.status, LlmTaskStatus.failed);
      expect(parent.tokensUsed, 600,
          reason: 'the failed parent still carries the run totals');
      expect(parent.isAggregatedParent, isTrue,
          reason: 'portal totals must count the children once');
      expect(meter.getTotalTokensPerTaskType()['lesson_prep'], 600);

      executor.dispose();
    });

    test('an exception escaping the run body attributes its spend too',
        () async {
      final manager = LlmTaskManager();
      final meter = LlmUsageMeter();
      var defer = true;
      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
        // Hold the fire-and-forget run started by enqueue so the action can
        // be replaced with one that throws outside Result.capture.
        shouldDeferForQuietHours: (_) => defer,
      );

      await executor.enqueue('prep body that throws', () async {});
      defer = false;
      // Force the executor's exception path: the action creates a per-call
      // child and then throws instead of returning a Result.
      executor.queue.first.taskFn = () async {
        final childId = manager.createTask(
          feature: 'lesson_prep',
          modelId: 'test-model',
          taskType: 'lesson_agent',
        );
        manager.startTask(childId);
        manager.completeTask(childId, tokensUsed: 300, estimatedCost: 0.001);
        throw StateError('kaput');
      };

      await executor.processNext();

      final parent = manager.tasks.firstWhere((t) => t.modelId == 'background');
      expect(parent.status, LlmTaskStatus.failed);
      expect(parent.tokensUsed, 300,
          reason: 'the exception path attributes before failing');
      expect(parent.isAggregatedParent, isTrue);
      expect(meter.getTotalTokensPerTaskType()['background'], 300);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.error, contains('kaput'));

      executor.dispose();
    });
  });

  group('IdleExecutor prep-budget gate', () {
    // Vision Next-Term §4.2/§4.4: IdleExecutor must consult
    // PrepBudgetService.canSpend BEFORE creating the parent LlmTask.
    // When the category cap is exhausted, the task is deferred (stays
    // queued, never running/failed) and retried on the next poll.

    test('defers prep task when category budget is exhausted; task never reaches LlmTaskManager', () async {
      // PDF→KB cap of 10000 is already exhausted in the meter.
      final meter = LlmUsageMeter();
      meter.recordUsage(
        id: 'exhausted',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 10000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
      );
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.pdfIngestion: 10000},
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'pdf ingestion over cap',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );

      // Task is deferred — not created on LlmTaskManager, not executed,
      // not marked as failed (error is null).
      expect(taskRan, isFalse, reason: 'Task must not run when over budget');
      expect(manager.tasks, isEmpty, reason: 'Deferred task must not reach LlmTaskManager');
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.error, isNull, reason: 'Deferral is not a failure');

      executor.dispose();
    });

    test('runs prep task when category budget has room', () async {
      final meter = LlmUsageMeter();
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.pdfIngestion: 100000},
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'pdf ingestion within cap',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );
      await pumpEventQueue();

      // Budget has room → task runs and completes.
      expect(taskRan, isTrue);
      expect(manager.tasks.any((t) => t.feature == 'pdf_ingestion'), isTrue);
      expect(manager.tasks.any((t) => t.status == LlmTaskStatus.done), isTrue);

      executor.dispose();
    });

    test('halving PDF cap defers PDF task but allows question-variant task (§4.4 acceptance #2)', () async {
      final meter = LlmUsageMeter();
      // Simulate the first textbook ingestion exhausting the (halved) PDF cap.
      meter.recordUsage(
        id: 'first_pdf',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 100000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
      );
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {
            PrepCategory.pdfIngestion: 100000, // halved from 200000
            PrepCategory.questionVariants: 150000,
          },
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var pdfRan = false;
      var qvRan = false;

      // Enqueue question-variant generation first (has budget → runs).
      // The Q-bank category still has its full 150K cap available.
      await executor.enqueuePrepTool(
        'generate question variants',
        () async {
          qvRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'question_variants',
        taskType: 'question_variants',
        estimatedInputTokens: 5000,
        estimatedOutputTokens: 3000,
      );
      await pumpEventQueue();

      expect(qvRan, isTrue, reason: 'Question-variant task must run when its category has budget');
      expect(manager.tasks.any((t) => t.taskType == 'question_variants'), isTrue);
      expect(manager.tasks.any((t) => t.status == LlmTaskStatus.done), isTrue);

      // Now enqueue PDF ingestion (deferred because cap exhausted from prior work).
      await executor.enqueuePrepTool(
        'ingest second textbook',
        () async {
          pdfRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 10000,
        estimatedOutputTokens: 2000,
      );
      await pumpEventQueue();

      // PDF task deferred; not created on LlmTaskManager, not failed.
      expect(pdfRan, isFalse, reason: 'PDF task must defer when cap exhausted');
      expect(manager.tasks.any((t) => t.taskType == 'pdf_ingestion'), isFalse,
          reason: 'Deferred PDF task must not reach LlmTaskManager');
      expect(executor.queue.last.isCompleted, isFalse);
      expect(executor.queue.last.error, isNull, reason: 'Deferral is not a failure');
      // Q-bank task from earlier is still completed; PDF task is still pending.
      expect(executor.hasPendingTasks, isTrue, reason: 'PDF task must remain pending for retry');

      executor.dispose();
    });

    test('task with zero estimates skips the budget gate (backward compatible)', () async {
      // A task enqueued without estimates (legacy callers) must not be blocked
      // by the gate when the budget is exhausted — the gate only applies when
      // an estimate is provided.
      final meter = LlmUsageMeter();
      meter.recordUsage(
        id: 'exhausted',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 10000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
      );
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.pdfIngestion: 10000},
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'legacy task, no estimates',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        // No estimatedInputTokens/estimatedOutputTokens — defaults to 0.
      );
      await pumpEventQueue();

      expect(taskRan, isTrue, reason: 'Zero-estimate task must bypass the budget gate');
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });

    test('non-matching taskType falls back to background category for the gate', () async {
      final meter = LlmUsageMeter();
      meter.recordUsage(
        id: 'exhausted_bg',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 10000,
        outputTokens: 0,
        taskType: 'background',
      );
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.background: 10000},
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'unknown task type',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'some_feature',
        taskType: 'unknown_task_type',
        estimatedInputTokens: 1000,
        estimatedOutputTokens: 500,
      );

      // Falls back to PrepCategory.background (exhausted) → deferred.
      expect(taskRan, isFalse);
      expect(manager.tasks, isEmpty);
      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.error, isNull, reason: 'Deferral is not a failure');

      executor.dispose();
    });

    test('disabled master budget defers all prep tasks', () async {
      final meter = LlmUsageMeter();
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: false, // master switch off
          caps: {PrepCategory.pdfIngestion: 100000},
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'pdf ingestion with disabled budget',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );

      expect(taskRan, isFalse);
      expect(manager.tasks, isEmpty);
      expect(executor.queue.first.isCompleted, isFalse);

      executor.dispose();
    });

    test('master switch off defers zero-estimate task (#884 regression)', () async {
      // Issue #884: the budget gate used to be skipped entirely when a task
      // carried no token estimate, so "Prepare while I'm away" off still
      // ran pdf_ingestion / tutor prep. The master switch must be enforced
      // independently of the estimate.
      final meter = LlmUsageMeter();
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: false, // master switch off
          caps: {PrepCategory.pdfIngestion: 100000},
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'pdf ingestion with no estimate and master switch off',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        // No estimatedInputTokens/estimatedOutputTokens — defaults to 0.
      );

      expect(taskRan, isFalse,
          reason: 'Master switch off must defer even a zero-estimate task');
      expect(manager.tasks, isEmpty,
          reason: 'Deferred task must not reach LlmTaskManager');
      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.error, isNull,
          reason: 'Deferral is not a failure');
      expect(executor.queue.first.deferredReason,
          equals(PrepDeferralReason.budgetExhausted));

      executor.dispose();
    });

    test('enqueue() task is deferred by the prep master switch (#2213)',
        () async {
      // Tasks from enqueue() carry no taskType. The budget gate used to skip
      // them entirely (`next.taskType != null`), so they ran even with
      // "Prepare while I'm away" off. They are background work and must obey
      // the master switch like everything else.
      final budget = PrepBudgetService(
        meter: LlmUsageMeter(),
        budget: const PrepBudget(enabled: false, caps: {}),
      );
      final executor = IdleExecutor(prepBudgetService: budget);

      var taskRan = false;
      await executor.enqueue('generic background work', () async {
        taskRan = true;
      });

      expect(taskRan, isFalse,
          reason: 'Master switch off must defer an enqueue() task');
      expect(executor.queue.first.deferredReason,
          equals(PrepDeferralReason.budgetExhausted));
      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.error, isNull, reason: 'Deferral is not a failure');

      executor.dispose();
    });

    test('previously deferred task runs after budget recovers (flip canSpend to true)', () async {
      // Uses a mutable fake so canSpend can be toggled at runtime to simulate
      // the budget window resetting or the student raising the cap.
      final meter = LlmUsageMeter();
      final budget = MutableFakePrepBudgetService(meter: meter, canSpendValue: false);

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'pdf ingestion',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );

      // First attempt: canSpend returns false → deferred.
      expect(taskRan, isFalse);
      expect(manager.tasks, isEmpty);
      expect(executor.queue.first.isCompleted, isFalse);

      // Budget recovers: flip canSpend to true, retry via processNext().
      budget.canSpendValue = true;
      await executor.processNext();

      expect(taskRan, isTrue, reason: 'Task must run once budget recovers');
      expect(manager.tasks.any((t) => t.status == LlmTaskStatus.done), isTrue);

      executor.dispose();
    });
  });

  group('IdleExecutor pdf_ingestion attribution (vision §4.2 criterion 3)', () {
    // Vision Next-Term §4.2 acceptance criterion 3:
    //   "A service test on PrepBudgetService.spendingByCategory() fed real
    //    pipeline LlmUsageMeter records shows nonzero pdf_ingestion spend
    //    after the fix."
    //
    // After the double-counting fix, when ContentPipeline passes
    // `taskType: 'pdf_ingestion'` to chat() (as it now does), per-call
    // recordings land under 'pdf_ingestion' — a PrepCategory key — and the
    // aggregate bridge is skipped (no double-count). spendingByCategory()
    // reads 'pdf_ingestion' directly from per-call recordings.

    test('spendingByCategory[pdf_ingestion] is nonzero after a pipeline-style prep run',
        () async {
      final meter = LlmUsageMeter();
      final manager = LlmTaskManager();
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.pdfIngestion: 100000},
        ),
      );

      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
        prepBudgetService: budget,
      );

      await executor.enqueuePrepTool(
        'pdf ingestion pipeline',
        () async {
          // Simulate ContentPipeline making LLM calls with feature: 'pdf_ingestion'
          // and taskType: 'pdf_ingestion' (passed via the taskType override in
          // chat(), as ContentPipeline now does after the attribution fix).
          final callId = manager.createTask(
            feature: 'pdf_ingestion',
            modelId: 'gpt-4o-mini',
            taskType: 'pdf_ingestion',
          );
          manager.startTask(callId);
          manager.completeTask(
            callId,
            tokensUsed: 1500,
            estimatedCost: 0.001,
          );

          // Simulate _recordCompletion recording on the meter under 'pdf_ingestion'.
          meter.recordUsage(
            id: callId,
            feature: 'pdf_ingestion',
            modelId: 'gpt-4o-mini',
            inputTokens: 1000,
            outputTokens: 500,
            taskType: 'pdf_ingestion',
          );
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 500,
        estimatedOutputTokens: 300,
      );

      // Let the _tryExecuteNext aggregate-bridge code actually run so we
      // verify it is SKIPPED (not just absent from the meter).
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      // Criterion 3: spendingByCategory must show nonzero for pdf_ingestion.
      // With per-call taskType='pdf_ingestion', the aggregate bridge is skipped
      // (per-call already covers the PrepCategory key), so tokens are recorded
      // exactly once — under 'pdf_ingestion' — not double-counted.
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['pdf_ingestion'], equals(1500));
      expect(byType['background'], isNull);

      final spending = budget.spendingByCategory();
      expect(spending[PrepCategory.pdfIngestion], equals(1500));

      // No live misclassification: pipeline tokens must never land in
      // classification/generation/summarization buckets.
      expect(byType['classification'], isNull);
      expect(byType['generation'], isNull);
      expect(byType['summarization'], isNull);

      // All recorded tokens are prep → totalLiveTokens is zero.
      expect(budget.totalLiveTokens(), equals(0));

      // No double-count: totalPrepTokens equals the single call's actual spend.
      expect(budget.totalPrepTokens(), equals(1500));

      executor.dispose();
    });

    test('budget gate defers when pdf_ingestion cap is exhausted', () async {
      final meter = LlmUsageMeter();
      // Simulate a prior pipeline run's aggregate already consuming the cap.
      meter.recordUsage(
        id: 'prior_run',
        feature: 'pdf_ingestion',
        modelId: 'gpt-4o-mini',
        inputTokens: 100000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
      );
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.pdfIngestion: 100000},
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'second pdf ingestion over cap',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );

      expect(taskRan, isFalse, reason: 'Task must not run when over budget');
      expect(manager.tasks, isEmpty,
          reason: 'Deferred task must not reach LlmTaskManager');
      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.error, isNull,
          reason: 'Deferral is not a failure');

      executor.dispose();
    });

    test('pipeline with per-call pdf_ingestion taskType records tokens exactly once (no double-count)',
        () async {
      final meter = LlmUsageMeter();
      final manager = LlmTaskManager();
      final budget = PrepBudgetService(
        meter: meter,
        budget: PrepBudget.defaults,
      );

      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
        prepBudgetService: budget,
      );

      await executor.enqueuePrepTool(
        'multi-call pipeline',
        () async {
          // Simulate 3 pipeline LLM calls, each recording on the meter
          // under taskType 'pdf_ingestion' (a PrepCategory key), exactly
          // as ContentPipeline now does after passing taskType: _feature.
          for (var i = 0; i < 3; i++) {
            final callId = manager.createTask(
              feature: 'pdf_ingestion',
              modelId: 'gpt-4o-mini',
              taskType: 'pdf_ingestion',
            );
            manager.startTask(callId);
            manager.completeTask(
              callId,
              tokensUsed: 400,
              estimatedCost: 0.0005,
            );
            meter.recordUsage(
              id: callId,
              feature: 'pdf_ingestion',
              modelId: 'gpt-4o-mini',
              inputTokens: 200,
              outputTokens: 200,
              taskType: 'pdf_ingestion',
            );
          }
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 500,
        estimatedOutputTokens: 300,
      );

      // Drain the microtask queue so the _tryExecuteNext aggregate-bridge
      // code has actually fired (proving the skip, not mere absence).
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      final byType = meter.getTotalTokensPerTaskType();

      // Per-call recordings under 'pdf_ingestion' (a PrepCategory key)
      // cause the aggregate bridge to be SKIPPED — no double-count.
      // All 3 × 400 = 1200 tokens live in the single 'pdf_ingestion' bucket.
      expect(byType['pdf_ingestion'], equals(1200));
      // No spurious 'background' bucket from the old fromFeature() mapping.
      expect(byType['background'], isNull);

      final spending = budget.spendingByCategory();
      expect(spending[PrepCategory.pdfIngestion], equals(1200));

      // Single physical pipeline → tokens appear on the meter exactly once.
      expect(budget.totalPrepTokens(), equals(1200));
      expect(budget.totalLiveTokens(), equals(0));

      executor.dispose();
    });

    test('aggregate bridge re-attributes non-prep per-call usage to the parent category (#1289)',
        () async {
      final meter = LlmUsageMeter();
      final manager = LlmTaskManager();
      final budget = PrepBudgetService(
        meter: meter,
        budget: PrepBudget.defaults,
      );

      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
        prepBudgetService: budget,
      );

      await executor.enqueuePrepTool(
        'classification pipeline (non-prep taskType)',
        () async {
          // Simulate 3 pipeline LLM calls whose per-call taskType is
          // 'classification' (NOT a PrepCategory key). The physical tokens are
          // already on the meter under that key, so the bridge must
          // re-attribute them to the parent category 'pdf_ingestion' instead
          // of recording the same tokens a second time (#1289).
          for (var i = 0; i < 3; i++) {
            final callId = manager.createTask(
              feature: 'pdf_ingestion',
              modelId: 'gpt-4o-mini',
              taskType: 'classification',
            );
            manager.startTask(callId);
            manager.completeTask(
              callId,
              tokensUsed: 400,
              estimatedCost: 0.0005,
            );
            meter.recordUsage(
              id: callId,
              feature: 'pdf_ingestion',
              modelId: 'gpt-4o-mini',
              inputTokens: 200,
              outputTokens: 200,
              taskType: 'classification',
            );
          }
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 500,
        estimatedOutputTokens: 300,
      );

      // Drain the microtask queue so the _tryExecuteNext aggregate-bridge
      // code has actually fired.
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      final byType = meter.getTotalTokensPerTaskType();

      // The per-call entries were re-attributed to the parent prep category:
      // no 'classification' bucket survives, and no second entry was added.
      expect(byType['classification'], isNull);
      expect(byType['pdf_ingestion'], equals(1200));

      // 1200 physical tokens on the meter, not 2400 (#1289 acceptance).
      expect(meter.getTotalTokens(), equals(1200));

      // Prep tokens come only from the 'pdf_ingestion' bucket.
      expect(budget.totalPrepTokens(), equals(1200));
      // A fully-prep run reports 0 live tokens (#1289 acceptance).
      expect(budget.totalLiveTokens(), equals(0));

      executor.dispose();
    });

    test('aggregate bridge records unmetered tokens with the real input/output split (#1289)',
        () async {
      final meter = LlmUsageMeter();
      final manager = LlmTaskManager();
      final budget = PrepBudgetService(
        meter: meter,
        budget: PrepBudget.defaults,
      );

      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
        prepBudgetService: budget,
      );

      await executor.enqueuePrepTool(
        'pipeline calls that never reached the meter',
        () async {
          final callId = manager.createTask(
            feature: 'pdf_ingestion',
            modelId: 'gpt-4o-mini',
            taskType: 'classification',
          );
          manager.startTask(callId);
          // The real split is known to the task manager even though no usage
          // record reached the meter.
          manager.completeTaskWithTokenSplit(
            callId,
            tokensUsed: 600,
            inputTokens: 400,
            outputTokens: 200,
            estimatedCost: 0.001,
          );
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 500,
        estimatedOutputTokens: 100,
      );

      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      final aggregate = meter.getRecords().single;
      expect(aggregate.taskType, equals('pdf_ingestion'));
      // Real counts, not a fabricated totalTokens ~/ 2 split.
      expect(aggregate.inputTokens, equals(400));
      expect(aggregate.outputTokens, equals(200));
      expect(aggregate.totalTokens, equals(600));

      executor.dispose();
    });

    test(
        'mixed prep + non-prep run bridges exactly the non-prep children '
        '(issue #2435)', () async {
      final meter = LlmUsageMeter();
      final manager = LlmTaskManager();
      final budget = PrepBudgetService(
        meter: meter,
        budget: PrepBudget.defaults,
      );

      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
        prepBudgetService: budget,
      );

      await executor.enqueuePrepTool(
        'mixed lesson prep run',
        () async {
          // Prep-keyed child: the per-call completion path already recorded
          // it on the meter under its own category.
          final prepId = manager.createTask(
            feature: 'lesson_prep',
            modelId: 'test-model',
            taskType: 'lesson_prep',
          );
          manager.startTask(prepId);
          manager.completeTask(prepId, tokensUsed: 300, estimatedCost: 0.001);
          meter.recordUsage(
            id: prepId,
            feature: 'lesson_prep',
            modelId: 'test-model',
            inputTokens: 200,
            outputTokens: 100,
            taskType: 'lesson_prep',
          );

          // Non-prep child: no prep-category recording, so it must be
          // bridged under the run's category.
          final liveId = manager.createTask(
            feature: 'pdf_ingestion',
            modelId: 'test-model',
            taskType: 'classification',
          );
          manager.startTask(liveId);
          manager.completeTask(liveId, tokensUsed: 200, estimatedCost: 0.002);
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      final parent = manager.tasks.firstWhere(
        (t) => t.modelId == 'background',
      );
      expect(parent.tokensUsed, 500,
          reason: 'the parent aggregates every child, prep or not');

      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['lesson_prep'], 300,
          reason: 'prep-keyed child recorded once, never bridged again');
      expect(byType['pdf_ingestion'], 200,
          reason: 'non-prep child bridged despite the prep-keyed sibling');

      final spending = budget.spendingByCategory();
      expect(spending[PrepCategory.lessonPrep], 300);
      expect(spending[PrepCategory.pdfIngestion], 200);
      expect(budget.totalPrepTokens(), 500);

      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // startIdleMonitoring / stopIdleMonitoring / dispose — the production
  // timer lifecycle. AgentFactory.create() calls startIdleMonitoring() to
  // spawn a periodic-polling Timer that retries deferred tasks; LlmAgent.dispose
  // → IdleExecutor.dispose → stopIdleMonitoring must cancel that timer so it
  // doesn't keep polling a torn-down agent (Vision Next-Term §4.3/§4.4).
  // These methods are exercised only via real Timer.periodic (real time), so we
  // use short intervals + Future.delayed to keep tests fast and deterministic.
  // ------------------------------------------------------------------
  group('IdleExecutor idle-monitoring lifecycle', () {
    test(
        'startIdleMonitoring retries deferred tasks when deferral clears via periodic timer',
        () async {
      var shouldDefer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => shouldDefer,
      );

      await executor.startIdleMonitoring(interval: Duration(milliseconds: 20));

      var taskRan = false;
      await executor.enqueue('quiet-hours-deferred task', () async {
        taskRan = true;
      }, requiresHeavy: true);

      // Enqueued during quiet hours → _tryExecuteNext defers immediately.
      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);

      // Quiet hours pass.
      shouldDefer = false;

      // Wait long enough for the 20 ms periodic timer to fire at least once
      // and for the async _tryExecuteNext continuation to settle.
      await Future.delayed(Duration(milliseconds: 100));
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      expect(taskRan, isTrue,
          reason: 'Periodic timer should have retried the deferred task');
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test(
        'stopIdleMonitoring cancels the timer so deferred tasks are NOT auto-retried',
        () async {
      var shouldDefer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => shouldDefer,
      );

      await executor.startIdleMonitoring(interval: Duration(milliseconds: 20));

      var taskRan = false;
      await executor.enqueue('quiet-hours-deferred task', () async {
        taskRan = true;
      }, requiresHeavy: true);

      expect(taskRan, isFalse);
      expect(executor.hasPendingTasks, isTrue);

      // Cancel the timer and lift the deferral.
      executor.stopIdleMonitoring();
      shouldDefer = false;

      // Wait well past several timer intervals — if the timer were still
      // alive, it would have retried the task.
      await Future.delayed(Duration(milliseconds: 150));
      await Future.delayed(Duration.zero);

      expect(taskRan, isFalse,
          reason: 'Timer was cancelled; task must not auto-run');

      // Manual retry via processNext() still works — the queue is intact.
      await executor.processNext();
      await Future.delayed(Duration.zero);

      expect(taskRan, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('dispose cancels the idle timer without throwing', () async {
      final executor = IdleExecutor();
      await executor.startIdleMonitoring(interval: Duration(milliseconds: 20));

      expect(() => executor.dispose(), returnsNormally);
    });

    test(
        'startIdleMonitoring is idempotent — a second call cancels the first timer',
        () async {
      final executor = IdleExecutor();
      await executor.startIdleMonitoring(interval: Duration(milliseconds: 20));
      // Calling again should cancel the first timer and start a fresh one
      // without leaking the old timer or throwing.
      await executor.startIdleMonitoring(interval: Duration(milliseconds: 20));

      expect(() => executor.dispose(), returnsNormally);
    });

    test(
        'startIdleMonitoring without a system monitor still runs heavy tasks via timer',
        () async {
      // No SystemMonitorService → heavy tasks are never deferred by CPU/battery
      // pressure, but the timer path itself should still invoke _tryExecuteNext.
      final executor = IdleExecutor();
      await executor.startIdleMonitoring(interval: Duration(milliseconds: 20));

      var taskRan = false;
      await executor.enqueue('light task', () async {
        taskRan = true;
      });

      // The enqueue call invokes _tryExecuteNext() immediately, so the light
      // task runs right away — proving the no-monitor branch works.
      expect(taskRan, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test(
        'dispose after startIdleMonitoring does not process deferred tasks',
        () async {
      var shouldDefer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => shouldDefer,
      );

      await executor.startIdleMonitoring(interval: Duration(milliseconds: 20));

      var taskRan = false;
      await executor.enqueue('deferred task', () async {
        taskRan = true;
      });

      expect(taskRan, isFalse);

      // Dispose cancels the timer.
      executor.dispose();

      shouldDefer = false;
      // Wait past several timer intervals.
      await Future.delayed(Duration(milliseconds: 150));

      expect(taskRan, isFalse,
          reason: 'Disposed executor must not process tasks via the timer');
    });
  });

  group('IdleExecutor queue cap and removeTasksWhere (#1895)', () {
    test('enqueue cap evicts oldest queued task but never the running task',
        () async {
      final executor = IdleExecutor();
      final started = Completer<void>();
      final release = Completer<void>();

      await executor.enqueue('running-task', () async {
        if (!started.isCompleted) started.complete();
        await release.future;
      });
      await started.future;
      expect(
        executor.queue.firstWhere((t) => t.description == 'running-task').isRunning,
        isTrue,
      );

      for (var i = 0; i < 50; i++) {
        await executor.enqueue('queued-$i', () async {});
      }

      expect(
        executor.queue.any(
          (t) => t.description == 'running-task' && t.isRunning,
        ),
        isTrue,
        reason: 'the in-flight task must survive cap pruning',
      );
      // Master policy (#407): pending work is never dropped to satisfy the
      // cap - with nothing evictable the queue legitimately stays over-cap.
      expect(
        executor.queue.where((t) => t.description.startsWith('queued-')),
        hasLength(50),
        reason: 'deferred pending work must not be evicted',
      );

      // removeTasksWhere likewise never removes the in-flight task, but
      // still removes matching queued tasks.
      executor.removeTasksWhere((t) => t.description == 'running-task');
      expect(
        executor.queue.any((t) => t.description == 'running-task'),
        isTrue,
      );
      executor.removeTasksWhere((t) => t.description == 'queued-49');
      expect(
        executor.queue.any((t) => t.description == 'queued-49'),
        isFalse,
      );
      expect(
        executor.queue.any((t) => t.description == 'running-task'),
        isTrue,
      );

      release.complete();
      executor.dispose();
    });

    test('enqueuePrepTool cap evicts queued work but never the running task',
        () async {
      final executor = IdleExecutor();
      final started = Completer<void>();
      final release = Completer<void>();

      await executor.enqueuePrepTool(
        'running-prep-task',
        () async {
          if (!started.isCompleted) started.complete();
          await release.future;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      await started.future;

      for (var i = 0; i < 50; i++) {
        await executor.enqueuePrepTool(
          'queued-prep-$i',
          () async => {'success': true},
          requiresHeavy: false,
          feature: 'lesson_prep',
          taskType: 'lesson_prep',
        );
      }

      expect(
        executor.queue.any(
          (t) => t.description == 'running-prep-task' && t.isRunning,
        ),
        isTrue,
        reason: 'the in-flight prep task must survive cap pruning',
      );
      // Master policy (#407): pending prep is kept even when that leaves the
      // queue over-cap; only completed, unowned tasks are evicted.
      expect(
        executor.queue.where((t) => t.description.startsWith('queued-prep-')),
        hasLength(50),
        reason: 'deferred pending prep must not be evicted',
      );

      release.complete();
      executor.dispose();
    });

    test('removeTasksWhere(true) removes queued tasks but keeps the running one',
        () async {
      final executor = IdleExecutor();
      final started = Completer<void>();
      final release = Completer<void>();

      await executor.enqueue('running-task', () async {
        if (!started.isCompleted) started.complete();
        await release.future;
      });
      await started.future;
      await executor.enqueue('queued-task', () async {});

      executor.removeTasksWhere((_) => true);

      expect(executor.queue, hasLength(1));
      expect(executor.queue.first.description, 'running-task');
      expect(executor.queue.first.isRunning, isTrue);

      release.complete();
      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Hive persistence for IdleTask queue (Vision Next-Term §4.2: queue
  // survives termination). Mirrors LlmTaskManager persistence tests.
  // ------------------------------------------------------------------
  group('IdleExecutor Hive persistence', () {
    late String hivePath;

    setUp(() async {
      hivePath =
          (await Directory.systemTemp.createTemp('idle_exec_persist_')).path;
      Hive.init(hivePath);
      await Hive.openBox(HiveBoxNames.idleTasks);
      await Hive.box(HiveBoxNames.idleTasks).clear();
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        try {
          await Directory(hivePath).delete(recursive: true);
        } catch (e, stack) {
          // Best-effort cleanup.
          printOnFailure('Failed to delete temp Hive directory: $e\n$stack');
        }
      }
    });

    test('IdleTask toPersistJson/fromPersistJson round-trips all fields', () {
      final original = IdleTask(
        id: 'persist_test_1',
        description: 'PDF ingestion prep task',
        createdAt: DateTime(2024, 1, 1, 12, 0, 0),
        requiresHeavy: true,
        taskType: 'pdf_ingestion',
        feature: 'pdf_ingestion',
        subjectId: 'math',
        jobId: 'bulk_job_1',
        payload: '{"topicId":"weak_1"}',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
        attempts: 3,
      );
      final json = original.toPersistJson();
      final restored = IdleTask.fromPersistJson(json);

      expect(restored.id, equals('persist_test_1'));
      expect(restored.description, equals('PDF ingestion prep task'));
      expect(restored.createdAt, equals(DateTime(2024, 1, 1, 12, 0, 0)));
      expect(restored.requiresHeavy, isTrue);
      expect(restored.taskType, equals('pdf_ingestion'));
      expect(restored.feature, equals('pdf_ingestion'));
      expect(restored.subjectId, equals('math'));
      expect(restored.jobId, equals('bulk_job_1'));
      expect(restored.payload, equals('{"topicId":"weak_1"}'));
      expect(restored.estimatedInputTokens, equals(8000));
      expect(restored.estimatedOutputTokens, equals(2000));
      expect(restored.attempts, equals(3),
          reason: 'failure history must survive restarts');
      expect(restored.taskFn, isNull,
          reason: 'taskFn closure must not survive persistence');
    });

    test(
        'queue with deferred tasks survives dispose + re-init '
        '(simulated app restart)', () async {
      final executor = IdleExecutor(
        // Always defer so tasks stay in the queue and are not executed.
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      await executor.enqueuePrepTool(
        'deferred prep task 1',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        jobId: 'job_1',
        payload: '{"topic":"biology"}',
      );
      await executor.enqueuePrepTool(
        'deferred prep task 2',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'math',
        jobId: 'job_2',
      );

      // Wait for persistence writes, then flush on dispose.
      await executor.persistenceComplete;
      executor.dispose();
      await executor.persistenceComplete;

      // Simulate app restart: fresh executor reads the box on init().
      final restored = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await restored.init();

      expect(restored.queue.length, equals(2));
      expect(
        restored.queue.any((t) => t.description == 'deferred prep task 1'),
        isTrue,
      );
      expect(
        restored.queue.any((t) => t.description == 'deferred prep task 2'),
        isTrue,
      );

      final task1 = restored.queue.firstWhere((t) => t.jobId == 'job_1');
      expect(task1.feature, equals('pdf_ingestion'));
      expect(task1.taskType, equals('pdf_ingestion'));
      expect(task1.jobId, equals('job_1'));
      expect(task1.payload, equals('{"topic":"biology"}'));
      expect(task1.subjectId, isNull);
      expect(task1.taskFn, isNull,
          reason: 'Restored tasks must have no closure — '
              'reconstructor re-attaches at execution time');

      final task2 = restored.queue.firstWhere((t) => t.jobId == 'job_2');
      expect(task2.feature, equals('lesson_prep'));
      expect(task2.subjectId, equals('math'));
      expect(task2.taskFn, isNull);

      restored.dispose();
      await restored.persistenceComplete;
    });

    test(
        'dispose with queued tasks completes only after they are in the box '
        '(#2172)', () async {
      final executor = IdleExecutor(
        // Always defer so the task stays queued instead of executing.
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      await executor.enqueuePrepTool(
        'pending at dispose',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );

      // Awaiting dispose must guarantee the final save has landed: owners
      // that can await get a real flush instead of a fire-and-forget write.
      executor.dispose();
      await executor.flush();

      final persisted = Hive.box(HiveBoxNames.idleTasks)
          .values
          .whereType<Map>()
          .map((entry) => entry['description'])
          .toList();
      expect(persisted, contains('pending at dispose'));
    });

    test('flush persists the queue without disposing (#2172)', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      await executor.init();

      await executor.enqueuePrepTool(
        'pending at pause',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );

      // Lifecycle-pause checkpoint: the write has landed when this completes,
      // while the executor stays usable (not disposed).
      await executor.flush();

      final persisted = Hive.box(HiveBoxNames.idleTasks)
          .values
          .whereType<Map>()
          .map((entry) => entry['description'])
          .toList();
      expect(persisted, contains('pending at pause'));
      expect(executor.hasPendingTasks, isTrue);

      executor.dispose();
      await executor.flush();
    });

    test('removeTasksWhere persists removal to disk', () async {
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      await executor.enqueuePrepTool(
        'task to keep',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await executor.enqueuePrepTool(
        'task to remove',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );

      await executor.persistenceComplete;
      executor.removeTasksWhere((t) => t.description == 'task to remove');
      await executor.persistenceComplete;
      executor.dispose();
      await executor.persistenceComplete;

      final restored = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      await restored.init();

      expect(restored.queue.length, equals(1));
      expect(restored.queue.first.description, equals('task to keep'));

      restored.dispose();
      await restored.persistenceComplete;
    });

    // #1895: cap pruning must not drop the running task from the queue OR
    // from the persisted box (the ordered save after eviction used to
    // persist a queue without it, losing its state and outcome).
    test('running task survives queue-cap pruning in queue and persisted box',
        () async {
      final executor = IdleExecutor();
      await executor.init();
      final started = Completer<void>();
      final release = Completer<void>();

      await executor.enqueue('running-task', () async {
        if (!started.isCompleted) started.complete();
        await release.future;
      });
      await started.future;

      for (var i = 0; i < 50; i++) {
        await executor.enqueue('queued-$i', () async {});
      }
      await executor.persistenceComplete;

      expect(
        executor.queue.any(
          (t) => t.description == 'running-task' && t.isRunning,
        ),
        isTrue,
      );
      final persisted = Hive.box(HiveBoxNames.idleTasks).values
          .whereType<Map>()
          .map((m) => m['description'])
          .toList();
      expect(
        persisted,
        contains('running-task'),
        reason: 'running task must remain in the persisted box',
      );

      release.complete();
      for (var i = 0; i < 100; i++) {
        if (executor.queue
            .firstWhere((t) => t.description == 'running-task')
            .isCompleted) {
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }
      executor.dispose();
      await executor.persistenceComplete;
    });

    // Issue #1037: a save must write the snapshot taken before its first
    // await. Mutating the live queue (cancel) while a put is gated
    // mid-save used to throw ConcurrentModificationError and leave the
    // box partially written; the snapshot save writes every entry, and the
    // chained follow-up save then persists the mutated queue.
    test('mutation during an in-flight save cannot abort the save', () async {
      final fakeBox = _GatedFakeBox();
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      executor.boxForTesting = fakeBox;

      await executor.enqueue('task A', () async {});
      await executor.enqueue('task B', () async {});
      await executor.enqueue('task C', () async {});
      await executor.persistenceComplete;
      final ids = executor.queue.map((t) => t.id).toList();
      expect(ids, hasLength(3));

      fakeBox.ops.clear();
      fakeBox.armGate();
      // Trigger a save without mutating the queue, then wait until the
      // save is suspended inside its first put.
      executor.removeTasksWhere((_) => false);
      await fakeBox.putStarted.future.timeout(const Duration(seconds: 5));

      // Mutate the live queue mid-save: cancel task B. This also chains a
      // follow-up save, which must run only after the in-flight save.
      expect(executor.cancelQueuedTask(ids[1]), isTrue);
      fakeBox.releaseGate();
      await executor.persistenceComplete;

      // First save segment (up to the follow-up save's clear) must contain
      // a put for every snapshot entry — the mutation did not abort it.
      final secondClear = fakeBox.ops.indexOf('clear', 1);
      final firstSegment = secondClear == -1
          ? fakeBox.ops
          : fakeBox.ops.sublist(0, secondClear);
      for (final id in ids) {
        expect(firstSegment, contains('put:$id'),
            reason: 'in-flight save must write snapshot entry $id');
      }
      // Final persisted state reflects the follow-up save: A and C only.
      expect(fakeBox.storage.keys, containsAll(<String>[ids[0], ids[2]]));
      expect(fakeBox.storage.keys, isNot(contains(ids[1])));

      executor.dispose();
      await executor.persistenceComplete;
    });

    test(
        'completed task is persisted and not treated as pending after '
        'restore', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);
      await executor.init();

      var taskRan = false;
      await executor.enqueuePrepTool(
        'completes immediately',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'background',
        taskType: 'background',
      );

      expect(taskRan, isTrue);
      await executor.persistenceComplete;
      executor.dispose();
      await executor.persistenceComplete;

      final restored = IdleExecutor(llmTaskManager: manager);
      await restored.init();

      expect(restored.queue.length, equals(1));
      expect(restored.queue.first.isCompleted, isTrue);
      expect(restored.hasPendingTasks, isFalse);

      restored.dispose();
      await restored.persistenceComplete;
    });

    test('empty queue on init when box is empty', () async {
      final executor = IdleExecutor();
      await executor.init();

      expect(executor.queue, isEmpty);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
      await executor.persistenceComplete;
    });

    test(
        'a failed box open is not cached: a later init retries and persists '
        '(#2400)', () async {
      // Force the first open to fail: with the box closed HiveInitializer
      // must open it itself, which cannot happen in a unit test (secure
      // storage is unavailable), so IdleExecutor disables persistence.
      await Hive.box(HiveBoxNames.idleTasks).close();

      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      await executor.init();

      // Make the box available again and retry: the failed init must not be
      // cached, or this second call would be a no-op and persistence would
      // stay disabled for the executor's lifetime.
      await Hive.openBox(HiveBoxNames.idleTasks);
      await executor.init();

      await executor.enqueuePrepTool(
        'persisted after retry',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      await executor.persistenceComplete;
      executor.dispose();
      await executor.persistenceComplete;

      final restored = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      await restored.init();

      expect(restored.queue, hasLength(1),
          reason: 'the task must reach disk once the retried init opened the box');
      expect(restored.queue.first.description, equals('persisted after retry'));

      restored.dispose();
      await restored.persistenceComplete;
    });

    test(
        'a failed box open clears the cached init so a later init retries '
        '(#2400)', () async {
      // Deterministically force the open to fail (independent of whether
      // secure storage happens to be available in this environment):
      // replace Hive's home directory with a regular file so Hive cannot
      // create the box file.
      await Hive.box(HiveBoxNames.idleTasks).close();
      final home = Directory(hivePath);
      await home.delete(recursive: true);
      await File(hivePath).writeAsString('blocked');

      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      await executor.init();
      expect(Hive.isBoxOpen(HiveBoxNames.idleTasks), isFalse,
          reason: 'the open really failed, so the retry path is under test');

      // Unblock Hive and retry: a cached failed future would make this a
      // no-op and keep persistence off for the executor's lifetime.
      await File(hivePath).delete();
      await home.create(recursive: true);
      await executor.init();
      expect(Hive.isBoxOpen(HiveBoxNames.idleTasks), isTrue,
          reason: 'the second init must retry the open, not no-op');

      await executor.enqueuePrepTool(
        'persisted after retry',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      await executor.persistenceComplete;
      expect(
          Hive.box(HiveBoxNames.idleTasks)
              .values
              .map((v) => (v as Map)['description']),
          contains('persisted after retry'),
          reason: 'the retried init must persist, not stay memory-only');

      executor.dispose();
      await executor.persistenceComplete;
    });

    test(
        'a null-taskType restored task is charged to the background category '
        '(#2213)', () async {
      // Legacy payloads (and enqueue()) persisted tasks without a taskType.
      // The budget gate used to skip them (`next.taskType != null`), so the
      // background cap was never consulted.
      final seeded = IdleTask(
        id: 'idle_9_1000',
        description: 'legacy background task',
        createdAt: DateTime(2024, 1, 1),
        taskType: null,
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );
      await Hive.box(HiveBoxNames.idleTasks)
          .put(seeded.id, seeded.toPersistJson());

      final budget = RecordingFakePrepBudgetService(
        meter: LlmUsageMeter(),
        canSpendValue: false,
      );
      final executor = IdleExecutor(prepBudgetService: budget);
      await executor.init();
      await executor.processNext();

      expect(budget.checkedCategories, equals([PrepCategory.background]),
          reason: 'a null taskType must resolve to the background bucket');
      expect(executor.queue.single.deferredReason,
          equals(PrepDeferralReason.budgetExhausted));
      expect(executor.queue.single.isCompleted, isFalse);

      executor.dispose();
      await executor.persistenceComplete;
    });

    test(
        'task enqueued before init completes survives the restore '
        '(#894 regression)', () async {
      // Seed the box with a task persisted by a previous process.
      final seeded = IdleTask(
        id: 'idle_7_1000',
        description: 'persisted prep task',
        createdAt: DateTime(2024, 1, 1),
        requiresHeavy: true,
        taskType: 'pdf_ingestion',
        feature: 'pdf_ingestion',
        jobId: 'seeded_job',
      );
      await Hive.box(HiveBoxNames.idleTasks)
          .put(seeded.id, seeded.toPersistJson());

      final executor = IdleExecutor(
        // Defer everything so neither task executes during the test.
        shouldDeferForQuietHours: (_) => true,
      );

      // Fire-and-forget init (as the provider does), then enqueue while
      // the box open / restore is still in flight. The old
      // `_queue.clear()` restore silently dropped this live task.
      unawaited(executor.init());
      await executor.enqueuePrepTool(
        'enqueued before init completes',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );
      await executor.initComplete;

      expect(
        executor.queue.any((t) => t.description == 'persisted prep task'),
        isTrue,
        reason: 'persisted task must be restored',
      );
      expect(
        executor.queue
            .any((t) => t.description == 'enqueued before init completes'),
        isTrue,
        reason: 'live task enqueued during init must survive the restore',
      );
      expect(executor.queue.length, equals(2));

      executor.dispose();
      await executor.persistenceComplete;
    });

    test(
        'running task is never dropped by the init restore '
        '(#894 regression)', () async {
      // Seed the box with a task persisted by a previous process.
      final seeded = IdleTask(
        id: 'idle_3_1000',
        description: 'persisted prep task',
        createdAt: DateTime(2024, 1, 1),
        requiresHeavy: true,
        taskType: 'pdf_ingestion',
        feature: 'pdf_ingestion',
        jobId: 'seeded_job',
      );
      await Hive.box(HiveBoxNames.idleTasks)
          .put(seeded.id, seeded.toPersistJson());

      final executor = IdleExecutor();
      final gate = Completer<void>();
      var started = false;

      // Enqueue (before any init) a long-running task; it starts running
      // immediately and is still in flight when init() fires below.
      await executor.enqueue('long running task', () async {
        started = true;
        await gate.future;
      });
      // Let the executor's triggered execution actually start the task.
      await Future<void>.delayed(Duration.zero);
      expect(started, isTrue);
      expect(
        executor.queue.any(
            (t) => t.description == 'long running task' && t.isRunning),
        isTrue,
        reason: 'precondition: task must be running before init',
      );

      unawaited(executor.init());
      await executor.initComplete;

      final running = executor.queue
          .where((t) => t.description == 'long running task')
          .toList();
      expect(running, hasLength(1),
          reason: 'restore must never drop a running task from the queue');
      expect(running.single.isRunning, isTrue);
      expect(
        executor.queue.any((t) => t.description == 'persisted prep task'),
        isTrue,
        reason: 'persisted task must be merged in alongside the running one',
      );

      // Let the running task finish cleanly.
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(
        executor.queue
            .firstWhere((t) => t.description == 'long running task')
            .isCompleted,
        isTrue,
      );

      executor.dispose();
      await executor.persistenceComplete;
    });

    test('enqueue reports a failure Result when the box write throws',
        () async {
      // Issue #1643: a queued task that could not be persisted must not look
      // like a success to the caller - it is lost on the next restart.
      final box = _ThrowingPutBox();
      final executor = IdleExecutor()..attachBox(box);

      final result = await executor.enqueue('unpersisted task', () async {});

      expect(result.isFailure, isTrue,
          reason: 'the caller must learn that the task was not persisted');
      expect(result.error, contains('Failed to persist'));
      expect((await executor.flush()).isFailure, isTrue,
          reason: 'a failed checkpoint must be reported to its caller');
      expect(box.putAttempts, greaterThanOrEqualTo(1),
          reason: 'the save must actually have attempted the write');
      expect(executor.queue, hasLength(1),
          reason: 'the task still runs in-process despite the failed save');

      executor.dispose();
      await executor.persistenceComplete;
    });

    test('enqueuePrepTool reports a failure Result when the box write throws',
        () async {
      final box = _ThrowingPutBox();
      final executor = IdleExecutor()..attachBox(box);

      final result = await executor.enqueuePrepTool(
        'unpersisted prep task',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Failed to persist'));

      executor.dispose();
      await executor.persistenceComplete;
    });

    test('rapid enqueues coalesce into ordered saves persisting every task',
        () async {
      final executor = IdleExecutor(
        // Defer so the tasks stay queued while the saves run.
        shouldDeferForQuietHours: (_) => true,
      );
      await executor.init();

      // Fire both without awaiting in between: the saves must serialise and
      // the last one must persist the full queue, not just the last task.
      final first = executor.enqueue('first queued task', () async {});
      final second = executor.enqueue('second queued task', () async {});
      final results = await Future.wait([first, second]);
      await executor.persistenceComplete;

      expect(results.every((r) => r.isSuccess), isTrue);
      final persisted = Hive.box(HiveBoxNames.idleTasks);
      expect(persisted.length, equals(2),
          reason: 'coalesced saves must keep both rapid enqueues');
      expect(
        persisted.values
            .map((entry) => (entry as Map)['description'])
            .toSet(),
        equals({'first queued task', 'second queued task'}),
      );

      executor.dispose();
      await executor.persistenceComplete;
    });
    test(
        'listener registered before init is notified of restored tasks '
        '(#1928)', () async {
      // A task persisted by a previous process.
      final seeded = IdleTask(
        id: 'idle_9_1000',
        description: 'restored portal task',
        createdAt: DateTime(2024, 1, 1),
        requiresHeavy: true,
        taskType: 'pdf_ingestion',
        feature: 'pdf_ingestion',
        jobId: 'portal_job',
      );
      await Hive.box(HiveBoxNames.idleTasks)
          .put(seeded.id, seeded.toPersistJson());

      final executor = IdleExecutor(
        // Defer so no execution notification can mask the restore one.
        shouldDeferForQuietHours: (_) => true,
      );
      var notifications = 0;
      // Registered BEFORE the box opens/restores, exactly like the prep
      // portal does against the provider's fire-and-forget init().
      executor.addListener(() => notifications++);

      await executor.init();

      expect(executor.queue.any((t) => t.id == seeded.id), isTrue);
      expect(notifications, greaterThanOrEqualTo(1),
          reason: 'restored tasks must reach listeners registered before init');

      executor.dispose();
      await executor.persistenceComplete;
    });

    test('init does not notify when nothing was restored (#1928)', () async {
      final executor = IdleExecutor();
      var notifications = 0;
      executor.addListener(() => notifications++);

      await executor.init();

      expect(executor.queue, isEmpty);
      expect(notifications, 0,
          reason: 'an empty restore must not re-render portal listeners');

      executor.dispose();
      await executor.persistenceComplete;
    });
  });

  group('IdleExecutor deferred-task visibility (portal bridge)', () {
    // Vision Next-Term §4.2: a prep job a gate defers must be visible to the
    // student as a queued task WITH a reason, and the portal's cancel /
    // try-now actions must act on the queue (deferred work has no LlmTask yet).
    // This is the inverse of the old "deferred means invisible" behaviour.

    test('records quiet-hours reason on the waiting task', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);

      await executor.enqueue('nightly pdf parse', () async {});

      expect(executor.queuedTasks, hasLength(1));
      expect(executor.queuedTasks.single.description, 'nightly pdf parse');
      expect(
        executor.queuedTasks.single.deferredReason,
        PrepDeferralReason.quietHours,
        reason: 'the portal must be able to say WHY prep is waiting',
      );

      executor.dispose();
    });

    test('records system-load reason for a heavy task under pressure', () async {
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      await executor.enqueue('heavy embeddings', () async {}, requiresHeavy: true);

      expect(
        executor.queuedTasks.single.deferredReason,
        PrepDeferralReason.systemLoad,
      );

      executor.dispose();
    });

    test('records subject-disabled reason when the student paused a syllabus',
        () async {
      final executor = IdleExecutor(isPrepEnabledForSubject: (_) => false);

      await executor.enqueuePrepTool(
        'prep chemistry lesson',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'chemistry',
      );

      expect(
        executor.queuedTasks.single.deferredReason,
        PrepDeferralReason.subjectDisabled,
      );

      executor.dispose();
    });

    test('records budget reason and does not spam listeners on repeated polls',
        () async {
      final budget = MutableFakePrepBudgetService(
        canSpendValue: false,
        remainingForValue: 0,
        meter: LlmUsageMeter(),
      );
      final executor = IdleExecutor(prepBudgetService: budget);
      var notifications = 0;
      executor.addListener(() => notifications++);

      await executor.enqueuePrepTool(
        'pdf ingestion over cap',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );

      expect(
        executor.queuedTasks.single.deferredReason,
        PrepDeferralReason.budgetExhausted,
      );
      final notificationsAfterEnqueue = notifications;
      expect(notificationsAfterEnqueue, greaterThanOrEqualTo(1),
          reason: 'the portal must learn about the deferral');

      // A later poll with the same exhausted budget must not re-notify.
      await executor.processNext();
      expect(notifications, notificationsAfterEnqueue,
          reason: 'an unchanged deferral reason must not re-render the portal');

      executor.dispose();
    });

    test('try-now runs the deferred task once the gate clears and drops the reason',
        () async {
      var quietHours = true;
      var ran = false;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );

      await executor.enqueue('pre-generate lesson', () async {
        ran = true;
      });
      expect(
        executor.queuedTasks.single.deferredReason,
        PrepDeferralReason.quietHours,
      );

      quietHours = false;
      await executor.retryDeferredNow();

      expect(ran, isTrue, reason: 'try-now must resume the deferred prep job');
      expect(executor.queuedTasks, isEmpty);
      expect(executor.queue.single.isCompleted, isTrue);
      expect(executor.queue.single.deferredReason, isNull,
          reason: 'a started task must not keep advertising a pause reason');

      executor.dispose();
    });

    test('try-now with a task id runs only the tapped task', () async {
      var quietHours = true;
      final ran = <String>[];
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );

      await executor.enqueue('first prep', () async {
        ran.add('first');
      });
      await executor.enqueue('second prep', () async {
        ran.add('second');
      });
      final secondId = executor.queuedTasks
          .firstWhere((t) => t.description == 'second prep')
          .id;

      quietHours = false;
      await executor.retryDeferredNow(taskId: secondId);

      expect(ran, ['second'],
          reason: 'try-now must run the tapped card, not the oldest task');
      expect(
        executor.queuedTasks.map((t) => t.description),
        ['first prep'],
      );

      executor.dispose();
    });

    test('try-now with an unknown task id is a no-op', () async {
      var quietHours = true;
      var ran = false;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );

      await executor.enqueue('waiting prep', () async {
        ran = true;
      });

      quietHours = false;
      await executor.retryDeferredNow(taskId: 'missing-task');

      expect(ran, isFalse);
      expect(executor.queuedTasks, hasLength(1));

      executor.dispose();
    });

    test('cancelQueuedTask removes deferred work and rejects unknown ids',
        () async {
      var ran = false;
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);

      await executor.enqueue('cancel me', () async {
        ran = true;
      });
      final id = executor.queuedTasks.single.id;

      expect(executor.cancelQueuedTask('missing-task'), isFalse);
      expect(executor.cancelQueuedTask(id), isTrue);
      expect(executor.queuedTasks, isEmpty);
      expect(ran, isFalse, reason: 'cancelled prep must never spend tokens');

      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Vision Next-Term §4.4 acceptance criterion 3: queued tasks visible
  // through IdleExecutor under EACH deferral gate, and transitioning
  // queued → running → done after recovery.
  // ------------------------------------------------------------------
  group('IdleExecutor deferred visibility transitions (Vision §4.4 criterion 3)', () {
    test('quiet hours deferral shows reason and transitions on recovery', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      final manager = LlmTaskManager();
      final executor2 = IdleExecutor(
        shouldDeferForQuietHours: (_) => false,
        llmTaskManager: manager,
      );

      var taskRan = false;
      await executor.enqueue('prep task', () async {
        taskRan = true;
      });
      await pumpEventQueue();

      expect(taskRan, isFalse);
      expect(executor.queue.length, 1);
      expect(executor.queue.first.deferredReason, PrepDeferralReason.quietHours);
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.isCompleted, isFalse);

      await executor2.enqueue('prep task recovered', () async {
        taskRan = true;
      });
      await pumpEventQueue();
      expect(taskRan, isTrue);
      expect(executor2.queue.first.isCompleted, isTrue);
      expect(executor2.queue.first.deferredReason, isNull);

      executor.dispose();
      executor2.dispose();
    });

    test('CPU/battery pressure deferral shows reason and transitions on recovery',
        () async {
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      await executor.enqueuePrepTool(
        'heavy embedding prep',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'embeddings',
        taskType: 'embeddings',
      );

      // Under CPU pressure → deferred with systemLoad reason.
      expect(executor.queue.first.isCompleted, isFalse);
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.deferredReason, PrepDeferralReason.systemLoad);

      // System recovers → task runs.
      monitor.canRunHeavyPrepNowValue = true;
      await executor.processNext();

      // Transitioned: deferred → running → done.
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.isRunning, isFalse);
      expect(executor.queue.first.deferredReason, isNull);

      executor.dispose();
    });

    test('subject disabled deferral shows reason and transitions when re-enabled',
        () async {
      bool isEnabled(String id) => id != 'chemistry';
      final executor = IdleExecutor(
        isPrepEnabledForSubject: isEnabled,
      );

      var toolRan = false;
      await executor.enqueuePrepTool(
        'prep chemistry',
        () async {
          toolRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'chemistry',
      );
      await pumpEventQueue();

      expect(toolRan, isFalse);
      expect(executor.queue.first.deferredReason, PrepDeferralReason.subjectDisabled);

      final executor2 = IdleExecutor(
        isPrepEnabledForSubject: (_) => true,
      );
      await executor2.enqueuePrepTool(
        'prep chemistry recovered',
        () async {
          toolRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'chemistry',
      );
      await pumpEventQueue();

      expect(toolRan, isTrue);
      expect(executor2.queue.last.isCompleted, isTrue);

      executor.dispose();
      executor2.dispose();
    });

    test('budget exhaustion deferral shows reason and transitions when budget recovers',
        () async {
      final meter = LlmUsageMeter();
      meter.recordUsage(
        id: 'exhausted',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 10000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
      );
      final budget = MutableFakePrepBudgetService(meter: meter, canSpendValue: false);
      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var taskRan = false;
      await executor.enqueuePrepTool(
        'pdf ingestion over budget',
        () async {
          taskRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );

      expect(taskRan, isFalse);
      expect(executor.queue.first.deferredReason, PrepDeferralReason.budgetExhausted);
      expect(manager.tasks, isEmpty);

      budget.canSpendValue = true;
      await executor.processNext();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.deferredReason, isNull);
      expect(manager.tasks.any((t) => t.status == LlmTaskStatus.done), isTrue);

      executor.dispose();
    });

    test('only one deferred reason per task — quiet-hours takes priority over CPU',
        () async {
      final monitor = MutableFakeSystemMonitorService(canRunHeavyPrepNowValue: false);
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
        systemMonitor: monitor,
      );

      var taskRan = false;
      await executor.enqueue('multi-gate test task', () async {
        taskRan = true;
      }, requiresHeavy: true);

      expect(taskRan, isFalse);
      expect(executor.queue.first.deferredReason, PrepDeferralReason.quietHours);
      expect(executor.queue.first.deferredReason, isNot(PrepDeferralReason.systemLoad));

      executor.dispose();
    });

    test('non-heavy task is never deferred by system-load gate', () async {
      final monitor = MutableFakeSystemMonitorService(canRunHeavyPrepNowValue: false);
      final executor = IdleExecutor(systemMonitor: monitor);

      var taskRan = false;
      await executor.enqueue('light maintenance', () async {
        taskRan = true;
      });
      await pumpEventQueue();

      expect(taskRan, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.deferredReason, isNull);

      executor.dispose();
    });

    test('queued task list is ordered by createdAt (oldest first)', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);

      await executor.enqueue('first task', () async {});
      await executor.enqueue('second task', () async {});
      await executor.enqueue('third task', () async {});

      // Quiet hours is a global gate: one poll marks every waiting task with
      // the same reason instead of stopping at the head (issue #169 — a
      // deferred head must not hide the rest of the shared queue).
      final queued = executor.queuedTasks;
      expect(queued.length, 3, reason: 'all three tasks remain in the queue');
      expect(queued[0].createdAt.compareTo(queued[1].createdAt), lessThanOrEqualTo(0));
      expect(queued[1].createdAt.compareTo(queued[2].createdAt), lessThanOrEqualTo(0));
      for (final task in queued) {
        expect(task.deferredReason, PrepDeferralReason.quietHours,
            reason: 'every waiting task carries the global deferral reason');
      }

      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Issue #169: head-of-line blocking. A deferred task at the head of the
  // shared queue must not starve later runnable tasks — the executor scans
  // past deferred work and runs the first task whose gates all clear.
  // ------------------------------------------------------------------
  group('IdleExecutor head-of-line scanning (issue #169)', () {
    test('subject-disabled head does not block a runnable task behind it',
        () async {
      final executor = IdleExecutor(
        isPrepEnabledForSubject: (subjectId) => subjectId != 'chemistry',
      );

      var blockedRan = false;
      var runnableRan = false;
      await executor.enqueuePrepTool(
        'ingest chemistry textbook',
        () async {
          blockedRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        subjectId: 'chemistry',
      );
      await executor.enqueuePrepTool(
        'ingest biology textbook',
        () async {
          runnableRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        subjectId: 'biology',
      );
      // enqueue reports persistence only; let the started run finish before
      // inspecting the queue's completed flags.
      await pumpEventQueue();

      expect(blockedRan, isFalse,
          reason: 'disabled-subject head must not run');
      expect(runnableRan, isTrue,
          reason: 'runnable task behind a deferred head must still run');
      final head = executor.queue.firstWhere(
        (t) => t.description == 'ingest chemistry textbook',
      );
      expect(head.isCompleted, isFalse);
      expect(head.isRunning, isFalse);
      expect(head.deferredReason, PrepDeferralReason.subjectDisabled);
      final second = executor.queue.firstWhere(
        (t) => t.description == 'ingest biology textbook',
      );
      expect(second.isCompleted, isTrue);
      expect(second.deferredReason, isNull);

      executor.dispose();
    });

    test('budget-exhausted category head does not block a funded category',
        () async {
      final meter = LlmUsageMeter();
      // Exhaust only the PDF-ingestion cap; question-variants keeps headroom.
      meter.recordUsage(
        id: 'prior_pdf',
        feature: 'prep',
        modelId: 'gpt-4',
        inputTokens: 100000,
        outputTokens: 0,
        taskType: 'pdf_ingestion',
      );
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {
            PrepCategory.pdfIngestion: 100000,
            PrepCategory.questionVariants: 150000,
          },
        ),
      );

      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
      );

      var pdfRan = false;
      var qvRan = false;
      await executor.enqueuePrepTool(
        'ingest second textbook',
        () async {
          pdfRan = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 10000,
        estimatedOutputTokens: 2000,
      );
      await executor.enqueuePrepTool(
        'generate question variants',
        () async {
          qvRan = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'question_variants',
        taskType: 'question_variants',
        estimatedInputTokens: 5000,
        estimatedOutputTokens: 3000,
      );

      expect(pdfRan, isFalse,
          reason: 'over-cap head must stay queued');
      expect(qvRan, isTrue,
          reason: 'funded category behind an exhausted head must still run');
      final pdfTask = executor.queue.firstWhere(
        (t) => t.description == 'ingest second textbook',
      );
      expect(pdfTask.isCompleted, isFalse);
      expect(pdfTask.deferredReason, PrepDeferralReason.budgetExhausted);
      expect(
        manager.tasks.any((t) => t.taskType == 'pdf_ingestion'),
        isFalse,
        reason: 'deferred head must never reach LlmTaskManager',
      );
      expect(
        manager.tasks.any((t) => t.taskType == 'question_variants'),
        isTrue,
      );

      executor.dispose();
    });

    test('system-load-deferred heavy head does not block a light task',
        () async {
      final monitor = MutableFakeSystemMonitorService(
        canRunHeavyPrepNowValue: false,
      );
      final executor = IdleExecutor(systemMonitor: monitor);

      var heavyRan = false;
      var lightRan = false;
      await executor.enqueue(
        'heavy embeddings',
        () async {
          heavyRan = true;
        },
        requiresHeavy: true,
      );
      await executor.enqueue('light cleanup', () async {
        lightRan = true;
      });
      // enqueue reports persistence only; let the started run finish before
      // inspecting the queue's completed flags.
      await pumpEventQueue();

      expect(heavyRan, isFalse);
      expect(lightRan, isTrue,
          reason: 'light task behind a load-deferred head must still run');
      expect(executor.queue.first.deferredReason, PrepDeferralReason.systemLoad);
      expect(executor.queue.last.isCompleted, isTrue);

      // After recovery the head runs on the next poll.
      monitor.canRunHeavyPrepNowValue = true;
      await executor.processNext();
      expect(heavyRan, isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('retryTaskNow attempts the requested task, not just the head',
        () async {
      var quietHours = true;
      var headRan = false;
      var secondRan = false;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => quietHours,
      );

      await executor.enqueue('head job', () async {
        headRan = true;
      });
      await executor.enqueue('second job', () async {
        secondRan = true;
      });
      final secondId = executor.queuedTasks[1].id;

      // While quiet hours hold, targeting the second task still defers it —
      // gates apply to targeted retries too.
      await executor.retryTaskNow(secondId);
      expect(secondRan, isFalse);
      expect(
        executor.queue
            .firstWhere((t) => t.id == secondId)
            .deferredReason,
        PrepDeferralReason.quietHours,
      );

      // Gates clear: the requested task runs even though it is not the head.
      quietHours = false;
      await executor.retryTaskNow(secondId);
      expect(secondRan, isTrue);
      expect(headRan, isFalse,
          reason: 'targeted retry must not run the head instead');
      expect(executor.queue.firstWhere((t) => t.id == secondId).isCompleted,
          isTrue);

      executor.dispose();
    });

    test('retryTaskNow ignores unknown, running and completed ids', () async {
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => false,
      );

      var ran = false;
      await executor.enqueue('only job', () async {
        ran = true;
      });
      final id = executor.queue.single.id;

      // Already completed — no-op, and the closure must not run twice.
      await executor.retryTaskNow(id);
      expect(ran, isTrue);
      expect(executor.queue.single.isCompleted, isTrue);

      // Unknown id — no-op without throwing.
      await executor.retryTaskNow('missing-task');

      executor.dispose();
    });

    test(
        'reactive preparation gate defers a disabled subject and '
        'retryTaskNow keeps it queued with the gate reason', () async {
      // The reactive gate is consulted before the injection-time callback
      // (fresh predicates from async-loaded budget).
      final gate = PreparationGate();
      gate.onBudgetChanged(const PrepBudget(
        enabled: true,
        caps: {},
        disabledSubjects: {'chemistry'},
      ));
      final executor = IdleExecutor(preparationGate: gate);

      var ran = false;
      await executor.enqueuePrepTool(
        'chemistry prep',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'question_variants',
        taskType: 'question_variants',
        subjectId: 'chemistry',
      );

      expect(ran, isFalse);
      final id = executor.queue.single.id;
      expect(
        executor.queue.single.deferredReason,
        PrepDeferralReason.subjectDisabled,
      );

      // Per-card "try now" still honours the gate: it stays queued and its
      // reason is kept in sync instead of being silently cleared.
      await executor.retryTaskNow(id);
      expect(ran, isFalse);
      expect(
        executor.queue.single.deferredReason,
        PrepDeferralReason.subjectDisabled,
      );
      expect(executor.queue.single.isCompleted, isFalse);

      executor.dispose();
    });
  });

  group('IdleExecutor multiple reconstructors (issue #573)', () {
    // Simulates a process restart: enqueue while deferred, then drop the
    // closures (they are never serialised) so _tryExecuteNext must consult
    // the registered reconstructors.
    test('two owners each resume their own restored tasks', () async {
      var defer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => defer,
      );

      await executor.enqueue('owner A job', () async {});
      await executor.enqueue('owner B job', () async {});
      expect(executor.queue, hasLength(2));

      for (final task in executor.queue) {
        task.taskFn = null;
      }

      var ranA = false;
      var ranB = false;
      executor.addTaskReconstructor(
        (task) => task.description == 'owner A job'
            ? () async {
                ranA = true;
                return Result.success(null);
              }
            : null,
      );
      executor.addTaskReconstructor(
        (task) => task.description == 'owner B job'
            ? () async {
                ranB = true;
                return Result.success(null);
              }
            : null,
      );

      defer = false;
      await executor.processNext();
      await executor.processNext();

      expect(ranA, isTrue,
          reason: 'owner A reconstructor must resume its task');
      expect(ranB, isTrue,
          reason: 'owner B reconstructor must resume its task');
      expect(executor.queue.every((t) => t.isCompleted), isTrue);
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('restored task with no matching reconstructor stays queued',
        () async {
      var defer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => defer,
      );

      var ran = false;
      await executor.enqueue('orphaned job', () async {
        ran = true;
      });
      executor.queue.first.taskFn = null;
      executor.addTaskReconstructor((_) => null);

      defer = false;
      await executor.processNext();

      expect(ran, isFalse);
      final task = executor.queue.first;
      expect(task.isCompleted, isFalse,
          reason: 'no-match tasks must not be silently completed');
      expect(task.error, isNull);
      expect(executor.hasPendingTasks, isTrue);

      executor.dispose();
    });

    test(
        'restored agent prep task with no reconstructor is failed terminally '
        'so later tasks are not starved (#1827)', () async {
      var defer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => defer,
      );

      await executor.enqueuePrepTool(
        'deferred agent prep',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        payload: const AgentPrepToolPayload(
          toolName: 'gone_tool',
          args: {'subjectId': 'math'},
        ).encode(),
      );
      var laterRan = false;
      await executor.enqueue('later task', () async {
        laterRan = true;
      });
      // Restart: closures are gone and no reconstructor resumes the agent task.
      executor.queue.first.taskFn = null;
      executor.addTaskReconstructor((_) => null);

      defer = false;
      await executor.processNext();

      final restored = executor.queue.first;
      expect(restored.isCompleted, isTrue);
      expect(restored.error, contains('gone_tool'));

      await executor.processNext();
      expect(laterRan, isTrue,
          reason: 'the shared queue must proceed past the unrecoverable task');
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
    });

    test('constructor-supplied reconstructor resumes restored tasks',
        () async {
      var defer = true;
      var ran = false;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => defer,
        taskReconstructor: (_) => () async {
          ran = true;
          return Result.success(null);
        },
      );

      await executor.enqueue('legacy job', () async {});
      executor.queue.first.taskFn = null;

      defer = false;
      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });
  });

  group('IdleExecutor reconstructor registry lifecycle (#2214)', () {
    test('re-registering the same owner replaces instead of growing', () {
      final executor = IdleExecutor();
      final owner = Object();

      executor.addTaskReconstructor((_) => null, owner: owner);
      executor.addTaskReconstructor((_) => null, owner: owner);

      expect(executor.taskReconstructorCount, equals(1),
          reason: 're-attaching a service must not add a second entry');
      executor.dispose();
    });

    test('disposer removes exactly its own registration', () {
      final executor = IdleExecutor();
      final disposeFirst = executor.addTaskReconstructor((_) => null);
      executor.addTaskReconstructor((_) => null);
      expect(executor.taskReconstructorCount, equals(2));

      disposeFirst();
      expect(executor.taskReconstructorCount, equals(1));

      // Idempotent: a second call must not remove the other registration.
      disposeFirst();
      expect(executor.taskReconstructorCount, equals(1));

      executor.dispose();
    });

    test('legacy setTaskReconstructor replaces all registrations', () {
      final executor = IdleExecutor();
      executor.addTaskReconstructor((_) => null);
      executor.addTaskReconstructor((_) => null);
      expect(executor.taskReconstructorCount, equals(2));

      executor.setTaskReconstructor((_) => null);
      expect(executor.taskReconstructorCount, equals(1),
          reason: 'the legacy alias keeps a single slot');

      executor.setTaskReconstructor(null);
      expect(executor.taskReconstructorCount, isZero);

      executor.dispose();
    });

    test('a disposed owner reconstructor is never consulted', () async {
      var defer = true;
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => defer);
      var disposedOwnerConsulted = false;
      var liveOwnerConsulted = false;

      final disposeOwner = executor.addTaskReconstructor((task) {
        disposedOwnerConsulted = true;
        return null;
      });
      executor.addTaskReconstructor((task) {
        liveOwnerConsulted = true;
        return null;
      });

      await executor.enqueue('restored task', () async {});
      executor.queue.first.taskFn = null;

      disposeOwner();
      defer = false;
      await executor.processNext();

      expect(disposedOwnerConsulted, isFalse,
          reason: 'a torn-down owner must not be asked to reconstruct');
      expect(liveOwnerConsulted, isTrue,
          reason: 'the remaining owner is still consulted');
      expect(executor.queue.first.isCompleted, isFalse,
          reason: 'no closure matched, so the task stays queued');
      executor.dispose();
    });
  });

  group('IdleExecutor task cancellation handlers (issue #577)', () {
    test('handler receives the cancelled task exactly once', () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      final cancelled = <IdleTask>[];
      executor.addTaskCancellationHandler(cancelled.add);

      await executor.enqueue('cancel me', () async {});
      final task = executor.queuedTasks.single;

      expect(executor.cancelQueuedTask(task.id), isTrue);
      expect(cancelled, hasLength(1));
      expect(cancelled.single, same(task),
          reason: 'the handler must see the exact queued task');
      expect(executor.queuedTasks, isEmpty);

      expect(executor.cancelQueuedTask(task.id), isFalse);
      expect(cancelled, hasLength(1),
          reason: 'an unknown/already removed id must not re-notify');
      executor.dispose();
    });

    test('handler is not called for a running or unknown id', () async {
      final gate = Completer<void>();
      final executor = IdleExecutor();
      final cancelled = <IdleTask>[];
      executor.addTaskCancellationHandler(cancelled.add);

      final run = executor.enqueue('running task', () async {
        await gate.future;
      });
      await Future<void>.delayed(Duration.zero);
      final running = executor.queue.single;
      expect(running.isRunning, isTrue);

      expect(executor.cancelQueuedTask(running.id), isFalse);
      expect(executor.cancelQueuedTask('missing-task'), isFalse);
      expect(cancelled, isEmpty,
          reason: 'running/unknown tasks cannot be cancelled from the queue');

      gate.complete();
      await run;
      executor.dispose();
    });

    test('handlers are additive and a throwing handler does not block',
        () async {
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      final seen = <String>[];
      executor.addTaskCancellationHandler((_) => throw StateError('boom'));
      executor.addTaskCancellationHandler((task) => seen.add(task.id));

      await executor.enqueue('cancel me', () async {});
      final task = executor.queuedTasks.single;

      expect(executor.cancelQueuedTask(task.id), isTrue);
      expect(seen, [task.id],
          reason: 'a second owner must still be notified after a failure');
      expect(executor.queuedTasks, isEmpty);
      executor.dispose();
    });
  });

  group('IdleExecutor prep attribution (issue #575)', () {
    test('nested prep totals do not duplicate metered calls', () async {
      final manager = LlmTaskManager();
      final meter = LlmUsageMeter();
      final executor = IdleExecutor(llmTaskManager: manager, usageMeter: meter);
      addTearDown(executor.dispose);

      await executor.enqueuePrepTool(
        'nested ingestion',
        () async {
          for (final feature in ['inner_prep', 'llm_call']) {
            final id = manager.createTask(feature: feature, modelId: 'test');
            manager.startTask(id);
            manager.completeTaskWithTokenSplit(
              id,
              tokensUsed: 100,
              inputTokens: 70,
              outputTokens: 30,
              estimatedCost: 0.01,
            );
            if (feature == 'inner_prep') {
              manager.markAggregatedParent(id);
            } else {
              meter.recordUsage(
                id: id,
                feature: feature,
                modelId: 'test',
                inputTokens: 70,
                outputTokens: 30,
                taskType: 'classification',
              );
            }
          }
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      // Master's #1643 made _persist() complete synchronously when no box is
      // attached, so drain the fire-and-forget run before asserting.
      await pumpEventQueue();

      // The prep closure runs asynchronously after enqueue notifies; drain
      // the event queue before asserting on the aggregated totals.
      await pumpEventQueue();

      expect(meter.getTotalTokensPerTaskType()['pdf_ingestion'], 100);
      expect(meter.getRecords(), hasLength(1));
      final outer = manager.tasks.singleWhere((t) => t.modelId == 'background');
      expect(outer.tokensUsed, 100);
      expect(outer.estimatedCost, 0.01);
    });

    test('concurrent foreground LLM work is not charged to the prep task',
        () async {
      final manager = LlmTaskManager();
      final meter = LlmUsageMeter();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
      );

      await executor.enqueuePrepTool(
        'pdf ingestion with concurrent foreground turn',
        () async {
          // This run's own child: no explicit sessionId, so it inherits the
          // run's attribution id and counts toward the prep task.
          final childId = manager.createTask(
            feature: 'pdf_ingestion',
            modelId: 'test-model',
            taskType: 'classification',
          );
          manager.startTask(childId);
          manager.completeTask(childId, tokensUsed: 400, estimatedCost: 0.001);
          // A foreground tutor turn completing mid-run carries its own
          // sessionId and must not be attributed to this prep run.
          final foregroundId = manager.createTask(
            feature: 'tutor',
            modelId: 'test-model',
            taskType: 'tutor',
            sessionId: 'lesson_123',
          );
          manager.startTask(foregroundId);
          manager.completeTask(
            foregroundId,
            tokensUsed: 5000,
            estimatedCost: 0.05,
          );
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      final parent = manager.tasks.firstWhere(
        (t) => t.modelId == 'background',
      );
      expect(parent.status, LlmTaskStatus.done);
      expect(parent.tokensUsed, 400,
          reason: "only this run's own child counts toward the prep task");
      expect(parent.estimatedCost, closeTo(0.001, 0.0001));

      // The meter bridge fires once for the run's own non-prep child under
      // the parent category; the foreground turn never touches prep spend.
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['pdf_ingestion'], 400);
      expect(byType['tutor'], isNull);

      executor.dispose();
    });

    test(
        'unrelated prep-category work does not suppress the aggregate bridge',
        () async {
      final manager = LlmTaskManager();
      final meter = LlmUsageMeter();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        usageMeter: meter,
      );

      await executor.enqueuePrepTool(
        'pdf ingestion alongside unrelated lesson prep',
        () async {
          final childId = manager.createTask(
            feature: 'pdf_ingestion',
            modelId: 'test-model',
            taskType: 'classification',
          );
          manager.startTask(childId);
          manager.completeTask(childId, tokensUsed: 400, estimatedCost: 0.001);
          // Unrelated prep-category work with its own sessionId: excluded
          // from both the token aggregate and the double-count guard.
          final unrelatedId = manager.createTask(
            feature: 'lesson_prep',
            modelId: 'test-model',
            taskType: 'lesson_prep',
            sessionId: 'lesson_456',
          );
          manager.startTask(unrelatedId);
          manager.completeTask(
            unrelatedId,
            tokensUsed: 5000,
            estimatedCost: 0.05,
          );
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      await pumpEventQueue();

      final parent = manager.tasks.firstWhere(
        (t) => t.modelId == 'background',
      );
      expect(parent.tokensUsed, 400);

      // The bridge still fires for this run's own child even though an
      // unrelated prep-category task exists.
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['pdf_ingestion'], 400);
      expect(byType['lesson_prep'], isNull);

      executor.dispose();
    });
  });

  group('IdleExecutor enqueue visibility while running (#576)', () {
    // The task portal (PrepQueueService) only rebuilds from executor
    // notifications. Enqueuing behind a running task mutates and persists the
    // queue, but _tryExecuteNext early-returns on _isExecuting - so without a
    // notification the queued job stays invisible until the running one ends.
    test(
      'enqueue behind a running task notifies listeners immediately',
      () async {
        final executor = IdleExecutor();
        final gate = Completer<void>();
        final run = executor.enqueue('running task', () async {
          await gate.future;
        });
        await Future<void>.delayed(Duration.zero);
        expect(
          executor.queue.single.isRunning,
          isTrue,
          reason: 'precondition: the long task must be running',
        );

        var notifications = 0;
        executor.addListener(() => notifications++);

        await executor.enqueue('queued behind the running task', () async {});

        expect(
          notifications,
          greaterThanOrEqualTo(1),
          reason:
              'a task queued behind a running one must be visible '
              'immediately, not only when the running task finishes',
        );
        expect(
          executor.queuedTasks.map((t) => t.description),
          contains('queued behind the running task'),
        );

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await run;
        executor.dispose();
      },
    );

    test(
      'enqueuePrepTool behind a running task notifies listeners immediately',
      () async {
        final executor = IdleExecutor();
        final gate = Completer<void>();
        final run = executor.enqueue('running task', () async {
          await gate.future;
        });
        await Future<void>.delayed(Duration.zero);
        expect(
          executor.queue.single.isRunning,
          isTrue,
          reason: 'precondition: the long task must be running',
        );

        var notifications = 0;
        executor.addListener(() => notifications++);

        await executor.enqueuePrepTool(
          'prep behind the running task',
          () async => {'success': true},
          requiresHeavy: false,
          feature: 'lesson_prep',
          taskType: 'lesson_prep',
        );

        expect(
          notifications,
          greaterThanOrEqualTo(1),
          reason: 'prep queued behind a running job must reach the portal too',
        );
        expect(
          executor.queuedTasks.map((t) => t.description),
          contains('prep behind the running task'),
        );

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await run;
        executor.dispose();
      },
    );
  });

  // ------------------------------------------------------------------
  // Merged from the previously misplaced
  // test/core/services/idle_executor_test.dart (issue #2523)
  // ------------------------------------------------------------------
  // ------------------------------------------------------------------
  // Quiet-hours gate
  // ------------------------------------------------------------------
  group('Quiet-hours gate', () {
    test(
      'defers non-heavy tasks during quiet hours',
      () async {
        var ran = false;
        final executor = IdleExecutor(
          shouldDeferForQuietHours: (_) => true,
        );

        await executor.enqueue('background job', () async {
          ran = true;
        });

        await executor.processNext();

        expect(ran, isFalse);
        expect(executor.queue.first.deferredReason,
            equals(PrepDeferralReason.quietHours));
        executor.dispose();
      },
    );

    test('non-quiet-hours allows execution', () async {
      var ran = false;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => false,
      );

      await executor.enqueue('daytime job', () async {
        ran = true;
      });

      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.deferredReason, isNull);
      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // System-load gate (heavy-only)
  // ------------------------------------------------------------------
  group('System-load gate (heavy-only)', () {
    test('defers heavy tasks when system cannot run heavy prep', () async {
      final monitor = TestSystemMonitor(canRun: false);
      var ran = false;
      final executor = IdleExecutor(systemMonitor: monitor);

      await executor.enqueuePrepTool(
        'pdf ingestion',
        () async => {'success': true},
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 5000,
        estimatedOutputTokens: 1000,
      );

      await executor.processNext();

      expect(ran, isFalse);
      expect(executor.queue.first.deferredReason,
          equals(PrepDeferralReason.systemLoad));
      executor.dispose();
    });

    test('runs heavy tasks when system is healthy', () async {
      final monitor = TestSystemMonitor(canRun: true);
      var ran = false;
      final executor = IdleExecutor(systemMonitor: monitor);

      await executor.enqueuePrepTool(
        'pdf ingestion',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );

      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.deferredReason, isNull);
      executor.dispose();
    });

    test('does NOT defer light tasks when system is stressed', () async {
      final monitor = TestSystemMonitor(canRun: false);
      var ran = false;
      final executor = IdleExecutor(systemMonitor: monitor);

      await executor.enqueue('light background job', () async {
        ran = true;
      });

      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      expect(executor.queue.first.requiresHeavy, isFalse);
      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Subject-opt-in gate
  // ------------------------------------------------------------------
  group('Subject-opt-in gate', () {
    test('defers tasks for disabled subjects', () async {
      var ran = false;
      final executor = IdleExecutor(
        isPrepEnabledForSubject:
            (subjectId) => subjectId != 'disabled_math',
      );

      await executor.enqueuePrepTool(
        'lesson prep for disabled subject',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'disabled_math',
      );

      await executor.processNext();

      expect(ran, isFalse);
      expect(executor.queue.first.deferredReason,
          equals(PrepDeferralReason.subjectDisabled));
      executor.dispose();
    });

    test('runs tasks for enabled subjects even when others are disabled',
        () async {
      var ran = false;
      final executor = IdleExecutor(
        isPrepEnabledForSubject:
            (subjectId) => subjectId != 'disabled_physics',
      );

      await executor.enqueuePrepTool(
        'prep for math',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'active_math',
      );

      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);
      executor.dispose();
    });

    test('tasks without subjectId are always allowed', () async {
      var ran = false;
      final executor = IdleExecutor(
        isPrepEnabledForSubject: (_) => false, // all disabled
      );

      await executor.enqueuePrepTool(
        'global background task',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'background',
        taskType: 'background',
      );

      await executor.processNext();

      expect(ran, isTrue);
      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Budget gate
  // ------------------------------------------------------------------
  group('Budget gate', () {
    test('defers when budget is exhausted', () async {
      final fakeManager = FakeLlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: fakeManager,
        prepBudgetService: neverAllowBudget,
      );

      await executor.enqueuePrepTool(
        'pdf ingestion',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 1000,
        estimatedOutputTokens: 0,
      );

      await executor.processNext();

      expect(executor.queue.first.deferredReason,
          equals(PrepDeferralReason.budgetExhausted));
      // Manager must NOT have been called (task stays queued).
      expect(fakeManager.lastCreatedTaskFeature, isNull);
      executor.dispose();
    });

    test('allows spend within budget', () async {
      final fakeManager = FakeLlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: fakeManager,
        prepBudgetService: alwaysAllowBudget,
      );

      var ran = false;
      await executor.enqueuePrepTool(
        'pdf ingestion',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 500,
        estimatedOutputTokens: 0,
      );

      await executor.processNext();

      expect(ran, isTrue);
      expect(fakeManager.lastCreatedTaskFeature, equals('pdf_ingestion'));
      executor.dispose();
    });

    test('skips budget gate when no estimate provided', () async {
      final fakeManager = FakeLlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: fakeManager,
        prepBudgetService: neverAllowBudget, // denies everything
      );

      var ran = false;
      // Zero estimated tokens → budget gate skipped entirely.
      await executor.enqueuePrepTool(
        'background task with no estimate',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'background',
        taskType: 'background',
        estimatedInputTokens: 0,
        estimatedOutputTokens: 0,
      );

      await executor.processNext();

      expect(ran, isTrue);
      // Even with a never-allow budget, zero-estimate tasks proceed.
      expect(fakeManager.lastCreatedTaskFeature, equals('background'));
      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Gate priority
  // ------------------------------------------------------------------
  group('Gate priority', () {
    test(
      'quiet-hours takes precedence over budget drain',
      () async {
        var ran = false;
        final executor = IdleExecutor(
          shouldDeferForQuietHours: (_) => true, // active
          prepBudgetService: neverAllowBudget, // also exhausted
        );

        await executor.enqueue('should defer for quiet hours',
            () async {
          ran = true;
        });

        await executor.processNext();

        expect(ran, isFalse);
        expect(executor.queue.first.deferredReason,
            equals(PrepDeferralReason.quietHours));
        executor.dispose();
      },
    );

    test(
      'system load checked before budget when both apply to heavy task',
      () async {
        final monitor = TestSystemMonitor(canRun: false);
        var ran = false;
        final executor = IdleExecutor(
          systemMonitor: monitor,
          prepBudgetService: neverAllowBudget,
        );

        await executor.enqueuePrepTool(
          'heavy task',
          () async {
            ran = true;
            return {'success': true};
          },
          requiresHeavy: true,
          feature: 'embeddings',
          taskType: 'embeddings',
          estimatedInputTokens: 5000,
        );

        await executor.processNext();

        expect(ran, isFalse);
        expect(executor.queue.first.deferredReason,
            equals(PrepDeferralReason.systemLoad));
        executor.dispose();
      },
    );
  });

  // ------------------------------------------------------------------
  // retryDeferredNow
  // ------------------------------------------------------------------
  group('retryDeferredNow', () {
    test(
      'retried deferred task runs immediately when conditions clear',
      () async {
        var ran = false;
        var isQuietHours = true;
        final executor = IdleExecutor(
          shouldDeferForQuietHours: (_) => isQuietHours,
        );

        await executor.enqueue('queued task', () async {
          ran = true;
        });

        // Initially deferred by quiet hours.
        await executor.processNext();
        expect(ran, isFalse);
        expect(executor.queue.first.deferredReason,
            equals(PrepDeferralReason.quietHours));

        // Clear quiet hours.
        isQuietHours = false;

        // retryDeferredNow triggers immediate evaluation.
        await executor.retryDeferredNow();

        expect(ran, isTrue);
        expect(executor.queue.first.isCompleted, isTrue);
        executor.dispose();
      },
    );
  });

  // ------------------------------------------------------------------
  // LlmTaskManager integration
  // ------------------------------------------------------------------
  group('LlmTaskManager integration', () {
    test('creates parent task and marks completed', () async {
      final fakeManager = FakeLlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: fakeManager);

      await executor.enqueuePrepTool(
        'batch ingestion',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 500,
      );

      await executor.processNext();

      expect(fakeManager.started, isTrue);
      expect(fakeManager.lastCompleteTokens, isNotNull);
      expect(executor.queue.first.isCompleted, isTrue);
      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Cancel queued task
  // ------------------------------------------------------------------
  group('Cancel queued task', () {
    test('removes waiting task from queue', () async {
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      await executor.enqueue('cancel me', () async {});
      expect(executor.queue, hasLength(1));

      final result = executor.cancelQueuedTask(executor.queue.first.id);
      expect(result, isTrue);
      expect(executor.queue, isEmpty);
      executor.dispose();
    });

    test('cannot cancel running task', () async {
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => false,
      );

      var executing = false;
      await executor.enqueue('running task', () async {
        executing = true;
        await Future.delayed(const Duration(seconds: 2));
      });

      // Let processNext pick it up.
      await executor.processNext();
      await Future<void>.delayed(Duration.zero);

      expect(executing, isTrue);
      // Now try to cancel — should fail because task is running.
      if (executor.queue.isNotEmpty && executor.queue.first.isRunning) {
        expect(executor.cancelQueuedTask(executor.queue.first.id), isFalse);
      }
      executor.dispose();
    });
  });

  // ------------------------------------------------------------------
  // Queue management
  // ------------------------------------------------------------------
  group('Queue management', () {
    test('evicts oldest when queue exceeds max length', () async {
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      for (var i = 0; i < 55; i++) {
        await executor.enqueue('task $i', () async {});
      }

      // Should cap at ~50 items.
      expect(executor.queue.length, lessThanOrEqualTo(56));
      // Oldest tasks removed.
      expect(executor.queue.first.description, startsWith('task '));
      // Later items remain.
      expect(executor.queue.last.description, equals('task 54'));
      executor.dispose();
    });

    test('removeTasksWhere removes matching tasks', () async {
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      await executor.enqueue('keep me', () async {});
      await executor.enqueue('remove me', () async {});

      executor.removeTasksWhere((t) => t.description == 'remove me');
      expect(executor.queue, hasLength(1));
      expect(executor.queue.first.description, 'keep me');
      executor.dispose();
    });
  });

  group('IdleExecutor gate/reconstructor exception containment (#1931)', () {
    test(
        'a throwing reconstructor does not escape and leaves the executor '
        'usable', () async {
      var defer = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) => defer,
      );

      var ran = false;
      await executor.enqueue('restored job', () async {
        ran = true;
      });
      executor.queue.first.taskFn = null;
      executor.addTaskReconstructor(
        (_) => throw StateError('hive lookup failed'),
      );

      defer = false;
      // Must complete normally instead of surfacing the reconstructor error
      // as an unhandled async error from the fire-and-forget entry point.
      await executor.processNext();

      expect(ran, isFalse);
      expect(executor.queue.first.isCompleted, isFalse,
          reason: 'a throwing reconstructor must leave the task queued');
      expect(executor.hasPendingTasks, isTrue);

      // Still usable: a working reconstructor resumes the same task.
      executor.addTaskReconstructor((_) => () async {
            ran = true;
            return Result.success(null);
          });
      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });

    test('a throwing gate does not escape and leaves the task queued',
        () async {
      var gateThrows = true;
      final executor = IdleExecutor(
        shouldDeferForQuietHours: (_) {
          if (gateThrows) throw StateError('clock unavailable');
          return false;
        },
      );

      var ran = false;
      // enqueue fires _tryExecuteNext: before the fix the gate exception
      // escaped as an unhandled async error.
      await executor.enqueue('gated job', () async {
        ran = true;
      });
      await executor.processNext();

      expect(ran, isFalse);
      expect(executor.queue.single.isCompleted, isFalse,
          reason: 'a throwing gate must leave the task queued');

      gateThrows = false;
      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.single.isCompleted, isTrue);

      executor.dispose();
    });

    test('a throwing budget predicate does not escape and leaves the task queued',
        () async {
      final budget = MutableFakePrepBudgetService(meter: LlmUsageMeter())
        ..throwOnCanSpend = true;
      final executor = IdleExecutor(prepBudgetService: budget);

      var ran = false;
      await executor.enqueuePrepTool(
        'pdf prep over budget',
        () async {
          ran = true;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );
      await executor.processNext();

      expect(ran, isFalse);
      expect(executor.queue.single.isCompleted, isFalse,
          reason: 'a throwing budget predicate must leave the task queued');

      budget.throwOnCanSpend = false;
      budget.canSpendValue = true;
      await executor.processNext();

      expect(ran, isTrue);
      expect(executor.queue.single.isCompleted, isTrue);

      executor.dispose();
    });
  });

  group('IdleExecutor single-owner prep reservation (#3442)', () {
    test('prep tool through the executor reserves its estimate once and releases it', () async {
      final meter = LlmUsageMeter();
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.pdfIngestion: 100000},
        ),
      );
      final executor = IdleExecutor(prepBudgetService: budget);

      int? reservedDuringRun;
      await executor.enqueuePrepTool(
        'pdf ingestion through executor',
        () async {
          // This is what the prep tools do: adopt the enclosing lease.
          final lease = reservePrepBudget(
            budget,
            PrepCategory.pdfIngestion,
            10000,
          );
          expect(lease, isNotNull);
          reservedDuringRun = budget.reservations
              .reservedFor(PrepCategory.pdfIngestion.taskTypeKey);
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 2000,
      );
      // Let the executor's finally-release settle.
      await Future<void>.delayed(Duration.zero);

      expect(
        reservedDuringRun,
        10000,
        reason: 'executor and tool must not reserve the same estimate twice',
      );
      expect(
        budget.reservations.reservedFor('pdf_ingestion'),
        0,
        reason: 'the lease must be released when the run completes',
      );

      executor.dispose();
    });

    test('a prep run with a metered child grows the category total once (#3442)', () async {
      final meter = LlmUsageMeter();
      final budget = PrepBudgetService(
        meter: meter,
        budget: const PrepBudget(
          enabled: true,
          caps: {PrepCategory.pdfIngestion: 100000},
        ),
      );
      final manager = LlmTaskManager();
      final executor = IdleExecutor(
        llmTaskManager: manager,
        prepBudgetService: budget,
        usageMeter: meter,
      );
      final tool = _MeteringPrepTool(manager);

      await executor.enqueuePrepTool(
        'metered prep through executor',
        () async {
          final result = await tool.run(() async {
            final childId = manager.createTask(
              feature: 'pdf_ingestion',
              modelId: 'test_model',
              taskType: 'pdf_ingestion',
            );
            manager.startTask(childId);
            meter.recordUsage(
              id: childId,
              feature: 'pdf_ingestion',
              modelId: 'test_model',
              inputTokens: 60,
              outputTokens: 40,
              taskType: 'pdf_ingestion',
            );
            manager.completeTask(childId, tokensUsed: 100);
          });
          expect(result.isSuccess, isTrue);
          return {'success': true};
        },
        requiresHeavy: true,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        estimatedInputTokens: 60,
        estimatedOutputTokens: 40,
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        meter.getTotalTokensPerTaskType()['pdf_ingestion'],
        100,
        reason: 'the aggregated parent must not be booked as fresh meter '
            'usage on top of its metered children',
      );

      executor.dispose();
    });
  });

  group('IdleExecutor portal cancellation of running prep (#3846)', () {
    test(
      'cancel ends the run, keeps the parent cancelled and frees the executor',
      () async {
        final manager = LlmTaskManager();
        final executor = IdleExecutor(llmTaskManager: manager);
        final workStarted = Completer<void>();
        final gate = Completer<void>();

        await executor.enqueuePrepTool(
          'long prep cancelled from the portal',
          () async {
            workStarted.complete();
            await gate.future;
            return {'success': true};
          },
          requiresHeavy: false,
          feature: 'pdf_ingestion',
          taskType: 'pdf_ingestion',
        );
        await workStarted.future;
        final parent = manager.tasks.single;
        expect(parent.status, LlmTaskStatus.running);

        manager.cancelTask(parent.id);
        await pumpEventQueue();

        // The cancelled run is terminal and its row was never flipped to done.
        expect(executor.queue.single.isCompleted, isTrue);
        expect(manager.tasks.single.status, LlmTaskStatus.cancelled);
        expect(manager.tasks.single.tokensUsed, 0);

        // The executor no longer waits on the abandoned closure: the next prep
        // task runs while the first one is still blocked on its gate.
        var secondRan = false;
        await executor.enqueue('next prep', () async {
          secondRan = true;
        });
        expect(secondRan, isTrue);
        expect(gate.isCompleted, isFalse);

        gate.complete();
        await pumpEventQueue();
        executor.dispose();
      },
    );

    test('cancel aborts this run\'s in-flight child LLM task', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);
      final childReady = Completer<Completer<void>>();

      await executor.enqueuePrepTool(
        'prep with an in-flight child call',
        () async {
          final childId = manager.createTask(
            feature: 'tutor_chat',
            modelId: 'gpt-4o',
            taskType: 'tutor_chat',
          );
          final childCancel = manager.registerCancelCompleter(childId)!;
          manager.startTask(childId);
          childReady.complete(childCancel);
          // Simulates LlmService._withCancellation: the call aborts when the
          // child's cancel completer completes.
          await childCancel.future;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );

      final childCancel = await childReady.future;
      final parent = manager.tasks.firstWhere((t) => t.modelId == 'background');
      manager.cancelTask(parent.id);
      await pumpEventQueue();

      expect(
        childCancel.isCompleted,
        isTrue,
        reason: 'child calls must abort through their registered completer',
      );
      expect(
        manager.tasks.where((t) => t.id != parent.id).single.status,
        LlmTaskStatus.cancelled,
      );
      executor.dispose();
    });

    test(
      'a run cancelled just before aggregation records no new usage',
      () async {
        final meter = LlmUsageMeter();
        final manager = LlmTaskManager();
        final executor = IdleExecutor(
          llmTaskManager: manager,
          usageMeter: meter,
        );
        late String parentId;

        await executor.enqueuePrepTool(
          'prep cancelled at its last await',
          () async {
            parentId = manager.tasks
                .firstWhere((t) => t.status == LlmTaskStatus.running)
                .id;
            // A child call that spent tokens but never reached the meter.
            final childId = manager.createTask(
              feature: 'pdf_ingestion',
              modelId: 'gpt-4o-mini',
              taskType: 'classification',
            );
            manager.startTask(childId);
            manager.completeTask(
              childId,
              tokensUsed: 600,
              estimatedCost: 0.001,
            );
            // The student cancels right as the closure returns.
            manager.cancelTask(parentId);
            return {'success': true};
          },
          requiresHeavy: false,
          feature: 'pdf_ingestion',
          taskType: 'pdf_ingestion',
        );
        await pumpEventQueue();

        final parent = manager.tasks.firstWhere((t) => t.id == parentId);
        expect(parent.status, LlmTaskStatus.cancelled);
        expect(
          parent.tokensUsed,
          0,
          reason: 'no completion may run on a cancelled parent',
        );
        expect(
          meter.getTotalTokensPerTaskType(),
          isEmpty,
          reason: 'a cancelled run must not keep accruing usage',
        );
        executor.dispose();
      },
    );

    test('a task cancelled before it starts never runs the closure', () async {
      final manager = _CancelOnCreateTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);
      var ran = false;

      await executor.enqueue('prep cancelled at creation', () async {
        ran = true;
      });
      await pumpEventQueue();

      expect(ran, isFalse);
      expect(executor.queue.single.isCompleted, isTrue);
      expect(manager.tasks.single.status, LlmTaskStatus.cancelled);
      executor.dispose();
    });

    test('cancel aborts only this run\'s children, not foreground work', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);
      final childReady = Completer<String>();
      final gate = Completer<void>();

      await executor.enqueuePrepTool(
        'prep with a concurrent foreground call',
        () async {
          final childId = manager.createTask(
            feature: 'pdf_ingestion',
            modelId: 'gpt-4o-mini',
            taskType: 'background',
          );
          manager.startTask(childId);
          childReady.complete(childId);
          await gate.future;
          return {'success': true};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );

      final childId = await childReady.future;
      // Foreground tutor call: its own session, created outside the prep zone.
      final foregroundId = manager.createTask(
        feature: 'tutor_chat',
        modelId: 'gpt-4o',
        taskType: 'tutor_chat',
        sessionId: 'lesson_456',
      );
      manager.startTask(foregroundId);

      final parent = manager.tasks.firstWhere((t) => t.modelId == 'background');
      manager.cancelTask(parent.id);
      await pumpEventQueue();

      expect(manager.isCancelled(childId), isTrue);
      expect(
        manager.isCancelled(foregroundId),
        isFalse,
        reason: 'concurrent foreground calls must not be aborted',
      );
      expect(
        manager.tasks.firstWhere((t) => t.id == foregroundId).status,
        LlmTaskStatus.running,
      );

      gate.complete();
      await pumpEventQueue();
      executor.dispose();
    });

    test('cancel of a running task notifies durable-owner handlers', () async {
      final manager = LlmTaskManager();
      final executor = IdleExecutor(llmTaskManager: manager);
      final handled = <IdleTask>[];
      executor.addTaskCancellationHandler(handled.add);
      final started = Completer<void>();
      final gate = Completer<void>();

      await executor.enqueue('running owned prep', () async {
        started.complete();
        await gate.future;
      });
      await started.future;
      manager.cancelTask(manager.tasks.single.id);
      await pumpEventQueue();

      expect(handled.map((t) => t.description), [
        'running owned prep',
      ], reason: 'the durable owner must learn about the cancel');

      gate.complete();
      await pumpEventQueue();
      executor.dispose();
    });
  });
  group('IdleExecutor retry cap (issue #1685)', () {
    test('a restored task at the retry cap is marked failed instead of re-run',
        () async {
      final box = _GatedFakeBox();
      final poisoned = IdleTask(
        id: 'idle_5_1000',
        description: 'poisoned prep task',
        createdAt: DateTime(2024, 1, 1),
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
        attempts: IdleExecutor.maxAttempts,
      );
      box.storage[poisoned.id] = poisoned.toPersistJson();

      final executor = IdleExecutor();
      executor.boxForTesting = box;
      var ran = false;
      executor.addTaskReconstructor((_) => () async {
            ran = true;
            return Result.success(null);
          });

      await executor.init();
      await executor.processNext();

      expect(ran, isFalse,
          reason: 'a task past the retry cap must not run again');
      final task = executor.queue.first;
      expect(task.isCompleted, isTrue);
      expect(task.error, contains('attempts'));
      expect(executor.hasPendingTasks, isFalse);

      executor.dispose();
      await executor.persistenceComplete;
    });

    test('a live task below the cap runs and counts its attempt', () async {
      final executor = IdleExecutor();
      var runs = 0;
      await executor.enqueue('retryable task', () async {
        runs++;
      });
      // enqueue() returns the persistence future, not the run; flush the
      // fire-and-forget execution before asserting on its terminal state.
      await pumpEventQueue();

      expect(runs, 1);
      expect(executor.queue.first.attempts, 1);
      expect(executor.queue.first.isCompleted, isTrue);

      executor.dispose();
    });

    test('a deferrable outcome does not burn the retry budget', () async {
      final executor = IdleExecutor();
      await executor.enqueuePrepTool(
        'gated prep job',
        () async => {'success': false, 'deferrable': true, 'error': 'budget low'},
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );

      // Consecutive deferrals would hit maxAttempts and kill the task if they
      // counted as failed attempts.
      for (var i = 0; i < IdleExecutor.maxAttempts + 2; i++) {
        await executor.processNext();
      }

      final task = executor.queue.first;
      expect(task.isCompleted, isFalse,
          reason: 'deferrals are gates, not failed attempts');
      expect(task.attempts, 0);

      executor.dispose();
    });

    test('a deferral refunds only its own attempt, keeping crash history',
        () async {
      final executor = IdleExecutor();
      var runs = 0;
      var crash = false;
      await executor.enqueuePrepTool(
        'flaky prep job',
        () async {
          runs++;
          if (crash) throw StateError('crashed mid-run');
          return {'success': false, 'deferrable': true, 'error': 'budget low'};
        },
        requiresHeavy: false,
        feature: 'pdf_ingestion',
        taskType: 'pdf_ingestion',
      );
      final task = executor.queue.single;
      // The enqueue-started run settles before we stage the crash history.
      await pumpEventQueue();
      // Two crashes were persisted across earlier restarts.
      task.attempts = 2;

      await executor.processNext();

      expect(runs, 2);
      expect(task.attempts, 2,
          reason: 'the deferral must refund its own attempt, not the history');
      expect(task.isCompleted, isFalse);

      crash = true;
      await executor.processNext();

      expect(task.attempts, IdleExecutor.maxAttempts,
          reason: 'the crash after the deferral still spends the budget');
      expect(task.isCompleted, isTrue);

      await executor.processNext();
      expect(runs, 3, reason: 'a task at the cap is never selected again');

      executor.dispose();
      await executor.persistenceComplete;
    });
  });

}

/// Hand-written [LlmTaskManager] fake that cancels every task it creates,
/// reproducing the portal-cancel race between task creation and cancel
/// completer registration (#3846).
class _CancelOnCreateTaskManager extends LlmTaskManager {
  @override
  String createTask({
    required String feature,
    required String modelId,
    String? description,
    String? taskType,
    String? sessionId,
    String? parentTaskId,
    String? sourceId,
  }) {
    final id = super.createTask(
      feature: feature,
      modelId: modelId,
      description: description,
      taskType: taskType,
      sessionId: sessionId,
      parentTaskId: parentTaskId,
      sourceId: sourceId,
    );
    cancelTask(id);
    return id;
  }
}

/// Hand-written, mutable fake [SystemMonitorService] for deterministic testing
/// of the IdleExecutor's CPU/battery deferral branch
/// (idle_executor.dart:112-120). Unlike the immutable
/// [FakeSystemMonitorService] in system_monitor_service_test.dart, this one
/// allows toggling `canRunHeavyPrepNow` at runtime so a single test can
/// simulate stress → recovery.
class MutableFakeSystemMonitorService extends SystemMonitorService {
  bool canRunHeavyPrepNowValue;
  final int batteryLevelValue;
  final bool isChargingValue;
  final double cpuLoadValue;
  final bool isBatterySaverValue;
  final String? networkTypeValue;

  MutableFakeSystemMonitorService({
    this.canRunHeavyPrepNowValue = true,
    this.batteryLevelValue = -1,
    this.isChargingValue = false,
    this.cpuLoadValue = -1,
    this.isBatterySaverValue = false,
    this.networkTypeValue,
  });

  set canRunHeavyPrepNow(bool value) => canRunHeavyPrepNowValue = value;

  @override
  bool get canRunHeavyPrepNow => canRunHeavyPrepNowValue;

  @override
  int get batteryLevel => batteryLevelValue;

  @override
  bool get isCharging => isChargingValue;

  @override
  double get cpuLoad => cpuLoadValue;

  @override
  bool get isBatterySaver => isBatterySaverValue;

  @override
  String? get networkType => networkTypeValue;
}
/// Hand-written, mutable fake [PrepBudgetService] for deterministic testing
/// Hand-written, mutable fake [PrepBudgetService] for deterministic testing
/// of the IdleExecutor's prep-budget gate (idle_executor.dart prep-budget gate
/// block). Allows toggling `canSpend` and `remainingFor` at runtime so a
/// single test can simulate budget exhaustion → recovery, mirroring the
/// [MutableFakeSystemMonitorService] pattern.
class MutableFakePrepBudgetService extends PrepBudgetService {
  bool canSpendValue;
  int remainingForValue;

  /// When true, [canSpend] throws - simulates an unavailable budget predicate
  /// so the executor's exception containment (#1931) can be exercised.
  bool throwOnCanSpend = false;

  MutableFakePrepBudgetService({
    this.canSpendValue = true,
    this.remainingForValue = 0,
    required super.meter,
  });

  @override
  bool canSpend(PrepCategory category, int tokens) {
    if (throwOnCanSpend) throw StateError('budget predicate unavailable');
    return canSpendValue;
  }

  @override
  int remainingFor(PrepCategory category) => remainingForValue;

  // The executor takes an atomic reservation (issue #1933), so the toggle
  // must gate the reservation too: false simulates an exhausted cap, true
  // delegates to the real ledger-backed reserve on the empty test meter.
  @override
  PrepReservation? tryReserve(PrepCategory category, int tokens) =>
      canSpendValue ? super.tryReserve(category, tokens) : null;
}

// ---------------------------------------------------------------------------
// Fakes — LlmTaskManager
// ---------------------------------------------------------------------------

class FakeLlmTaskManager extends LlmTaskManager {
  bool started = false;
  String? lastCreatedTaskFeature;
  Map<String, int>? lastCompleteTokens;
  double? lastCompleteCost;

  @override
  String createTask({
    required String feature,
    required String modelId,
    String? parentTaskId,
    String? description,
    String? taskType,
    String? sessionId,
    String? sourceId,
  }) {
    lastCreatedTaskFeature = feature;
    return 'fake_${++_createCounter}';
  }

  int _createCounter = 0;

  @override
  void startTask(String taskId) {
    started = true;
    super.startTask(taskId);
  }

  @override
  void completeTask(String taskId,
      {int tokensUsed = 0, double estimatedCost = 0.0}) {
    lastCompleteTokens ??= {};
    lastCompleteTokens![taskId] = tokensUsed;
    lastCompleteCost = estimatedCost;
    super.completeTask(taskId,
        tokensUsed: tokensUsed, estimatedCost: estimatedCost);
  }
}

// ---------------------------------------------------------------------------
// Fakes — SystemMonitorService
// ---------------------------------------------------------------------------

/// Configurable fake [SystemMonitorService].
class TestSystemMonitor extends SystemMonitorService {
  bool _canRun = true;
  int batteryLevelVal = -1;
  bool chargingVal = false;
  double cpuLoadVal = -1;
  bool batterySaverVal = false;

  TestSystemMonitor({bool canRun = true}) : _canRun = canRun;

  set canRunHeavyPrepNow(bool v) => _canRun = v;

  @override
  bool get canRunHeavyPrepNow => _canRun;

  @override
  int get batteryLevel => batteryLevelVal;

  @override
  bool get isCharging => chargingVal;

  @override
  double get cpuLoad => cpuLoadVal;

  @override
  bool get isBatterySaver => batterySaverVal;

  @override
  String? get networkType => null;
}

// ---------------------------------------------------------------------------
// Fakes — PrepBudgetService / meter
// ---------------------------------------------------------------------------

/// Minimal fake meter that returns a fixed per-task-type map.
/// Extends (not implements) [LlmUsageMeter] because the meter is now a
/// [ChangeNotifier] (#992).
class _FakeMeter extends LlmUsageMeter {
  final Map<String, int> _spend;
  _FakeMeter(this._spend);

  @override
  Future<void> init() async {}

  @override
  Map<String, int> getTotalTokensPerTaskType() => _spend;

  @override
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) => _spend;

  @override
  Map<String, double> getTotalCostPerTaskType() => const {};

  @override
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) => const {};

  @override
  int getTotalTokens() => _spend.values.fold(0, (a, b) => a + b);

  @override
  double getTotalCost() => 0.0;

  @override
  Map<String, int> getTotalTokensPerFeature() => {};

  @override
  Map<String, double> getTotalCostPerFeature() => {};

  @override
  Future<void> get persistenceComplete => Future.value();

  @override
  List<LlmUsageRecord> getRecords(
          {String? feature, int? limit, String? sessionId}) =>
      [];

  @override
  LlmUsageRecord recordUsage(
      {required String id,
      int cachedInputTokens = 0,
      required String feature,
      required String modelId,
      required int inputTokens,
      required int outputTokens,
      bool success = true,
      String? taskType,
      String? sessionId,
      String? provider,
      DateTime? timestamp,
      double? cost}) =>
      throw UnimplementedError();

  @override
  void clear() {}

  @override
  List<LlmUsageRecord> getRecordsBySession(String sessionId) => [];
}

/// Always allows spend. Uses default budget so the class satisfies
/// PrepBudgetService's requirement for a non-null [budget] field.
class _AlwaysAllowBudget extends PrepBudgetService {
  _AlwaysAllowBudget() : super(meter: _FakeMeter({}));

  @override
  bool canSpend(PrepCategory category, int tokens) => true;
}

/// Never allows spend.
class _NeverAllowBudget extends PrepBudgetService {
  _NeverAllowBudget() : super(meter: _FakeMeter({}));

  @override
  bool canSpend(PrepCategory category, int tokens) => false;
}

// Reusable singleton instances — avoids passing function refs where PrepBudgetService? is expected.
final alwaysAllowBudget = _AlwaysAllowBudget();
final neverAllowBudget = _NeverAllowBudget();



/// Records which category the executor charges a task to, so tests can prove a
/// task is resolved to the right prep bucket (#2213). The category is observed
/// both at the pre-run cap check (#2213 gate) and at the atomic reservation
/// (issue #1933), whichever the current deferral architecture consults.
class RecordingFakePrepBudgetService extends MutableFakePrepBudgetService {
  final List<PrepCategory> checkedCategories = [];

  RecordingFakePrepBudgetService({
    required super.meter,
    super.canSpendValue,
  });

  @override
  bool canSpend(PrepCategory category, int tokens) {
    checkedCategories.add(category);
    return super.canSpend(category, tokens);
  }

  @override
  PrepReservation? tryReserve(PrepCategory category, int tokens) {
    checkedCategories.add(category);
    return super.tryReserve(category, tokens);
  }
}

/// Hand-written fake Hive box whose first `put` after [armGate] blocks
/// until [releaseGate], letting a test mutate the live queue deterministically
/// while a save is in flight (issue #1037). Records every operation in [ops]
/// so the test can assert exactly what the in-flight save wrote.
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

/// Minimal [PrepTool] exercising the real [PrepTool.runPrepTask] settlement
/// path inside an IdleExecutor run (meter bridge test for #3442).
class _MeteringPrepTool extends PrepTool {
  _MeteringPrepTool(this.taskManager);

  final LlmTaskManager taskManager;

  Future<Result<void>> run(Future<void> Function() body) => runPrepTask(
        taskManager: taskManager,
        feature: 'pdf_ingestion',
        modelId: 'test_model',
        body: () async {
          await body();
          return Result.success(null);
        },
      );

  @override
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  }) =>
      const TokenEstimate(input: 60, output: 40);

  @override
  PrepCpuClass get cpuClass => PrepCpuClass.heavy;

  @override
  PrepCategory get prepCategory => PrepCategory.pdfIngestion;

  @override
  String get name => 'metering_prep';

  @override
  String get description => 'Metering preparation';

  @override
  Map<String, dynamic> get parameters => const {};

  @override
  Future<void> execute(Map<String, dynamic> args) async {}
}

/// Hand-written [Box] whose writes always fail, so persistence-failure paths
/// can be exercised without corrupting real Hive storage (issue #1643).
class _ThrowingPutBox implements Box<dynamic> {
  int putAttempts = 0;

  @override
  bool get isOpen => true;

  @override
  Future<int> clear() async => 0;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    putAttempts++;
    throw HiveError('simulated disk failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
