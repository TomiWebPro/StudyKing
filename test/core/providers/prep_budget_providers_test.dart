import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/core/errors/result.dart';

class FakePrepBudgetRepositoryImpl extends PrepBudgetRepository {
  PrepBudget current = PrepBudget.defaults;
  int initCallCount = 0;
  int saveCallCount = 0;
  bool shouldFail = false;

  /// When set, [init] waits on it so a test can hold the initial load in
  /// flight and poke the controller meanwhile.
  Completer<void>? initGate;

  @override
  Future<Result<void>> init() async {
    initCallCount++;
    final gate = initGate;
    if (gate != null) await gate.future;
    if (shouldFail) return Result.failure('Simulated init failure');
    return Result.success(null);
  }

  @override
  Result<PrepBudget> load() {
    if (shouldFail) return Result.failure('Simulated load failure');
    return Result.success(current);
  }

  @override
  Future<Result<void>> save(PrepBudget budget) async {
    saveCallCount++;
    if (shouldFail) return Result.failure('Simulated save failure');
    current = budget;
    return Result.success(null);
  }
}

/// Drains enough microtask cycles for PrepBudgetSettingsController._load()
/// (which awaits repo.init() then calls sync repo.load()) to complete.
Future<void> _waitForLoad() async {
  for (var i = 0; i < 5; i++) {
    await Future.delayed(Duration.zero);
  }
}

class _FakeMeter extends LlmUsageMeter {
  final Map<String, int> _perTaskTypeTokens;

  _FakeMeter(this._perTaskTypeTokens);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Map<String, int> getTotalTokensPerTaskType() => _perTaskTypeTokens;

  // Timeless fake: injected spend counts as inside any rolling window.
  @override
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) =>
      _perTaskTypeTokens;

  @override
  Map<String, double> getTotalCostPerTaskType() =>
      {for (final k in _perTaskTypeTokens.keys) k: 0.0};

  @override
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) =>
      {for (final k in _perTaskTypeTokens.keys) k: 0.0};
}

void main() {
  group('prepBudgetRepositoryProvider', () {
    test('creates a PrepBudgetRepository', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final repo = container.read(prepBudgetRepositoryProvider);
      expect(repo, isA<PrepBudgetRepository>());
    });
  });

  group('prepBudgetSettingsProvider', () {
    test('falls back to defaults when no persisted data', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      container.read(prepBudgetSettingsProvider);
      await _waitForLoad();

      final budget = container.read(prepBudgetSettingsProvider);
      expect(budget.enabled, isTrue);
      expect(budget.caps[PrepCategory.pdfIngestion], 180000);
    });

    test('loads persisted budget from repository', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      fakeRepo.current = PrepBudget(
        enabled: false,
        caps: {PrepCategory.background: 10000},
      );
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      container.read(prepBudgetSettingsProvider);
      await _waitForLoad();

      final budget = container.read(prepBudgetSettingsProvider);
      expect(budget.enabled, isFalse);
      expect(budget.caps[PrepCategory.background], 10000);
      // Categories not in the persisted map are simply absent.
      expect(budget.caps[PrepCategory.pdfIngestion], isNull);
    });

    // Issue #1068: a failed load must not restore permissive defaults —
    // the master switch stays off, disabled subjects stay in force via the
    // gate, and the failure is exposed for the Settings UI to show/retry.
    group('failed load (#1068)', () {
      test(
          'load failure keeps deny state, exposes error, and does not '
          'overwrite the gate with defaults', () async {
        final fakeRepo = FakePrepBudgetRepositoryImpl()..shouldFail = true;
        final container = ProviderContainer(
          overrides: [
            prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
          ],
        );
        addTearDown(() => container.dispose());

        final controller = container.read(prepBudgetSettingsProvider.notifier);
        // Seed the gate with a last-known budget that disables math: if the
        // failed load pushed permissive defaults into the gate, math would
        // be re-enabled below.
        final gate = PreparationGate();
        gate.onBudgetChanged(PrepBudget.defaults
            .copyWith(disabledSubjects: {'math'}));
        controller.preparationGate = gate;

        await _waitForLoad();

        final budget = container.read(prepBudgetSettingsProvider);
        expect(budget.enabled, isFalse,
            reason: 'failed load must not re-enable the master switch');
        expect(budget.caps[PrepCategory.pdfIngestion], 0,
            reason: 'failed load must not restore default caps');
        expect(controller.loadError, isNotNull);
        expect(container.read(prepBudgetLoadErrorProvider), isNotNull);
        expect(gate.currentState.isPrepEnabledForSubject('math'), isFalse,
            reason: 'gate keeps last-known state on load failure');
      });

      test('a fresh gate denies every subject until a budget is pushed',
          () {
        final gate = PreparationGate();
        expect(gate.currentState.isPrepEnabledForSubject('math'), isFalse);
        expect(gate.currentState.isPrepEnabledForSubject('anything'), isFalse);
      });

      test('reload after a failed load applies the persisted budget', () async {
        final fakeRepo = FakePrepBudgetRepositoryImpl()..shouldFail = true;
        final container = ProviderContainer(
          overrides: [
            prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
          ],
        );
        addTearDown(() => container.dispose());

        final controller = container.read(prepBudgetSettingsProvider.notifier);
        await _waitForLoad();
        expect(controller.loadError, isNotNull);
        expect(container.read(prepBudgetSettingsProvider).enabled, isFalse);

        // Storage recovers; the student had prep off with math disabled.
        fakeRepo.shouldFail = false;
        fakeRepo.current = PrepBudget(
          enabled: false,
          caps: {PrepCategory.background: 10000},
          disabledSubjects: {'math'},
        );

        await controller.reload();
        await _waitForLoad();

        expect(controller.loadError, isNull);
        expect(container.read(prepBudgetLoadErrorProvider), isNull);
        final budget = container.read(prepBudgetSettingsProvider);
        expect(budget.enabled, isFalse);
        expect(budget.caps[PrepCategory.background], 10000);
        expect(budget.disabledSubjects, contains('math'));
      });
    });

    // Issue #2421: a setter must not write the deny-all placeholder over the
    // saved configuration.
    test('edits after a failed load leave the persisted budget unchanged',
        () async {
      final saved = PrepBudget(
        enabled: false,
        caps: {PrepCategory.background: 10000},
        quietHoursStart: 22,
        quietHoursEnd: 7,
        disabledSubjects: {'math'},
      );
      final fakeRepo = FakePrepBudgetRepositoryImpl()
        ..current = saved
        ..shouldFail = true;
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());
      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      final results = [
        await controller.setEnabled(true),
        await controller.setCategoryCap(PrepCategory.pdfIngestion, 1),
        await controller.setQuietHours(),
        await controller.setSubjectPrepEnabled('math', true),
      ];

      expect(results.every((r) => r.isFailure), isTrue);
      expect(fakeRepo.saveCallCount, 0);
      expect(fakeRepo.current, same(saved));
    });

    // Issue #2677: loads run one after another, so an older result can never
    // replace a newer one.
    test('a reload during the first load does not overlap it', () async {
      final gate = Completer<void>();
      final fakeRepo = FakePrepBudgetRepositoryImpl()..initGate = gate;
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());
      final controller = container.read(prepBudgetSettingsProvider.notifier);

      final reloaded = controller.reload();
      await _waitForLoad();
      expect(fakeRepo.initCallCount, 1);
      expect(controller.isLoading, isTrue);

      fakeRepo.current = PrepBudget(
        enabled: false,
        caps: {PrepCategory.background: 5},
      );
      gate.complete();
      await reloaded;

      expect(fakeRepo.initCallCount, 2);
      expect(controller.isLoading, isFalse);
      expect(container.read(prepBudgetSettingsProvider).enabled, isFalse);
    });

    test('setEnabled persists through repository', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      final result = await controller.setEnabled(false);

      expect(result.isSuccess, isTrue);
      expect(fakeRepo.saveCallCount, 1);
      expect(fakeRepo.current.enabled, isFalse);
      expect(container.read(prepBudgetSettingsProvider).enabled, isFalse);
    });

    // Issue #2430: a failed save must not leave an optimistic value on
    // screen. The setter returns the failure and the visible state keeps the
    // last persisted budget.
    test('failed save returns failure and keeps the last persisted state',
        () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();
      final before = container.read(prepBudgetSettingsProvider);

      fakeRepo.shouldFail = true;
      final enabled = await controller.setEnabled(false);
      final cap = await controller.setCategoryCap(PrepCategory.pdfIngestion, 1);
      final quiet =
          await controller.setQuietHours(startHour: 22, endHour: 8);
      final subject = await controller.setSubjectPrepEnabled('math', false);

      for (final result in [enabled, cap, quiet, subject]) {
        expect(result.isFailure, isTrue);
        expect(result.error, contains('Simulated save failure'));
      }
      final after = container.read(prepBudgetSettingsProvider);
      expect(after.enabled, before.enabled);
      expect(after.caps[PrepCategory.pdfIngestion],
          before.caps[PrepCategory.pdfIngestion]);
      expect(after.quietHoursStart, before.quietHoursStart);
      expect(after.quietHoursEnd, before.quietHoursEnd);
      expect(after.disabledSubjects, before.disabledSubjects);
      expect(fakeRepo.current.enabled, before.enabled);
    });

    test('setCategoryPercent persists correct token amount', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      // 10% of 500000 = 50000 requested, but the defaults already sum to
      // the 500k reference, so embeddings' partition room is its current
      // 45000 — the raise clamps there (issue #1041).
      await controller.setCategoryPercent(PrepCategory.embeddings, 10);

      expect(fakeRepo.current.caps[PrepCategory.embeddings], 45000);
      expect(fakeRepo.saveCallCount, 1);
    });

    // Issue #1041: sliders are shares of ONE budget. Raising every slider
    // to 100% through the controller must leave the persisted caps summing
    // to at most the 500k reference — never 2.5M.
    test('raising every category to 100% cannot exceed the reference total',
        () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      for (final category in PrepCategory.values) {
        await controller.setCategoryPercent(category, 100);
        final state = container.read(prepBudgetSettingsProvider);
        expect(state.totalCappedTokens,
            lessThanOrEqualTo(PrepBudget.referenceTotalTokens),
            reason: 'after raising ${category.name} to 100%');
        expect(state.totalPercentAllocated, lessThanOrEqualTo(100));
      }
      expect(fakeRepo.current.totalCappedTokens,
          lessThanOrEqualTo(PrepBudget.referenceTotalTokens));
    });

    test('setCategoryCap clamps to the partition room left by others',
        () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      await controller.setCategoryCap(PrepCategory.pdfIngestion, 500000);

      final state = container.read(prepBudgetSettingsProvider);
      expect(state.caps[PrepCategory.pdfIngestion], 180000);
      expect(state.totalCappedTokens,
          lessThanOrEqualTo(PrepBudget.referenceTotalTokens));
      expect(fakeRepo.current.caps[PrepCategory.pdfIngestion], 180000);
    });

    test('setCategoryCap persists absolute tokens', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      await controller.setCategoryCap(PrepCategory.pdfIngestion, 50000);

      expect(fakeRepo.current.caps[PrepCategory.pdfIngestion], 50000);
      expect(fakeRepo.saveCallCount, 1);
    });

    test('setQuietHours persists start and end hours', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      await controller.setQuietHours(startHour: 22, endHour: 8);

      expect(fakeRepo.current.quietHoursStart, 22);
      expect(fakeRepo.current.quietHoursEnd, 8);
      expect(fakeRepo.saveCallCount, 1);
    });

    test('setQuietHours clears when both hours are null', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      fakeRepo.current = PrepBudget.defaults.copyWith(quietHoursStart: 22, quietHoursEnd: 8);
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      await controller.setQuietHours(startHour: null, endHour: null);

      expect(fakeRepo.current.quietHoursStart, isNull);
      expect(fakeRepo.current.quietHoursEnd, isNull);
    });

    test('setQuietHours clamps hours to 0–23', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      await controller.setQuietHours(startHour: 25, endHour: -1);

      expect(fakeRepo.current.quietHoursStart, 23);
      expect(fakeRepo.current.quietHoursEnd, 0);
    });

    test('setSubjectPrepEnabled adds subject to disabled set when false', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      await controller.setSubjectPrepEnabled('math', false);

      expect(fakeRepo.current.disabledSubjects, contains('math'));
      expect(fakeRepo.saveCallCount, 1);
    });

    test('setSubjectPrepEnabled removes subject from disabled set when true', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      fakeRepo.current = PrepBudget.defaults.copyWith(disabledSubjects: {'math'});
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();

      await controller.setSubjectPrepEnabled('math', true);

      expect(fakeRepo.current.disabledSubjects, isNot(contains('math')));
      expect(fakeRepo.current.disabledSubjects, isEmpty);
    });

    // Issue #1557: the toggle must never show a value that was not persisted.
    test('a failed save reverts the toggle and exposes the error', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();
      expect(container.read(prepBudgetSettingsProvider).enabled, isTrue);

      fakeRepo.shouldFail = true;
      await controller.setEnabled(false);

      expect(container.read(prepBudgetSettingsProvider).enabled, isTrue,
          reason: 'a failed save must revert the optimistic toggle');
      expect(controller.saveError, isNotNull);
      expect(container.read(prepBudgetSaveErrorProvider), isNotNull);

      // A later successful save clears the error again.
      fakeRepo.shouldFail = false;
      await controller.setEnabled(false);
      expect(container.read(prepBudgetSettingsProvider).enabled, isFalse);
      expect(controller.saveError, isNull);
      expect(container.read(prepBudgetSaveErrorProvider), isNull);
    });

    // Issue #608: every setter must revert on a failed save, not only the
    // master toggle exercised above.
    test(
      'a failed save reverts the category cap and exposes the error',
      () async {
        final fakeRepo = FakePrepBudgetRepositoryImpl();
        final container = ProviderContainer(
          overrides: [
            prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
          ],
        );
        addTearDown(() => container.dispose());

        final controller = container.read(prepBudgetSettingsProvider.notifier);
        await _waitForLoad();
        final previousCap = container
            .read(prepBudgetSettingsProvider)
            .caps[PrepCategory.lessonPrep]!;

        // Stay inside the #1041 partition room: the default caps already sum
        // to the 500k reference, so raising lessonPrep would be clamped to its
        // current cap and the revert assertion below would be vacuous.
        fakeRepo.shouldFail = true;
        await controller.setCategoryCap(
          PrepCategory.lessonPrep,
          previousCap - 1000,
        );

        expect(
          container
              .read(prepBudgetSettingsProvider)
              .caps[PrepCategory.lessonPrep],
          previousCap,
          reason: 'a failed save must revert the optimistic cap',
        );
        expect(controller.saveError, isNotNull);
        expect(container.read(prepBudgetSaveErrorProvider), isNotNull);

        // A later successful save clears the error again.
        fakeRepo.shouldFail = false;
        await controller.setCategoryCap(
          PrepCategory.lessonPrep,
          previousCap - 1000,
        );
        expect(
          container
              .read(prepBudgetSettingsProvider)
              .caps[PrepCategory.lessonPrep],
          previousCap - 1000,
        );
        expect(controller.saveError, isNull);
        expect(container.read(prepBudgetSaveErrorProvider), isNull);
      },
    );

    test('a failed save reverts quiet hours and exposes the error', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      await _waitForLoad();
      expect(
        container.read(prepBudgetSettingsProvider).quietHoursStart,
        isNull,
      );
      expect(container.read(prepBudgetSettingsProvider).quietHoursEnd, isNull);

      fakeRepo.shouldFail = true;
      await controller.setQuietHours(startHour: 22, endHour: 6);

      final reverted = container.read(prepBudgetSettingsProvider);
      expect(
        reverted.quietHoursStart,
        isNull,
        reason: 'a failed save must revert the optimistic quiet hours',
      );
      expect(reverted.quietHoursEnd, isNull);
      expect(controller.saveError, isNotNull);
      expect(container.read(prepBudgetSaveErrorProvider), isNotNull);

      // A later successful save clears the error again.
      fakeRepo.shouldFail = false;
      await controller.setQuietHours(startHour: 22, endHour: 6);
      final saved = container.read(prepBudgetSettingsProvider);
      expect(saved.quietHoursStart, 22);
      expect(saved.quietHoursEnd, 6);
      expect(controller.saveError, isNull);
      expect(container.read(prepBudgetSaveErrorProvider), isNull);
    });

    test(
      'a failed save reverts the subject prep preference and exposes the error',
      () async {
        final fakeRepo = FakePrepBudgetRepositoryImpl();
        final container = ProviderContainer(
          overrides: [
            prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
          ],
        );
        addTearDown(() => container.dispose());

        final controller = container.read(prepBudgetSettingsProvider.notifier);
        await _waitForLoad();
        expect(
          container.read(prepBudgetSettingsProvider).disabledSubjects,
          isEmpty,
        );

        fakeRepo.shouldFail = true;
        await controller.setSubjectPrepEnabled('math', false);

        expect(
          container.read(prepBudgetSettingsProvider).disabledSubjects,
          isEmpty,
          reason:
              'a failed save must revert the optimistic disabled-subject entry',
        );
        expect(controller.saveError, isNotNull);
        expect(container.read(prepBudgetSaveErrorProvider), isNotNull);

        // A later successful save clears the error again.
        fakeRepo.shouldFail = false;
        await controller.setSubjectPrepEnabled('math', false);
        expect(
          container.read(prepBudgetSettingsProvider).disabledSubjects,
          contains('math'),
        );
        expect(controller.saveError, isNull);
        expect(container.read(prepBudgetSaveErrorProvider), isNull);
      },
    );

    // Issue #1557: editing during the initial load was silently reverted by
    // the late load result (and could clobber the persisted budget).
    test('an edit while the initial load is in flight is ignored', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl()
        ..initGate = Completer<void>()
        ..current = PrepBudget.defaults.copyWith(enabled: false);
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      final controller = container.read(prepBudgetSettingsProvider.notifier);
      expect(controller.isLoading, isTrue);

      await controller.setEnabled(true);

      expect(fakeRepo.saveCallCount, 0,
          reason: 'no save may run before the persisted budget is known');
      expect(container.read(prepBudgetSettingsProvider).enabled, isFalse,
          reason: 'fail-closed placeholder must not be flipped mid-load');

      fakeRepo.initGate!.complete();
      await _waitForLoad();

      expect(controller.isLoading, isFalse);
      expect(container.read(prepBudgetSettingsProvider).enabled, isFalse,
          reason: 'the persisted budget wins; the ignored edit never reapplied');
      expect(fakeRepo.saveCallCount, 0);
    });
  });

  group('prepBudgetServiceProvider', () {
    test('wires meter and budget so remainingFor reflects live spend', () {
      final fakeMeter = _FakeMeter({'pdf_ingestion': 60000});
      final service = PrepBudgetService(
        meter: fakeMeter,
        budget: PrepBudget.defaults,
      );
      final container = ProviderContainer(
        overrides: [
          llmUsageMeterProvider.overrideWith((ref) => fakeMeter),
          prepBudgetServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());

      final result = container.read(prepBudgetServiceProvider);
      expect(result.remainingFor(PrepCategory.pdfIngestion), 180000 - 60000);
      expect(result.spendingByCategory()[PrepCategory.pdfIngestion], 60000);
    });

    test('reads spend per category via taskTypeKey', () {
      final fakeMeter = _FakeMeter({
        'pdf_ingestion': 50000,
        'question_variants': 30000,
        'lesson_prep': 20000,
        'embeddings': 5000,
        'background': 10000,
        'unknown_thing': 9999,
      });
      final container = ProviderContainer(
        overrides: [
          llmUsageMeterProvider.overrideWith((ref) => fakeMeter),
          prepBudgetServiceProvider.overrideWithValue(
            PrepBudgetService(meter: fakeMeter, budget: PrepBudget.defaults),
          ),
        ],
      );
      addTearDown(() => container.dispose());

      final service = container.read(prepBudgetServiceProvider);
      final spending = service.spendingByCategory();
      expect(spending[PrepCategory.pdfIngestion], 50000);
      expect(spending[PrepCategory.questionVariants], 30000);
      expect(spending[PrepCategory.lessonPrep], 20000);
      expect(spending[PrepCategory.embeddings], 5000);
      expect(spending[PrepCategory.background], 10000);
    });

    test('disabled budget denies all spend', () {
      final fakeMeter = _FakeMeter({'background': 1});
      final container = ProviderContainer(
        overrides: [
          llmUsageMeterProvider.overrideWith((ref) => fakeMeter),
          prepBudgetServiceProvider.overrideWithValue(
            PrepBudgetService(
              meter: fakeMeter,
              budget: PrepBudget.defaults.copyWith(enabled: false),
            ),
          ),
        ],
      );
      addTearDown(() => container.dispose());

      final service = container.read(prepBudgetServiceProvider);
      expect(service.canSpend(PrepCategory.background, 1), isFalse);
    });

    test('single instance of service is returned', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      final fakeMeter = _FakeMeter({});
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
          llmUsageMeterProvider.overrideWith((ref) => fakeMeter),
        ],
      );
      addTearDown(() => container.dispose());

      container.read(prepBudgetSettingsProvider);
      await _waitForLoad();

      final service1 = container.read(prepBudgetServiceProvider);
      final service2 = container.read(prepBudgetServiceProvider);
      expect(service1, same(service2));
    });

    // Behavioral assertion: overriding the repository changes the budget
    // the service sees, proving the dependency wiring works.
    test('overriding repository changes budget seen by service', () async {
      final fakeRepo = FakePrepBudgetRepositoryImpl();
      fakeRepo.current = PrepBudget(
        enabled: true,
        caps: {PrepCategory.embeddings: 10000},
      );
      final container = ProviderContainer(
        overrides: [
          prepBudgetRepositoryProvider.overrideWith((ref) => fakeRepo),
        ],
      );
      addTearDown(() => container.dispose());

      container.read(prepBudgetSettingsProvider);
      await _waitForLoad();

      final service = container.read(prepBudgetServiceProvider);
      expect(service.remainingFor(PrepCategory.embeddings), 10000);
    });
  });
}
