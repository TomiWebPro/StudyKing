import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';
import 'package:studyking/features/sessions/services/session_migration_service.dart';

Map<String, dynamic> _row(String id) => {
      'id': id,
      'studentId': 's1',
      'startTime': '2025-01-15T10:00:00',
    };

void main() {
  group('SessionMigrationService collision-visible', () {
    late String hivePath;

    setUp(() async {
      hivePath =
          (await Directory.systemTemp.createTemp('migration_atomic_')).path;
      Hive.init(hivePath);
      if (!Hive.isAdapterRegistered(36)) {
        Hive.registerAdapter(SessionAdapter());
      }
    });

    tearDown(() async {
      await Hive.close();
      await Directory(hivePath).delete(recursive: true);
    });

    test('collision is visible via Result report (no silent skipped++)',
        () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
      await Hive.openBox<int>(HiveBoxNames.dbVersion);
      final focus = Hive.box<String>(HiveBoxNames.focusSessions);
      final target = Hive.box<Session>(HiveBoxNames.sessionsTyped);

      await target.put(
        'dup',
        Session(id: 'dup', studentId: 'existing', startTime: DateTime(2025, 1, 15)),
      );
      await focus.put('dup-src', jsonEncode(_row('dup')));
      await focus.put('ok-src', jsonEncode(_row('ok-1')));

      final result = await SessionMigrationService.migrateIfNeeded();
      expect(result.isSuccess, isTrue);
      final report = result.data!;
      // Behavioral: collisions surfaced with keys, not a bare count.
      expect(report.hasCollisions, isTrue);
      expect(report.collisions, contains('dup'));
      expect(report.moved, 1);
      // Existing record preserved (never overwritten).
      expect(target.get('dup')!.studentId, 'existing');
      expect(target.get('ok-1')!.studentId, 's1');
      // Collided source retained for review; moved source cleaned.
      expect(focus.containsKey('dup-src'), isTrue);
      expect(focus.containsKey('ok-src'), isFalse);
    });

    test('failure-path: invalid rows counted separately from collisions',
        () async {
      await Hive.openBox<String>(HiveBoxNames.focusSessions);
      await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
      await Hive.openBox<int>(HiveBoxNames.dbVersion);
      final focus = Hive.box<String>(HiveBoxNames.focusSessions);
      await focus.put('bad', 'not-json');

      final result = await SessionMigrationService.migrateIfNeeded();
      expect(result.isSuccess, isTrue);
      expect(result.data!.skippedInvalid, 1);
      expect(result.data!.collisions, isEmpty);
      expect(Hive.box<Session>(HiveBoxNames.sessionsTyped).isEmpty, isTrue);
    });
  });
}
