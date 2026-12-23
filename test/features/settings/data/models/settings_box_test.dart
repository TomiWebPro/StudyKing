import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';

void main() {
  group('SettingsBox', () {
    test('uses constructor defaults', () {
      final settings = SettingsBox();

      expect(settings.apiKey, '');
      expect(settings.apiBaseUrl, 'https://openrouter.ai/api/v1');
      expect(settings.selectedModel, '');
      expect(settings.themeMode, 0);
      expect(settings.fontSize, 16.0);
      expect(settings.totalSessionCount, 0);
      expect(settings.totalStudyTimeMs, 0);
      expect(settings.totalQuestions, 0);
      expect(settings.themeModeEnum, ThemeMode.system);
    });

    test('maps theme mode safely including fallback', () {
      final settings = SettingsBox(themeMode: 1);
      expect(settings.themeModeEnum, ThemeMode.light);

      settings.setThemeMode(ThemeMode.dark);
      expect(settings.themeMode, ThemeMode.dark.index);
      expect(settings.themeModeEnum, ThemeMode.dark);

      settings.themeMode = 99;
      expect(settings.themeModeEnum, ThemeMode.light);
    });

    test('serializes and deserializes json with values', () {
      final settings = SettingsBox(
        apiKey: 'secret-key',
        apiBaseUrl: 'https://api.example.com',
        selectedModel: 'model-x',
        themeMode: 2,
        fontSize: 18.5,
        totalSessionCount: 12,
        totalStudyTimeMs: 99000,
        totalQuestions: 42,
      );

      final json = settings.toJson();
      final restored = SettingsBox.fromJson(json);

      expect(restored.apiKey, isEmpty);
      expect(json.containsKey('apiKey'), isFalse);
      expect(json.containsKey('backupApiKey'), isFalse);
      expect(restored.apiBaseUrl, settings.apiBaseUrl);
      expect(restored.selectedModel, settings.selectedModel);
      expect(restored.themeMode, settings.themeMode);
      expect(restored.fontSize, settings.fontSize);
      expect(restored.totalSessionCount, settings.totalSessionCount);
      expect(restored.totalStudyTimeMs, settings.totalStudyTimeMs);
      expect(restored.totalQuestions, settings.totalQuestions);
      expect(restored.revisionRemindersEnabled, settings.revisionRemindersEnabled);
      expect(restored.lessonNotificationsEnabled, settings.lessonNotificationsEnabled);
      expect(restored.overworkAlertsEnabled, settings.overworkAlertsEnabled);
      expect(restored.planAdjustmentNotificationsEnabled, settings.planAdjustmentNotificationsEnabled);
    });

    test('serializes and deserializes notification preference fields', () {
      final settings = SettingsBox(
        revisionRemindersEnabled: false,
        lessonNotificationsEnabled: false,
        overworkAlertsEnabled: true,
        planAdjustmentNotificationsEnabled: false,
      );

      final json = settings.toJson();
      final restored = SettingsBox.fromJson(json);

      expect(restored.revisionRemindersEnabled, isFalse);
      expect(restored.lessonNotificationsEnabled, isFalse);
      expect(restored.overworkAlertsEnabled, isTrue);
      expect(restored.planAdjustmentNotificationsEnabled, isFalse);
    });

    test('fromJson applies defaults for missing/null values', () {
      final restored = SettingsBox.fromJson({
        'apiKey': null,
        'apiBaseUrl': null,
        'selectedModel': null,
        'themeMode': null,
        'fontSize': null,
        'totalSessionCount': null,
        'totalStudyTimeMs': null,
        'totalQuestions': null,
      });

      expect(restored.apiKey, '');
      expect(restored.apiBaseUrl, 'https://openrouter.ai/api/v1');
      expect(restored.selectedModel, '');
      expect(restored.themeMode, 0);
      expect(restored.fontSize, 16.0);
      expect(restored.totalSessionCount, 0);
      expect(restored.totalStudyTimeMs, 0);
      expect(restored.totalQuestions, 0);
    });

    test('fromJson clamps a persisted font size above the slider range', () {
      final restored = SettingsBox.fromJson({'fontSize': 32});

      expect(restored.fontSize, 30.0);
    });

    test('fromJson clamps a persisted font size below the slider range', () {
      final restored = SettingsBox.fromJson({'fontSize': 4});

      expect(restored.fontSize, 10.0);
    });

    test('fromJson keeps an in-range persisted font size', () {
      final restored = SettingsBox.fromJson({'fontSize': 18.5});

      expect(restored.fontSize, 18.5);
    });

    test('toString masks api key and includes readable values', () {
      final hidden = SettingsBox(apiKey: '', themeMode: 1, fontSize: 15.6);
      final shown = SettingsBox(apiKey: 'abcdefgh12345678', themeMode: 2, fontSize: 21.2);

      expect(hidden.toString(), contains('(hidden)'));
      expect(hidden.toString(), contains('ThemeMode.light'));
      expect(hidden.toString(), contains('16px'));

      expect(shown.toString(), contains('(hidden)'));
      expect(shown.toString(), contains('ThemeMode.dark'));
      expect(shown.toString(), contains('21px'));
    });
  });

  group('SettingsBox constructor fields', () {
    test('sets studyRemindersEnabled from constructor', () {
      final settings = SettingsBox(studyRemindersEnabled: false);
      expect(settings.studyRemindersEnabled, isFalse);
    });

    test('sets reduceMotion from constructor', () {
      final settings = SettingsBox(reduceMotion: true);
      expect(settings.reduceMotion, isTrue);
    });

    test('sets largeTouchTargets from constructor', () {
      final settings = SettingsBox(largeTouchTargets: true);
      expect(settings.largeTouchTargets, isTrue);
    });

    test('sets revisionRemindersEnabled from constructor', () {
      final settings = SettingsBox(revisionRemindersEnabled: false);
      expect(settings.revisionRemindersEnabled, isFalse);
    });

    test('sets lessonNotificationsEnabled from constructor', () {
      final settings = SettingsBox(lessonNotificationsEnabled: false);
      expect(settings.lessonNotificationsEnabled, isFalse);
    });

    test('sets overworkAlertsEnabled from constructor', () {
      final settings = SettingsBox(overworkAlertsEnabled: false);
      expect(settings.overworkAlertsEnabled, isFalse);
    });

    test('sets planAdjustmentNotificationsEnabled from constructor', () {
      final settings = SettingsBox(planAdjustmentNotificationsEnabled: false);
      expect(settings.planAdjustmentNotificationsEnabled, isFalse);
    });
  });

  group('SettingsBox.fromJson numeric tolerance (#1611)', () {
    test('non-num numeric fields fall back to their defaults', () {
      final restored = SettingsBox.fromJson(const {
        'themeMode': 'dark',
        'fontSize': '16',
        'totalSessionCount': true,
        'totalStudyTimeMs': 'lots',
        'totalQuestions': <String>[],
        'requestTimeoutSeconds': '120',
        'sessionDurationMinutes': <String, dynamic>{},
        'breakDurationSeconds': '300',
        'dailyReminderHour': '9',
        'dailyReminderMinute': null,
        'lastConnectionTestMs': 'now',
      });

      expect(restored.themeMode, 0);
      expect(restored.fontSize, SettingsBox.defaultFontSize);
      expect(restored.totalSessionCount, 0);
      expect(restored.totalStudyTimeMs, 0);
      expect(restored.totalQuestions, 0);
      expect(restored.requestTimeoutSeconds,
          SettingsBox.defaultRequestTimeoutSeconds);
      expect(restored.sessionDurationMinutes,
          SettingsBox.defaultSessionDurationMinutes);
      expect(restored.breakDurationSeconds,
          SettingsBox.defaultBreakDurationSeconds);
      expect(restored.dailyReminderHour, SettingsBox.defaultDailyReminderHour);
      expect(restored.dailyReminderMinute, 0);
      expect(restored.lastConnectionTestMs, 0);
    });

    test('malformed numeric fields do not abort restoring the rest', () {
      final restored = SettingsBox.fromJson(const {
        'fontSize': 'huge',
        'apiBaseUrl': 'https://api.example.com',
        'selectedModel': 'model-x',
        'studyRemindersEnabled': false,
        'weeklyDigestEnabled': false,
        'ocrMode': 'fast',
      });

      expect(restored.fontSize, SettingsBox.defaultFontSize);
      expect(restored.apiBaseUrl, 'https://api.example.com');
      expect(restored.selectedModel, 'model-x');
      expect(restored.studyRemindersEnabled, isFalse);
      expect(restored.weeklyDigestEnabled, isFalse);
      expect(restored.ocrMode, 'fast');
    });

    test('valid numeric values still round-trip', () {
      final restored = SettingsBox.fromJson(const {
        'themeMode': 2,
        'fontSize': 18.5,
        'totalSessionCount': 12,
        'requestTimeoutSeconds': 60,
        'dailyReminderHour': 7,
      });

      expect(restored.themeMode, 2);
      expect(restored.fontSize, 18.5);
      expect(restored.totalSessionCount, 12);
      expect(restored.requestTimeoutSeconds, 60);
      expect(restored.dailyReminderHour, 7);
    });
  });

}
