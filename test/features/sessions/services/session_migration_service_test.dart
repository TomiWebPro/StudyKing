import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';
import 'package:studyking/features/sessions/services/session_migration_service.dart';

Map<String, dynamic> createFocusSessionJson({
  String id = 'focus-1',
  String studentId = 'student-1',
  String? subjectId = 'subject-1',
  String? topicId = 'topic-1',
  String startTime = '2025-01-15T10:00:00',
  String? endTime = '2025-01-15T10:25:00',
  int actualDurationSeconds = 1500,
  int plannedDurationMinutes = 25,
  bool completed = true,
  String? createdAt,
  Map<String, dynamic> topicBreakdown = const {},
  Map<String, dynamic> masteryChanges = const {},
}) {
  return {
    'id': id,
    'studentId': studentId,
    'subjectId': subjectId,
    'topicId': topicId,
    'startTime': startTime,
    'endTime': endTime,
    'actualDurationSeconds': actualDurationSeconds,
    'plannedDurationMinutes': plannedDurationMinutes,
    'completed': completed,
    // FocusSession.toJson always emits both keys, even when empty;
    // production rows therefore always carry them.
    'topicBreakdown': topicBreakdown,
    'masteryChanges': masteryChanges,
    if (createdAt != null) 'createdAt': createdAt,
  };
}

void main() {
  group('SessionMigrationService', () {
    late String hivePath;

    setUp(() async {
      hivePath = (await Directory.systemTemp.createTemp(
        'migration_test_',
      )).path;
      Hive.init(hivePath);
      if (!Hive.isAdapterRegistered(36)) {
        Hive.registerAdapter(SessionAdapter());
      }
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    test(
      'cold upgrade moves both sources once and persists completion',
      () async {
        for (final name in [
          HiveBoxNames.sessions,
          HiveBoxNames.focusSessions,
        ]) {
          final source = await Hive.openBox<String>(name);
          await source.put('old', jsonEncode(createFocusSessionJson(id: name)));
        }
        await Hive.close();
        expect(
          (await SessionMigrationService.migrateIfNeeded()).isSuccess,
          isTrue,
        );
        expect(Hive.box<Session>(HiveBoxNames.sessionsTyped).length, 2);
        for (final name in [
          HiveBoxNames.sessions,
          HiveBoxNames.focusSessions,
        ]) {
          expect(Hive.box<String>(name).isEmpty, isTrue);
        }
        await Hive.close();
        final source = await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await source.put('new', jsonEncode(createFocusSessionJson()));
        expect(
          (await SessionMigrationService.migrateIfNeeded()).isSuccess,
          isTrue,
        );
        expect(source.containsKey('new'), isTrue);
      },
    );

    test('full migration lifecycle', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);

      focusBox.put(
        's1',
        jsonEncode(
          createFocusSessionJson(
            id: 'f1',
            studentId: 'stu-1',
            subjectId: 'sub-1',
            topicId: 'topic-1',
            startTime: '2025-01-15T10:00:00',
            endTime: '2025-01-15T10:45:00',
            actualDurationSeconds: 2700,
            plannedDurationMinutes: 45,
            completed: true,
          ),
        ),
      );
      focusBox.put('corrupt', 'not-json');

      sessionsBox.put(
        'f2',
        Session(
          id: 'f2',
          studentId: 'existing',
          startTime: DateTime(2025, 1, 15),
          type: SessionType.focus,
        ),
      );
      focusBox.put('dup', jsonEncode(createFocusSessionJson(id: 'f2')));

      focusBox.put(
        's3',
        jsonEncode(
          createFocusSessionJson(
            id: 'f3',
            endTime: null,
            actualDurationSeconds: 0,
            completed: false,
          ),
        ),
      );

      await SessionMigrationService.migrateIfNeeded();

      expect(sessionsBox.containsKey('f1'), isTrue);
      expect(sessionsBox.containsKey('f3'), isTrue);
      expect(sessionsBox.containsKey('f2'), isTrue);
      expect(sessionsBox.length, 3);

      final migrated = sessionsBox.get('f1')!;
      expect(migrated.id, 'f1');
      expect(migrated.studentId, 'stu-1');
      expect(migrated.subjectId, 'sub-1');
      expect(migrated.topicId, 'topic-1');
      expect(migrated.type, SessionType.focus);
      expect(migrated.startTime, DateTime(2025, 1, 15, 10, 0, 0));
      expect(migrated.endTime, DateTime(2025, 1, 15, 10, 45, 0));
      expect(migrated.actualDurationMs, 2700000);
      expect(migrated.plannedDurationMinutes, 45);
      expect(migrated.completed, isTrue);

      final migratedIncomplete = sessionsBox.get('f3')!;
      expect(migratedIncomplete.actualDurationMs, 0);
      expect(migratedIncomplete.completed, isFalse);
      expect(migratedIncomplete.endTime, isNull);

      await SessionMigrationService.migrateIfNeeded();
      expect(sessionsBox.length, 3);
    });

    group('migration done flag (#1645)', () {
      test(
        'unmigratable rows keep the flag unset and are retried',
        () async {
          await Hive.openBox<String>(HiveBoxNames.focusSessions);
          await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
          final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
          final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
          final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);

          focusBox.put(
            'good',
            jsonEncode(createFocusSessionJson(id: 'good-1')),
          );
          focusBox.put('bad', 'not-json');

          await SessionMigrationService.migrateIfNeeded();

          expect(sessionsBox.containsKey('good-1'), isTrue);
          expect(
            focusBox.containsKey('bad'),
            isTrue,
            reason: 'an undecodable row must be kept, never deleted',
          );
          expect(
            versions.get(SessionMigrationService.flag),
            isNull,
            reason: 'setting the flag would strand the skipped row forever',
          );

          // A later, fixed decoder (or a repaired row) can still migrate it.
          focusBox.put(
            'bad',
            jsonEncode(createFocusSessionJson(id: 'bad-1')),
          );
          await SessionMigrationService.migrateIfNeeded();

          expect(sessionsBox.containsKey('bad-1'), isTrue);
          expect(versions.get(SessionMigrationService.flag), 1);
        },
      );

      test('a clean migration sets the flag and is not re-run', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);

        focusBox.put('s1', jsonEncode(createFocusSessionJson(id: 'f1')));

        await SessionMigrationService.migrateIfNeeded();
        expect(versions.get(SessionMigrationService.flag), 1);

        focusBox.put(
          'late',
          jsonEncode(createFocusSessionJson(id: 'late-1')),
        );
        await SessionMigrationService.migrateIfNeeded();

        expect(focusBox.containsKey('late'), isTrue);
        expect(
          Hive.box<Session>(HiveBoxNames.sessionsTyped).containsKey('late-1'),
          isFalse,
          reason: 'a completed migration must not scan again',
        );
      });

      test('rows already in the typed box do not block the flag', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);

        sessionsBox.put(
          'dup-1',
          Session(
            id: 'dup-1',
            studentId: 'existing',
            startTime: DateTime(2025, 1, 15),
            type: SessionType.focus,
          ),
        );
        focusBox.put(
          'dup',
          jsonEncode(createFocusSessionJson(id: 'dup-1')),
        );

        await SessionMigrationService.migrateIfNeeded();

        expect(
          focusBox.containsKey('dup'),
          isTrue,
          reason: 'an existing ID collision is never discarded',
        );
        expect(
          versions.get(SessionMigrationService.flag),
          1,
          reason: 'the session already exists in the typed box, so nothing '
              'is stranded by marking the migration done',
        );
      });
    });

    test(
      'completes without error when focus_sessions box does not exist',
      () async {
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        await expectLater(SessionMigrationService.migrateIfNeeded(), completes);
      },
    );

    test('skips migration gracefully when focus_sessions is empty', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      await SessionMigrationService.migrateIfNeeded();

      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      expect(sessionsBox.isEmpty, isTrue);
    });

    test('handles corrupt JSON entry gracefully', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      focusBox.put('corrupt', 'not-valid-json-at-all{{{');

      await SessionMigrationService.migrateIfNeeded();

      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      expect(sessionsBox.isEmpty, isTrue);
    });

    test('handles missing required fields in JSON gracefully', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      focusBox.put(
        'partial',
        jsonEncode({'id': 'partial-1', 'studentId': 'stu-1'}),
      );

      await SessionMigrationService.migrateIfNeeded();

      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      expect(sessionsBox.isEmpty, isTrue);
    });

    test('handles results from second call gracefully (idempotent)', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      focusBox.put('s1', jsonEncode(createFocusSessionJson(id: 'f1')));

      await SessionMigrationService.migrateIfNeeded();
      await SessionMigrationService.migrateIfNeeded();

      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      expect(sessionsBox.length, 1);
    });

    test(
      'focus rows with empty breakdown maps are deleted after migration',
      () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);

        // A row exactly as FocusSession.toJson emits it in production:
        // both per-topic keys present but empty.
        focusBox.put(
          'prod',
          jsonEncode(
            FocusSession(
              id: 'prod-1',
              studentId: 'stu-1',
              startTime: DateTime(2025, 1, 15, 10),
              endTime: DateTime(2025, 1, 15, 10, 25),
            ).toJson(),
          ),
        );
        focusBox.put(
          'empty',
          jsonEncode(createFocusSessionJson(id: 'empty-1')),
        );

        final result = await SessionMigrationService.migrateIfNeeded();

        expect(result.isSuccess, isTrue);
        expect(sessionsBox.containsKey('prod-1'), isTrue);
        expect(sessionsBox.containsKey('empty-1'), isTrue);
        expect(focusBox.containsKey('prod'), isFalse);
        expect(focusBox.containsKey('empty'), isFalse);
      },
    );

    test(
      'focus rows with non-empty per-topic data are retained',
      () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);

        focusBox.put(
          'keep-breakdown',
          jsonEncode(
            createFocusSessionJson(
              id: 'keep-1',
              topicBreakdown: {
                'topic-1': {
                  'topicId': 'topic-1',
                  'correct': 3,
                  'total': 4,
                  'accuracyPercent': 75.0,
                  'masteryDelta': 0.1,
                },
              },
            ),
          ),
        );
        focusBox.put(
          'keep-mastery',
          jsonEncode(
            createFocusSessionJson(
              id: 'keep-2',
              masteryChanges: {'topic-1': 0.2},
            ),
          ),
        );

        final result = await SessionMigrationService.migrateIfNeeded();

        expect(result.isSuccess, isTrue);
        expect(sessionsBox.containsKey('keep-1'), isTrue);
        expect(sessionsBox.containsKey('keep-2'), isTrue);
        expect(focusBox.containsKey('keep-breakdown'), isTrue);
        expect(focusBox.containsKey('keep-mastery'), isTrue);
      },
    );

    group('error-state: result return values', () {
      test('migrateIfNeeded returns success on clean migration', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        focusBox.put('s1', jsonEncode(createFocusSessionJson(id: 'ok-1')));

        final result = await SessionMigrationService.migrateIfNeeded();
        expect(result.isSuccess, isTrue);
      });

      test('migrateIfNeeded returns success for empty focus box', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final result = await SessionMigrationService.migrateIfNeeded();
        expect(result.isSuccess, isTrue);
      });

      test('migrateIfNeeded is idempotent at Result level', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final result1 = await SessionMigrationService.migrateIfNeeded();
        final result2 = await SessionMigrationService.migrateIfNeeded();

        expect(result1.isSuccess, isTrue);
        expect(result2.isSuccess, isTrue);
      });

      test(
        'migrateIfNeeded sets createdAt from startTime when missing',
        () async {
          await Hive.openBox<String>(HiveBoxNames.focusSessions);
          await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

          final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
          focusBox.put(
            's1',
            jsonEncode(createFocusSessionJson(id: 'f1', createdAt: null)),
          );

          final result = await SessionMigrationService.migrateIfNeeded();
          expect(result.isSuccess, isTrue);

          final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
          final migrated = sessionsBox.get('f1')!;
          expect(migrated.createdAt, migrated.startTime);
        },
      );
    });
  });
}
