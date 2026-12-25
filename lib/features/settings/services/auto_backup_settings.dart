import 'package:hive_flutter/hive_flutter.dart';

/// Typed, defensive reads of the auto-backup settings stored as raw keys in
/// the settings box.
///
/// A restored backup can hold a value of the wrong type (a double interval, a
/// non-ISO date, a path from another device). Casting blindly used to throw
/// inside the auto-backup check and the settings dialog, silently disabling
/// auto-backup forever (#1488); every read here falls back instead.
class AutoBackupSettings {
  AutoBackupSettings._();

  static const String intervalDaysKey = 'autoBackupIntervalDays';
  static const String lastBackupDateKey = 'lastAutoBackupDate';
  static const String lastBackupPathKey = 'lastAutoBackupPath';

  /// Configured interval in days; 0 means auto-backup is off.
  ///
  /// A numeric value stored as a double (e.g. `7.0` from a restored backup)
  /// is coerced so auto-backup keeps running with that interval; anything
  /// non-numeric counts as off.
  static int intervalDays(Box box) {
    // The typed settings record is the single source of truth; the raw key
    // is only a fallback for boxes written by older builds.
    final stored = box.get('settings');
    if (stored is Map) {
      final typed = stored['autoBackupIntervalDays'];
      if (typed is num) return typed.toInt();
    }
    final raw = box.get(intervalDaysKey);
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return 0;
  }

  /// Time of the last successful backup, or null when the stored value is
  /// missing or not an ISO-8601 date.
  ///
  /// Null counts as "never backed up" for the due check, so a malformed date
  /// makes the next check run instead of throwing and disabling backups.
  static DateTime? lastBackupDate(Box box) {
    final raw = box.get(lastBackupDateKey);
    if (raw is! String) return null;
    return DateTime.tryParse(raw);
  }

  /// Path of the last successful backup, or null when missing or empty.
  static String? lastBackupPath(Box box) {
    final raw = box.get(lastBackupPathKey);
    if (raw is! String || raw.isEmpty) return null;
    return raw;
  }
}
