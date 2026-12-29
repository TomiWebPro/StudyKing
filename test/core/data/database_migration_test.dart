import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/storage_key.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/sessions/services/session_migration_service.dart';

void main() {
  group('DatabaseMigration', () {
    late Directory hiveDir;
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      hiveDir = await Directory.systemTemp.createTemp('hive_test_');
      Hive.init(hiveDir.path);
      addTearDown(() async {
        await Hive.close();
        await hiveDir.delete(recursive: true);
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
      await expectLater(
        DatabaseMigration.runMigrations(),
        throwsA(isA<UnsupportedDatabaseVersionException>()),
      );
      expect(box.get('version'), 99);
    });

    test(
      'downgrade exception carries a user-facing explanation (#2417)',
      () async {
        final box = await Hive.openBox<int>('db_version');
        final stored = DatabaseMigration.currentVersionNum + 1;
        await box.put('version', stored);

        try {
          await DatabaseMigration.runMigrations();
          fail('expected UnsupportedDatabaseVersionException');
        } on UnsupportedDatabaseVersionException catch (e) {
          expect(e.storedVersion, stored);
          expect(e.supportedVersion, DatabaseMigration.currentVersionNum);
          expect(e.message, contains('newer version of StudyKing'));
          expect(e.message, contains('Downgrading is not supported'));
          expect(e.message, contains('data has not been changed'));
        }

        // The newer database must be left untouched, never rewritten.
        expect(box.get('version'), stored);
      },
    );

    test('runMigrations is idempotent', () async {
      await DatabaseMigration.runMigrations();
      await DatabaseMigration.runMigrations();

      final box = Hive.box<int>('db_version');
      expect(box.get('version'), DatabaseMigration.currentVersionNum);
    });

    test('re-keys legacy mastery rows from their typed fields', () async {
      await HiveInitializer.initialize();
      final mastery = Hive.box<MasteryState>(HiveBoxNames.masteryStates);
      const legacyKey = 'stu1_topic1';
      await mastery.put(
        legacyKey,
        MasteryState.initial(studentId: 'stu1', topicId: 'topic1'),
      );
      // Simulate an install that predates the length-prefixed keys.
      await Hive.box<int>(HiveBoxNames.dbVersion).put('version', 2);

      await DatabaseMigration.runMigrations();

      final migratedKey = buildStorageKey(['stu1', 'topic1']);
      expect(mastery.get(legacyKey), isNull);
      expect(mastery.get(migratedKey), isNotNull);
      expect(mastery.get(migratedKey)!.topicId, 'topic1');
      expect(mastery.get(migratedKey)!.studentId, 'stu1');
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

    test(
      'resumeSessionMigrationAfterRestore migrates legacy rows once',
      () async {
        HiveInitializer.registerAdapters();
        final versions = await Hive.openBox<int>(
          DatabaseMigration.versionBoxName,
        );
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

        final first =
            await DatabaseMigration.resumeSessionMigrationAfterRestore();
        expect(first.isSuccess, isTrue);
        expect(typed.get('s1'), isA<Session>());
        expect(legacy.containsKey('s1'), isFalse);

        // Running it again must not duplicate or lose anything.
        final second =
            await DatabaseMigration.resumeSessionMigrationAfterRestore();
        expect(second.isSuccess, isTrue);
        expect(typed.length, 1);
        expect(versions.get('version'), DatabaseMigration.currentVersionNum);
      },
    );

    test(
      'resumeSessionMigrationAfterRestore is a no-op without the version box',
      () async {
        final result =
            await DatabaseMigration.resumeSessionMigrationAfterRestore();

        expect(result.isSuccess, isTrue);
      },
    );

    // #3456: a restore commits its writes, then the post-restore drain clears
    // the migration flag before migrating. If that drain fails or the app is
    // killed in between, `version` stays at currentVersionNum, so the step
    // loop never re-runs step 2 and the restored legacy rows would stay
    // invisible to SessionRepository forever.
    test(
      'runMigrations drains legacy rows stranded after a failed drain',
      () async {
        HiveInitializer.registerAdapters();
        final versions = await Hive.openBox<int>(
          DatabaseMigration.versionBoxName,
        );
        await versions.put('version', DatabaseMigration.currentVersionNum);
        final legacy = await Hive.openBox<String>(HiveBoxNames.sessions);
        final focus = await Hive.openBox<String>(HiveBoxNames.focusSessions);
        final typed = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        await legacy.put(
          's1',
          jsonEncode({
            'id': 's1',
            'startTime': '2025-01-01T10:00:00.000Z',
            'plannedDurationMinutes': 25,
          }),
        );
        await focus.put(
          'f1',
          jsonEncode({
            'id': 'f1',
            'startTime': '2025-01-02T10:00:00.000Z',
            'durationMinutes': 30,
          }),
        );
        // The flag was cleared by the drain and the drain did not complete.
        expect(versions.get(SessionMigrationService.flag), isNull);

        await DatabaseMigration.runMigrations();

        expect(typed.get('s1'), isA<Session>());
        expect(typed.get('f1'), isA<Session>());
        expect(legacy.containsKey('s1'), isFalse);
        expect(focus.containsKey('f1'), isFalse);
        expect(versions.get(SessionMigrationService.flag), 1);
        expect(versions.get('version'), DatabaseMigration.currentVersionNum);
      },
    );

    test('HiveInitializer.initialize drains stranded legacy rows', () async {
      HiveInitializer.registerAdapters();
      final versions = await Hive.openBox<int>(
        DatabaseMigration.versionBoxName,
      );
      await versions.put('version', DatabaseMigration.currentVersionNum);
      final legacy = await Hive.openBox<String>(HiveBoxNames.sessions);
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
      await legacy.put(
        's1',
        jsonEncode({
          'id': 's1',
          'startTime': '2025-01-01T10:00:00.000Z',
          'plannedDurationMinutes': 25,
        }),
      );

      await HiveInitializer.initialize();

      final typed = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      expect(typed.get('s1'), isA<Session>());
      expect(legacy.containsKey('s1'), isFalse);
      expect(
        Hive.box<int>(
          DatabaseMigration.versionBoxName,
        ).get(SessionMigrationService.flag),
        1,
      );
    });

    test(
      'runMigrations keeps a completed session migration untouched',
      () async {
        HiveInitializer.registerAdapters();
        final versions = await Hive.openBox<int>(
          DatabaseMigration.versionBoxName,
        );
        await versions.put('version', DatabaseMigration.currentVersionNum);
        await versions.put(SessionMigrationService.flag, 1);
        final legacy = await Hive.openBox<String>(HiveBoxNames.sessions);
        final typed = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        await legacy.put(
          's1',
          jsonEncode({
            'id': 's1',
            'startTime': '2025-01-01T10:00:00.000Z',
            'plannedDurationMinutes': 25,
          }),
        );

        await DatabaseMigration.runMigrations();

        expect(typed.containsKey('s1'), isFalse);
        expect(legacy.containsKey('s1'), isTrue);
        expect(versions.get(SessionMigrationService.flag), 1);
      },
    );

    test('validateSchema checks the initialized schema', () async {
      await HiveInitializer.initialize();

      final result = await DatabaseMigration.validateSchema();

      expect(result.isValid, isTrue);
      expect(result.missingBoxes, isEmpty);
      expect(result.hasErrors, isFalse);
      expect(result.currentVersion, DatabaseMigration.currentVersionNum);
    });

    test('validateSchema handles errors gracefully', () async {
      final result = await DatabaseMigration.validateSchema();

      expect(result.isValid, isFalse);
      expect(result.hasErrors, isTrue);
      expect(result.missingBoxes, isNotEmpty);
      expect(result.currentVersion, 0);
      expect(result.error, isNull);
    });

    test(
      'validateSchema reports the missing version box without throwing',
      () async {
        // A missing db_version box used to throw out of the unguarded read.
        final result = await DatabaseMigration.validateSchema();

        expect(result.isValid, isFalse);
        expect(
          result.missingBoxes,
          contains(DatabaseMigration.versionBoxName),
        );
        expect(result.currentVersion, 0);
        expect(result.error, isNull);
      },
    );

    test('validateSchema reports a corrupt box as invalid (#795)', () async {
      await HiveInitializer.initialize();
      // mastery_states is not in the old hand-maintained list, and its file
      // exists after initialize, so only a real open+read can catch this.
      final box = Hive.box<MasteryState>(HiveBoxNames.masteryStates);
      await box.close();
      final file = File('${hiveDir.path}/${HiveBoxNames.masteryStates}.hive');
      expect(await file.exists(), isTrue);
      await file.writeAsBytes(<int>[0, 0, 0, 4, 0, 0, 0, 0, 1, 2, 3, 4]);

      final result = await DatabaseMigration.validateSchema();

      expect(result.isValid, isFalse);
      expect(result.missingBoxes, [HiveBoxNames.masteryStates]);
    });

    test(
      'validateSchema ignores the retired answers and sessions boxes (#795)',
      () async {
        await HiveInitializer.initialize();
        final corruptions = <Future<void>>[];
        const retired = {HiveBoxNames.answers, HiveBoxNames.sessions};
        HiveInitializer.visitBoxes(<T>(String name) {
          if (!retired.contains(name)) return;
          corruptions.add(() async {
            final box = await HiveInitializer.box<T>(name);
            await box.close();
            final file = File('${hiveDir.path}/$name.hive');
            expect(await file.exists(), isTrue);
            await file.writeAsBytes(<int>[0, 0, 0, 4, 0, 0, 0, 0, 1, 2, 3, 4]);
          }());
        });
        await Future.wait(corruptions);

        final result = await DatabaseMigration.validateSchema();

        expect(result.isValid, isTrue);
        expect(result.missingBoxes, isEmpty);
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
