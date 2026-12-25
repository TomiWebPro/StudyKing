import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';

/// A record as written before the keys moved to secure storage: fields 0 and
/// 28 hold them.
class _LegacySettingsAdapter extends TypeAdapter<SettingsBox> {
  @override
  final int typeId = 4;

  @override
  SettingsBox read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, SettingsBox obj) {
    final fields = <int, Object?>{
      0: 'legacy-key',
      1: obj.apiBaseUrl,
      2: obj.selectedModel,
      3: obj.themeMode,
      4: obj.fontSize,
      5: obj.totalSessionCount,
      6: obj.totalStudyTimeMs,
      7: obj.totalQuestions,
      8: obj.studyRemindersEnabled,
      9: obj.requestTimeoutSeconds,
      10: obj.sessionDurationMinutes,
      11: obj.highContrastEnabled,
      12: obj.largeTouchTargets,
      13: obj.reduceMotion,
      14: obj.revisionRemindersEnabled,
      15: obj.lessonNotificationsEnabled,
      16: obj.overworkAlertsEnabled,
      17: obj.planAdjustmentNotificationsEnabled,
      18: obj.breakDurationSeconds,
      19: obj.dailyReminderHour,
      20: obj.dailyReminderMinute,
      21: obj.firstFocusVisit,
      22: obj.dailyReminderEnabled,
      23: obj.llmProviderName,
      24: obj.lastConnectionTestMs,
      25: obj.lastLlmError,
      26: obj.boldText,
      27: obj.backupLlmProviderName,
      28: 'legacy-backup-key',
      29: obj.backupBaseUrl,
      30: obj.backupModel,
    };
    writer.writeByte(fields.length);
    fields.forEach((index, value) {
      writer
        ..writeByte(index)
        ..write(value);
    });
  }
}

void main() {
  test('the adapter still reads the legacy key fields (#3936)', () async {
    final dir = await Directory.systemTemp.createTemp('sk_legacy_settings');
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    Hive.registerAdapter<SettingsBox>(_LegacySettingsAdapter(), override: true);
    var box = await Hive.openBox<dynamic>('settings');
    await box.put('record', SettingsBox());
    await box.close();

    Hive.registerAdapter<SettingsBox>(SettingsBoxAdapter(), override: true);
    box = await Hive.openBox<dynamic>('settings');
    final record = box.get('record') as SettingsBox;

    expect(record.apiKey, 'legacy-key');
    expect(record.backupApiKey, 'legacy-backup-key');
  });
}