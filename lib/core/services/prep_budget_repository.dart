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

  Box<dynamic>? _box;

  /// Attaches an already-open settings [box] (mirrors `Repository.attachBox`).
  /// Used by tests to inject a fake/throwing box without touching Hive.
  void attachBox(Box<dynamic> box) {
    _box = box;
  }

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
  /// A successfully opened box with no persisted keys is a first run and
  /// yields [PrepBudget.defaults]. Any other problem — box not open, or a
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
      final enabled = box.get(_enabledKey, defaultValue: true) as bool? ?? true;
      final stored = box.get(_capsKey);
      final caps = <PrepCategory, int>{};
      if (stored == null) {
        // Absent key: first run, defaults are legitimate (#1805).
        caps.addAll(PrepBudget.defaults.caps);
      } else if (stored is Map) {
        // Validate every persisted entry: a malformed caps value must fail
        // the load, never silently fall back to permissive defaults.
        for (final entry in stored.entries) {
          if (entry.key is! String || entry.value is! num) {
            _logger.w(
              'Malformed prep budget cap entry: ${entry.key} = ${entry.value}',
            );
            return Result.failure(
              'Failed to load prep budget: malformed cap entry '
              '${entry.key} = ${entry.value}',
            );
          }
        }
        for (final category in PrepCategory.values) {
          final storedCap = stored[category.taskTypeKey];
          // Missing categories fall back to defaults; present-but-malformed
          // entries were rejected above.
          caps[category] = storedCap is num
              ? storedCap.toInt()
              : (PrepBudget.defaults.caps[category] ?? 0);
        }
      } else {
        _logger.w(
          'Malformed prepBudgetCaps: expected Map, got ${stored.runtimeType}',
        );
        return Result.failure(
          'Failed to load prep budget: prepBudgetCaps is not a Map',
        );
      }
      final quietStart = box.get(_quietStartKey) as int?;
      final quietEnd = box.get(_quietEndKey) as int?;
      final disabledList = box.get(_disabledSubjectsKey);
      final Set<String> disabledSubjects;
      if (disabledList == null) {
        disabledSubjects = <String>{};
      } else if (disabledList is List) {
        if (disabledList.any((entry) => entry is! String)) {
          _logger.w(
            'Malformed prepBudgetDisabledSubjects: non-String entries in '
            '$disabledList',
          );
          return Result.failure(
            'Failed to load prep budget: malformed disabled-subject entries',
          );
        }
        disabledSubjects = disabledList.cast<String>().toSet();
      } else {
        _logger.w(
          'Malformed prepBudgetDisabledSubjects: expected List, got '
          '${disabledList.runtimeType}',
        );
        return Result.failure(
          'Failed to load prep budget: prepBudgetDisabledSubjects is not a List',
        );
      }
      final window = PrepBudgetWindow.fromName(box.get(_windowKey) as String?);
      return Result.success(PrepBudget(
        enabled: enabled,
        caps: caps,
        quietHoursStart: quietStart?.clamp(0, 23),
        quietHoursEnd: quietEnd?.clamp(0, 23),
        disabledSubjects: disabledSubjects,
        window: window,
      ));
    } catch (e) {
      _logger.w('Failed to load prep budget from settings box', e);
      return Result.failure('Failed to load prep budget: $e');
    }
  }

  static const _allKeys = [
    _enabledKey,
    _capsKey,
    _quietStartKey,
    _quietEndKey,
    _disabledSubjectsKey,
    _windowKey,
  ];

  /// Persists the given [budget]. Returns a failure if the settings box is not
  /// available, so callers can decide whether to surface an error.
  ///
  /// All keys are applied as a single `putAll` batch (plus one `deleteAll`
  /// for removed quiet-hours keys). The previously persisted values are
  /// snapshotted first and restored if any write fails, so a failed save
  /// never leaves a half-applied budget behind (#1806).
  Future<Result<void>> save(PrepBudget budget) async {
    final box = _box;
    if (box == null || !box.isOpen) {
      return Result.failure('PrepBudgetRepository: settings box not open');
    }
    final previous = <String, dynamic>{
      for (final key in _allKeys)
        if (box.containsKey(key)) key: box.get(key),
    };
    try {
      final caps = <String, int>{
        for (final category in PrepCategory.values)
          category.taskTypeKey: budget.caps[category] ?? 0,
      };
      final values = <String, dynamic>{
        _enabledKey: budget.enabled,
        _capsKey: caps,
        _disabledSubjectsKey: budget.disabledSubjects.toList(),
        _windowKey: budget.window.name,
        if (budget.quietHoursStart != null)
          _quietStartKey: budget.quietHoursStart,
        if (budget.quietHoursEnd != null) _quietEndKey: budget.quietHoursEnd,
      };
      await box.putAll(values);
      final removedKeys =
          _allKeys.where((key) => !values.containsKey(key)).toList();
      if (removedKeys.isNotEmpty) {
        await box.deleteAll(removedKeys);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to persist prep budget', e);
      try {
        if (previous.isNotEmpty) {
          await box.putAll(previous);
        }
        final addedKeys =
            _allKeys.where((key) => !previous.containsKey(key)).toList();
        if (addedKeys.isNotEmpty) {
          await box.deleteAll(addedKeys);
        }
      } catch (rollbackError) {
        _logger.w(
          'Failed to roll back prep budget after failed save',
          rollbackError,
        );
      }
      return Result.failure('Failed to persist prep budget: $e');
    }
  }
}
