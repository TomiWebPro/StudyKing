import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';

class SettingsService {
  static final Logger _logger = const Logger('SettingsService');

  /// Conservative daily cap applied when a stored `dailyCapMinutes`
  /// value is present but unreadable (#1758). Returning 0 there would
  /// silently disable the overwork guard ("no limit"); an absent key
  /// still means an explicit/no limit (0).
  static const int conservativeDailyCapMinutes = 120;

  static int getDailyCapMinutes() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return 0;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final raw = box.get('dailyCapMinutes');
      if (raw == null) return 0;
      final int? minutes;
      if (raw is num) {
        minutes = raw.round();
      } else {
        minutes = int.tryParse('$raw') ?? double.tryParse('$raw')?.round();
      }
      if (minutes != null && minutes >= 0) return minutes;
      _logger.w(
        'getDailyCapMinutes: unreadable dailyCapMinutes value '
        '(got ${raw.runtimeType}: $raw), defaulting to $conservativeDailyCapMinutes',
      );
      return conservativeDailyCapMinutes;
    } catch (e) {
      _logger.w('getDailyCapMinutes failed, defaulting to $conservativeDailyCapMinutes', e);
      return conservativeDailyCapMinutes;
    }
  }

  static int getMentorCheckinFrequency() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return 1;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      return box.get('mentorCheckinFrequencyDays', defaultValue: 1) as int;
    } catch (e) {
      _logger.w('getMentorCheckinFrequency failed, defaulting to 1', e);
      return 1;
    }
  }

  static int getScheduleDurationMinutes() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return defaultSessionDurationMinutes;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final stored = box.get('defaultScheduleDuration', defaultValue: defaultSessionDurationMinutes) as int;
      return stored > 0 && stored <= 480 ? stored : defaultSessionDurationMinutes;
    } catch (e) {
      _logger.w('getScheduleDurationMinutes failed, defaulting to $defaultSessionDurationMinutes', e);
      return defaultSessionDurationMinutes;
    }
  }

  static int getTeachingDurationMinutes() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return 45;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final stored = box.get('defaultTeachingDuration', defaultValue: 45) as int;
      return stored > 0 && stored <= 480 ? stored : 45;
    } catch (e) {
      _logger.w('getTeachingDurationMinutes failed, defaulting to 45', e);
      return 45;
    }
  }

  /// Wellbeing reminder keys stored in the settings box as a JSON-encoded list.
  /// Each entry is a map with `reminderType` (bedtime|break|pacing), `time`
  /// (HH:MM), `enabled` (bool), and optional `note` (String).
  static const String _wellbeingRemindersKey = 'wellbeing_reminders';

  /// Reads all persisted wellbeing reminders from the settings box.
  /// Returns an empty list when the box is closed or the key is absent.
  ///
  /// Entries are parsed one by one (#770): a malformed entry (not a map,
  /// or a map with non-String keys) is logged with its index/value and
  /// skipped, so one bad entry never discards the valid reminders — and
  /// a following [saveWellbeingReminder] therefore preserves them.
  static List<Map<String, dynamic>> getWellbeingReminders() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
      _logger.w('getWellbeingReminders: settings box is not open, returning empty list');
      return [];
    }
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final raw = box.get(_wellbeingRemindersKey);
      if (raw == null) return [];
      if (raw is! List) {
        _logger.w(
          'getWellbeingReminders: skipping malformed value (expected List, got ${raw.runtimeType}): $raw',
        );
        return [];
      }
      final reminders = <Map<String, dynamic>>[];
      for (var i = 0; i < raw.length; i++) {
        final entry = raw[i];
        if (entry is! Map) {
          _logger.w(
            'getWellbeingReminders: skipping malformed reminder at index $i (expected Map, got ${entry.runtimeType}): $entry',
          );
          continue;
        }
        Object? nonStringKey;
        for (final key in entry.keys) {
          if (key is! String) {
            nonStringKey = key;
            break;
          }
        }
        if (nonStringKey != null) {
          _logger.w(
            'getWellbeingReminders: skipping malformed reminder at index $i (non-String key ${nonStringKey.runtimeType}: $nonStringKey): $entry',
          );
          continue;
        }
        reminders.add(Map<String, dynamic>.from(entry));
      }
      return reminders;
    } catch (e) {
      _logger.w('getWellbeingReminders failed, returning empty list', e);
      return [];
    }
  }

  /// Adds or replaces a wellbeing reminder. If a reminder with the same
  /// `reminderType` already exists it is updated in place; otherwise the
  /// new reminder is appended.
  ///
  /// Disabling a reminder is a flag-only change (#2022): the model routinely
  /// emits an empty/garbage `time` (or no `note`) when the student says "turn
  /// off my bedtime reminder", so for `enabled == false` the previously stored
  /// `time`/`note` are kept instead of being clobbered. Otherwise a later
  /// re-enable or display would have no time left to restore.
  static Future<bool> saveWellbeingReminder(Map<String, dynamic> reminder) async {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
      _logger.w('saveWellbeingReminder: settings box is not open, reminder not persisted: $reminder');
      return false;
    }
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final existing = getWellbeingReminders();
      final reminderType = reminder['reminderType'] as String? ?? '';
      final index = existing.indexWhere(
        (r) => (r['reminderType'] as String? ?? '') == reminderType,
      );
      if (index >= 0) {
        final previous = existing[index];
        final merged = Map<String, dynamic>.from(previous);
        for (final entry in reminder.entries) {
          if (entry.value != null) merged[entry.key] = entry.value;
        }
        if (reminder['enabled'] == false) {
          final storedTime = previous['time'];
          if (storedTime is String && storedTime.isNotEmpty) {
            merged['time'] = storedTime;
          }
          final storedNote = previous['note'];
          if (reminder['note'] == null && storedNote != null) {
            merged['note'] = storedNote;
          }
        }
        existing[index] = merged;
      } else {
        existing.add(reminder);
      }
      await box.put(_wellbeingRemindersKey, existing);
      return true;
    } catch (e) {
      _logger.w('saveWellbeingReminder failed to persist reminder', e);
      return false;
    }
  }
}
