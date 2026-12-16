import 'package:studyking/features/sessions/services/session_migration_service.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/storage_key.dart';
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
          await _rekeyMasteryRows();
        default:
          throw StateError('Missing database migration $step');
      }
      await versions.put('version', step);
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
