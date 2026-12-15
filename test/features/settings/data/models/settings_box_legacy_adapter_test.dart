import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';

/// Writes the pre-field-31 SettingsBox binary format: fields 0-30 present
/// (including legacy secret fields 0 and 28), fields 31/32 absent.
class _LegacySettingsBoxAdapter extends TypeAdapter<SettingsBox> {
  @override
  final int typeId = 4;

  @override
  SettingsBox read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return SettingsBox(
      apiKey: fields[0] as String? ?? '',
      backupApiKey: fields[28] as String? ?? '',
    );
  }

  @override
  void write(BinaryWriter writer, SettingsBox obj) {
    writer
      ..writeByte(31)
      ..writeByte(0)
      ..write(obj.apiKey)
      ..writeByte(1)
      ..write(obj.apiBaseUrl)
      ..writeByte(2)
      ..write(obj.selectedModel)
      ..writeByte(3)
      ..write(obj.themeMode)
      ..writeByte(4)
      ..write(obj.fontSize)
      ..writeByte(5)
      ..write(obj.totalSessionCount)
      ..writeByte(6)
      ..write(obj.totalStudyTimeMs)
      ..writeByte(7)
      ..write(obj.totalQuestions)
      ..writeByte(8)
      ..write(obj.studyRemindersEnabled)
      ..writeByte(9)
      ..write(obj.requestTimeoutSeconds)
      ..writeByte(10)
      ..write(obj.sessionDurationMinutes)
      ..writeByte(11)
      ..write(obj.highContrastEnabled)
      ..writeByte(12)
      ..write(obj.largeTouchTargets)
      ..writeByte(13)
      ..write(obj.reduceMotion)
      ..writeByte(14)
      ..write(obj.revisionRemindersEnabled)
      ..writeByte(15)
      ..write(obj.lessonNotificationsEnabled)
      ..writeByte(16)
      ..write(obj.overworkAlertsEnabled)
      ..writeByte(17)
      ..write(obj.planAdjustmentNotificationsEnabled)
      ..writeByte(18)
      ..write(obj.breakDurationSeconds)
      ..writeByte(19)
      ..write(obj.dailyReminderHour)
      ..writeByte(20)
      ..write(obj.dailyReminderMinute)
      ..writeByte(21)
      ..write(obj.firstFocusVisit)
      ..writeByte(22)
      ..write(obj.dailyReminderEnabled)
      ..writeByte(23)
      ..write(obj.llmProviderName)
      ..writeByte(24)
      ..write(obj.lastConnectionTestMs)
      ..writeByte(25)
      ..write(obj.lastLlmError)
      ..writeByte(26)
      ..write(obj.boldText)
      ..writeByte(27)
      ..write(obj.backupLlmProviderName)
      ..writeByte(28)
      ..write(obj.backupApiKey)
      ..writeByte(29)
      ..write(obj.backupBaseUrl)
      ..writeByte(30)
      ..write(obj.backupModel);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _LegacySettingsBoxAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

void main() {
  late String hivePath;

  setUpAll(() async {
    hivePath = (await Directory.systemTemp.createTemp('settings_legacy_')).path;
    Hive.init(hivePath);
  });

  tearDownAll(() async {
    await Hive.close();
    await Directory(hivePath).delete(recursive: true);
  });

  test('generated adapter reads legacy binary without losing migrated keys', () async {
    Hive.registerAdapter(_LegacySettingsBoxAdapter());
    final box = await Hive.openBox<dynamic>('legacy_settings');
    await box.put(
      'settings',
      SettingsBox(
        apiKey: 'legacy-key',
        backupApiKey: 'legacy-backup-key',
        apiBaseUrl: 'https://legacy.example.com',
        selectedModel: 'legacy-model',
        themeMode: 2,
        fontSize: 19.0,
        totalSessionCount: 11,
        weeklyDigestEnabled: false,
        ocrMode: 'fast',
      ),
    );
    await box.flush();
    await box.close();

    // Swap in the generated adapter, as after `build_runner build`.
    Hive.registerAdapter(SettingsBoxAdapter(), override: true);
    final reopened = await Hive.openBox<dynamic>('legacy_settings');
    final restored = reopened.get('settings') as SettingsBox;

    // Legacy secret fields survive so the repository migration can move
    // them to secure storage instead of dropping them as ''.
    expect(restored.apiKey, equals('legacy-key'));
    expect(restored.backupApiKey, equals('legacy-backup-key'));
    expect(restored.apiBaseUrl, equals('https://legacy.example.com'));
    expect(restored.selectedModel, equals('legacy-model'));
    expect(restored.themeMode, equals(2));
    expect(restored.fontSize, equals(19.0));
    expect(restored.totalSessionCount, equals(11));
    // Fields added after this binary was written fall back to defaults
    // instead of throwing a null-cast error.
    expect(restored.weeklyDigestEnabled, isTrue);
    expect(restored.ocrMode, equals('hybrid'));

    await reopened.close();
  });
}
