import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/logger.dart';

/// Persists the student's preparation budget as raw keys under the settings
/// box (vision Next-Term §4.2 "Preparation budget" settings surface).
///
/// Stored keys (all under [HiveBoxNames.settings]):
///  - `prepBudgetEnabled` : bool, the "Prepare while I'm away" master switch.
///  - `prepBudgetCaps`    : `Map<String,int>` from [PrepCategory.taskTypeKey]
///    to a token cap. Missing categories fall back to [PrepBudget.defaults].
///  - `prepBudgetQuietStart`: int hour (0–23) or absent (quiet hours off).
///  - `prepBudgetQuietEnd`  : int hour (0–23) or absent (quiet hours off).
///  - `prepBudgetDisabledSubjects`: `List<String>` of subject IDs where
///    preparation is disabled (per-syllabus opt-in, vision §4.2).
///  - `prepBudgetWindow`  : `String` ([PrepBudgetWindow.name]) for the
///    rolling cap window; absent/unknown falls back to
///    [PrepBudgetWindow.week].
///
/// Using raw keys (rather than HiveFields on [SettingsBox]) keeps this
/// opt-in feature decoupled from the SettingsBox adapter generation and the
/// legacy migration path used by [SettingsRepository].
class PrepBudgetRepository {
  static final Logger _logger = const Logger('PrepBudgetRepository');
  static const String _enabledKey = 'prepBudgetEnabled';
  static const String _capsKey = 'prepBudgetCaps';
  static const String _quietStartKey = 'prepBudgetQuietStart';
  static const String _quietEndKey = 'prepBudgetQuietEnd';
  static const String _disabledSubjectsKey = 'prepBudgetDisabledSubjects';
  static const String _windowKey = 'prepBudgetWindow';

  /// Every key this repository owns. Used to tell a first run (no prep state
  /// at all) from a partial/corrupt state (some keys persisted, others lost).
  static const List<String> _ownedKeys = [
    _enabledKey,
    _capsKey,
    _quietStartKey,
    _quietEndKey,
    _disabledSubjectsKey,
    _windowKey,
  ];

  Box<dynamic>? _box;

  /// Opens the settings box if it is not already open. Safe to call repeatedly.
  Future<Result<void>> init() async {
    if (_box != null && _box!.isOpen) return Result.success(null);
    try {
      _box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to open settings box for prep budget', e);
      _box = null;
      return Result.failure('Failed to open settings box: $e');
    }
  }

  /// Loads the persisted budget.
  ///
  /// A successfully opened box with no prep keys is a first run and yields
  /// [PrepBudget.defaults]. Any other problem — box not open, a partially
  /// persisted state (some prep keys but no master switch/caps, #1934), or a
  /// persisted value that fails to decode — is a *failure*, never a
  /// permissive-defaults success: returning defaults would silently
  /// re-enable preparation (master switch on, no disabled subjects, no
  /// quiet hours) for a student who had switched it off (issue #1068).
  /// Callers must keep their last-known/deny state and surface the error.
  Result<PrepBudget> load() {
    final box = _box;
    if (box == null || !box.isOpen) {
      _logger.w('Failed to load prep budget: settings box not open');
      return Result.failure('PrepBudgetRepository: settings box not open');
    }
    try {
      // The settings box is shared with unrelated settings, so a first run
      // is decided on the keys this repository owns: with no prep key at all
      // there is nothing to preserve and defaults are safe. As soon as ANY
      // prep key exists the state is partial unless the full master state
      // (enabled + caps) is present, and defaulting the missing pieces would
      // silently re-enable preparation the student switched off (#1934).
      final hasAnyPrepState = _ownedKeys.any(box.containsKey);
      if (!hasAnyPrepState) {
        return Result.success(PrepBudget.defaults);
      }
      final enabledRaw = box.get(_enabledKey);
      final stored = box.get(_capsKey);
      if (enabledRaw is! bool || stored is! Map) {
        _logger.w(
          'Prep budget state is partial or corrupt '
          '(enabled=${enabledRaw?.runtimeType}, caps=${stored?.runtimeType}); '
          'refusing to fall back to permissive defaults',
        );
        return Result.failure(
          'Failed to load prep budget: incomplete persisted state',
        );
      }
      final quietStartRaw = box.get(_quietStartKey);
      final quietEndRaw = box.get(_quietEndKey);
      final disabledList = box.get(_disabledSubjectsKey);
      final windowRaw = box.get(_windowKey);
      // A value that does not decode is a failure, never a default: defaults
      // could re-enable preparation the student had switched off (#1805).
      final malformed = <String>[
        if (PrepCategory.values.any((c) =>
            stored[c.taskTypeKey] != null && stored[c.taskTypeKey] is! num))
          _capsKey,
        if (quietStartRaw != null && quietStartRaw is! int) _quietStartKey,
        if (quietEndRaw != null && quietEndRaw is! int) _quietEndKey,
        if (disabledList != null &&
            (disabledList is! List || disabledList.any((e) => e is! String)))
          _disabledSubjectsKey,
        if (windowRaw != null &&
            !PrepBudgetWindow.values.any((w) => w.name == windowRaw))
          _windowKey,
      ];
      if (malformed.isNotEmpty) {
        _logger.w('Prep budget has malformed values: ${malformed.join(', ')}');
        return Result.failure(
          'Failed to load prep budget: malformed ${malformed.join(', ')}',
        );
      }
      final enabled = enabledRaw;
      final caps = <PrepCategory, int>{};
      for (final category in PrepCategory.values) {
        final storedCap = stored[category.taskTypeKey];
        caps[category] = storedCap is num
            ? storedCap.toInt()
            : (PrepBudget.defaults.caps[category] ?? 0);
      }
      final quietStart = quietStartRaw as int?;
      final quietEnd = quietEndRaw as int?;
      final disabledSubjects = disabledList is List
          ? disabledList.whereType<String>().toSet()
          : <String>{};
      final window = PrepBudgetWindow.fromName(windowRaw as String?);
      final budget = PrepBudget(
        enabled: enabled,
        caps: caps,
        quietHoursStart: quietStart?.clamp(0, 23),
        quietHoursEnd: quietEnd?.clamp(0, 23),
        disabledSubjects: disabledSubjects,
        window: window,
      );
      // Legacy persisted budgets could allocate more than the reference
      // total across categories; bring them back inside the partition
      // (issue #1041) instead of resurrecting the over-allocation.
      final normalized = budget.clampedToReferenceBudget();
      if (!identical(normalized, budget)) {
        _logger.w(
          'Stored prep budget caps summed to ${budget.totalCappedTokens} '
          'tokens, exceeding ${PrepBudget.referenceTotalTokens}; clamped on load',
        );
      }
      return Result.success(normalized);
    } catch (e) {
      _logger.w('Failed to load prep budget from settings box', e);
      return Result.failure('Failed to load prep budget: $e');
    }
  }

  /// Persists the given [budget]. Returns a failure if the settings box is not
  /// available, so callers can decide whether to surface an error.
  Future<Result<void>> save(PrepBudget budget) async {
    final box = _box;
    if (box == null || !box.isOpen) {
      return Result.failure('PrepBudgetRepository: settings box not open');
    }
    // What is stored now, so a half-done save can be undone (#4025).
    final keys = [
      _enabledKey,
      _capsKey,
      _quietStartKey,
      _quietEndKey,
      _disabledSubjectsKey,
      _windowKey,
    ];
    final before = <String, Object?>{
      for (final key in keys)
        if (box.containsKey(key)) key: box.get(key),
    };
    try {
      // Persist only partition-valid caps (issue #1041): a budget built
      // outside the enforcing setters is clamped before it reaches disk.
      final normalized = budget.clampedToReferenceBudget();
      if (!identical(normalized, budget)) {
        _logger.w(
          'Prep budget caps summed to ${budget.totalCappedTokens} tokens, '
          'exceeding ${PrepBudget.referenceTotalTokens}; clamped before save',
        );
      }
      final caps = <String, int>{
        for (final category in PrepCategory.values)
          category.taskTypeKey: normalized.caps[category] ?? 0,
      };
      await box.put(_enabledKey, budget.enabled);
      await box.put(_capsKey, caps);
      if (budget.quietHoursStart != null) {
        await box.put(_quietStartKey, budget.quietHoursStart!);
      } else {
        await box.delete(_quietStartKey);
      }
      if (budget.quietHoursEnd != null) {
        await box.put(_quietEndKey, budget.quietHoursEnd!);
      } else {
        await box.delete(_quietEndKey);
      }
      await box.put(
        _disabledSubjectsKey,
        budget.disabledSubjects.toList(),
      );
      await box.put(_windowKey, budget.window.name);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to persist prep budget', e);
      try {
        for (final key in keys) {
          if (before.containsKey(key)) {
            await box.put(key, before[key]);
          } else {
            await box.delete(key);
          }
        }
      } catch (restoreError) {
        _logger.w('Failed to restore the prep budget', restoreError);
      }
      return Result.failure('Failed to persist prep budget: $e');
    }
  }
}
