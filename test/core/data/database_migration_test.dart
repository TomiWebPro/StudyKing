import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/storage_key.dart';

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
