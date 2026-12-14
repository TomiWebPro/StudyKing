import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_initializer.dart';

void main() {
  late String tempDirPath;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('hive_test_');
    tempDirPath = dir.path;
    Hive.init(tempDirPath);
    await HiveInitializer.initialize();
  });

  tearDownAll(() {
    final boxes = [
      'question_evaluations', 'mastery_states', 'question_mastery_states',
      'topic_dependencies', 'learning_plans',
      'subjects', 'topics', 'questions', 'answers', 'sources',
      'attempts', 'lessonBlocks', 'lessons', 'sessions', 'progress', 'tasks',
      'conversations', 'tutor_sessions', 'plan_adherence_metrics',
      'mastery_improvement_metrics',
      'db_version',
    ];
    for (final box in boxes) {
      if (Hive.isBoxOpen(box)) {
        Hive.deleteBoxFromDisk(box);
      }
    }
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
  });
}
