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
      // The typed settings record is the single source of truth; the raw
      // top-level key is only a fallback for boxes written by older builds
      // (SettingsRepository migrates it on the next settings read).
      final stored = box.get('settings');
      final raw = stored is Map && stored.containsKey('dailyCapMinutes')
          ? stored['dailyCapMinutes']
          : box.get('dailyCapMinutes');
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

  /// Whether lesson reminders may be armed at all: the master "Enable
  /// Notifications" switch AND the lesson channel toggle (#314).
  ///
  /// Reads the persisted settings record (`SettingsBox`) the same way as
  /// [_readSessionDurationMinutes], with the legacy top-level keys as
  /// fallback for boxes written before the record existed. Defaults to
  /// enabled when the box is closed or the value is unreadable, so a broken
  /// settings read never silently stops reminders.
  static bool getLessonRemindersEnabled() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return true;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      bool? readBool(Object? value) => value is bool ? value : null;
      final stored = box.get('settings');
      bool? notificationsEnabled;
      bool? lessonNotifications;
      if (stored is Map) {
        notificationsEnabled = readBool(stored['studyRemindersEnabled']);
        lessonNotifications = readBool(stored['lessonNotificationsEnabled']);
      }
      notificationsEnabled ??= readBool(box.get('studyRemindersEnabled'));
      lessonNotifications ??= readBool(box.get('lessonNotificationsEnabled'));
      return (notificationsEnabled ?? true) && (lessonNotifications ?? true);
    } catch (e) {
      _logger.w(
        'Failed to read lesson reminder settings, defaulting to enabled',
        e,
      );
      return true;
    }
  }

  /// Settings-box key holding the ISO timestamp of the last mentor
  /// wellbeing check attempt. Persisted so the check-in cadence survives
  /// restarts instead of re-running on every daily tick.
  static const String mentorLastCheckinKey = 'mentor_last_checkin';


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

  /// Persists the mentor check-in frequency in days (0 disables it).
  /// Returns false when the settings box is unavailable or the write fails.
  static Future<bool> setMentorCheckinFrequency(int days) async {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return false;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      await box.put('mentorCheckinFrequencyDays', days);
      return true;
    } catch (e) {
      _logger.w('setMentorCheckinFrequency failed', e);
      return false;
    }
  }

  /// The last mentor wellbeing check attempt, or null when it never ran or
  /// the stored value is unreadable.
  static DateTime? getMentorLastCheckin() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return null;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final raw = box.get(mentorLastCheckinKey);
      if (raw is! String) return null;
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) {
        _logger.w('Unparsable mentor_last_checkin value: $raw');
      }
      return parsed;
    } catch (e) {
      _logger.w('getMentorLastCheckin failed', e);
      return null;
    }
  }

  /// Records [at] as the last mentor check attempt. Returns false when the
  /// settings box is unavailable or the write fails.
  static Future<bool> setMentorLastCheckin(DateTime at) async {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return false;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      await box.put(mentorLastCheckinKey, at.toIso8601String());
      return true;
    } catch (e) {
      _logger.w('setMentorLastCheckin failed', e);
      return false;
    }
  }

  /// Settings-box key holding the explicit syllabus focus
  /// (`{subjectId, subjectTitle, days, expiresAt}`) so a focus the student
  /// set "for the next 2 weeks" survives a restart (#4054).
  static const String syllabusFocusKey = 'syllabus_focus';

  /// The persisted explicit syllabus focus, or null when it is absent,
  /// unreadable or the settings box is closed.
  static Map<String, dynamic>? getSyllabusFocus() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return null;
    try {
      final raw = Hive.box(HiveBoxNames.settings).get(syllabusFocusKey);
      if (raw == null) return null;
      if (raw is! Map) {
        _logger.w(
          'getSyllabusFocus: ignoring malformed value '
          '(expected Map, got ${raw.runtimeType}): $raw',
        );
        return null;
      }
      return Map<String, dynamic>.from(raw);
    } catch (e) {
      _logger.w('getSyllabusFocus failed', e);
      return null;
    }
  }

  /// Persists the explicit syllabus focus. Returns false when the settings
  /// box is unavailable or the write fails.
  static Future<bool> setSyllabusFocus(Map<String, dynamic> focus) async {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return false;
    try {
      await Hive.box(HiveBoxNames.settings).put(syllabusFocusKey, focus);
      return true;
    } catch (e) {
      _logger.w('setSyllabusFocus failed', e);
      return false;
    }
  }

  /// Clears the persisted explicit syllabus focus. A closed settings box is a
  /// no-op success (there is nothing persisted to clear); returns false only
  /// when an actual clear failed.
  static Future<bool> clearSyllabusFocus() async {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return true;
    try {
      await Hive.box(HiveBoxNames.settings).delete(syllabusFocusKey);
      return true;
    } catch (e) {
      _logger.w('clearSyllabusFocus failed', e);
      return false;
    }
  }

  /// The student's configured Session Duration, read from the persisted
  /// settings record (`SettingsBox.sessionDurationMinutes`) so mentor
  /// scheduling and tutor sessions honour the same setting as the focus
  /// timer. The two getters below used to read top-level
  /// `defaultScheduleDuration` / `defaultTeachingDuration` Hive keys that no
  /// production code ever wrote, so the setting never reached them (#1287).
  ///
  /// Returns [fallback] when the settings box is closed, the value is absent,
  /// or the stored value is unreadable/out of range.
  static int _readSessionDurationMinutes(int fallback) {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return fallback;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final stored = box.get('settings');
      int? minutes;
      if (stored is Map) {
        minutes = (stored['sessionDurationMinutes'] as num?)?.toInt();
      }
      // Boxes written before the settings record existed keep the value at
      // the top level until SettingsRepository.getSettings() migrates it.
      minutes ??= (box.get('sessionDurationMinutes') as num?)?.toInt();
      if (minutes == null) return fallback;
      if (minutes > 0 && minutes <= 480) return minutes;
      _logger.w(
        'sessionDurationMinutes out of range ($minutes), defaulting to $fallback',
      );
      return fallback;
    } catch (e) {
      _logger.w('Failed to read sessionDurationMinutes, defaulting to $fallback', e);
      return fallback;
    }
  }

  static int getScheduleDurationMinutes() =>
      _readSessionDurationMinutes(defaultSessionDurationMinutes);

  static int getTeachingDurationMinutes() =>
      _readSessionDurationMinutes(defaultSessionDurationMinutes);

  /// Wellbeing reminder keys stored in the settings box as a list of maps.
  /// Each entry is a map with `reminderType` (bedtime|break|pacing), `time`
  /// (HH:MM), `enabled` (bool), and optional `note` (String).
  ///
  /// Public so the backup restore contract validates the same storage key
  /// this service writes and reads, instead of duplicating the literal.
  static const String wellbeingRemindersKey = 'wellbeing_reminders';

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
      final raw = box.get(wellbeingRemindersKey);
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
      await box.put(wellbeingRemindersKey, existing);
      return true;
    } catch (e) {
      _logger.w('saveWellbeingReminder failed to persist reminder', e);
      return false;
    }
  }
}
