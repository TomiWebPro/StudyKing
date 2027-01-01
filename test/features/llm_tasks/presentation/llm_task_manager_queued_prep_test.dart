import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/idle_executor_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/features/llm_tasks/presentation/llm_task_manager_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/errors/result.dart';

class _FakeMeter extends LlmUsageMeter {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Map<String, int> getTotalTokensPerTaskType() => {};

  @override
  Map<String, double> getTotalCostPerTaskType() => {};
}

class _FakeTaskManager extends LlmTaskManager {
  final List<LlmTask> _tasks = [];

  @override
  List<LlmTask> get tasks => List.unmodifiable(_tasks);

  @override
  List<LlmTask> get activeTasks => _tasks
      .where((t) =>
          t.status == LlmTaskStatus.running || t.status == LlmTaskStatus.queued)
      .toList();

  @override
  Future<Result<void>> init() async => Result.success(null);

  void addCompletedTokenTask() {
    _tasks.add(LlmTask(
      id: 'completed_token_task',
      feature: 'tutor',
      modelId: 'gpt-4o',
      status: LlmTaskStatus.done,
      startTime: DateTime.now(),
      endTime: DateTime.now(),
      tokensUsed: 500,
      estimatedCost: 0.01,
    ));
  }

  @override
  String createTask({
    required String feature,
    required String modelId,
    String? parentTaskId,
    String? description,
    String? sessionId,
    String? taskType,
    String? sourceId,
  }) {
    final id = 'task_${_tasks.length + 1}';
    _tasks.add(LlmTask(
      id: id,
      feature: feature,
      modelId: modelId,
      startTime: DateTime.now(),
      description: description,
      taskType: taskType,
      sourceId: sourceId,
    ));
    return id;
  }
}

/// Widget-level proof of the Vision Next-Term §4.2 requirement that deferred
/// prep is visible in the task portal ("queued → running → done/failed,
/// retry/cancel") — the inverse of the old behaviour where a deferred job left
/// no trace because no [LlmTask] existed yet.
void main() {
  testWidgets('shows a deferred prep job with its reason and cancel action',
      (tester) async {
    final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
    addTearDown(executor.dispose);
    await executor.enqueue('nightly chemistry pdf parse', () async {});

    await tester.pumpWidget(_app(executor: executor));

    expect(find.text('Queued preparation'), findsOneWidget);
    expect(find.text('nightly chemistry pdf parse'), findsOneWidget);
    expect(find.text('Waiting for quiet hours to end'), findsOneWidget);
    expect(find.text('No LLM tasks yet'), findsNothing,
        reason: 'queued prep alone must not show the empty state');

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('nightly chemistry pdf parse'), findsNothing);
    expect(executor.queuedTasks, isEmpty);
    expect(find.text('No LLM tasks yet'), findsOneWidget);
  });

  testWidgets('try now runs the deferred job when the gate clears',
      (tester) async {
    var quietHours = true;
    final executor = IdleExecutor(
      shouldDeferForQuietHours: (_) => quietHours,
    );
    addTearDown(executor.dispose);
    await executor.enqueue('pre-generate organic chemistry lesson', () async {});

    await tester.pumpWidget(_app(executor: executor));
    expect(find.text('Waiting for quiet hours to end'), findsOneWidget);

    quietHours = false;
    await tester.tap(find.text('Try now'));
    await tester.pumpAndSettle();

    expect(executor.queuedTasks, isEmpty);
    expect(find.text('Queued preparation'), findsNothing);
  });

  // #2006: Try now must run the tapped card, not the oldest task in the queue.
  testWidgets('try now runs the tapped card, not the oldest queued task',
      (tester) async {
    var quietHours = true;
    final ran = <String>[];
    final executor = IdleExecutor(
      shouldDeferForQuietHours: (_) => quietHours,
    );
    addTearDown(executor.dispose);
    await executor.enqueue('first prep job', () async {
      ran.add('first');
    });
    await executor.enqueue('second prep job', () async {
      ran.add('second');
    });
    // The executor only stamps the oldest task on each poll, but restored
    // tasks keep their persisted reason - so several cards can offer Try now
    // at once (the state this issue is about).
    executor.queuedTasks
        .firstWhere((t) => t.description == 'second prep job')
        .deferredReason = PrepDeferralReason.quietHours;

    await tester.pumpWidget(_app(executor: executor));
    expect(find.text('Try now'), findsNWidgets(2));

    quietHours = false;
    final secondTryNow = find.descendant(
      of: find.ancestor(
        of: find.text('second prep job'),
        matching: find.byType(Card),
      ),
      matching: find.text('Try now'),
    );
    await tester.tap(secondTryNow);
    await tester.pumpAndSettle();

    expect(ran, ['second'],
        reason: 'the tapped card must run, never the oldest task');
    expect(executor.queuedTasks.single.description, 'first prep job');
  });

  // #2006: a throwing executor must be handled (snackbar), never leak an
  // unhandled async error from the discarded onPressed future.
  testWidgets('a throwing executor is reported instead of crashing',
      (tester) async {
    final executor = _ThrowingExecutor();
    addTearDown(executor.dispose);
    await executor.enqueue('exploding prep job', () async {});

    await tester.pumpWidget(_app(executor: executor));
    expect(find.text('Waiting for quiet hours to end'), findsOneWidget);

    await tester.tap(find.text('Try now'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.text("Couldn't start this task — it will retry automatically"),
      findsOneWidget,
    );
    expect(executor.queuedTasks, hasLength(1));
  });

  testWidgets('explains budget exhaustion for a paused prep job',
      (tester) async {
    final budget = PrepBudgetService(
      meter: _FakeMeter(),
      budget: const PrepBudget(
        enabled: true,
        caps: {},
      ),
    );
    final executor = IdleExecutor(prepBudgetService: _ExhaustedBudget());
    addTearDown(executor.dispose);

    await executor.enqueuePrepTool(
      'expand chemistry question bank',
      () async => {'success': true},
      requiresHeavy: false,
      feature: 'question_variants',
      taskType: 'question_variants',
      estimatedInputTokens: 4000,
      estimatedOutputTokens: 1000,
    );

    await tester.pumpWidget(_app(executor: executor, budget: budget));

    expect(find.text('expand chemistry question bank'), findsOneWidget);
    expect(
      find.text("Paused — this category's preparation budget is used up"),
      findsOneWidget,
    );
  });

  // #1685: a task retried after crashes must show HOW MANY attempts it has
  // burned in the portal, so a poisoned job is diagnosable before the retry
  // cap gives up on it.
  testWidgets('shows the attempt count for a retried queued prep job',
      (tester) async {
    final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
    addTearDown(executor.dispose);
    await executor.enqueue('flaky chemistry pdf parse', () async {});
    executor.queue.first.attempts = 2;

    await tester.pumpWidget(_app(executor: executor));

    expect(find.text('2 attempts'), findsOneWidget);
  });

  // #2002: the queued-prep header stack must be bounded/scrollable on
  // phone sizes instead of overflowing the fixed-height Expanded.
  testWidgets(
      'renders at 360x640 with two queued prep tasks and a token task '
      'without overflow (#2002)', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
    addTearDown(executor.dispose);
    await executor.enqueue('nightly chemistry pdf parse', () async {});
    await executor.enqueue('pre-generate biology lesson', () async {});
    expect(executor.queuedTasks, hasLength(2));

    final manager = _FakeTaskManager()..addCompletedTokenTask();

    await tester.pumpWidget(_app(executor: executor, taskManager: manager));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Queued preparation'), findsOneWidget);

    // Every queued card stays reachable by scrolling the screen.
    await tester.scrollUntilVisible(
      find.text('nightly chemistry pdf parse'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('nightly chemistry pdf parse'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('pre-generate biology lesson'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('pre-generate biology lesson'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _app({
  required IdleExecutor executor,
  PrepBudgetService? budget,
  LlmTaskManager? taskManager,
}) {
  final meter = _FakeMeter();
  return ProviderScope(
    overrides: [
      idleExecutorProvider.overrideWithValue(executor),
      llmTaskManagerProvider.overrideWithValue(taskManager ?? _FakeTaskManager()),
      prepBudgetServiceProvider.overrideWithValue(
        budget ?? PrepBudgetService(meter: meter, budget: PrepBudget.defaults),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const LlmTaskManagerScreen(),
    ),
  );
}

/// Hand-written fake budget gate that always refuses spend, so the executor
/// defers prep with [PrepDeferralReason.budgetExhausted].
class _ExhaustedBudget extends PrepBudgetService {
  _ExhaustedBudget()
      : super(
          meter: _FakeMeter(),
          budget: const PrepBudget(enabled: true, caps: {}),
        );

  @override
  bool canSpend(PrepCategory category, int tokens) => false;

  @override
  int remainingFor(PrepCategory category) => 0;
}

/// Hand-written fake executor whose try-now always fails, proving the screen
/// handles the error instead of leaking an unhandled async exception (#2006).
class _ThrowingExecutor extends IdleExecutor {
  _ThrowingExecutor() : super(shouldDeferForQuietHours: (_) => true);

  @override
  Future<void> retryDeferredNow({String? taskId}) async {
    throw StateError('executor exploded in try-now');
  }
}
