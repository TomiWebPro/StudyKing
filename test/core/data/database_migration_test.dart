import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/sessions/services/session_migration_service.dart';

void main() {
  group('DatabaseMigration', () {
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('hive_test_');
      Hive.init(dir.path);
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
    });

    test('runMigrations completes without error', () async {
      await expectLater(DatabaseMigration.runMigrations(), completes);
    });

    test('runMigrations creates version box and sets version', () async {
      await DatabaseMigration.runMigrations();

      final box = Hive.box<int>('db_version');
      expect(box.get('version'), DatabaseMigration.currentVersionNum);
    });

    test('future schema is never downgraded', () async {
      final box = await Hive.openBox<int>('db_version');
      await box.put('version', 99);
      await expectLater(DatabaseMigration.runMigrations(), throwsStateError);
      expect(box.get('version'), 99);
    });

    test('runMigrations is idempotent', () async {
      await DatabaseMigration.runMigrations();
      await DatabaseMigration.runMigrations();

      final box = Hive.box<int>('db_version');
      expect(box.get('version'), DatabaseMigration.currentVersionNum);
    });

    test('runMigrations retries session rows kept by an incomplete migration',
        () async {
      HiveInitializer.registerAdapters();
      final versions = await Hive.openBox<int>(DatabaseMigration.versionBoxName);
      await versions.put('version', DatabaseMigration.currentVersionNum);
      final focus = await Hive.openBox<String>(HiveBoxNames.focusSessions);
      final typed = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
      await focus.put('bad', 'not-json');

      await DatabaseMigration.runMigrations();
      expect(
        versions.get(SessionMigrationService.flag),
        isNull,
        reason: 'the undecodable row is not migrated yet',
      );
      expect(focus.containsKey('bad'), isTrue);

      // A later, fixed decoder (or a repaired row) is migrated on next start
      // even though the schema version is already current.
      await focus.put(
        'bad',
        jsonEncode({
          'id': 'bad-1',
          'startTime': '2025-01-01T10:00:00.000Z',
          'plannedDurationMinutes': 25,
        }),
      );
      await DatabaseMigration.runMigrations();

      expect(typed.containsKey('bad-1'), isTrue);
      expect(versions.get(SessionMigrationService.flag), 1);
    });

    test('resumeSessionMigrationAfterRestore migrates legacy rows once',
        () async {
      HiveInitializer.registerAdapters();
      final versions = await Hive.openBox<int>(DatabaseMigration.versionBoxName);
      await versions.put('version', DatabaseMigration.currentVersionNum);
      await versions.put(SessionMigrationService.flag, 1);
      final legacy = await Hive.openBox<String>(HiveBoxNames.sessions);
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      final typed = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
      await legacy.put(
        's1',
        jsonEncode({
          'id': 's1',
          'startTime': '2025-01-01T10:00:00.000Z',
          'plannedDurationMinutes': 25,
        }),
      );

      final first = await DatabaseMigration.resumeSessionMigrationAfterRestore();
      expect(first.isSuccess, isTrue);
      expect(typed.get('s1'), isA<Session>());
      expect(legacy.containsKey('s1'), isFalse);

      // Running it again must not duplicate or lose anything.
      final second = await DatabaseMigration.resumeSessionMigrationAfterRestore();
      expect(second.isSuccess, isTrue);
      expect(typed.length, 1);
      expect(versions.get('version'), DatabaseMigration.currentVersionNum);
    });

    test(
      'resumeSessionMigrationAfterRestore is a no-op without the version box',
      () async {
        final result =
            await DatabaseMigration.resumeSessionMigrationAfterRestore();

        expect(result.isSuccess, isTrue);
      },
    );

    test('validateSchema checks the initialized schema', () async {
      await HiveInitializer.initialize();

      final result = await DatabaseMigration.validateSchema();

      expect(result.isValid, isTrue);
      expect(result.missingBoxes, isEmpty);
      expect(result.hasErrors, isFalse);
    });

    test('validateSchema handles errors gracefully', () async {
      final result = await DatabaseMigration.validateSchema();

      expect(result.isValid, isFalse);
      expect(result.hasErrors, isTrue);
    });

    test(
      'validateSchema logs the error when the version box is missing',
      () async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() => debugPrint = original);

        // dbVersion box was never opened, so validateSchema hits its outer catch.
        final result = await DatabaseMigration.validateSchema();

        expect(result.isValid, isFalse);
        expect(result.hasErrors, isTrue);
        expect(
          logs.where(
            (l) => l.contains('[W]') && l.contains('Schema validation failed'),
          ),
          isNotEmpty,
        );
      },
    );

    test('DatabaseValidationResult defaults', () {
      final result = DatabaseValidationResult();

      expect(result.isValid, isTrue);
      expect(result.missingBoxes, []);
      expect(result.currentVersion, 0);
      expect(result.error, isNull);
      expect(result.hasErrors, isFalse);
    });

    test('DatabaseValidationResult with errors', () {
      final result = DatabaseValidationResult(
        isValid: false,
        missingBoxes: ['topics', 'questions'],
        error: 'Connection failed',
      );

      expect(result.isValid, isFalse);
      expect(result.missingBoxes, ['topics', 'questions']);
      expect(result.error, 'Connection failed');
      expect(result.hasErrors, isTrue);
    });

    test('DatabaseValidationResult with only missing boxes', () {
      final result = DatabaseValidationResult(missingBoxes: ['topics']);

      expect(result.isValid, isTrue);
      expect(result.missingBoxes, ['topics']);
      expect(result.error, isNull);
      expect(result.hasErrors, isTrue);
    });

    test('DatabaseValidationResult with non-default version', () {
      final result = DatabaseValidationResult(currentVersion: 5);

      expect(result.currentVersion, 5);
      expect(result.isValid, isTrue);
      expect(result.hasErrors, isFalse);
    });

    test('DatabaseValidationResult with error only', () {
      final result = DatabaseValidationResult(
        isValid: false,
        error: 'Disk full',
      );

      expect(result.isValid, isFalse);
      expect(result.missingBoxes, isEmpty);
      expect(result.error, 'Disk full');
      expect(result.hasErrors, isTrue);
    });
  });
}
