import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/theme/app_ui_style.dart';

import '../../../../core/constants/app_api_config.dart';
import '../../../../core/constants/app_runtime_config.dart';
import '../../../../core/constants/spaced_repetition_config.dart';
import '../../../../core/utils/logger.dart';

part 'settings_box.g.dart';

/// Typed classification of one JSON field of [SettingsBox].
///
/// [credentialBound] fields belong to a secret kept outside the box (an API
/// key in secure storage): a backup must never re-pair them with another
/// configuration. [identity] fields mark a payload as settings data when a
/// legacy backup carries no record-type tag.
class SettingsJsonField {
  final String key;
  final bool credentialBound;
  final bool identity;

  const SettingsJsonField(
    this.key, {
    this.credentialBound = false,
    this.identity = false,
  });
}

@HiveType(typeId: 4)
class SettingsBox {
  static final Logger _logger = const Logger('SettingsBox');

  static const double defaultFontSize = 16.0;
  static const int defaultRequestTimeoutSeconds = 120;

  /// Inclusive range the request-timeout control can represent. Stored
  /// values outside it are kept as data (never silently clamped on save)
  /// and rejected by the settings repository on write (#2705).
  static const int minRequestTimeoutSeconds = 30;
  static const int maxRequestTimeoutSeconds = 300;
  static const int defaultSessionDurationMinutes = 30;
  static const int defaultBreakDurationSeconds = 300;
  static const int defaultDailyReminderHour = 9;
  static const int defaultDailyReminderMinute = 0;
  static const String defaultOcrMode = 'hybrid';
  static const String defaultUiStyle = 'standard';

  late String apiKey;

  @HiveField(1)
  late String apiBaseUrl;

  @HiveField(2)
  late String selectedModel;

  @HiveField(3)
  late int themeMode;

  @HiveField(4)
  late double fontSize;

  @HiveField(5)
  late int totalSessionCount;

  @HiveField(6)
  late int totalStudyTimeMs;

  @HiveField(7)
  late int totalQuestions;

  @HiveField(8)
  late bool studyRemindersEnabled;

  @HiveField(9)
  late int requestTimeoutSeconds;

  @HiveField(10)
  late int sessionDurationMinutes;

  @HiveField(11)
  late bool highContrastEnabled;

  @HiveField(12)
  late bool largeTouchTargets;

  @HiveField(13)
  late bool reduceMotion;

  @HiveField(14)
  late bool revisionRemindersEnabled;

  @HiveField(15)
  late bool lessonNotificationsEnabled;

  @HiveField(16)
  late bool overworkAlertsEnabled;

  @HiveField(17)
  late bool planAdjustmentNotificationsEnabled;

  @HiveField(18)
  late int breakDurationSeconds;

  @HiveField(19)
  late int dailyReminderHour;

  @HiveField(20)
  late int dailyReminderMinute;

  @HiveField(21)
  late bool firstFocusVisit;

  @HiveField(22)
  late bool dailyReminderEnabled;

  @HiveField(23)
  late String llmProviderName;

  @HiveField(24)
  late int lastConnectionTestMs;

  @HiveField(25)
  late String lastLlmError;

  @HiveField(26)
  late bool boldText;

  @HiveField(27)
  late String backupLlmProviderName;

  late String backupApiKey;

  @HiveField(29)
  late String backupBaseUrl;

  @HiveField(30)
  late String backupModel;

  @HiveField(31)
  late bool weeklyDigestEnabled;

  @HiveField(32)
  late String ocrMode;

  /// Whether low-mastery topic nudges are sent (#3905).
  @HiveField(33)
  late bool weakTopicsEnabled;

  /// Unlocks the interface styles that are still being tried out.
  @HiveField(34)
  late bool experimentalModeEnabled;

  /// Storage key of the chosen [AppUiStyle]. Kept while experimental mode is
  /// off, so turning it on again restores the student's choice.
  @HiveField(35)
  late String uiStyle;

  // SR / focus configuration used to live as untyped raw Hive keys
  // ('srMinIntervalDays', 'dailyCapMinutes', ...) read by static
  // SettingsService getters. They are typed fields now so one channel
  // (SettingsBox via SettingsController) owns every setting; the repository
  // migrates legacy raw keys on first read. New HiveField ids with defaults
  // are read-compatible with older boxes.
  @HiveField(36)
  late int srMinIntervalDays;

  @HiveField(37)
  late int srMaxIntervalDays;

  @HiveField(38)
  late int srDailyReviewLimit;

  @HiveField(39)
  late int dailyCapMinutes;

  @HiveField(40)
  late int autoBackupIntervalDays;

  /// Configurable SM-2 ease-factor floor (#2773). Id 41: ids 36-40 are
  /// taken on current master (SR intervals/daily limit, daily cap,
  /// auto-backup), so the PR's original 39 could not be reused.
  @HiveField(41)
  late double srMinEaseFactor;

  /// JSON text of the `TaskModelConfig`: the models chosen for single kinds
  /// of AI work. Empty when every task uses the default (#1072).
  @HiveField(42)
  late String taskModelConfigJson;

  SettingsBox({
    this.apiKey = '',
    this.apiBaseUrl = ApiConfig.openRouterBaseUrlString,
    this.selectedModel = '',
    this.themeMode = 0,
    this.fontSize = defaultFontSize,
    this.totalSessionCount = 0,
    this.totalStudyTimeMs = 0,
    this.totalQuestions = 0,
    this.studyRemindersEnabled = true,
    this.requestTimeoutSeconds = defaultRequestTimeoutSeconds,
    this.sessionDurationMinutes = defaultSessionDurationMinutes,
    this.highContrastEnabled = false,
    this.largeTouchTargets = false,
    this.reduceMotion = false,
    this.boldText = false,
    this.revisionRemindersEnabled = true,
    this.lessonNotificationsEnabled = true,
    this.overworkAlertsEnabled = true,
    this.planAdjustmentNotificationsEnabled = true,
    this.breakDurationSeconds = defaultBreakDurationSeconds,
    this.dailyReminderHour = defaultDailyReminderHour,
    this.dailyReminderMinute = defaultDailyReminderMinute,
    this.firstFocusVisit = true,
    this.dailyReminderEnabled = false,
    this.llmProviderName = 'openRouter',
    this.lastConnectionTestMs = 0,
    this.lastLlmError = '',
    this.backupLlmProviderName = '',
    this.backupApiKey = '',
    this.backupBaseUrl = '',
    this.backupModel = '',
    this.weeklyDigestEnabled = true,
    this.ocrMode = defaultOcrMode,
    this.weakTopicsEnabled = true,
    this.experimentalModeEnabled = false,
    this.uiStyle = defaultUiStyle,
    this.srMinIntervalDays = SrConfig.defaultMinIntervalDays,
    this.srMaxIntervalDays = SrConfig.defaultMaxIntervalDays,
    this.srDailyReviewLimit = SrConfig.defaultDailyReviewLimit,
    this.dailyCapMinutes = 0,
    this.autoBackupIntervalDays = 0,
    this.srMinEaseFactor = SrConfig.defaultMinEaseFactor,
    this.taskModelConfigJson = '',
  });

  ThemeMode get themeModeEnum => ThemeMode.values.firstWhere(
    (m) => m.index == themeMode,
    orElse: () => ThemeMode.light,
  );

  void setThemeMode(ThemeMode mode) {
    themeMode = mode.index;
  }

  OcrMode get ocrModeEnum => OcrMode.fromString(ocrMode);

  /// One JSON field emitted by [toJson], with the cross-cutting roles it
  /// plays. The registry lives here, next to the fields it describes, so
  /// consumers (backup/restore, legacy-payload detection) never mirror the
  /// settings shape themselves (#2877, hand-enumerated-mirror-list).
  static const List<SettingsJsonField> jsonFields = [
    SettingsJsonField('apiBaseUrl', credentialBound: true, identity: true),
    SettingsJsonField('selectedModel', credentialBound: true),
    SettingsJsonField('themeMode', identity: true),
    SettingsJsonField('fontSize', identity: true),
    SettingsJsonField('totalSessionCount'),
    SettingsJsonField('totalStudyTimeMs'),
    SettingsJsonField('totalQuestions'),
    SettingsJsonField('studyRemindersEnabled'),
    SettingsJsonField('requestTimeoutSeconds'),
    SettingsJsonField('sessionDurationMinutes'),
    SettingsJsonField('highContrastEnabled'),
    SettingsJsonField('largeTouchTargets'),
    SettingsJsonField('reduceMotion'),
    SettingsJsonField('boldText'),
    SettingsJsonField('revisionRemindersEnabled'),
    SettingsJsonField('lessonNotificationsEnabled'),
    SettingsJsonField('overworkAlertsEnabled'),
    SettingsJsonField('planAdjustmentNotificationsEnabled'),
    SettingsJsonField('breakDurationSeconds'),
    SettingsJsonField('dailyReminderHour'),
    SettingsJsonField('dailyReminderMinute'),
    SettingsJsonField('firstFocusVisit'),
    SettingsJsonField('dailyReminderEnabled'),
    SettingsJsonField('llmProviderName', credentialBound: true),
    SettingsJsonField('lastConnectionTestMs'),
    SettingsJsonField('lastLlmError'),
    SettingsJsonField('backupLlmProviderName', credentialBound: true),
    SettingsJsonField('backupBaseUrl', credentialBound: true),
    SettingsJsonField('backupModel', credentialBound: true),
    SettingsJsonField('weeklyDigestEnabled'),
    SettingsJsonField('ocrMode'),
    SettingsJsonField('weakTopicsEnabled'),
    SettingsJsonField('experimentalModeEnabled'),
    SettingsJsonField('uiStyle'),
    SettingsJsonField('taskModelConfigJson', credentialBound: true),
  ];

  /// Fields bound to a secret stored outside this box (the API keys live in
  /// secure storage). A restore keeps the local values of these fields so a
  /// stored key is never re-paired with a backup's endpoint/provider/model
  /// (#828).
  static final Set<String> credentialBoundJsonFields = {
    for (final field in jsonFields)
      if (field.credentialBound) field.key,
  };

  /// Fields always emitted by [toJson] and stable enough to recognise an
  /// untagged legacy settings payload in a backup.
  static final Set<String> identityJsonFields = {
    for (final field in jsonFields)
      if (field.identity) field.key,
  };

  /// The single per-category nudge gate (#2800): every nudge writer and
  /// renderer (engagement scheduler, mentor wellbeing service, mentor
  /// screen) asks here instead of keeping its own type-to-switch copy.
  ///
  /// [nudgeType] is the nudge's `nudgeType` string. Pass [nudgeId] whenever
  /// the record is at hand: the leading id segment is the *cause*, and one
  /// nudge type covers several unrelated causes - `wellbeing_` (late-night)
  /// and `inactive_` share the `overwork` type with the real `overwork_`
  /// warning, and `streak_` shares `planAdjustment` with actual plan
  /// adjustments. Gating by type alone would silence late-night
  /// wellbeing messages when "overwork alerts" is turned off.
  bool allowsNudge(String nudgeType, {String? nudgeId}) {
    // Master switch: no study reminder of any kind while this is off.
    if (!studyRemindersEnabled) return false;
    if (nudgeId != null) {
      bool causeIs(String prefix) =>
          nudgeId == prefix || nudgeId.startsWith('${prefix}_');
      // The real overwork warning only. Late-night (`wellbeing_`) and
      // inactivity (`inactive_`) keep their own identity.
      if (causeIs('overwork')) return overworkAlertsEnabled;
      if (causeIs('revision') || causeIs('proactive_revision')) {
        return revisionRemindersEnabled;
      }
      if (causeIs('plan') || causeIs('adp_reg')) {
        return planAdjustmentNotificationsEnabled;
      }
      if (causeIs('lesson')) return lessonNotificationsEnabled;
      if (causeIs('weak')) return weakTopicsEnabled;
      // Causes with no dedicated switch (late-night, streak, inactivity,
      // welcome-back, proactive streak).
      return true;
    }
    return switch (nudgeType) {
      'overwork' => overworkAlertsEnabled,
      'revision' => revisionRemindersEnabled,
      'planAdjustment' => planAdjustmentNotificationsEnabled,
      'lessonReminder' => lessonNotificationsEnabled,
      'weeklyDigest' => weeklyDigestEnabled,
      'weakTopics' => weakTopicsEnabled,
      _ => true,
    };
  }

  AppUiStyle get uiStyleEnum => AppUiStyle.fromStorage(uiStyle);

  /// The style to render: experimental styles need experimental mode.
  AppUiStyle get effectiveUiStyle =>
      experimentalModeEnabled ? uiStyleEnum : AppUiStyle.standard;

  Map<String, dynamic> toJson() {
    return {
      'apiBaseUrl': apiBaseUrl,
      'selectedModel': selectedModel,
      'themeMode': themeMode,
      'fontSize': fontSize,
      'totalSessionCount': totalSessionCount,
      'totalStudyTimeMs': totalStudyTimeMs,
      'totalQuestions': totalQuestions,
      'studyRemindersEnabled': studyRemindersEnabled,
      'requestTimeoutSeconds': requestTimeoutSeconds,
      'sessionDurationMinutes': sessionDurationMinutes,
      'highContrastEnabled': highContrastEnabled,
      'largeTouchTargets': largeTouchTargets,
      'reduceMotion': reduceMotion,
      'boldText': boldText,
      'revisionRemindersEnabled': revisionRemindersEnabled,
      'lessonNotificationsEnabled': lessonNotificationsEnabled,
      'overworkAlertsEnabled': overworkAlertsEnabled,
      'planAdjustmentNotificationsEnabled': planAdjustmentNotificationsEnabled,
      'breakDurationSeconds': breakDurationSeconds,
      'dailyReminderHour': dailyReminderHour,
      'dailyReminderMinute': dailyReminderMinute,
      'firstFocusVisit': firstFocusVisit,
      'dailyReminderEnabled': dailyReminderEnabled,
      'llmProviderName': llmProviderName,
      'lastConnectionTestMs': lastConnectionTestMs,
      'lastLlmError': lastLlmError,
      'backupLlmProviderName': backupLlmProviderName,
      'backupBaseUrl': backupBaseUrl,
      'backupModel': backupModel,
      'weeklyDigestEnabled': weeklyDigestEnabled,
      'ocrMode': ocrMode,
      'weakTopicsEnabled': weakTopicsEnabled,
      'experimentalModeEnabled': experimentalModeEnabled,
      'uiStyle': uiStyle,
      'taskModelConfigJson': taskModelConfigJson,
      'srMinIntervalDays': srMinIntervalDays,
      'srMaxIntervalDays': srMaxIntervalDays,
      'srDailyReviewLimit': srDailyReviewLimit,
      'dailyCapMinutes': dailyCapMinutes,
      'autoBackupIntervalDays': autoBackupIntervalDays,
      'srMinEaseFactor': srMinEaseFactor,
    };
  }

  factory SettingsBox.fromJson(Map<String, dynamic> json) {
    return SettingsBox(
      apiBaseUrl: json['apiBaseUrl'] is String
          ? json['apiBaseUrl'] as String
          : ApiConfig.openRouterBaseUrlString,
      selectedModel:
          json['selectedModel'] is String ? json['selectedModel'] as String : '',
      themeMode: json['themeMode'] is num
          ? (json['themeMode'] as num).toInt()
          : 0,
      fontSize: (json['fontSize'] is num
              ? (json['fontSize'] as num).toDouble()
              : defaultFontSize)
          .clamp(UiConfig.minFontSize, UiConfig.maxFontSize)
          .toDouble(),
      totalSessionCount: json['totalSessionCount'] is num
          ? (json['totalSessionCount'] as num).toInt()
          : 0,
      totalStudyTimeMs: json['totalStudyTimeMs'] is num
          ? (json['totalStudyTimeMs'] as num).toInt()
          : 0,
      totalQuestions: json['totalQuestions'] is num
          ? (json['totalQuestions'] as num).toInt()
          : 0,
      studyRemindersEnabled: json['studyRemindersEnabled'] is bool
          ? json['studyRemindersEnabled'] as bool
          : true,
      requestTimeoutSeconds: json['requestTimeoutSeconds'] is num
          ? (json['requestTimeoutSeconds'] as num).toInt()
          : defaultRequestTimeoutSeconds,
      sessionDurationMinutes: json['sessionDurationMinutes'] is num
          ? (json['sessionDurationMinutes'] as num).toInt()
          : defaultSessionDurationMinutes,
      highContrastEnabled: json['highContrastEnabled'] is bool
          ? json['highContrastEnabled'] as bool
          : false,
      largeTouchTargets: json['largeTouchTargets'] is bool
          ? json['largeTouchTargets'] as bool
          : false,
      reduceMotion: json['reduceMotion'] is bool
          ? json['reduceMotion'] as bool
          : false,
      boldText: json['boldText'] is bool ? json['boldText'] as bool : false,
      revisionRemindersEnabled: json['revisionRemindersEnabled'] is bool
          ? json['revisionRemindersEnabled'] as bool
          : true,
      lessonNotificationsEnabled: json['lessonNotificationsEnabled'] is bool
          ? json['lessonNotificationsEnabled'] as bool
          : true,
      overworkAlertsEnabled: json['overworkAlertsEnabled'] is bool
          ? json['overworkAlertsEnabled'] as bool
          : true,
      planAdjustmentNotificationsEnabled:
          json['planAdjustmentNotificationsEnabled'] is bool
              ? json['planAdjustmentNotificationsEnabled'] as bool
              : true,
      breakDurationSeconds: json['breakDurationSeconds'] is num
          ? (json['breakDurationSeconds'] as num).toInt()
          : defaultBreakDurationSeconds,
      dailyReminderHour: _sanitizedReminderHour(
        json['dailyReminderHour'] is num
            ? (json['dailyReminderHour'] as num).toInt()
            : null,
      ),
      dailyReminderMinute: _sanitizedReminderMinute(
        json['dailyReminderMinute'] is num
            ? (json['dailyReminderMinute'] as num).toInt()
            : null,
      ),
      firstFocusVisit: json['firstFocusVisit'] is bool
          ? json['firstFocusVisit'] as bool
          : true,
      dailyReminderEnabled: json['dailyReminderEnabled'] is bool
          ? json['dailyReminderEnabled'] as bool
          : false,
      llmProviderName: json['llmProviderName'] is String
          ? json['llmProviderName'] as String
          : 'openRouter',
      lastConnectionTestMs: json['lastConnectionTestMs'] is num
          ? (json['lastConnectionTestMs'] as num).toInt()
          : 0,
      lastLlmError: json['lastLlmError'] is String
          ? json['lastLlmError'] as String
          : '',
      backupLlmProviderName: json['backupLlmProviderName'] is String
          ? json['backupLlmProviderName'] as String
          : '',
      backupBaseUrl: json['backupBaseUrl'] is String
          ? json['backupBaseUrl'] as String
          : '',
      backupModel: json['backupModel'] is String
          ? json['backupModel'] as String
          : '',
      weeklyDigestEnabled: json['weeklyDigestEnabled'] is bool
          ? json['weeklyDigestEnabled'] as bool
          : true,
      ocrMode: json['ocrMode'] is String
          ? OcrMode.fromString(json['ocrMode'] as String).name
          : defaultOcrMode,
      weakTopicsEnabled: json['weakTopicsEnabled'] is bool
          ? json['weakTopicsEnabled'] as bool
          : true,
      experimentalModeEnabled: json['experimentalModeEnabled'] is bool
          ? json['experimentalModeEnabled'] as bool
          : false,
      uiStyle: AppUiStyle.fromStorage(json['uiStyle']).storageKey,
      taskModelConfigJson: json['taskModelConfigJson'] is String
          ? json['taskModelConfigJson'] as String
          : '',
      srMinIntervalDays:
          (json['srMinIntervalDays'] as num?)?.toInt() ??
          SrConfig.defaultMinIntervalDays,
      srMaxIntervalDays:
          (json['srMaxIntervalDays'] as num?)?.toInt() ??
          SrConfig.defaultMaxIntervalDays,
      srDailyReviewLimit:
          (json['srDailyReviewLimit'] as num?)?.toInt() ??
          SrConfig.defaultDailyReviewLimit,
      dailyCapMinutes: (json['dailyCapMinutes'] as num?)?.toInt() ?? 0,
      autoBackupIntervalDays:
          (json['autoBackupIntervalDays'] as num?)?.toInt() ?? 0,
      srMinEaseFactor: (json['srMinEaseFactor'] as num?)?.toDouble() ??
          SrConfig.defaultMinEaseFactor,
    );
  }

  /// Decodes the field map of a persisted Hive frame written by an older
  /// [SettingsBoxAdapter] version (see `settings_box.g.dart`).
  ///
  /// A field missing from the frame - a record written before that field
  /// existed - keeps the constructor default. A present field with an
  /// unexpected type is corruption rather than legacy data, so it fails with
  /// the field name and both types instead of being silently defaulted.
  /// `null` values are treated as absent: Hive writes no entry for a null
  /// field, and the generated adapter already tolerated null where it cast to
  /// a nullable type.
  static Result<SettingsBox> fromLegacyFields(Map<int, dynamic> fields) {
    final decoded = SettingsBox();
    final problems = <String>[];

    void take<T>(int id, String name, void Function(T value) assign) {
      if (!fields.containsKey(id)) return;
      final value = fields[id];
      if (value == null) return;
      if (value is T) {
        assign(value);
      } else {
        problems.add(
          '$name (HiveField $id): expected $T, got ${value.runtimeType}',
        );
      }
    }

    take<String>(0, 'apiKey', (v) => decoded.apiKey = v);
    take<String>(1, 'apiBaseUrl', (v) => decoded.apiBaseUrl = v);
    take<String>(2, 'selectedModel', (v) => decoded.selectedModel = v);
    take<int>(3, 'themeMode', (v) => decoded.themeMode = v);
    take<double>(4, 'fontSize', (v) => decoded.fontSize = v);
    take<int>(5, 'totalSessionCount', (v) => decoded.totalSessionCount = v);
    take<int>(6, 'totalStudyTimeMs', (v) => decoded.totalStudyTimeMs = v);
    take<int>(7, 'totalQuestions', (v) => decoded.totalQuestions = v);
    take<bool>(
      8,
      'studyRemindersEnabled',
      (v) => decoded.studyRemindersEnabled = v,
    );
    take<int>(
      9,
      'requestTimeoutSeconds',
      (v) => decoded.requestTimeoutSeconds = v,
    );
    take<int>(
      10,
      'sessionDurationMinutes',
      (v) => decoded.sessionDurationMinutes = v,
    );
    take<bool>(
      11,
      'highContrastEnabled',
      (v) => decoded.highContrastEnabled = v,
    );
    take<bool>(12, 'largeTouchTargets', (v) => decoded.largeTouchTargets = v);
    take<bool>(13, 'reduceMotion', (v) => decoded.reduceMotion = v);
    take<bool>(
      14,
      'revisionRemindersEnabled',
      (v) => decoded.revisionRemindersEnabled = v,
    );
    take<bool>(
      15,
      'lessonNotificationsEnabled',
      (v) => decoded.lessonNotificationsEnabled = v,
    );
    take<bool>(
      16,
      'overworkAlertsEnabled',
      (v) => decoded.overworkAlertsEnabled = v,
    );
    take<bool>(
      17,
      'planAdjustmentNotificationsEnabled',
      (v) => decoded.planAdjustmentNotificationsEnabled = v,
    );
    take<int>(
      18,
      'breakDurationSeconds',
      (v) => decoded.breakDurationSeconds = v,
    );
    take<int>(19, 'dailyReminderHour', (v) => decoded.dailyReminderHour = v);
    take<int>(
      20,
      'dailyReminderMinute',
      (v) => decoded.dailyReminderMinute = v,
    );
    take<bool>(21, 'firstFocusVisit', (v) => decoded.firstFocusVisit = v);
    take<bool>(
      22,
      'dailyReminderEnabled',
      (v) => decoded.dailyReminderEnabled = v,
    );
    take<String>(23, 'llmProviderName', (v) => decoded.llmProviderName = v);
    take<int>(
      24,
      'lastConnectionTestMs',
      (v) => decoded.lastConnectionTestMs = v,
    );
    take<String>(25, 'lastLlmError', (v) => decoded.lastLlmError = v);
    take<bool>(26, 'boldText', (v) => decoded.boldText = v);
    take<String>(
      27,
      'backupLlmProviderName',
      (v) => decoded.backupLlmProviderName = v,
    );
    take<String>(28, 'backupApiKey', (v) => decoded.backupApiKey = v);
    take<String>(29, 'backupBaseUrl', (v) => decoded.backupBaseUrl = v);
    take<String>(30, 'backupModel', (v) => decoded.backupModel = v);
    take<bool>(
      31,
      'weeklyDigestEnabled',
      (v) => decoded.weeklyDigestEnabled = v,
    );
    take<String>(32, 'ocrMode', (v) => decoded.ocrMode = v);
    take<bool>(33, 'weakTopicsEnabled', (v) => decoded.weakTopicsEnabled = v);
    take<bool>(
      34,
      'experimentalModeEnabled',
      (v) => decoded.experimentalModeEnabled = v,
    );
    take<String>(35, 'uiStyle', (v) => decoded.uiStyle = v);
    take<int>(36, 'srMinIntervalDays', (v) => decoded.srMinIntervalDays = v);
    take<int>(37, 'srMaxIntervalDays', (v) => decoded.srMaxIntervalDays = v);
    take<int>(38, 'srDailyReviewLimit', (v) => decoded.srDailyReviewLimit = v);
    take<int>(39, 'dailyCapMinutes', (v) => decoded.dailyCapMinutes = v);
    take<int>(40, 'autoBackupIntervalDays', (v) => decoded.autoBackupIntervalDays = v);
    take<double>(41, 'srMinEaseFactor', (v) => decoded.srMinEaseFactor = v);
    take<String>(
      42,
      'taskModelConfigJson',
      (v) => decoded.taskModelConfigJson = v,
    );

    if (problems.isNotEmpty) {
      return Result.failure(
        'SettingsBox.fromLegacyFields: ${problems.join('; ')}',
      );
    }
    return Result.success(decoded);
  }

  /// Accepts only a real clock hour; a restored/edited value outside 0-23
  /// would crash the time picker (debug) or silently normalize to a
  /// different time (release), so it falls back to the default with a
  /// warning instead (#2364).
  static int _sanitizedReminderHour(int? hour) {
    if (hour == null) return defaultDailyReminderHour;
    if (hour < 0 || hour > 23) {
      _logger.w(
        'Invalid daily reminder hour $hour; falling back to $defaultDailyReminderHour',
      );
      return defaultDailyReminderHour;
    }
    return hour;
  }

  /// Minute counterpart of [_sanitizedReminderHour] (#2364).
  static int _sanitizedReminderMinute(int? minute) {
    if (minute == null) return defaultDailyReminderMinute;
    if (minute < 0 || minute > 59) {
      _logger.w(
        'Invalid daily reminder minute $minute; falling back to $defaultDailyReminderMinute',
      );
      return defaultDailyReminderMinute;
    }
    return minute;
  }

  SettingsBox copyWith({
    String? apiKey,
    String? apiBaseUrl,
    String? selectedModel,
    ThemeMode? themeModeEnum,
    double? fontSize,
    int? totalSessionCount,
    int? totalStudyTimeMs,
    int? totalQuestions,
    bool? studyRemindersEnabled,
    int? requestTimeoutSeconds,
    int? sessionDurationMinutes,
    bool? highContrastEnabled,
    bool? largeTouchTargets,
    bool? reduceMotion,
    bool? boldText,
    bool? revisionRemindersEnabled,
    bool? lessonNotificationsEnabled,
    bool? overworkAlertsEnabled,
    bool? planAdjustmentNotificationsEnabled,
    int? breakDurationSeconds,
    int? dailyReminderHour,
    int? dailyReminderMinute,
    bool? firstFocusVisit,
    bool? dailyReminderEnabled,
    String? llmProviderName,
    int? lastConnectionTestMs,
    String? lastLlmError,
    String? backupLlmProviderName,
    String? backupApiKey,
    String? backupBaseUrl,
    String? backupModel,
    bool? weeklyDigestEnabled,
    String? ocrMode,
    bool? weakTopicsEnabled,
    bool? experimentalModeEnabled,
    String? uiStyle,
    String? taskModelConfigJson,
    int? srMinIntervalDays,
    int? srMaxIntervalDays,
    int? srDailyReviewLimit,
    int? dailyCapMinutes,
    int? autoBackupIntervalDays,
    double? srMinEaseFactor,
  }) {
    return SettingsBox(
      apiKey: apiKey ?? this.apiKey,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      selectedModel: selectedModel ?? this.selectedModel,
      themeMode: themeModeEnum?.index ?? themeMode,
      fontSize: fontSize ?? this.fontSize,
      totalSessionCount: totalSessionCount ?? this.totalSessionCount,
      totalStudyTimeMs: totalStudyTimeMs ?? this.totalStudyTimeMs,
      totalQuestions: totalQuestions ?? this.totalQuestions,
      studyRemindersEnabled:
          studyRemindersEnabled ?? this.studyRemindersEnabled,
      requestTimeoutSeconds:
          requestTimeoutSeconds ?? this.requestTimeoutSeconds,
      sessionDurationMinutes:
          sessionDurationMinutes ?? this.sessionDurationMinutes,
      highContrastEnabled: highContrastEnabled ?? this.highContrastEnabled,
      largeTouchTargets: largeTouchTargets ?? this.largeTouchTargets,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      boldText: boldText ?? this.boldText,
      revisionRemindersEnabled:
          revisionRemindersEnabled ?? this.revisionRemindersEnabled,
      lessonNotificationsEnabled:
          lessonNotificationsEnabled ?? this.lessonNotificationsEnabled,
      overworkAlertsEnabled:
          overworkAlertsEnabled ?? this.overworkAlertsEnabled,
      planAdjustmentNotificationsEnabled:
          planAdjustmentNotificationsEnabled ??
          this.planAdjustmentNotificationsEnabled,
      breakDurationSeconds: breakDurationSeconds ?? this.breakDurationSeconds,
      dailyReminderHour: dailyReminderHour ?? this.dailyReminderHour,
      dailyReminderMinute: dailyReminderMinute ?? this.dailyReminderMinute,
      firstFocusVisit: firstFocusVisit ?? this.firstFocusVisit,
      dailyReminderEnabled: dailyReminderEnabled ?? this.dailyReminderEnabled,
      llmProviderName: llmProviderName ?? this.llmProviderName,
      lastConnectionTestMs: lastConnectionTestMs ?? this.lastConnectionTestMs,
      lastLlmError: lastLlmError ?? this.lastLlmError,
      backupLlmProviderName:
          backupLlmProviderName ?? this.backupLlmProviderName,
      backupApiKey: backupApiKey ?? this.backupApiKey,
      backupBaseUrl: backupBaseUrl ?? this.backupBaseUrl,
      backupModel: backupModel ?? this.backupModel,
      weeklyDigestEnabled: weeklyDigestEnabled ?? this.weeklyDigestEnabled,
      ocrMode: ocrMode ?? this.ocrMode,
      weakTopicsEnabled: weakTopicsEnabled ?? this.weakTopicsEnabled,
      experimentalModeEnabled:
          experimentalModeEnabled ?? this.experimentalModeEnabled,
      uiStyle: uiStyle ?? this.uiStyle,
      taskModelConfigJson: taskModelConfigJson ?? this.taskModelConfigJson,
      srMinIntervalDays: srMinIntervalDays ?? this.srMinIntervalDays,
      srMaxIntervalDays: srMaxIntervalDays ?? this.srMaxIntervalDays,
      srDailyReviewLimit: srDailyReviewLimit ?? this.srDailyReviewLimit,
      dailyCapMinutes: dailyCapMinutes ?? this.dailyCapMinutes,
      autoBackupIntervalDays:
          autoBackupIntervalDays ?? this.autoBackupIntervalDays,
      srMinEaseFactor: srMinEaseFactor ?? this.srMinEaseFactor,
    );
  }

  @override
  String toString() {
    return 'SettingsBox(apiKey: (hidden), themeMode: $themeModeEnum, fontSize: ${fontSize.round()}px, highContrast: $highContrastEnabled)';
  }
}
