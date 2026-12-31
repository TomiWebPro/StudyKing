import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/idle_executor_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/core/services/system_monitor_service.dart';

class _FakeTaskManager extends LlmTaskManager {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeMeter extends LlmUsageMeter {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Map<String, int> getTotalTokensPerTaskType() => {};

  @override
  Map<String, double> getTotalCostPerTaskType() => {};
}

/// Hand-written in-memory budget repository (no Hive I/O in tests) seeded with
/// the budget each test wants the executor's gates to see.
class _SeededBudgetRepository extends PrepBudgetRepository {
  _SeededBudgetRepository(this.budget);

  PrepBudget budget;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Result<PrepBudget> load() => Result.success(budget);

  @override
  Future<Result<void>> save(PrepBudget updated) async {
    budget = updated;
    return Result.success(null);
  }
}

/// Drains Riverpod microtasks so the [PrepBudgetSettingsController] async load
/// completes and the reactive [PreparationGate] reflects the seeded budget.
Future<void> _drainBudgetLoad() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Builds a container whose persisted budget is already loaded and wired into
/// both the [PrepBudgetSettingsController] and the reactive [PreparationGate].
/// Pass [gate] to override [preparationGateProvider] with a hand-seeded gate.
Future<ProviderContainer> _readyContainer(
  PrepBudget budget, {
  PreparationGate? gate,
}) async {
  final container = _container(budget, gate: gate);
  container.read(prepBudgetSettingsProvider);
  // Give the lazy provider enough ticks for the repository init → load chain.
  await _drainBudgetLoad();
  return container;
}

/// Creates a [PreparationGate] pre-seeded with the budget's disabled subjects,
/// for tests that inject a deterministic gate instead of relying on async load
/// timing.
PreparationGate _seededGate(PrepBudget budget) {
  final gate = PreparationGate();
  gate.onBudgetChanged(budget);
  return gate;
}

ProviderContainer _container(PrepBudget budget, {PreparationGate? gate}) {
  final meter = _FakeMeter();
  final repository = _SeededBudgetRepository(budget);
  return ProviderContainer(
    overrides: [
      llmTaskManagerProvider.overrideWithValue(_FakeTaskManager()),
      llmUsageMeterProvider.overrideWithValue(meter),
      systemMonitorServiceProvider
          .overrideWithValue(const NoopSystemMonitorService()),
      prepBudgetRepositoryProvider.overrideWithValue(repository),
      prepBudgetServiceProvider
          .overrideWithValue(PrepBudgetService(meter: meter, budget: budget)),
      if (gate != null) preparationGateProvider.overrideWithValue(gate),
    ],
  );
}

void main() {
  group('idleExecutorProvider (Vision Next-Term §4.2 shared prep queue)', () {
    test('is a singleton per scope so every prep owner shares one queue', () {
      final container = _container(PrepBudget.defaults);
      addTearDown(container.dispose);

      final first = container.read(idleExecutorProvider);
      final second = container.read(idleExecutorProvider);

      expect(identical(first, second), isTrue);
    });

    test('quiet hours from the student budget defer prep (dependency wiring)',
        () async {
      final hour = DateTime.now().hour;
      final container = await _readyContainer(
        PrepBudget(
          enabled: true,
          caps: const {},
          quietHoursStart: hour,
          quietHoursEnd: (hour + 1) % 24,
        ),
      );
      addTearDown(container.dispose);

      final executor = container.read(idleExecutorProvider);
      // The provider opens the queue's persistence box fire-and-forget; wait for
      // it so the restore cannot race this enqueue.
      await executor.initComplete;
      await executor.enqueue('nightly pdf parse', () async {});

      expect(executor.queuedTasks, hasLength(1));
      expect(
        executor.queuedTasks.single.deferredReason,
        PrepDeferralReason.quietHours,
        reason: 'the queue must use the persisted PrepBudget quiet hours',
      );
    });

    test('a subject disabled in the budget defers its prep', () async {
      // Inject a deterministic gate (via the provider override) seeded with
      // chemistry disabled, instead of mutating the static PreparationGate.current.
      final seededGate = _seededGate(
        const PrepBudget(
          enabled: true,
          caps: {},
          disabledSubjects: {'chemistry'},
        ),
      );
      final container = await _readyContainer(
        const PrepBudget(
          enabled: true,
          caps: {},
          disabledSubjects: {'chemistry'},
        ),
        gate: seededGate,
      );
      addTearDown(container.dispose);

      final executor = container.read(idleExecutorProvider);
      await executor.initComplete;

      expect(
        seededGate.currentState.isPrepEnabledForSubject('chemistry'),
        isFalse,
        reason: 'chemistry must be disabled in seeded gate',
      );

      // Clear any stale tasks left by previous tests (e.g. restored from Hive
      // box). Otherwise those take priority in _tryExecuteNext() and our
      // chemistry task gets processed later without seeing our gate.
      executor.removeTasksWhere((t) => t.subjectId == null || t.description != 'prep chemistry lesson');

      await executor.enqueuePrepTool(
        'prep chemistry lesson',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        subjectId: 'chemistry',
      );

      // Find the chemistry-specific task among potentially multiple queued tasks
      // (e.g. a restored task from Hive). We verify *its* deferral reason rather
      // than asserting total queue length, because other gate conditions may have
      // deferred or processed additional tasks on previous poll cycles.
      final chemistryTask = executor.queue.firstWhere(
        (t) => t.subjectId == 'chemistry',
        orElse: () => throw StateError('chemistry task not found'),
      );
      expect(
        chemistryTask.deferredReason,
        PrepDeferralReason.subjectDisabled,
        reason: 'subject-disabled tasks must be deferred even when the executor '
            'has access to fresh budget predicates via the injected gate. '
            'queueLen=${executor.queue.length} reasons=${executor.queue.map((t) => '${t.subjectId}:${t.deferredReason}').toList()}',
      );
    });

    test('starts idle monitoring and stops it when the scope is torn down',
        () async {
      final container = await _readyContainer(PrepBudget.defaults);

      final executor = container.read(idleExecutorProvider);
      expect(executor.isMonitoring, isTrue,
          reason: 'off-period prep must poll without a screen open');

      container.dispose();
      expect(executor.isMonitoring, isFalse,
          reason: 'the provider owns the polling timer lifecycle');
    });

    // Issue #1763: the executor uses the app-wide PrepBudgetService, so an
    // override of it changes the executor's budget decision.
    test('an overridden prepBudgetServiceProvider gates the executor',
        () async {
      final meter = _FakeMeter();
      final container = ProviderContainer(
        overrides: [
          llmTaskManagerProvider.overrideWithValue(_FakeTaskManager()),
          llmUsageMeterProvider.overrideWithValue(meter),
          systemMonitorServiceProvider
              .overrideWithValue(const NoopSystemMonitorService()),
          prepBudgetRepositoryProvider.overrideWithValue(
              _SeededBudgetRepository(PrepBudget.defaults)),
          prepBudgetServiceProvider.overrideWithValue(
              PrepBudgetService(meter: meter, budget: PrepBudget.denyAll)),
        ],
      );
      addTearDown(container.dispose);
      container.read(prepBudgetSettingsProvider);
      await _drainBudgetLoad();

      final executor = container.read(idleExecutorProvider);
      await executor.initComplete;
      executor.removeTasksWhere((_) => true);
      await executor.enqueuePrepTool(
        'prep over the overridden budget',
        () async => {'success': true},
        requiresHeavy: false,
        feature: 'lesson_prep',
        taskType: 'lesson_prep',
        estimatedInputTokens: 100,
        estimatedOutputTokens: 100,
      );

      expect(executor.queuedTasks.single.deferredReason,
          PrepDeferralReason.budgetExhausted);
    });

    test('budget edits keep the same executor instance and take effect in place',
        () async {
      final container = await _readyContainer(PrepBudget.defaults);
      addTearDown(container.dispose);

      final first = container.read(idleExecutorProvider);
      await first.initComplete;

      // Edit a prep-budget setting: previously this rebuilt the executor via
      // prepBudgetServiceProvider, disposing the running queue mid-flight
      // so the fresh executor could re-run the in-flight task (issue #574).
      final hour = DateTime.now().hour;
      await container
          .read(prepBudgetSettingsProvider.notifier)
          .setQuietHours(startHour: hour, endHour: (hour + 1) % 24);
      await _drainBudgetLoad();

      final second = container.read(idleExecutorProvider);
      expect(identical(first, second), isTrue,
          reason: 'budget edits must not rebuild the shared executor');

      // The edit takes effect without a rebuild: new prep defers.
      second.removeTasksWhere((_) => true);
      await second.enqueue('nightly pdf parse', () async {});
      expect(
        second.queuedTasks.single.deferredReason,
        PrepDeferralReason.quietHours,
        reason: 'the live executor must use the edited quiet-hours window',
      );
    });

    // Issue #2163: the gate must not outlive its ProviderContainer.
    test('disposing the scope disposes the gate and clears current', () async {
      final container = await _readyContainer(PrepBudget.defaults);
      final gate = container.read(preparationGateProvider);
      expect(PreparationGate.current, same(gate));

      container.dispose();

      expect(PreparationGate.current, isNull,
          reason: 'a disposed scope must not leave its gate installed');
      expect(gate.mounted, isFalse,
          reason: 'the dispose hook must dispose the gate');
    });

    // Issue #2163: a dead scope's gate must never decide gating for a new one.
    test('a disposed scope never gates a new scope', () async {
      final first = await _readyContainer(
        PrepBudget.defaults.copyWith(disabledSubjects: {'chemistry'}),
      );
      final firstGate = first.read(preparationGateProvider);
      expect(firstGate.currentState.isPrepEnabledForSubject('chemistry'),
          isFalse);
      first.dispose();
      expect(PreparationGate.current, isNull);

      final second = await _readyContainer(PrepBudget.defaults);
      addTearDown(second.dispose);
      final secondGate = second.read(preparationGateProvider);

      expect(PreparationGate.current, same(secondGate));
      expect(secondGate.currentState.isPrepEnabledForSubject('chemistry'),
          isTrue,
          reason: 'the dead scope must not keep gating subjects in a new scope');
    });
  });
}
