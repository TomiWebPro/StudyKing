import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/settings/data/adapters.dart';
import 'package:studyking/features/settings/data/adapters/legacy_safe_settings_box_adapter.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';

/// A [BinaryReader] over a raw Hive field map, shaped exactly like the bytes
/// the generated adapter reads: a field count, then id/value pairs.
class _RawFrameReader implements BinaryReader {
  _RawFrameReader(Map<int, dynamic> fields) : _entries = fields.entries.toList();

  final List<MapEntry<int, dynamic>> _entries;
  int _step = 0;

  @override
  int readByte() {
    final step = _step++;
    if (step == 0) return _entries.length;
    return _entries[(step - 1) ~/ 2].key;
  }

  @override
  dynamic read([int? typeId]) {
    final step = _step++;
    return _entries[(step - 1) ~/ 2].value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not supported');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = await Directory.systemTemp.createTemp('settings_box_adapter_');
    Hive.init(hiveDir.path);
    registerSettingsAdapters();
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  group('LegacySafeSettingsBoxAdapter', () {
    test('registration keeps typeId 4', () {
      expect(Hive.isAdapterRegistered(4), isTrue);
      expect(LegacySafeSettingsBoxAdapter().typeId, 4);
    });

    test('a reduced legacy frame decodes to constructor defaults', () {
      // Fields 8-13, 23, 26, 27 and 29-30 were added after the first records
      // were persisted, so an old record simply lacks them.
      final decoded = LegacySafeSettingsBoxAdapter().read(_RawFrameReader({
        1: 'https://legacy.url',
        2: 'legacy-model',
        3: 1,
        4: 18.5,
        5: 7,
      }));

      expect(decoded.apiBaseUrl, 'https://legacy.url');
      expect(decoded.selectedModel, 'legacy-model');
      expect(decoded.themeMode, 1);
      expect(decoded.fontSize, 18.5);
      expect(decoded.totalSessionCount, 7);
      expect(decoded.studyRemindersEnabled, isTrue);
      expect(decoded.requestTimeoutSeconds,
          SettingsBox.defaultRequestTimeoutSeconds);
      expect(decoded.sessionDurationMinutes,
          SettingsBox.defaultSessionDurationMinutes);
      expect(decoded.llmProviderName, 'openRouter');
    });

    test('the generated adapter still throws on the same frame (red-first guard)',
        () {
      expect(
        () => SettingsBoxAdapter().read(_RawFrameReader({1: 'https://legacy.url'})),
        throwsA(isA<TypeError>()),
      );
    });

    test('wrong-typed fields are rejected with field name and both types', () {
      expect(
        () => LegacySafeSettingsBoxAdapter()
            .read(_RawFrameReader({9: 'x', 26: 'yes'})),
        throwsA(isA<SettingsBoxDecodeException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('requestTimeoutSeconds'),
            contains('expected int, got String'),
            contains('boldText'),
            contains('expected bool, got String'),
          ),
        )),
      );
    });

    test('a full record round-trips through a real box', () async {
      final box = await Hive.openBox<SettingsBox>('settings_roundtrip');
      final original = SettingsBox(
        apiKey: 'sk-original-secret',
        backupApiKey: 'sk-backup-secret',
        apiBaseUrl: 'https://round.trip',
        selectedModel: 'model-x',
        themeMode: 2,
        fontSize: 18.5,
        totalSessionCount: 12,
        totalStudyTimeMs: 99000,
        totalQuestions: 42,
        studyRemindersEnabled: false,
        requestTimeoutSeconds: 60,
        sessionDurationMinutes: 45,
        highContrastEnabled: true,
        largeTouchTargets: false,
        reduceMotion: true,
        boldText: true,
        revisionRemindersEnabled: true,
        lessonNotificationsEnabled: false,
        overworkAlertsEnabled: true,
        planAdjustmentNotificationsEnabled: false,
        breakDurationSeconds: 120,
        dailyReminderHour: 7,
        dailyReminderMinute: 30,
        firstFocusVisit: false,
        dailyReminderEnabled: true,
        llmProviderName: 'ollama',
        lastConnectionTestMs: 123,
        lastLlmError: 'boom',
        backupLlmProviderName: 'openAI',
        backupBaseUrl: 'https://backup',
        backupModel: 'backup-model',
        weeklyDigestEnabled: false,
        ocrMode: 'vision',
      );

      await box.put('settings', original);
      // Reopen so the record is decoded from its binary frame instead of
      // being served from the box's in-memory cache.
      await box.close();
      final reopened = await Hive.openBox<SettingsBox>('settings_roundtrip');
      final restored = reopened.get('settings')!;

      expect(restored.toJson(), original.toJson());
      // Secrets are never part of the persisted frame.
      expect(restored.apiKey, isEmpty);
      expect(restored.backupApiKey, isEmpty);
      await reopened.close();
    });
  });
}
