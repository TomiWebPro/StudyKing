import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  late String dirPath;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('backup_atomic_');
    dirPath = dir.path;
    addTearDown(() async {
      await Hive.close();
      await Directory(dirPath).delete(recursive: true);
    });
    Hive.init(dirPath);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
      if (call.method == 'getTemporaryDirectory' ||
          call.method == 'getApplicationDocumentsDirectory') {
        return dirPath;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
  });

  group('DataBackupService atomic restore', () {
    test('overwrite validates all boxes before mutating (no partial apply)',
        () async {
      final service = DataBackupService();
      final attempts = await Hive.openBox(HiveBoxNames.attempts);
      final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
      await attempts.put('old', 'keep attempt');
      await sessions.put('existing', 'keep session');

      final result = await service.applyRestore({
        HiveBoxNames.attempts: [
          {'id': 'new'}
        ],
        HiveBoxNames.sessions: [
          {'id': 'invalid-type'}
        ],
      }, merge: false, deserialize: (_, record) => record);

      expect(result.isFailure, isTrue);
      // Behavioral: neither box was mutated when validation failed.
      expect(attempts.toMap(), {'old': 'keep attempt'});
      expect(sessions.toMap(), {'existing': 'keep session'});
    });

    test('failure-path: invalid key is skipped and counted, not restored',
        () async {
      final service = DataBackupService();
      final box = await Hive.openBox(HiveBoxNames.attempts);
      await box.put('keep', 'original');

      final result = await service.applyRestore({
        HiveBoxNames.attempts: [
          {'noId': true}
        ],
      }, merge: true, deserialize: (_, record) => record['noId']);

      // Master #3901: a record without a restorable key is skipped and
      // reported instead of aborting the restore; merge mode keeps rows.
      expect(result.isSuccess, isTrue);
      expect(result.data?.skippedRecords, 1);
      expect(box.get('keep'), 'original');
    });

    test('merge keeps existing keys and adds new ones', () async {
      final service = DataBackupService();
      final box = await Hive.openBox<dynamic>(HiveBoxNames.settings);
      await box.put('existing', 'stay');

      final result = await service.applyRestore({
        HiveBoxNames.settings: [
          {'_backupKey': 'fresh', '_backupValue': 'new'}
        ],
      }, merge: true, deserialize: (_, record) => record);

      expect(result.isSuccess, isTrue);
      expect(box.get('existing'), 'stay');
      expect(box.get('fresh'), 'new');
    });
  });
}
