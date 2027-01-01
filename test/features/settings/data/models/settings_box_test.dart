import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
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
      expect(
        restored.revisionRemindersEnabled,
        settings.revisionRemindersEnabled,
      );
      expect(
        restored.lessonNotificationsEnabled,
        settings.lessonNotificationsEnabled,
      );
      expect(restored.overworkAlertsEnabled, settings.overworkAlertsEnabled);
      expect(
        restored.planAdjustmentNotificationsEnabled,
        settings.planAdjustmentNotificationsEnabled,
      );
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

    test('serializes and deserializes SR/focus configuration fields', () {
      final settings = SettingsBox(
        srMinIntervalDays: 3,
        srMaxIntervalDays: 90,
        srDailyReviewLimit: 10,
        dailyCapMinutes: 60,
        autoBackupIntervalDays: 7,
      );

      final restored = SettingsBox.fromJson(settings.toJson());

      expect(restored.srMinIntervalDays, 3);
      expect(restored.srMaxIntervalDays, 90);
      expect(restored.srDailyReviewLimit, 10);
      expect(restored.dailyCapMinutes, 60);
      expect(restored.autoBackupIntervalDays, 7);
    });

    test('SR/focus configuration defaults when absent from stored json', () {
      final restored = SettingsBox.fromJson({});

      expect(restored.srMinIntervalDays, 1);
      expect(restored.srMaxIntervalDays, 200);
      expect(restored.srDailyReviewLimit, 0);
      expect(restored.dailyCapMinutes, 0);
      expect(restored.autoBackupIntervalDays, 0);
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
      final shown = SettingsBox(
        apiKey: 'abcdefgh12345678',
        themeMode: 2,
        fontSize: 21.2,
      );

      expect(hidden.toString(), contains('(hidden)'));
      expect(hidden.toString(), contains('ThemeMode.light'));
      expect(hidden.toString(), contains('16px'));

      expect(shown.toString(), contains('(hidden)'));
      expect(shown.toString(), contains('ThemeMode.dark'));
      expect(shown.toString(), contains('21px'));
    });
  });

  group('SettingsBox json field classification', () {
    test('classifies only fields toJson emits, without duplicates', () {
      final emitted = SettingsBox().toJson().keys.toSet();
      final classified = SettingsBox.jsonFields.map((f) => f.key).toList();

      // Additive-robust: a new SettingsBox field may stay unclassified (it
      // then carries the default non-credential, non-identity role), but a
      // classification must never name a field that is not emitted, and no
      // field may be classified twice. This keeps a concurrent PR that adds
      // fields from breaking this test while still catching stale entries.
      expect(
        emitted.containsAll(classified),
        isTrue,
        reason:
            'classified fields not emitted: '
            '${classified.toSet().difference(emitted)}',
      );
      expect(classified.length, classified.toSet().length);
    });

    test('credential-bound fields are the ones paired with stored keys', () {
      expect(SettingsBox.credentialBoundJsonFields, {
        'apiBaseUrl',
        'selectedModel',
        'taskModelConfigJson',
        'llmProviderName',
        'backupLlmProviderName',
        'backupBaseUrl',
        'backupModel',
      });
      // Every credential-bound field is a real JSON field.
      final emitted = SettingsBox().toJson().keys.toSet();
      expect(
        emitted.containsAll(SettingsBox.credentialBoundJsonFields),
        isTrue,
      );
    });

    test(
      'identity fields are always emitted and identify a settings payload',
      () {
        expect(SettingsBox.identityJsonFields, isNotEmpty);
        final emitted = SettingsBox().toJson().keys.toSet();
        expect(emitted.containsAll(SettingsBox.identityJsonFields), isTrue);
      },
    );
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

    group('allowsNudge (single per-category gate, #2800)', () {
      test('the master study-reminders switch vetoes every nudge', () {
        final settings = SettingsBox(studyRemindersEnabled: false);
        expect(settings.allowsNudge('overwork'), isFalse);
        expect(settings.allowsNudge('revision'), isFalse);
        expect(settings.allowsNudge('planAdjustment'), isFalse);
        expect(
          settings.allowsNudge('overwork', nudgeId: 'overwork_1_s1'),
          isFalse,
        );
        expect(
          settings.allowsNudge('planAdjustment', nudgeId: 'streak_1_s1'),
          isFalse,
        );
      });

      test('each switch gates its own type when no cause is given', () {
        expect(
          SettingsBox(overworkAlertsEnabled: false).allowsNudge('overwork'),
          isFalse,
        );
        expect(
          SettingsBox(revisionRemindersEnabled: false).allowsNudge('revision'),
          isFalse,
        );
        expect(
          SettingsBox(planAdjustmentNotificationsEnabled: false)
              .allowsNudge('planAdjustment'),
          isFalse,
        );
        expect(
          SettingsBox(lessonNotificationsEnabled: false)
              .allowsNudge('lessonReminder'),
          isFalse,
        );
        expect(
          SettingsBox(weeklyDigestEnabled: false).allowsNudge('weeklyDigest'),
          isFalse,
        );
        // Defaults allow everything.
        expect(SettingsBox().allowsNudge('overwork'), isTrue);
        expect(SettingsBox().allowsNudge('revision'), isTrue);
      });

      test('the cause decides, not the shared type', () {
        final settings = SettingsBox(
          overworkAlertsEnabled: false,
          planAdjustmentNotificationsEnabled: false,
        );
        // Real overwork warning is gated…
        expect(
          settings.allowsNudge('overwork', nudgeId: 'overwork_1_s1'),
          isFalse,
        );
        // …but late-night wellbeing shares the overwork type and stays on…
        expect(
          settings.allowsNudge('overwork', nudgeId: 'wellbeing_1_s1'),
          isTrue,
        );
        // …inactivity too…
        expect(
          settings.allowsNudge('overwork', nudgeId: 'inactive_1_s1'),
          isTrue,
        );
        // …and streak celebrations share the plan-adjustment type.
        expect(
          settings.allowsNudge('planAdjustment', nudgeId: 'streak_1_s1'),
          isTrue,
        );
        // Actual plan adjustments are gated.
        expect(
          settings.allowsNudge('planAdjustment', nudgeId: 'plan_1_s1'),
          isFalse,
        );
        expect(
          settings.allowsNudge('planAdjustment', nudgeId: 'adp_reg_1_s1'),
          isFalse,
        );
      });

      test('revision and lesson switches follow their causes', () {
        final settings = SettingsBox(
          revisionRemindersEnabled: false,
          lessonNotificationsEnabled: false,
        );
        expect(
          settings.allowsNudge('revision', nudgeId: 'revision_1_s1'),
          isFalse,
        );
        expect(
          settings.allowsNudge('revision', nudgeId: 'proactive_revision_1_s1'),
          isFalse,
        );
        expect(
          settings.allowsNudge('lessonReminder', nudgeId: 'lesson_1_s1'),
          isFalse,
        );
        // A nudge cause without a dedicated switch is not suppressed by
        // an unrelated switch.
        expect(settings.allowsNudge('revision', nudgeId: 'weak_1_s1'), isTrue);
      });
    });
  });

  group('SettingsBox.fromLegacyFields (#651)', () {
    test('absent fields keep the constructor defaults', () {
      final result = SettingsBox.fromLegacyFields({
        1: 'https://legacy.url',
        3: 1,
      });

      expect(result.isSuccess, isTrue);
      final settings = result.data!;
      expect(settings.apiBaseUrl, 'https://legacy.url');
      expect(settings.themeMode, 1);
      expect(settings.studyRemindersEnabled, isTrue);
      expect(
        settings.requestTimeoutSeconds,
        SettingsBox.defaultRequestTimeoutSeconds,
      );
      expect(
        settings.sessionDurationMinutes,
        SettingsBox.defaultSessionDurationMinutes,
      );
      expect(settings.llmProviderName, 'openRouter');
      expect(settings.firstFocusVisit, isTrue);
    });

    test('present fields are decoded, including the secret fields', () {
      final result = SettingsBox.fromLegacyFields({
        0: 'sk-legacy',
        8: false,
        26: true,
        28: 'sk-backup',
        31: false,
        32: 'vision',
        33: false,
        34: true,
        35: '1999',
        36: 3,
        37: 90,
        38: 10,
        39: 60,
        40: 7,
      });

      expect(result.isSuccess, isTrue);
      final settings = result.data!;
      expect(settings.apiKey, 'sk-legacy');
      expect(settings.studyRemindersEnabled, isFalse);
      expect(settings.boldText, isTrue);
      expect(settings.backupApiKey, 'sk-backup');
      expect(settings.weeklyDigestEnabled, isFalse);
      expect(settings.ocrMode, 'vision');
      expect(settings.weakTopicsEnabled, isFalse);
      expect(settings.experimentalModeEnabled, isTrue);
      expect(settings.uiStyle, '1999');
      expect(settings.srMinIntervalDays, 3);
      expect(settings.srMaxIntervalDays, 90);
      expect(settings.srDailyReviewLimit, 10);
      expect(settings.dailyCapMinutes, 60);
      expect(settings.autoBackupIntervalDays, 7);
    });

    test('every generated adapter field id is handled', () {
      final generated = File(
        'lib/features/settings/data/models/settings_box.g.dart',
      ).readAsStringSync();
      final ids = RegExp(r'fields\[(\d+)\]')
          .allMatches(generated)
          .map((match) => int.parse(match.group(1)!))
          .toSet();

      expect(ids, isNotEmpty);
      for (final id in ids) {
        final result = SettingsBox.fromLegacyFields({id: #unsupported});
        expect(
          result.isFailure,
          isTrue,
          reason: 'HiveField $id is not handled by fromLegacyFields',
        );
      }
    });

    test('null values are treated as absent', () {
      final result = SettingsBox.fromLegacyFields({8: null, 26: null});

      expect(result.isSuccess, isTrue);
      expect(result.data!.studyRemindersEnabled, isTrue);
      expect(result.data!.boldText, isFalse);
    });

    test('unknown field ids are ignored', () {
      final result = SettingsBox.fromLegacyFields({
        1: 'https://x',
        99: 'future',
      });

      expect(result.isSuccess, isTrue);
      expect(result.data!.apiBaseUrl, 'https://x');
    });

    test('wrong-typed fields fail with field name and both types', () {
      final result = SettingsBox.fromLegacyFields({9: 'x', 26: 'yes'});

      expect(result.isFailure, isTrue);
      expect(result.error, contains('requestTimeoutSeconds'));
      expect(result.error, contains('expected int, got String'));
      expect(result.error, contains('boldText'));
      expect(result.error, contains('expected bool, got String'));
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

  group('Hive schema (#2773)', () {
    Map<int, String> annotatedFields() {
      final source = File(
        'lib/features/settings/data/models/settings_box.dart',
      ).readAsStringSync();
      final matches = RegExp(
        r'@HiveField\((\d+)\)\s*\n\s*late [\w<>?]+ (\w+);',
      ).allMatches(source);
      return {
        for (final match in matches)
          int.parse(match.group(1)!): match.group(2)!,
      };
    }

    test('@HiveField ids are unique and match SettingsBoxAdapter', () {
      final annotated = annotatedFields();
      expect(
        annotated.values.toSet().length,
        annotated.length,
        reason: 'duplicate @HiveField id in settings_box.dart',
      );

      // The SR settings and the experimental UI fields must never share ids:
      // the adapter persists them under distinct keys. Ids 36-40 were
      // already taken on master, so srMinEaseFactor landed on 41.
      expect(annotated[34], 'experimentalModeEnabled');
      expect(annotated[35], 'uiStyle');
      expect(annotated[36], 'srMinIntervalDays');
      expect(annotated[37], 'srMaxIntervalDays');
      expect(annotated[38], 'srDailyReviewLimit');
      expect(annotated[39], 'dailyCapMinutes');
      expect(annotated[40], 'autoBackupIntervalDays');
      expect(annotated[41], 'srMinEaseFactor');

      final adapter = File(
        'lib/features/settings/data/models/settings_box.g.dart',
      ).readAsStringSync();
      final writeBody = adapter.substring(
        adapter.indexOf('void write(BinaryWriter writer, SettingsBox obj)'),
      );
      final declaredCount = int.parse(
        RegExp(r'writeByte\((\d+)\)').firstMatch(writeBody)!.group(1)!,
      );
      final written = {
        for (final match in RegExp(
          r'writeByte\((\d+)\)\s*\n\s*\.\.write\(obj\.(\w+)\)',
        ).allMatches(writeBody))
          int.parse(match.group(1)!): match.group(2)!,
      };
      expect(written.length, declaredCount, reason: 'adapter count byte');
      expect(written, annotated, reason: 'adapter fields must match @HiveField ids');
    });

    test('binary round-trip keeps experimental/uiStyle and SR fields apart', () async {
      final dir = await Directory.systemTemp.createTemp('sk_settings_fields');
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      Hive.init(dir.path);
      Hive.registerAdapter<SettingsBox>(SettingsBoxAdapter(), override: true);

      final written = SettingsBox(
        experimentalModeEnabled: true,
        uiStyle: '1999',
        srMinIntervalDays: 5,
        srMaxIntervalDays: 77,
        srDailyReviewLimit: 9,
        srMinEaseFactor: 2.5,
      );
      var box = await Hive.openBox<SettingsBox>('settings_fields');
      await box.put('record', written);
      await box.close();

      box = await Hive.openBox<SettingsBox>('settings_fields');
      final restored = box.get('record')!;
      expect(restored.experimentalModeEnabled, isTrue);
      expect(restored.uiStyle, '1999');
      expect(restored.srMinIntervalDays, 5);
      expect(restored.srMaxIntervalDays, 77);
      expect(restored.srDailyReviewLimit, 9);
      expect(restored.srMinEaseFactor, 2.5);
      await box.close();
    });
  });

  // #2364: a restored/edited map can carry an out-of-range reminder time,
  // which used to crash the time picker (debug) or be silently normalized
  // to a different time (release).
  group('SettingsBox daily reminder time validation', () {
    late List<String> logs;
    late void Function(String? message, {int? wrapWidth}) originalDebugPrint;

    setUp(() {
      logs = [];
      originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        logs.add(message ?? '');
      };
    });

    tearDown(() {
      debugPrint = originalDebugPrint;
    });

    test('keeps valid hour and minute', () {
      final settings = SettingsBox.fromJson({
        'dailyReminderHour': 23,
        'dailyReminderMinute': 59,
      });

      expect(settings.dailyReminderHour, 23);
      expect(settings.dailyReminderMinute, 59);
      expect(logs, isEmpty);
    });

    test('falls back to defaults for hour 25 and minute 60', () {
      final settings = SettingsBox.fromJson({
        'dailyReminderHour': 25,
        'dailyReminderMinute': 60,
      });

      expect(settings.dailyReminderHour, SettingsBox.defaultDailyReminderHour);
      expect(
        settings.dailyReminderMinute,
        SettingsBox.defaultDailyReminderMinute,
      );
      expect(logs.any((l) => l.contains('hour 25')), isTrue);
      expect(logs.any((l) => l.contains('minute 60')), isTrue);
    });

    test('falls back to defaults for negative values', () {
      final settings = SettingsBox.fromJson({
        'dailyReminderHour': -1,
        'dailyReminderMinute': -5,
      });

      expect(settings.dailyReminderHour, SettingsBox.defaultDailyReminderHour);
      expect(
        settings.dailyReminderMinute,
        SettingsBox.defaultDailyReminderMinute,
      );
      expect(logs.any((l) => l.contains('hour -1')), isTrue);
      expect(logs.any((l) => l.contains('minute -5')), isTrue);
    });

    test('falls back to defaults for hour 24', () {
      final settings = SettingsBox.fromJson({'dailyReminderHour': 24});

      expect(settings.dailyReminderHour, SettingsBox.defaultDailyReminderHour);
      expect(logs.any((l) => l.contains('hour 24')), isTrue);
    });

    test('uses defaults when the values are absent', () {
      final settings = SettingsBox.fromJson({});

      expect(settings.dailyReminderHour, SettingsBox.defaultDailyReminderHour);
      expect(
        settings.dailyReminderMinute,
        SettingsBox.defaultDailyReminderMinute,
      );
      expect(logs, isEmpty);
    });
  });
}
