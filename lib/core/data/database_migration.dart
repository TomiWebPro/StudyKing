import 'package:studyking/features/sessions/services/session_migration_service.dart';
import 'package:studyking/features/settings/services/user_profile_schema_migration.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/storage_key.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../errors/result.dart';
import '../errors/data_failure.dart';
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
            throw ResultReadError(moved.error ?? 'Session migration failed',
              errorKind: moved.errorKind);
          }
        case 3:
          await _rekeyMasteryRows();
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
      throw ResultReadError(stranded.error ?? 'Session migration failed',
          errorKind: stranded.errorKind);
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
        return Result.propagate(moved);
      }
      return Result.success(null);
    } catch (e, stackTrace) {
      _logger.w('Could not resume migrations after restore', e, stackTrace);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageMigrationFailed,
        technicalDetail: e.toString(),
      ));
    }
  }

  /// Moves mastery rows from the legacy `'<studentId>_<topicId>'` keys to the
  /// length-prefixed [buildStorageKey] format. The new key is derived from the
  /// record's typed fields only - the old key is treated as opaque and never
  /// parsed. The new entry is written before the old one is deleted so an
  /// interruption can duplicate a row but never lose it.
  static Future<void> _rekeyMasteryRows() async {
    await _rekeyByTypedFields<MasteryState>(
      HiveBoxNames.masteryStates,
      (row) => buildStorageKey([row.studentId, row.topicId]),
      (row) => MasteryState.fromJson(row.toJson()),
    );
    await _rekeyByTypedFields<QuestionMasteryState>(
      HiveBoxNames.questionMasteryStates,
      (row) => buildStorageKey([row.studentId, row.questionId]),
      (row) => QuestionMasteryState.fromJson(row.toJson()),
    );
  }

  static Future<void> _rekeyByTypedFields<T>(
    String boxName,
    String Function(T row) keyOf,
    T Function(T row) copy,
  ) async {
    if (!Hive.isBoxOpen(boxName)) return;
    final box = Hive.box<T>(boxName);
    final rows = box.toMap().entries.toList();
    var moved = 0;
    for (final entry in rows) {
      final newKey = keyOf(entry.value);
      if (entry.key == newKey) continue;
      // A detached copy can be stored under the new key while the original
      // is still attached to the old one; then the old entry is dropped.
      await box.put(newKey, copy(entry.value));
      await box.delete(entry.key);
      moved++;
    }
    await box.flush();
    if (moved > 0) {
      _logger.i('Re-keyed $moved rows in $boxName');
    }
  }

  /// Boxes that are no longer part of the live schema.
  ///
  /// `answers` has no reader or writer left in the app (only backup labels)
  /// and `sessions` is the legacy box drained into `sessions_typed` by
  /// [SessionMigrationService]. Their state says nothing about the health of
  /// the current database, so [validateSchema] does not check them (#795).
  static const Set<String> _retiredValidationBoxes = {
    HiveBoxNames.answers,
    HiveBoxNames.sessions,
  };

  /// Checks that every box the app registers can actually be opened and read.
  ///
  /// The box list comes from [HiveInitializer.visitBoxes] - the same schema
  /// the app opens at startup - instead of a hand-maintained subset that
  /// drifts from it. Boxes are opened through [HiveInitializer.box], so a
  /// corrupt file is reported as invalid instead of passing on existence
  /// alone (including a box repaired by crash recovery, #1459), and a
  /// missing box is reported without being created (#795).
  static Future<DatabaseValidationResult> validateSchema() async {
    var currentVersion = 0;
    try {
      final invalidBoxes = <String>[];
      final checks = <Future<void> Function()>[];
      HiveInitializer.visitBoxes(<T>(String boxName) {
        if (_retiredValidationBoxes.contains(boxName)) return;
        checks.add(() async {
          try {
            // Opening a missing box would create it; validation is read-only.
            if (!Hive.isBoxOpen(boxName) && !await Hive.boxExists(boxName)) {
              invalidBoxes.add(boxName);
              return;
            }
            final box = await HiveInitializer.box<T>(boxName);
            // A box whose corrupt trailing frame was dropped by crash
            // recovery opens fine, but it was corrupt: report it invalid
            // instead of passing on the repaired open alone (#1459, #795).
            if (HiveInitializer.wasRecovered(boxName)) {
              invalidBoxes.add(boxName);
              return;
            }
            // Opening decodes the file, reading an entry proves the records
            // are usable too.
            if (box.isNotEmpty) box.get(box.keys.first);
          } catch (e) {
            _logger.w('Failed to read box "$boxName"', e);
            invalidBoxes.add(boxName);
          }
        });
      });
      // Sequential: keeps the schema order deterministic and does not open
      // the whole database at once.
      for (final check in checks) {
        await check();
      }
      // Guarded: on a first run the version box may not exist yet. The
      // unguarded read used to throw out of the method instead (#795).
      if (Hive.isBoxOpen(versionBoxName)) {
        currentVersion = Hive.box<int>(versionBoxName).get('version') ?? 0;
      }
      return DatabaseValidationResult(
        isValid: invalidBoxes.isEmpty,
        missingBoxes: invalidBoxes,
        currentVersion: currentVersion,
      );
    } catch (e) {
      _logger.w('Schema validation failed', e);
      return DatabaseValidationResult(
        isValid: false,
        error: e.toString(),
        currentVersion: currentVersion,
      );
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
