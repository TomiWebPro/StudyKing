import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/llm_providers.dart';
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
  return PrepBudgetSettingsController(
    ref.watch(prepBudgetRepositoryProvider),
    onLoadErrorChanged: (error) =>
        ref.read(prepBudgetLoadErrorProvider.notifier).state = error,
  );
});

/// Error from the most recent attempt to load the persisted prep budget, or
/// null when the last load succeeded (or has not run yet). Watched by the
/// Settings surface so a failed load is shown — with a retry — instead of
/// silently presenting permissive defaults (issue #1068).
final prepBudgetLoadErrorProvider = StateProvider<String?>((ref) => null);

class PrepBudgetSettingsController extends StateNotifier<PrepBudget> {
  static final Logger _logger = const Logger('PrepBudgetSettingsController');
  final PrepBudgetRepository _repository;
  final void Function(String? error)? _onLoadErrorChanged;
  bool _initialized = false;
  bool _hasLoadedSuccessfully = false;
  bool _isLoading = false;

  /// Error from the most recent failed load/init, or null when the last
  /// load succeeded. Exposed so the Settings UI (and tests) can surface the
  /// failure and offer [reload] instead of presenting permissive defaults.
  String? loadError;

  /// Whether edits may be persisted: only after a persisted budget has
  /// loaded successfully and no (re)load is in flight (issue #2421).
  ///
  /// Before the initial load completes — or after it fails — the
  /// in-memory state is still the fail-closed [PrepBudget.denyAll]
  /// placeholder (zero caps, no quiet hours, no disabled subjects).
  /// Persisting an edit derived from it would irreversibly overwrite
  /// the student's real saved configuration, so every setter refuses
  /// (no state change, no save) until this is true.
  bool get canPersistEdits => _hasLoadedSuccessfully && !_isLoading;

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
  })  : _onLoadErrorChanged = onLoadErrorChanged,
        super(PrepBudget.denyAll) {
    _load();
  }

  void _setLoadError(String? error) {
    loadError = error;
    _onLoadErrorChanged?.call(error);
  }

  /// Retries loading the persisted budget (Settings "Retry" affordance).
  Future<void> reload() async {
    _initialized = false;
    await _load();
  }

  Future<void> _load() async {
    if (_initialized) return;
    _initialized = true;
    _isLoading = true;
    try {
      final initResult = await _repository.init();
      if (!mounted) return;
      if (initResult.isFailure) {
        final error = initResult.error ?? 'Failed to open prep budget storage';
        _logger.w('Prep budget repository init failed: $error');
        _failLoad(error);
        return;
      }
      final result = _repository.load();
      if (result.isSuccess && result.data != null) {
        _hasLoadedSuccessfully = true;
        _setLoadError(null);
        state = result.data!;
        // Notify the reactive preparation gate so IdleExecutor's subject-opt-in
        // predicate reflects the loaded budget instead of stale defaults.
        preparationGate?.onBudgetChanged(result.data!);
      } else {
        _logger.w('Failed to load prep budget: ${result.error}');
        _failLoad(result.error ?? 'Failed to load prep budget');
      }
    } finally {
      _isLoading = false;
    }
  }

  /// Keeps the last-known (initially deny-all) budget and the preparation
  /// gate untouched — never restoring permissive defaults — while exposing
  /// [loadError] for the UI to surface. Reassigning a copy of the current
  /// state guarantees watchers rebuild to read the new error even when the
  /// controller was constructed without an error callback.
  void _failLoad(String error) {
    _hasLoadedSuccessfully = false;
    _setLoadError(error);
    state = state.copyWith();
  }

  /// Fail-closed persistence gate (issue #2421): refuses an edit while no
  /// successfully loaded budget is available to base it on, leaving both
  /// the in-memory state and the persisted budget untouched.
  bool _canPersist(String setter) {
    if (canPersistEdits) return true;
    _logger.w(
      'Refusing to persist prep budget via $setter: no successfully '
      'loaded budget yet (hasLoadedSuccessfully=$_hasLoadedSuccessfully, '
      'isLoading=$_isLoading, loadError=${loadError ?? 'none'}). '
      'Persisted budget left unchanged.',
    );
    return false;
  }

  /// Toggles the "Prepare while I'm away" master switch.
  Future<void> setEnabled(bool value) async {
    if (!_canPersist('setEnabled')) return;
    final updated = state.copyWith(enabled: value);
    state = updated;
    final result = await _repository.save(updated);
    if (result.isFailure) {
      _logger.w('Failed to persist prep budget: ${result.error}');
    }
  }

  /// Sets an absolute token cap for [category].
  Future<void> setCategoryCap(PrepCategory category, int tokens) async {
    if (!_canPersist('setCategoryCap')) return;
    final updated = state.copyWith(caps: {
      for (final c in PrepCategory.values) c: c == category ? tokens : (state.caps[c] ?? 0),
    });
    state = updated;
    final result = await _repository.save(updated);
    if (result.isFailure) {
      _logger.w('Failed to persist prep budget: ${result.error}');
    }
  }

  /// Sets a category cap from a percentage of [PrepBudget.referenceTotalTokens].
  Future<void> setCategoryPercent(PrepCategory category, int percent) =>
      setCategoryCap(category, (percent.clamp(0, 100) / 100 * PrepBudget.referenceTotalTokens).round());

  /// Configures the quiet-hours window (vision §4.2). Pass null for either
  /// hour to disable quiet hours. Hours are clamped to 0–23.
  Future<void> setQuietHours({int? startHour, int? endHour}) async {
    if (!_canPersist('setQuietHours')) return;
    // Build directly rather than via copyWith: the ?? cascade in copyWith
    // treats an explicit null as "keep current value", so passing null here
    // (i.e. clearing quiet hours) would be silently ignored. Constructing the
    // PrepBudget explicitly ensures null means null.
    final updated = PrepBudget(
      enabled: state.enabled,
      caps: Map<PrepCategory, int>.of(state.caps),
      quietHoursStart: startHour?.clamp(0, 23),
      quietHoursEnd: endHour?.clamp(0, 23),
      disabledSubjects: Set<String>.of(state.disabledSubjects),
      window: state.window,
    );
    state = updated;
    final result = await _repository.save(updated);
    if (result.isFailure) {
      _logger.w('Failed to persist quiet hours: ${result.error}');
    }
  }

  /// Toggles per-subject preparation opt-in (vision §4.2 "per-syllabus opt-in").
  /// When [enabled] is false the subject is added to the disabled set;
  /// when true it is removed.
  Future<void> setSubjectPrepEnabled(String subjectId, bool enabled) async {
    if (!_canPersist('setSubjectPrepEnabled')) return;
    final current = Set<String>.of(state.disabledSubjects);
    if (enabled) {
      current.remove(subjectId);
    } else {
      current.add(subjectId);
    }
    final updated = state.copyWith(disabledSubjects: current);
    state = updated;
    final result = await _repository.save(updated);
    if (result.isFailure) {
      _logger.w('Failed to persist subject prep preference: ${result.error}');
    }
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
/// Also exposes a static [current] reference so tests can install a hand-built
/// gate (e.g. with known `disabledSubjects`) and have IdleExecutor pick it up
/// without fighting Riverpod's override semantics. The provider wiring
/// (`preparationGateProvider`) automatically assigns the constructed instance
/// to [current].
class PreparationGate extends StateNotifier<PreparationGateState> {
  static final Logger _logger = const Logger('PreparationGate');

  /// Current active gate — set by [preparationGateProvider] and also
  /// accessible to tests that want to inject their own instance.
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
  return gate;
});

/// The single off-period preparation queue (Vision Next-Term §4.1–§4.3).
