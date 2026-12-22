import 'package:studyking/features/sessions/services/session_migration_service.dart';
import 'package:studyking/features/settings/services/user_profile_schema_migration.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../errors/result.dart';
import '../utils/logger.dart';
import 'hive_box_names.dart';

/// The on-disk database was written by a newer app version than this build
/// supports (an app downgrade).
///
/// [message] is user-facing: the startup error screen shows it with the
/// retry action, so a downgrade explains itself instead of rendering the
/// normal shell over an uninitialized database (#2417). The data on disk is
/// never modified in this state.
class UnsupportedDatabaseVersionException implements Exception {
  final int storedVersion;
  final int supportedVersion;

  const UnsupportedDatabaseVersionException({
    required this.storedVersion,
    required this.supportedVersion,
  });

  String get message =>
      'Your study data was saved by a newer version of StudyKing '
      '(database version $storedVersion; this build supports up to '
      '$supportedVersion). Downgrading is not supported - install the '
      'newer version again. Your data has not been changed.';

  @override
  String toString() => message;
}

class DatabaseMigration {
  static final Logger _logger = const Logger('DatabaseMigration');
  static const String versionBoxName = HiveBoxNames.dbVersion;
  static const int currentVersionNum = 3;

  static Future<void> runMigrations() async {
    final versions = await HiveInitializer.box<int>(versionBoxName);
    final version = versions.get('version') ?? 0;
    if (version < 0 || version > currentVersionNum) {
      if (version > currentVersionNum) {
        _logger.w(
          'Refusing to open database version $version with a build that '
          'supports only up to $currentVersionNum (downgrade)',
        );
        throw UnsupportedDatabaseVersionException(
          storedVersion: version,
          supportedVersion: currentVersionNum,
        );
      }
      throw StateError('Unsupported database version $version');
    }
    for (var step = version + 1; step <= currentVersionNum; step++) {
      switch (step) {
        case 1: // Original, unversioned schema.
          break;
        case 2:
          final moved = await SessionMigrationService.migrateIfNeeded();
          if (moved.isFailure) {
            throw StateError(moved.error ?? 'Session migration failed');
          }
        case 3:
          // Persist the documented defaults for profile fields added after
          // a record was written (#2267). Corrupt records stay untouched and
          // surface as Result.failure at the repository boundary.
          final backfilled =
              await UserProfileSchemaMigration.backfillMissingFields();
          if (backfilled.isFailure) {
            throw StateError(backfilled.error ?? 'Profile migration failed');
          }
        default:
          throw StateError('Missing database migration $step');
      }
      await versions.put('version', step);
    }
    // The session drain is idempotent and flag-guarded, so run it on every
    // startup. A restore clears the flag before migrating (see
    // [resumeSessionMigrationAfterRestore]); when that drain fails or the app
    // is killed mid-way, the restore is already committed and `version` stays
    // at [currentVersionNum], so the step loop above never re-runs step 2 and
    // the legacy rows would stay invisible forever (#3456). Re-running here
    // retries the drain; a completed migration is a no-op.
    final stranded = await SessionMigrationService.migrateIfNeeded();
    if (stranded.isFailure) {
      throw StateError(stranded.error ?? 'Session migration failed');
    }
  }

  /// Re-runs the idempotent session migration after a backup restore.
  ///
  /// Migration state is device-local: the `db_version` box is not part of a
  /// backup, so restoring an older backup on a device whose migrations already
  /// ran would leave the restored legacy `sessions`/`focus_sessions` rows
  /// invisible to `SessionRepository` forever (#2610). Clearing the flag makes
  /// the drain move them into `sessions_typed`; running it twice is a no-op.
  ///
  /// A no-op when Hive is not initialized (`db_version` not open), e.g. in
  /// unit tests that restore into ad-hoc boxes.
  static Future<Result<void>> resumeSessionMigrationAfterRestore() async {
    if (!Hive.isBoxOpen(versionBoxName)) return Result.success(null);
    try {
      final versions = Hive.box<int>(versionBoxName);
      await versions.delete(SessionMigrationService.flag);
      final moved = await SessionMigrationService.migrateIfNeeded();
      if (moved.isFailure) {
        _logger.w('Session migration after restore failed', moved.error);
        return Result.failure(moved.error ?? 'Session migration failed');
      }
      return Result.success(null);
    } catch (e, stackTrace) {
      _logger.w('Could not resume migrations after restore', e, stackTrace);
      return Result.failure('Could not resume migrations after restore: $e');
    }
  }

  static Future<DatabaseValidationResult> validateSchema() async {
    try {
      final boxes = [
        HiveBoxNames.topics,
        HiveBoxNames.questions,
        HiveBoxNames.answers,
        HiveBoxNames.sources,
        HiveBoxNames.attempts,
        HiveBoxNames.lessons,
        HiveBoxNames.sessions,
      ];

      final missingBoxes = <String>[];
      for (final boxName in boxes) {
        try {
          if (!Hive.isBoxOpen(boxName) && !await Hive.boxExists(boxName)) {
            missingBoxes.add(boxName);
          }
        } catch (e) {
          _logger.w('Failed to open box "$boxName"', e);
          missingBoxes.add(boxName);
        }
      }

      return DatabaseValidationResult(
        isValid: missingBoxes.isEmpty,
        missingBoxes: missingBoxes,
        currentVersion: Hive.box<int>(versionBoxName).get('version') ?? 0,
      );
    } catch (e) {
      _logger.w('Schema validation failed', e);
      return DatabaseValidationResult(isValid: false, error: e.toString());
    }
  }
}

class DatabaseValidationResult {
  final bool isValid;
  final List<String> missingBoxes;
  final int currentVersion;
  final String? error;

  DatabaseValidationResult({
    this.isValid = true,
    this.missingBoxes = const [],
    this.currentVersion = 0,
    this.error,
  });

  bool get hasErrors => error != null || !isValid || missingBoxes.isNotEmpty;
}
