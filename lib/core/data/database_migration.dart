import 'package:studyking/features/sessions/services/session_migration_service.dart';
import 'package:studyking/features/settings/services/user_profile_schema_migration.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../utils/logger.dart';
import 'hive_box_names.dart';

class DatabaseMigration {
  static final Logger _logger = const Logger('DatabaseMigration');
  static const String versionBoxName = HiveBoxNames.dbVersion;
  static const int currentVersionNum = 3;

  static Future<void> runMigrations() async {
    final versions = await HiveInitializer.box<int>(versionBoxName);
    final version = versions.get('version') ?? 0;
    if (version < 0 || version > currentVersionNum) {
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
