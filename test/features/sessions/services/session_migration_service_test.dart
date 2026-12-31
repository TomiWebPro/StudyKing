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
  List<String> subjectIds = const ['subject-1'],
  String startTime = '2025-01-15T10:00:00',
  String? endTime = '2025-01-15T10:25:00',
  int durationMinutes = 25,
  String? createdAt,
  Map<String, dynamic> topicBreakdown = const {},
  Map<String, double> masteryChanges = const {},
}) {
  // Exactly what FocusSessionRepository.save persists: FocusSession.toJson.
  final json = FocusSession(
    id: id,
    studentId: studentId,
    startTime: DateTime.parse(startTime),
    endTime: endTime == null ? null : DateTime.parse(endTime),
    durationMinutes: durationMinutes,
    subjectIds: subjectIds,
    masteryChanges: masteryChanges,
    topicBreakdown: topicBreakdown.map(
      (topic, stats) => MapEntry(
        topic,
        TopicPerformance.fromJson(stats as Map<String, dynamic>),
      ),
    ),
  ).toJson();
  if (createdAt != null) json['createdAt'] = createdAt;
  return json;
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

      await focusBox.put(
        's1',
        jsonEncode(
          createFocusSessionJson(
            id: 'f1',
            studentId: 'stu-1',
            subjectIds: const ['sub-1'],
            startTime: '2025-01-15T10:00:00',
            endTime: '2025-01-15T10:45:00',
            durationMinutes: 45,
          ),
        ),
      );
      await focusBox.put('corrupt', 'not-json');

      await sessionsBox.put(
        'f2',
        Session(
          id: 'f2',
          studentId: 'existing',
          startTime: DateTime(2025, 1, 15),
          type: SessionType.focus,
        ),
      );
      await focusBox.put('dup', jsonEncode(createFocusSessionJson(id: 'f2')));

      await focusBox.put(
        's3',
        jsonEncode(
          createFocusSessionJson(id: 'f3', endTime: null, durationMinutes: 0),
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
      expect(migrated.topicId, isNull);
      expect(migrated.type, SessionType.focus);
      expect(migrated.startTime, DateTime(2025, 1, 15, 10, 0, 0));
      expect(migrated.endTime, DateTime(2025, 1, 15, 10, 45, 0));
      expect(migrated.actualDurationMs, 2700000);
      expect(migrated.plannedDurationMinutes, isNull);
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

          await focusBox.put(
            'good',
            jsonEncode(createFocusSessionJson(id: 'good-1')),
          );
          await focusBox.put('bad', 'not-json');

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
          await focusBox.put(
            'bad',
            jsonEncode(createFocusSessionJson(id: 'bad-1')),
          );
          await SessionMigrationService.migrateIfNeeded();

          expect(sessionsBox.containsKey('bad-1'), isTrue);
          expect(versions.get(SessionMigrationService.flag), 1);
        },
      );

      test('the flag ends the legacy move, not the focus rows (#1724)',
          () async {
        final legacy = await Hive.openBox<String>(HiveBoxNames.sessions);
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);

        await focusBox.put('s1', jsonEncode(createFocusSessionJson(id: 'f1')));

        await SessionMigrationService.migrateIfNeeded();
        expect(versions.get(SessionMigrationService.flag), 1);

        await focusBox.put(
          'late',
          jsonEncode(createFocusSessionJson(id: 'late-1')),
        );
        await legacy.put(
          'late-legacy',
          jsonEncode(createFocusSessionJson(id: 'late-legacy')),
        );
        await SessionMigrationService.migrateIfNeeded();

        final typed = Hive.box<Session>(HiveBoxNames.sessionsTyped);
        expect(focusBox.containsKey('late'), isTrue);
        expect(typed.get('late-1')?.actualDurationMs, 25 * msPerMinute);
        expect(
          typed.containsKey('late-legacy'),
          isFalse,
          reason: 'the finished legacy move must not scan again',
        );
      });

      test('a focus row saved after a first start reaches the history once '
          '(#1724)', () async {
        Future<void> start() async {
          await Hive.close();
          await Hive.openBox<String>(HiveBoxNames.sessions);
          await Hive.openBox<String>(HiveBoxNames.focusSessions);
          await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
          await Hive.openBox<int>(HiveBoxNames.dbVersion);
        }

        // Fresh install: the first start has nothing to migrate.
        await start();
        await SessionMigrationService.migrateIfNeeded();
        await Hive.box<String>(HiveBoxNames.focusSessions).put(
          'focus_1',
          jsonEncode(createFocusSessionJson(id: 'focus_1')),
        );

        await start();
        final second = await SessionMigrationService.migrateIfNeeded();
        expect(second.data!.moved, 1);
        final typed = Hive.box<Session>(HiveBoxNames.sessionsTyped);
        expect(typed.keys, ['focus_1']);

        // The student deletes it from the history: it must stay deleted.
        await typed.delete('focus_1');
        await start();
        final third = await SessionMigrationService.migrateIfNeeded();
        expect(third.data!.moved, 0);
        expect(Hive.box<Session>(HiveBoxNames.sessionsTyped).keys, isEmpty);
        expect(
          Hive.box<String>(HiveBoxNames.focusSessions).keys,
          ['focus_1'],
          reason: 'the focus screen still shows its last session',
        );
      });

      test('an unreadable focus row is retried and stops nothing', () async {
        await SessionMigrationService.migrateIfNeeded();
        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        await focusBox.put('a', 'not json');
        await focusBox.put('b', jsonEncode(createFocusSessionJson(id: 'b')));

        expect((await SessionMigrationService.unifyFocusRows()).isSuccess, isTrue);
        final typed = Hive.box<Session>(HiveBoxNames.sessionsTyped);
        expect(typed.keys, ['b']);

        await focusBox.put('a', jsonEncode(createFocusSessionJson(id: 'a')));
        await SessionMigrationService.unifyFocusRows();
        expect(typed.keys, ['a', 'b']);
      });

      test('markers of pruned focus rows are dropped', () async {
        await SessionMigrationService.migrateIfNeeded();
        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        await focusBox.put('a', jsonEncode(createFocusSessionJson(id: 'a')));
        await SessionMigrationService.unifyFocusRows();
        await focusBox.delete('a');
        await focusBox.put('b', jsonEncode(createFocusSessionJson(id: 'b')));
        await SessionMigrationService.unifyFocusRows();

        expect(
          Hive.box<int>(HiveBoxNames.dbVersion).keys,
          unorderedEquals([SessionMigrationService.flag, 'focus_row:b']),
        );
      });

      test('unifyFocusRows waits for the boxes to be open', () async {
        final result = await SessionMigrationService.unifyFocusRows();
        expect(result.isSuccess, isTrue);
        expect(Hive.isBoxOpen(HiveBoxNames.sessionsTyped), isFalse);
      });

      test('rows already in the typed box do not block the flag', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);

        await sessionsBox.put(
          'dup-1',
          Session(
            id: 'dup-1',
            studentId: 'existing',
            startTime: DateTime(2025, 1, 15),
            type: SessionType.focus,
          ),
        );
        await focusBox.put(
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
      await focusBox.put('corrupt', 'not-valid-json-at-all{{{');

      await SessionMigrationService.migrateIfNeeded();

      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      expect(sessionsBox.isEmpty, isTrue);
    });

    test('skips a non-String legacy frame and migrates the rest', () async {
      // An older build could open the legacy box untyped, leaving one frame
      // with a non-String value. Box<String>.toMap() would cast it eagerly
      // and abort the whole migration.
      final legacy = await Hive.openBox(HiveBoxNames.focusSessions);
      await legacy.put('mistyped', 42);
      await legacy.put('valid', jsonEncode(createFocusSessionJson(id: 'ok-1')));
      await Hive.close();

      // Reopen typed (opening reads no values) and keep the handle open, as
      // the running app does, so the migration works on this box directly.
      final source = await Hive.openBox<String>(HiveBoxNames.focusSessions);

      final result = await SessionMigrationService.migrateIfNeeded();

      expect(result.isSuccess, isTrue);
      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      expect(sessionsBox.containsKey('ok-1'), isTrue);
      expect(sessionsBox.length, 1);
      expect(source.containsKey('valid'), isFalse);
      expect(source.containsKey('mistyped'), isTrue);
      // The pass completed, so a later startup does not retry and fail.
      expect(
        (await SessionMigrationService.migrateIfNeeded()).isSuccess,
        isTrue,
      );
    });

    test('handles missing required fields in JSON gracefully', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      await focusBox.put(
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
      await focusBox.put('s1', jsonEncode(createFocusSessionJson(id: 'f1')));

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
        await focusBox.put(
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
        await focusBox.put(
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

    test('focus rows with non-empty per-topic data are retained', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);

      await focusBox.put(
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
      await focusBox.put(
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
    });

    test('focus rows migrate the production FocusSession schema', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      await focusBox.put(
        'prod',
        jsonEncode(
          createFocusSessionJson(
            id: 'prod-1',
            studentId: 'stu-1',
            subjectIds: const ['sub-1', 'sub-2'],
            startTime: '2025-01-15T10:00:00',
            endTime: '2025-01-15T10:45:00',
            durationMinutes: 20,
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

      final result = await SessionMigrationService.migrateIfNeeded();

      expect(result.isSuccess, isTrue);
      final migrated = sessionsBox.get('prod-1')!;
      expect(migrated.subjectId, 'sub-1');
      expect(migrated.topicId, 'topic-1');
      // The recorded 20 minutes win over the 45-minute wall clock.
      expect(migrated.actualDurationMs, 20 * msPerMinute);
      // FocusSession has no planned duration; none is fabricated.
      expect(migrated.plannedDurationMinutes, isNull);
      expect(migrated.completed, isTrue);
    });

    test('incomplete focus rows stay in progress', () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

      final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
      final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped);
      await focusBox.put(
        'open',
        jsonEncode(
          createFocusSessionJson(
            id: 'open-1',
            endTime: null,
            durationMinutes: 0,
            subjectIds: const [],
          ),
        ),
      );

      final result = await SessionMigrationService.migrateIfNeeded();

      expect(result.isSuccess, isTrue);
      final migrated = sessionsBox.get('open-1')!;
      expect(migrated.endTime, isNull);
      expect(migrated.completed, isFalse);
      expect(migrated.status, SessionStatus.inProgress);
      expect(migrated.actualDurationMs, 0);
      expect(migrated.subjectId, isNull);
      expect(migrated.topicId, isNull);
    });

    test('legacy rows are deleted only after the target is flushed', () async {
      final source = await Hive.openBox<String>(HiveBoxNames.focusSessions);
      final target = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
      await source.put(
        'legacy-1',
        jsonEncode(
          FocusSession(
            id: 'migrated-1',
            studentId: 'stu-1',
            startTime: DateTime(2025, 1, 15, 10),
            endTime: DateTime(2025, 1, 15, 10, 25),
          ).toJson(),
        ),
      );
      final events = <String>[];

      final result = await SessionMigrationService.moveLegacyRows(
        _RecordingSourceBox(source, events),
        _RecordingTargetBox(target, events),
      );

      expect(result.isSuccess, isTrue);
      // ...and the delete is flushed too, before the one-shot flag (#3935).
      expect(events, ['put', 'flush', 'delete', 'flush']);
      expect(source.isEmpty, isTrue);
      expect(target.containsKey('migrated-1'), isTrue);
    });

    test('a failed target flush keeps the legacy row', () async {
      final source = await Hive.openBox<String>(HiveBoxNames.focusSessions);
      final target = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
      await source.put(
        'legacy-1',
        jsonEncode(
          FocusSession(
            id: 'migrated-1',
            studentId: 'stu-1',
            startTime: DateTime(2025, 1, 15, 10),
          ).toJson(),
        ),
      );

      final result = await SessionMigrationService.moveLegacyRows(
        _RecordingSourceBox(source, <String>[]),
        _FlushFailingTargetBox(target),
      );

      expect(result.isFailure, isTrue);
      expect(source.containsKey('legacy-1'), isTrue);
    });

    group('error-state: result return values', () {
      test('migrateIfNeeded returns success on clean migration', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);

        final focusBox = Hive.box<String>(HiveBoxNames.focusSessions);
        await focusBox.put(
          's1',
          jsonEncode(createFocusSessionJson(id: 'ok-1')),
        );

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
          await focusBox.put(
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

      test('migrateIfNeeded flushes the migration flag', () async {
        await Hive.openBox<String>(HiveBoxNames.focusSessions);
        await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        final versions = await Hive.openBox<int>(HiveBoxNames.dbVersion);
        final events = <String>[];

        final result = await SessionMigrationService.migrateIfNeeded(
          versionsBox: _RecordingVersionsBox(versions, events),
        );

        expect(result.isSuccess, isTrue);
        expect(events, ['put', 'flush']);
        expect(versions.get(SessionMigrationService.flag), 1);
      });
    });
  });
}

class _RecordingSourceBox implements Box<String> {
  _RecordingSourceBox(this._inner, this.events);

  final Box<String> _inner;
  final List<String> events;

  @override
  Iterable<dynamic> get keys => _inner.keys;

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);

  @override
  Map<dynamic, String> toMap() => _inner.toMap();

  @override
  Future<void> delete(dynamic key) async {
    events.add('delete');
    await _inner.delete(key);
  }

  @override
  Future<void> flush() async {
    events.add('flush');
    await _inner.flush();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _RecordingTargetBox implements Box<Session> {
  _RecordingTargetBox(this._inner, this.events);

  final Box<Session> _inner;
  final List<String> events;

  @override
  bool containsKey(dynamic key) => _inner.containsKey(key);

  @override
  Future<void> put(dynamic key, Session value) async {
    events.add('put');
    await _inner.put(key, value);
  }

  @override
  Future<void> flush() async {
    events.add('flush');
    await _inner.flush();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FlushFailingTargetBox implements Box<Session> {
  _FlushFailingTargetBox(this._inner);

  final Box<Session> _inner;

  @override
  bool containsKey(dynamic key) => _inner.containsKey(key);

  @override
  Future<void> put(dynamic key, Session value) => _inner.put(key, value);

  @override
  Future<void> flush() async => throw StateError('flush failed');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _RecordingVersionsBox implements Box<int> {
  _RecordingVersionsBox(this._inner, this.events);

  final Box<int> _inner;
  final List<String> events;

  @override
  int? get(dynamic key, {int? defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);

  @override
  Future<void> put(dynamic key, int value) async {
    events.add('put');
    await _inner.put(key, value);
  }

  @override
  Future<void> flush() async {
    events.add('flush');
    await _inner.flush();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
