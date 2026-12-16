import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/study_utils.dart';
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
    if (createdAt != null) 'createdAt': createdAt,
  };
}

void main() {
  group('SessionMigrationService', () {
    late String hivePath;

    setUp(() async {
      hivePath = (await Directory.systemTemp.createTemp(
        'migration_test_',
      ))
          .path;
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

    group('real FocusSession payloads (#2411)', () {
      test('keeps subject attribution and recorded duration', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final focusSession = FocusSession(
          id: 'focus-real',
          studentId: 'student-1',
          startTime: DateTime(2025, 2, 1, 9, 0),
          // Wall clock is 30 minutes, the recorded duration 25: the
          // recorded value must win over end - start.
          endTime: DateTime(2025, 2, 1, 9, 30),
          durationMinutes: 25,
          subjectIds: const ['subject-1'],
        );
        await Hive.box<String>(
          HiveBoxNames.focusSessions,
        ).put('focus-real', jsonEncode(focusSession.toJson()));

        final result = await SessionMigrationService.migrateIfNeeded();

        expect(result.isSuccess, isTrue);
        final migrated = Hive.box<Session>(
          HiveBoxNames.sessionsTyped,
        ).get('focus-real')!;
        expect(migrated.subjectId, 'subject-1');
        expect(migrated.actualDurationMs, 25 * msPerMinute);
        expect(migrated.status, SessionStatus.completed);
      });

      test(
        'retains every subject id when the session spans subjects',
        () async {
          await Hive.openBox<String>(HiveBoxNames.focusSessions);
          await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

          final focusSession = FocusSession(
            id: 'focus-multi',
            studentId: 'student-1',
            startTime: DateTime(2025, 2, 1, 9, 0),
            durationMinutes: 20,
            subjectIds: const ['subject-1', 'subject-2'],
          );
          await Hive.box<String>(
            HiveBoxNames.focusSessions,
          ).put('focus-multi', jsonEncode(focusSession.toJson()));

          await SessionMigrationService.migrateIfNeeded();

          final migrated = Hive.box<Session>(
            HiveBoxNames.sessionsTyped,
          ).get('focus-multi')!;
          expect(migrated.subjectId, 'subject-1');
          expect(migrated.sourceIds, ['subject-1', 'subject-2']);
          expect(migrated.actualDurationMs, 20 * msPerMinute);
        },
      );

      test(
        'prefers legacy actualDurationSeconds over durationMinutes',
        () async {
          await Hive.openBox<String>(HiveBoxNames.focusSessions);
          await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

          await Hive.box<String>(HiveBoxNames.focusSessions).put(
            'legacy',
            jsonEncode({
              'id': 'legacy',
              'studentId': 'student-1',
              'startTime': '2025-02-01T09:00:00',
              'actualDurationSeconds': 90,
              'durationMinutes': 10,
            }),
          );

          await SessionMigrationService.migrateIfNeeded();

          final migrated = Hive.box<Session>(
            HiveBoxNames.sessionsTyped,
          ).get('legacy')!;
          expect(migrated.actualDurationMs, 90 * msPerSecond);
        },
      );
    });

    group('legacy status inference (#2412)', () {
      test('unified store row without status migrates as completed', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        await sessions.put(
          'unified-1',
          jsonEncode({
            'id': 'unified-1',
            'studentId': 'student-1',
            'startTime': '2025-01-15T10:00:00',
            'endTime': '2025-01-15T10:30:00',
            'completed': true,
          }),
        );

        await SessionMigrationService.migrateIfNeeded();

        final migrated = Hive.box<Session>(
          HiveBoxNames.sessionsTyped,
        ).get('unified-1')!;
        expect(migrated.status, SessionStatus.completed);
        expect(migrated.completed, isTrue);
      });

      test(
        'focus store row without completed flag migrates as inProgress',
        () async {
          await Hive.openBox<String>(HiveBoxNames.focusSessions);
          await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
          await Hive.box<String>(HiveBoxNames.focusSessions).put(
            'focus-open',
            jsonEncode({
              'id': 'focus-open',
              'studentId': 'student-1',
              'startTime': '2025-01-15T10:00:00',
            }),
          );

          await SessionMigrationService.migrateIfNeeded();

          final migrated = Hive.box<Session>(
            HiveBoxNames.sessionsTyped,
          ).get('focus-open')!;
          expect(migrated.status, SessionStatus.inProgress);
          expect(migrated.completed, isFalse);
        },
      );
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
