import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/features/llm_tasks/services/llm_task_service.dart';
import 'package:studyking/features/mentor/services/tools/prep_tool.dart';

class _PrepTool extends PrepTool {
  _PrepTool(this.cpuClass, {this.taskManager});

  @override
  final PrepCpuClass cpuClass;

  final LlmTaskManager? taskManager;

  /// Exposes the shared completion contract (#405) to the tests.
  Future<Result<T>> run<T>(Future<Result<T>> Function() body) => runPrepTask(
    taskManager: taskManager,
    feature: 'test_prep',
    modelId: 'test_model',
    body: body,
  );

  @override
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  }) => const TokenEstimate(input: 160, output: 40);
  @override
  PrepCategory get prepCategory => PrepCategory.lessonPrep;
  @override
  String get name => 'test';
  @override
  String get description => 'Test preparation';
  @override
  Map<String, dynamic> get parameters => const {};
  @override
  Future<void> execute(Map<String, dynamic> args) async {}
}

void main() {
  test('budget includes both input and output tokens', () {
    expect(_PrepTool(PrepCpuClass.heavy).estimateTokens({}).total, 200);
  });

  test('only light tasks default to offline execution', () {
    expect(_PrepTool(PrepCpuClass.light).needsNetwork, isFalse);
    expect(_PrepTool(PrepCpuClass.medium).needsNetwork, isTrue);
    expect(_PrepTool(PrepCpuClass.heavy).needsNetwork, isTrue);
  });

  group('runPrepTask (#405 completion contract)', () {
    LlmTask parentOf(LlmTaskManager tm) =>
        tm.tasks.singleWhere((t) => t.feature == 'test_prep');

    test('keeps the task running until the body settles', () async {
      final tm = LlmTaskManager();
      final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);
      final completer = Completer<Result<void>>();

      final run = tool.run(() => completer.future);
      await Future<void>.delayed(Duration.zero);
      expect(
        parentOf(tm).status,
        LlmTaskStatus.running,
        reason: 'completion-before-check must not be expressible',
      );

      completer.complete(Result.success(null));
      expect((await run).isSuccess, isTrue);
      expect(parentOf(tm).status, LlmTaskStatus.done);
    });

    test('completes with the actual child usage, not the estimate', () async {
      final tm = LlmTaskManager();
      final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);

      final result = await tool.run(() async {
        final child = tm.createTask(feature: 'llm_call', modelId: 'gpt-4o');
        tm.startTask(child);
        tm.completeTaskWithTokenSplit(
          child,
          tokensUsed: 42,
          inputTokens: 30,
          outputTokens: 12,
          estimatedCost: 0.5,
        );
        return Result.success('ok');
      });

      expect(result.data, 'ok');
      final parent = parentOf(tm);
      expect(parent.status, LlmTaskStatus.done);
      expect(
        parent.tokensUsed,
        42,
        reason: 'estimate is 200; the task must book the real usage',
      );
      expect(parent.inputTokens, 30);
      expect(parent.outputTokens, 12);
      expect(parent.estimatedCost, 0.5);
    });

    test('nested prep settles the leaf token split and cost once', () async {
      final tm = LlmTaskManager();
      final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);
      final result = await tool.run(() => tool.run(() async {
        final child = tm.createTask(feature: 'llm_call', modelId: 'gpt-4o');
        tm.startTask(child);
        tm.completeTaskWithTokenSplit(
          child,
          tokensUsed: 42,
          inputTokens: 30,
          outputTokens: 12,
          estimatedCost: 0.5,
        );
        return Result.success('ok');
      }));

      expect(result.data, 'ok');
      final parents = tm.tasks.where((t) => t.isAggregatedParent);
      expect(parents, hasLength(2));
      for (final parent in parents) {
        expect(parent.tokensUsed, 42);
        expect(parent.inputTokens, 30);
        expect(parent.outputTokens, 12);
        expect(parent.estimatedCost, 0.5);
      }
    });

    test('fails the task with the body error and never completes it', () async {
      final tm = LlmTaskManager();
      final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);

      final result = await tool.run<String>(
        () async => Result.failure('generation exploded'),
      );

      expect(result.isFailure, isTrue);
      final parent = parentOf(tm);
      expect(parent.status, LlmTaskStatus.failed);
      expect(parent.tokensUsed, 0);
      expect(parent.error, contains('generation exploded'));
    });

    test('ignores tasks that predate the run', () async {
      final tm = LlmTaskManager();
      final before = tm.createTask(feature: 'old_work', modelId: 'gpt-4o');
      tm.completeTaskWithTokenSplit(before, tokensUsed: 99);
      final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);

      await tool.run(() async => Result.success(null));

      expect(parentOf(tm).tokensUsed, 0);
    });

    test(
      'counts only its own attribution session when one was stamped',
      () async {
        final tm = LlmTaskManager();
        final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);
        late int parentTokens;

        await runZoned(() async {
          await tool.run(() async {
            final mine = tm.createTask(feature: 'llm_call', modelId: 'gpt-4o');
            tm.completeTaskWithTokenSplit(mine, tokensUsed: 10);
            final foreground = tm.createTask(
              feature: 'tutor',
              modelId: 'gpt-4o',
              sessionId: 'lesson-9',
            );
            tm.completeTaskWithTokenSplit(foreground, tokensUsed: 90);
            return Result.success(null);
          });
          parentTokens = parentOf(tm).tokensUsed;
        }, zoneValues: {prepAttributionKey: 'prep-run-1'});

        expect(
          parentTokens,
          10,
          reason: 'concurrent foreground work is never charged to the run',
        );
      },
    );

    test(
      'portal totals count the settled run once when foreground work overlaps',
      () async {
        final tm = LlmTaskManager();
        final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);
        final service = LlmTaskService(manager: tm);

        await runZoned(() async {
          await tool.run(() async {
            final mine = tm.createTask(feature: 'llm_call', modelId: 'gpt-4o');
            tm.startTask(mine);
            tm.completeTaskWithTokenSplit(
              mine,
              tokensUsed: 42,
              inputTokens: 30,
              outputTokens: 12,
              estimatedCost: 0.5,
            );
            // Concurrent foreground work overlapping the run window: it is
            // not charged to the parent (different session) but it is real
            // spend that totals must keep.
            final foreground = tm.createTask(
              feature: 'tutor',
              modelId: 'gpt-4o',
              sessionId: 'lesson-9',
            );
            tm.startTask(foreground);
            tm.completeTaskWithTokenSplit(
              foreground,
              tokensUsed: 90,
              estimatedCost: 0.9,
            );
            return Result.success(null);
          });
        }, zoneValues: {prepAttributionKey: 'prep-run-1'});

        final parent = parentOf(tm);
        expect(
          parent.isAggregatedParent,
          isTrue,
          reason: 'the parent carries the children sum (#889)',
        );
        expect(
          service.totalTokenUsage,
          132,
          reason:
              'child 42 + foreground 90; the parent sum must not be added '
              'again (was 174: parent 42 + child 42 + foreground 90)',
        );
        expect(service.totalEstimatedCost, closeTo(1.4, 1e-9));
      },
    );

    test('fails the task and returns a failure when the body throws', () async {
      final tm = LlmTaskManager();
      final tool = _PrepTool(PrepCpuClass.heavy, taskManager: tm);

      final result = await tool.run<String>(
        () async => throw StateError('boom'),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('boom'));
      final parent = parentOf(tm);
      expect(parent.status, LlmTaskStatus.failed);
      expect(parent.error, contains('boom'));
    });

    test('runs the body without a task manager', () async {
      final tool = _PrepTool(PrepCpuClass.light);
      final result = await tool.run(() async => Result.success(7));
      expect(result.data, 7);
    });
  });
}
