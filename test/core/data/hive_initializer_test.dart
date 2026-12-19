import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';

import '../../helpers/hive_test_utils.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await HiveTestHelper.setUpHive();
    await HiveInitializer.initialize();
  });

  tearDownAll(() async {
    // Closes every box opened by HiveInitializer.initialize() and deletes
    // the temporary Hive directory.
    await HiveTestHelper.tearDownHive();
  });

  group('HiveInitializer', () {
    test('initialize opens all expected boxes', () {
      expect(Hive.isBoxOpen('question_evaluations'), isTrue);
      expect(Hive.isBoxOpen('mastery_states'), isTrue);
      expect(Hive.isBoxOpen('question_mastery_states'), isTrue);
      expect(Hive.isBoxOpen('topic_dependencies'), isTrue);
      expect(Hive.isBoxOpen('learning_plans'), isTrue);
      expect(Hive.isBoxOpen('subjects'), isTrue);
      expect(Hive.isBoxOpen('topics'), isTrue);
      expect(Hive.isBoxOpen('questions'), isTrue);
      expect(Hive.isBoxOpen('answers'), isTrue);
      expect(Hive.isBoxOpen('sources'), isTrue);
      expect(Hive.isBoxOpen('attempts'), isTrue);
      expect(Hive.isBoxOpen('lessons'), isTrue);
      expect(Hive.isBoxOpen('sessions'), isTrue);
      expect(Hive.isBoxOpen('progress'), isTrue);
      expect(Hive.isBoxOpen('tasks'), isTrue);
      expect(Hive.isBoxOpen('conversations'), isTrue);
      expect(Hive.isBoxOpen('tutor_sessions'), isTrue);
      expect(Hive.isBoxOpen('plan_adherence_metrics'), isTrue);
      expect(Hive.isBoxOpen('mastery_improvement_metrics'), isTrue);
    });

    test('initialize registers adapters', () {
      expect(Hive.isAdapterRegistered(24), isTrue);
      expect(Hive.isAdapterRegistered(14), isTrue);
      expect(Hive.isAdapterRegistered(16), isTrue);
      expect(Hive.isAdapterRegistered(17), isTrue);
      expect(Hive.isAdapterRegistered(18), isTrue);
      expect(Hive.isAdapterRegistered(19), isTrue);
      expect(Hive.isAdapterRegistered(12), isTrue);
      expect(Hive.isAdapterRegistered(27), isTrue);
      expect(Hive.isAdapterRegistered(28), isTrue);
      expect(Hive.isAdapterRegistered(30), isTrue);
      expect(Hive.isAdapterRegistered(31), isTrue);
    });

    test('can re-initialize without error when adapters already registered', () async {
      await expectLater(HiveInitializer.initialize(), completes);
    });
  });

  group('openIsolatedlyAndMigrate (#976)', () {
    test('one throwing box open still runs migrations for healthy boxes', () async {
      final opened = <String>[];
      Set<String>? failedSeenByMigration;
      final opens = <String, Future<dynamic> Function()>{
        'healthy_box': () async => opened.add('healthy_box'),
        'broken_box': () async => throw StateError('cannot open broken_box'),
        'other_healthy': () async => opened.add('other_healthy'),
      };

      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (failed) async => failedSeenByMigration = failed,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('broken_box'),
          ),
        ),
      );
      expect(opened, containsAll(<String>['healthy_box', 'other_healthy']));
      expect(failedSeenByMigration, {'broken_box'});
    });

    test('all failures are collected, not just the first', () async {
      final opens = <String, Future<dynamic> Function()>{
        'bad_one': () async => throw StateError('bad_one failed'),
        'bad_two': () async => throw StateError('bad_two failed'),
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(opens, migrate: (_) async {}),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('bad_one'), contains('bad_two')),
          ),
        ),
      );
    });

    test('completes when every box opens and migrations succeed', () async {
      Set<String>? failedSeenByMigration;
      var migrated = false;
      final opens = <String, Future<dynamic> Function()>{
        'box_a': () async => 'a',
        'box_b': () async => 'b',
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (failed) async {
            failedSeenByMigration = failed;
            migrated = true;
          },
        ),
        completes,
      );
      expect(migrated, isTrue);
      expect(failedSeenByMigration, isEmpty);
    });

    test('a throwing migration is surfaced as initialization failure', () async {
      final opens = <String, Future<dynamic> Function()>{
        'box_a': () async => 'a',
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (_) async => throw StateError('migration blew up'),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('migrations failed'),
          ),
        ),
      );
    });

    test('a key-vault failure wins over the aggregated error', () async {
      // The startup error screen keys its retry copy off the key-vault
      // exception, so it must not be buried in the aggregated StateError
      // (#1698/#787), even when another box and the migration also failed.
      final opens = <String, Future<dynamic> Function()>{
        'key_vault': () async =>
            throw const HiveKeyUnavailableException.missingKey(),
        'broken': () async => throw StateError('broken box'),
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (_) async => throw StateError('migration failed'),
        ),
        throwsA(isA<HiveKeyUnavailableException>()),
      );
    });

    test('a downgrade migration error keeps its user-facing type', () async {
      // The startup error screen explains a downgrade only when the typed
      // exception survives (#2417), so it must not be buried in the
      // aggregated StateError.
      final opens = <String, Future<dynamic> Function()>{
        'box_a': () async => 'a',
      };
      await expectLater(
        HiveInitializer.openIsolatedlyAndMigrate(
          opens,
          migrate: (_) async => throw const UnsupportedDatabaseVersionException(
            storedVersion: 99,
            supportedVersion: 42,
          ),
        ),
        throwsA(isA<UnsupportedDatabaseVersionException>()),
      );
    });

    test(
      'a downgrade error still wins over the aggregate when a box failed',
      () async {
        final opens = <String, Future<dynamic> Function()>{
          'broken': () async => throw StateError('broken box'),
        };
        await expectLater(
          HiveInitializer.openIsolatedlyAndMigrate(
            opens,
            migrate: (_) async =>
                throw const UnsupportedDatabaseVersionException(
                  storedVersion: 99,
                  supportedVersion: 42,
                ),
          ),
          throwsA(isA<UnsupportedDatabaseVersionException>()),
        );
      },
    );
  });

  group('migrateOpenedBoxes (#976)', () {
    test('a failed session box skips DatabaseMigration', () async {
      final versions = Hive.box<int>(HiveBoxNames.dbVersion);
      await versions.delete('version');

      await HiveInitializer.migrateOpenedBoxes({HiveBoxNames.sessions});

      expect(
        versions.get('version'),
        isNull,
        reason: 'runMigrations must not run while a session box is unavailable',
      );

      // With every box healthy the same call runs the migrations.
      await HiveInitializer.migrateOpenedBoxes({});
      expect(
        versions.get('version'),
        equals(DatabaseMigration.currentVersionNum),
      );
    });

    test('a failed lesson-recap box skips the recaps45 marker', () async {
      final versions = Hive.box<int>(HiveBoxNames.dbVersion);
      await versions.delete('recaps45');

      await HiveInitializer.migrateOpenedBoxes({HiveBoxNames.lessonRecaps});

      expect(
        versions.get('recaps45'),
        isNull,
        reason: 'the rewrite marker must not claim a skipped rewrite',
      );

      await HiveInitializer.migrateOpenedBoxes({});
      expect(versions.get('recaps45'), equals(1));
    });
  });
}
