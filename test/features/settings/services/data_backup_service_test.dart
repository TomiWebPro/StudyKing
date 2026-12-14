import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/adapters/learning_preference_adapter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/practice/data/adapters/mastery_improvement_adapter.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Expected plugin: path_provider ^2.0 (channel: plugins.flutter.io/path_provider)
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('studyking_backup_test_');
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (MethodCall methodCall) async {
      if (methodCall.method == 'getTemporaryDirectory') {
        return directory.path;
      }
      if (methodCall.method == 'getApplicationDocumentsDirectory') {
        return directory.path;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
  });

  String readBackupFile(String path) {
    if (path.endsWith('.skbak')) {
      final bytes = File(path).readAsBytesSync();
      final decompressed = GZipDecoder().decodeBytes(bytes);
      return utf8.decode(decompressed);
    }
    return File(path).readAsStringSync();
  }

  group('DataBackupService', () {
    late DataBackupService service;

    setUp(() {
      service = DataBackupService();
    });

    group('exportAllData', () {
      test('exports data to a file successfully', () async {
        final boxData = {
          'attempts': [
            {'id': 'a1', 'score': 85},
            {'id': 'a2', 'score': 92},
          ],
          'notes': [
            {'title': 'Note 1', 'content': 'Hello'},
          ],
        };

        final result = await service.exportAllData(boxData: boxData, compress: false);

        expect(result.isSuccess, isTrue);
        expect(result.data, isA<String>());
        expect((result.data as String).endsWith('.json'), isTrue);
      });

      test('exported file contains valid JSON with all data', () async {
        final boxData = {
          'sessions': [
            {'id': 's1', 'duration': 3600},
          ],
        };

        final result = await service.exportAllData(boxData: boxData, compress: false);
        final filePath = result.data!;
        final file = File(filePath);
        expect(await file.exists(), isTrue);

        final content = await file.readAsString();
        final decoded = jsonDecode(content) as Map<String, dynamic>;

        expect(decoded['version'], equals(1));
        expect(decoded['exportedAt'], isA<String>());
        expect(decoded['boxes'], isA<Map>());
        final boxes = decoded['boxes'] as Map;
        expect(boxes['sessions'], isA<List>());
      });

      test('accepts custom filename', () async {
        final result = await service.exportAllData(
          boxData: {},
          filename: 'my_custom_backup',
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('my_custom_backup'));
      });

      test('exports empty box data', () async {
        final result = await service.exportAllData(boxData: {}, compress: false);

        expect(result.isSuccess, isTrue);
        final filePath = result.data!;
        final file = File(filePath);
        final content = await file.readAsString();
        final decoded = jsonDecode(content) as Map<String, dynamic>;
        final boxes = decoded['boxes'] as Map;
        expect(boxes, isEmpty);
      });

      test('exports multiple boxes', () async {
        final boxData = {
          'box1': [{'k': 'v1'}],
          'box2': [{'k': 'v2'}],
          'box3': [{'k': 'v3'}],
        };

        final result = await service.exportAllData(boxData: boxData, compress: false);
        expect(result.isSuccess, isTrue);

        final content = await File(result.data!).readAsString();
        final decoded = jsonDecode(content) as Map<String, dynamic>;
        final boxes = decoded['boxes'] as Map;
        expect(boxes.length, equals(3));
      });

      test('export with persistent outputDir succeeds', () async {
        final result = await service.exportAllData(
          boxData: {'test': [{'k': 'v'}]},
          outputDir: 'persistent',
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, isA<String>());
      });

      test('export with custom filename includes the name', () async {
        final result = await service.exportAllData(
          boxData: {'test': [{'k': 'v'}]},
          filename: 'custom_name',
          compress: false,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('custom_name'));
      });
    });

    group('exportSingleBox', () {
      test('exports single box data', () async {
        final records = [
          {'id': 'r1', 'value': 10},
          {'id': 'r2', 'value': 20},
        ];

        final result = await service.exportSingleBox(
          boxName: 'practice',
          records: records,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('practice_backup'));
      });

      test('exported single box file contains valid structure', () async {
        final result = await service.exportSingleBox(
          boxName: 'testBox',
          records: [{'data': 'test'}],
        );

        final content = readBackupFile(result.data!);
        final decoded = jsonDecode(content) as Map<String, dynamic>;
        final boxes = decoded['boxes'] as Map;
        expect(boxes.containsKey('testBox'), isTrue);
        final boxData = boxes['testBox'] as List;
        expect(boxData.length, equals(1));
      });
    });

    group('authenticated backup', () {
      test('requires a password and rejects modified ciphertext', () async {
        const name = 'encrypted-roundtrip';
        const password = 'correct password';
        final data = {
          'attempts': [{'id': 'a1'}],
        };
        final first = await service.exportAllData(
          boxData: data,
          filename: name,
          encryptionPassword: password,
        );
        expect(first.error, isNull);
        final file = File(first.data!);
        final firstBytes = await file.readAsBytes();
        expect((await service.restoreData(file.path)).error,
            DataBackupService.passwordRequired);
        final restored = await service.restoreData(
          file.path,
          encryptionPassword: password,
        );
        expect(restored.error, isNull);
        expect(restored.data, data);

        final second = await service.exportAllData(
          boxData: data,
          filename: name,
          encryptionPassword: password,
        );
        expect(second.error, isNull);
        final secondBytes = await file.readAsBytes();
        expect(secondBytes, isNot(firstBytes));

        secondBytes[secondBytes.length - 1] ^= 1;
        await file.writeAsBytes(secondBytes);
        final corrupt = await service.restoreData(
          file.path,
          encryptionPassword: password,
        );
        expect(corrupt.error, DataBackupService.decryptionFailed);
      });

      test('does not silently write a plaintext password-protected backup', () async {
        final result = await service.exportAllData(
          boxData: {},
          compress: false,
          encryptionPassword: 'a password',
        );
        expect(result.isFailure, isTrue);
      });
    });

    group('applying backup records', () {
      test('round trips typed Hive boxes with their original keys', () async {
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await sessions.put(42, '{"id":"session-1","duration":120}');
        final data = service.collectAllBoxData();
        expect(data[HiveBoxNames.sessions], hasLength(1));

        final exported = await service.exportAllData(boxData: data);
        expect(exported.isSuccess, isTrue);
        await sessions.delete(42);
        final restored = await service.restoreData(exported.data!);
        expect(restored.isSuccess, isTrue);
        final applied = await service.applyRestore(
          restored.data!,
          merge: false,
          deserialize: (_, record) => record,
        );
        expect(applied.error, isNull);
        expect(sessions.get(42), '{"id":"session-1","duration":120}');
      });

      test('round trips DateTime values without turning them into strings', () async {
        final box = await Hive.openBox(HiveBoxNames.dashboardLayoutPrefs);
        final timestamp = DateTime.utc(2026, 1, 2, 3, 4, 5);
        await box.put('lastOpened', timestamp);

        final data = service.collectAllBoxData();
        final record = data[HiveBoxNames.dashboardLayoutPrefs]!.single;
        expect(record['_backupValueType'], 'DateTime');

        await box.clear();
        final applied = await service.applyRestore(
          {
            HiveBoxNames.dashboardLayoutPrefs: [record],
          },
          merge: false,
          deserialize: (_, value) => value,
        );

        expect(applied.error, isNull);
        expect(box.get('lastOpened'), isA<DateTime>());
        expect(
          (box.get('lastOpened') as DateTime).millisecondsSinceEpoch,
          timestamp.millisecondsSinceEpoch,
        );
      });

      test('uses the reconciled student key for restored learning preferences', () async {
        if (!Hive.isAdapterRegistered(43)) {
          Hive.registerAdapter(LearningPreferenceAdapter());
        }
        final preferences = await Hive.openBox<LearningPreference>(
          HiveBoxNames.learningPreferences,
        );
        final result = await service.applyRestore({
          HiveBoxNames.learningPreferences: [
            {'_backupKey': 'old-student', 'studentId': 'current-student'},
          ],
        }, merge: false, deserialize: (_, record) => LearningPreference.fromMap(record));

        expect(result.error, isNull);
        expect(preferences.get('current-student')?.studentId, 'current-student');
        expect(preferences.get('old-student'), isNull);
      });

      test('validates all selected boxes before applying an overwrite', () async {
        final attempts = await Hive.openBox(HiveBoxNames.attempts);
        final sessions = await Hive.openBox<String>(HiveBoxNames.sessions);
        await attempts.put('old', 'keep attempt');
        await sessions.put('existing', 'keep session');

        final result = await service.applyRestore({
          HiveBoxNames.attempts: [{'id': 'new'}],
          HiveBoxNames.sessions: [{'id': 'invalid-type'}],
        }, merge: false, deserialize: (_, record) => record);

        expect(result.isFailure, isTrue);
        expect(attempts.toMap(), {'old': 'keep attempt'});
        expect(sessions.toMap(), {'existing': 'keep session'});
      });
    });

    group('settings and mastery-improvement backup round trip', () {
      void ensureBackupAdapters() {
        if (!Hive.isAdapterRegistered(4)) {
          Hive.registerAdapter(SettingsBoxAdapter());
        }
        if (!Hive.isAdapterRegistered(31)) {
          Hive.registerAdapter(MasteryImprovementMetricAdapter());
        }
      }

      Object? productionDeserialize(
        String boxName,
        Map<String, dynamic> record,
      ) {
        if (boxName == HiveBoxNames.masteryImprovementMetrics) {
          return DataBackupService.decodeMasteryMetricRecord(record);
        }
        if (boxName == HiveBoxNames.settings) {
          return DataBackupService.decodeSettingsRecord(record);
        }
        return record;
      }

      MasteryImprovementMetric buildMetric({
        required String key,
        Map<String, dynamic>? metadata,
      }) {
        return MasteryImprovementMetric(
          date: DateTime.utc(2026, 3, 4, 5, 6, 7),
          studentId: 'student-$key',
          topicId: 'topic-$key',
          previousAccuracy: 0.5,
          currentAccuracy: 0.8,
          accuracyDelta: 0.3,
          previousMasteryLevel: 0.4,
          currentMasteryLevel: 0.7,
          previousLevel: MasteryLevel.browsing,
          currentLevel: MasteryLevel.developing,
          metadata: metadata,
        );
      }

      test('tags typed records and restores them with deep equality',
          () async {
        ensureBackupAdapters();
        final settings = await Hive.openBox(HiveBoxNames.settings);
        final metrics = await Hive.openBox<MasteryImprovementMetric>(
          HiveBoxNames.masteryImprovementMetrics,
        );

        await settings.put(
          'settings',
          SettingsBox(
            themeMode: 2,
            fontSize: 18.0,
            selectedModel: 'model-x',
          ),
        );
        const caps = {
          'pdf_ingestion': 500,
          'question_variants': 200,
          'lesson_prep': 1200,
          'embeddings': 800,
          'background': 300,
        };
        await settings.put('prepBudgetCaps', caps);
        await settings.put('prepBudgetEnabled', false);
        await settings.put('prepBudgetQuietStart', 22);
        await settings.put('prepBudgetQuietEnd', 7);
        await settings.put('llmProvider', 'openRouter');
        await settings.put('dailyCapMinutes', 45);
        await metrics.put('m1', buildMetric(key: 'm1', metadata: {
          'source': 'test',
        }));
        await metrics.put('m2', buildMetric(key: 'm2'));

        final data = service.collectAllBoxData();
        final settingsRecords = data[HiveBoxNames.settings]!;
        expect(
          settingsRecords
              .firstWhere((r) => r['_backupKey'] == 'settings')
              [DataBackupService.backupRecordTypeKey],
          DataBackupService.settingsBoxRecordType,
        );
        final capsRecord = settingsRecords
            .firstWhere((r) => r['_backupKey'] == 'prepBudgetCaps');
        expect(
          capsRecord.containsKey(DataBackupService.backupRecordTypeKey),
          isFalse,
        );
        expect(
          data[HiveBoxNames.masteryImprovementMetrics]!,
          hasLength(2),
        );
        expect(
          data[HiveBoxNames.masteryImprovementMetrics]!.first[
              DataBackupService.backupRecordTypeKey],
          DataBackupService.masteryMetricRecordType,
        );

        final exported = await service.exportAllData(boxData: data);
        expect(exported.isSuccess, isTrue);

        await settings.clear();
        await metrics.clear();

        final restored = await service.restoreData(exported.data!);
        expect(restored.isSuccess, isTrue);
        final applied = await service.applyRestore(
          restored.data!,
          merge: false,
          deserialize: productionDeserialize,
        );
        expect(applied.error, isNull);

        expect(settings.get('prepBudgetCaps'), equals(caps));
        expect(settings.get('prepBudgetEnabled'), isFalse);
        expect(settings.get('prepBudgetQuietStart'), 22);
        expect(settings.get('prepBudgetQuietEnd'), 7);
        expect(settings.get('llmProvider'), 'openRouter');
        expect(settings.get('dailyCapMinutes'), 45);
        final restoredSettings =
            Map<String, dynamic>.from(settings.get('settings') as Map);
        expect(restoredSettings['themeMode'], 2);
        expect(restoredSettings['fontSize'], 18.0);
        expect(restoredSettings['selectedModel'], 'model-x');
        expect(
          restoredSettings.containsKey(
            DataBackupService.backupRecordTypeKey,
          ),
          isFalse,
        );

        final restoredMetric = metrics.get('m1');
        expect(restoredMetric, isA<MasteryImprovementMetric>());
        expect(restoredMetric!.studentId, 'student-m1');
        expect(restoredMetric.topicId, 'topic-m1');
        expect(
          restoredMetric.date.millisecondsSinceEpoch,
          DateTime.utc(2026, 3, 4, 5, 6, 7).millisecondsSinceEpoch,
        );
        expect(restoredMetric.previousLevel, MasteryLevel.browsing);
        expect(restoredMetric.currentLevel, MasteryLevel.developing);
        expect(restoredMetric.metadata, {'source': 'test'});
        expect(metrics.get('m2')?.metadata, isNull);
      });

      test('handles untagged legacy backups without corrupting raw maps',
          () async {
        ensureBackupAdapters();
        await Hive.openBox(HiveBoxNames.settings);
        await Hive.openBox<MasteryImprovementMetric>(
          HiveBoxNames.masteryImprovementMetrics,
        );

        final legacySettingsPayload =
            SettingsBox(themeMode: 1, fontSize: 20.0).toJson();
        final legacyMetric = buildMetric(key: 'legacy').toJson();
        final applied = await service.applyRestore(
          {
            HiveBoxNames.settings: [
              {'_backupKey': 'settings', ...legacySettingsPayload},
              {
                '_backupKey': 'prepBudgetCaps',
                'lesson_prep': 900,
              },
            ],
            HiveBoxNames.masteryImprovementMetrics: [
              {'_backupKey': 'm1', ...legacyMetric},
            ],
          },
          merge: false,
          deserialize: productionDeserialize,
        );

        expect(applied.error, isNull);
        final settings = Hive.box(HiveBoxNames.settings);
        expect(
          settings.get('prepBudgetCaps'),
          equals({'lesson_prep': 900}),
        );
        final restoredSettings =
            Map<String, dynamic>.from(settings.get('settings') as Map);
        expect(restoredSettings['themeMode'], 1);
        expect(restoredSettings['fontSize'], 20.0);
        final metrics = Hive.box<MasteryImprovementMetric>(
          HiveBoxNames.masteryImprovementMetrics,
        );
        expect(metrics.get('m1'), isA<MasteryImprovementMetric>());
        expect(metrics.get('m1')?.studentId, 'student-legacy');
      });
    });

    group('restoreData', () {
      test('restores data from a valid backup file', () async {
        final exportResult = await service.exportAllData(boxData: {
          'attempts': [
            {'id': 'a1', 'score': 85},
            {'id': 'a2', 'score': 92},
          ],
        });

        final restoreResult = await service.restoreData(exportResult.data!);

        expect(restoreResult.isSuccess, isTrue);
        expect(restoreResult.data, isA<Map>());
        expect(restoreResult.data!.containsKey('attempts'), isTrue);
        expect(restoreResult.data!['attempts']!.length, equals(2));
      });

      test('restores data with correct field types', () async {
        final now = DateTime.now().toIso8601String();
        final exportResult = await service.exportAllData(boxData: {
          'metrics': [
            {'name': 'accuracy', 'value': 0.85, 'timestamp': now},
          ],
        });

        final restoreResult = await service.restoreData(exportResult.data!);

        expect(restoreResult.isSuccess, isTrue);
        final metrics = restoreResult.data!['metrics']!;
        expect(metrics[0]['name'], equals('accuracy'));
        expect(metrics[0]['value'], equals(0.85));
        expect(metrics[0]['timestamp'], equals(now));
      });

      test('returns failure for non-existent file', () async {
        final result = await service.restoreData('/nonexistent/path.json');

        expect(result.isFailure, isTrue);
      });

      test('returns failure for invalid JSON file', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/bad.json');
        await badFile.writeAsString('not json at all');

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('returns failure for missing version field', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/no_version.json');
        await badFile.writeAsString(jsonEncode({
          'exportedAt': DateTime.now().toIso8601String(),
          'boxes': {},
        }));

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('returns failure for missing exportedAt field', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/no_exported.json');
        await badFile.writeAsString(jsonEncode({
          'version': 1,
          'boxes': {},
        }));

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('returns failure for missing boxes field', () async {
        final tempDir = Directory.systemTemp.createTempSync('backup_test_');
        final badFile = File('${tempDir.path}/no_boxes.json');
        await badFile.writeAsString(jsonEncode({
          'version': 1,
          'exportedAt': DateTime.now().toIso8601String(),
        }));

        final result = await service.restoreData(badFile.path);

        expect(result.isFailure, isTrue);
      });

      test('re-imported data matches exported data', () async {
        final originalData = {
          'questions': [
            {'q': 'What?', 'a': 'Answer'},
          ],
          'progress': [
            {'topic': 'math', 'pct': 75},
          ],
        };

        final exportResult = await service.exportAllData(boxData: originalData);
        final restoreResult = await service.restoreData(exportResult.data!);

        expect(restoreResult.isSuccess, isTrue);
        expect(restoreResult.data!['questions']!, equals(originalData['questions']));
        expect(restoreResult.data!['progress']!, equals(originalData['progress']));
      });

      test('round-trip preserves data integrity', () async {
        final data = {
          'users': [
            {'id': 'u1', 'name': 'Alice', 'scores': [95, 87, 92]},
          ],
        };

        final exportResult = await service.exportAllData(boxData: data);
        final restoreResult = await service.restoreData(exportResult.data!);

        final users = restoreResult.data!['users']!;
        expect(users[0]['id'], equals('u1'));
        expect(users[0]['name'], equals('Alice'));
        expect((users[0]['scores'] as List).length, equals(3));
      });
    });
  });
}
