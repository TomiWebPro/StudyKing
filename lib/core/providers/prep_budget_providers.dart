// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/services/box_owner_registry.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/core/utils/logger.dart';

/// Immutable gate state holding freshly-computed predicates.
class PreparationGateState {
  final bool Function(String subjectId) isPrepEnabledForSubject;

  const PreparationGateState({
    this.isPrepEnabledForSubject = _alwaysDisabled,
  });

  /// Fail-closed default: before any budget has been pushed into the gate,
  /// no subject is prep-enabled (issue #1068).
  static bool _alwaysDisabled(_) => false;

  PreparationGateState copyWith({
    bool Function(String subjectId)? isPrepEnabledForSubject,
  }) {
    return PreparationGateState(
      isPrepEnabledForSubject:
          isPrepEnabledForSubject ?? this.isPrepEnabledForSubject,
    );
  }
}

/// Lazily-created persistence layer for the student's preparation budget.
/// Override this in tests with a hand-written fake to avoid Hive I/O.
final prepBudgetRepositoryProvider = Provider<PrepBudgetRepository>((ref) {
  return PrepBudgetRepository();
});

/// Live, persisted [PrepBudget] the student edits from Settings.
///
/// Holds the "Prepare while I'm away" master switch plus per-category token
/// caps. Edits are written through [PrepBudgetRepository] so they survive app
/// restarts (vision Next-Term §4.2).
final prepBudgetSettingsProvider =
    StateNotifierProvider<PrepBudgetSettingsController, PrepBudget>((ref) {
  final controller = PrepBudgetSettingsController(
    ref.watch(prepBudgetRepositoryProvider),
    onLoadErrorChanged: (error) =>
        ref.read(prepBudgetLoadErrorProvider.notifier).state = error,
    onSaveErrorChanged: (error) =>
        ref.read(prepBudgetSaveErrorProvider.notifier).state = error,
  );
  // The budget is cached from the settings box: a restore that rewrites it
  // must reload this owner instead of leaving it to overwrite the restored
  // values on its next save (#557).
  BoxOwnerRegistry.register(
    HiveBoxNames.settings,
    controller,
    controller.reload,
  );
  ref.onDispose(
    () => BoxOwnerRegistry.unregister(HiveBoxNames.settings, controller),
  );
  return controller;
});

/// Error from the most recent attempt to load the persisted prep budget, or
/// null when the last load succeeded (or has not run yet). Watched by the
/// Settings surface so a failed load is shown — with a retry — instead of
/// silently presenting permissive defaults (issue #1068).
final prepBudgetLoadErrorProvider = StateProvider<String?>((ref) => null);

/// Error from the most recent attempt to persist a prep-budget edit, or null
/// when the last save succeeded. The controller reverts the optimistic edit on
/// failure, so Settings shows this instead of a toggle that silently lies
/// about what was saved (issue #1557).
final prepBudgetSaveErrorProvider = StateProvider<String?>((ref) => null);

class PrepBudgetSettingsController extends StateNotifier<PrepBudget> {
  static final Logger _logger = const Logger('PrepBudgetSettingsController');
  final PrepBudgetRepository _repository;
  final void Function(String? error)? _onLoadErrorChanged;
  final void Function(String? error)? _onSaveErrorChanged;
  /// Loads requested and not yet finished.
  int _pendingLoads = 0;

  /// Whether the most recent load succeeded. Until it has, [state] is the
  /// fail-closed placeholder (or a stale copy) and must never be saved (#2421).
  bool _loaded = false;

  /// Tail of the load chain: loads run one after another (#2677).
  Future<void>? _loadFuture;

  /// Error from the most recent failed load/init, or null when the last
  /// load succeeded. Exposed so the Settings UI (and tests) can surface the
  /// failure and offer [reload] instead of presenting permissive defaults.
  String? loadError;

  /// Error from the most recent failed save, or null when the last save
  /// succeeded. The edit that failed has already been reverted from [state].
  String? saveError;

  /// Whether the initial (or a retried) load is still in flight. Settings
  /// disables its controls while true, and edits are ignored, so a late load
  /// can never silently revert a just-made toggle (issue #1557).
  bool get isLoading => _pendingLoads > 0;

  // Reactive preparation gate wired so IdleExecutor can always see fresh
  // budget predicates (subject-opt-in in particular must reflect the loaded
  // budget, not the construction-time default).
  PreparationGate? preparationGate;

  /// Starts fail-closed ([PrepBudget.denyAll]): until a persisted budget
  /// loads successfully, preparation stays off rather than briefly (or, on
  /// a load failure, permanently) showing the permissive defaults.
  PrepBudgetSettingsController(
    this._repository, {
    void Function(String? error)? onLoadErrorChanged,
    void Function(String? error)? onSaveErrorChanged,
  })  : _onLoadErrorChanged = onLoadErrorChanged,
        _onSaveErrorChanged = onSaveErrorChanged,
        super(PrepBudget.denyAll) {
    _load();
  }

  void _setLoadError(String? error) {
    loadError = error;
    _onLoadErrorChanged?.call(error);
  }

  void _setSaveError(String? error) {
    saveError = error;
    _onSaveErrorChanged?.call(error);
  }

  /// Retries loading the persisted budget (Settings "Retry" affordance).
  Future<void> reload() => _load();

  /// Queues one load behind any load still in flight, so two loads never
  /// overlap and an older result cannot replace a newer one (#2677).
  Future<void> _load() {
    _pendingLoads++;
    final previous = _loadFuture;
    final next =
        previous == null ? _runLoad() : previous.then((_) => _runLoad());
    _loadFuture = next;
    // Notify so a reload disables the Settings controls for its duration
    // (issue #1557).
    state = state.copyWith();
    return next;
  }

  Future<void> _runLoad() async {
    final initResult = await _repository.init();
    _pendingLoads--;
    // A newer load is queued behind this one: its result wins.
    if (!mounted || _pendingLoads > 0) return;
    if (initResult.isFailure) {
      final error = initResult.error ?? 'Failed to open prep budget storage';
      _logger.w('Prep budget repository init failed: $error');
      _failLoad(error);
      return;
    }
    final result = _repository.load();
    if (result.isSuccess && result.data != null) {
      _loaded = true;
      _setLoadError(null);
      state = result.data!;
      // Notify the reactive preparation gate so IdleExecutor's subject-opt-in
      // predicate reflects the loaded budget instead of stale defaults.
      preparationGate?.onBudgetChanged(result.data!);
    } else {
      _logger.w('Failed to load prep budget: ${result.error}');
      _failLoad(result.error ?? 'Failed to load prep budget');
    }
  }

  /// Keeps the last-known (initially deny-all) budget and the preparation
  /// gate untouched — never restoring permissive defaults — while exposing
  /// [loadError] for the UI to surface. Reassigning a copy of the current
  /// state guarantees watchers rebuild to read the new error even when the
  /// controller was constructed without an error callback.
  void _failLoad(String error) {
    _loaded = false;
    _setLoadError(error);
    state = state.copyWith();
  }

  /// Persists [updated] and only then publishes it as [state] (#2430).
  ///
  /// The state is never assigned optimistically: a failed save leaves the
  /// visible budget at its last persisted value, mirrors the error to
  /// [saveError] for the Settings banner (#1557) and returns the failure to
  /// the caller. Edits are refused while a load is in flight (the late load
  /// result would silently overwrite them) and after a failed load: saving the
  /// fail-closed placeholder would clobber the persisted budget (#2421).
  Future<Result<void>> _persist(PrepBudget updated, String what) async {
    if (isLoading) {
      _logger.w('$what: edit ignored while the prep budget is loading');
      return Result.failure('$what: still loading');
    }
    if (!_loaded) {
      _logger.w('$what: edit refused, the saved prep budget did not load');
      return Result.failure('$what: prep budget not loaded');
    }
    final result = await _repository.save(updated);
    if (!mounted) return result;
    if (result.isFailure) {
      _logger.w('Failed to persist $what: ${result.error}');
      _setSaveError(result.error ?? 'Failed to persist $what');
      // Notify watchers so the error surfaces even when the controller was
      // constructed without an error callback (same trick as _failLoad).
      state = state.copyWith();
      return result;
    }
    _setSaveError(null);
    state = updated;
    return Result.success(null);
  }

  /// Toggles the "Prepare while I'm away" master switch.
  Future<Result<void>> setEnabled(bool value) =>
      _persist(state.copyWith(enabled: value), 'prep budget');

  /// Sets an absolute token cap for [category], clamped to the partition
  /// room left by the other categories so the caps always sum to at most
  /// [PrepBudget.referenceTotalTokens] (issue #1041).
  Future<Result<void>> setCategoryCap(PrepCategory category, int tokens) {
    final room = state.roomForCategory(category);
    final clamped = tokens < 0 ? 0 : (tokens > room ? room : tokens);
    final updated = state.copyWith(caps: {
      for (final c in PrepCategory.values) c: c == category ? clamped : (state.caps[c] ?? 0),
    });
    return _persist(updated, 'prep budget');
  }

  /// Sets a category cap from a percentage of [PrepBudget.referenceTotalTokens].
  Future<Result<void>> setCategoryPercent(PrepCategory category, int percent) =>
      setCategoryCap(category, (percent.clamp(0, 100) / 100 * PrepBudget.referenceTotalTokens).round());

  /// Configures the quiet-hours window (vision §4.2). Pass null for either
  /// hour to disable quiet hours. Hours are clamped to 0–23.
  Future<Result<void>> setQuietHours({int? startHour, int? endHour}) {
    // clearQuietHours makes an explicit null mean "disable", not "keep the
    // current value" (issue #1936), so the obvious copyWith API works here.
    final updated = state.copyWith(
      quietHoursStart: startHour?.clamp(0, 23),
      quietHoursEnd: endHour?.clamp(0, 23),
      clearQuietHours: true,
    );
    return _persist(updated, 'quiet hours');
  }

  /// Toggles per-subject preparation opt-in (vision §4.2 "per-syllabus opt-in").
  /// When [enabled] is false the subject is added to the disabled set;
  /// when true it is removed.
  Future<Result<void>> setSubjectPrepEnabled(String subjectId, bool enabled) {
    final current = Set<String>.of(state.disabledSubjects);
    if (enabled) {
      current.remove(subjectId);
    } else {
      current.add(subjectId);
    }
    return _persist(
      state.copyWith(disabledSubjects: current),
      'subject prep preference',
    );
  }
}

/// Prepares the live [PrepBudgetService] from the student's persisted budget
/// and the live [LlmUsageMeter], so the Settings surface and the task-manager
/// portal can show spend-per-category counters and remaining budget bars.
final prepBudgetServiceProvider = Provider<PrepBudgetService>((ref) {
  return PrepBudgetService(
    meter: ref.watch(llmUsageMeterProvider),
    budget: ref.watch(prepBudgetSettingsProvider),
  );
});

/// Reactive gate used by [IdleExecutor] to evaluate all off-period-preparation
/// policy decisions without capturing stale budget state at construction time
/// (Vision Next-Term §4.2 subject-opt-in race condition).
///
/// The controller wires this gate during its async `_load()` so that when the
/// persisted budget becomes available, the executor's predicates update
/// automatically via Riverpod rebuilds — eliminating the timing gap where a
/// task would execute because `disabledSubjects` was still empty.
///
/// The last gate constructed by [preparationGateProvider] in this isolate, or
/// null once its scope has been disposed. Kept for observability and assertions
/// only: [IdleExecutor] takes its gate by injection, never from here, so a
/// stale gate from a dead scope can never gate live work (issue #2163).
class PreparationGate extends StateNotifier<PreparationGateState> {
  static final Logger _logger = const Logger('PreparationGate');

  /// Current active gate — set by the [PreparationGate] constructor and
  /// cleared by [preparationGateProvider]'s dispose hook. Never consulted for
  /// gating decisions; inject a gate explicitly instead.
  static PreparationGate? current;

  PreparationGate() : super(const PreparationGateState()) {
    PreparationGate.current = this;
  }

  /// The current gate state with freshly-computed predicates.
  PreparationGateState get currentState => state;

  /// Updates the gate when the student's budget changes. The gate
  /// re-evaluates *every* predicate lazily, so the idle executor can call
  /// them without race conditions.
  void onBudgetChanged(PrepBudget budget) {
    // QuietHours / system-load gates are still injected by callers at
    // IdleExecutor construction time — only the subject-opt-in predicate
    // is driven here because it depends directly on the loaded budget.
    // The master switch is part of the predicate: with preparation off
    // (including the fail-closed deny-all state) every subject is denied,
    // so the gate never reports prep enabled from permissive defaults.
    state = PreparationGateState(
      isPrepEnabledForSubject: (subjectId) =>
          budget.enabled && budget.isPrepEnabledForSubject(subjectId),
    );
    _logger.d(
      'Preparation gate updated: enabled=${budget.enabled}, '
      'quietHours=${budget.quietHoursStart}–${budget.quietHoursEnd}, '
      'subjectsDisabled=${budget.disabledSubjects.length}',
    );
  }
}

final preparationGateProvider = Provider<PreparationGate>((ref) {
  final budget = ref.read(prepBudgetSettingsProvider);
  final gate = PreparationGate();
  final settings = ref.read(prepBudgetSettingsProvider.notifier);
  settings.preparationGate = gate;
  gate.onBudgetChanged(budget);
  ref.listen<PrepBudget>(prepBudgetSettingsProvider, (_, next) {
    gate.onBudgetChanged(next);
  });
  // A disposed scope must not leave its gate installed (and never disposed):
  // IdleExecutor no longer reads the static fallback, but clearing it keeps
  // `current` honest for observers and tests, and disposing releases the
  // StateNotifier so a dead scope can never gate live work (issue #2163).
  ref.onDispose(() {
    if (PreparationGate.current == gate) PreparationGate.current = null;
    if (settings.preparationGate == gate) settings.preparationGate = null;
    gate.dispose();
  });
  return gate;
});

/// The single off-period preparation queue (Vision Next-Term §4.1–§4.3).
