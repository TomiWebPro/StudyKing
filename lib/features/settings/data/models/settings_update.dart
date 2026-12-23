import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_ui_style.dart';

class SettingsUpdate {
  final String? apiKey;
  final String? apiBaseUrl;
  final String? selectedModel;
  final ThemeMode? themeMode;
  final double? fontSize;
  final bool? studyRemindersEnabled;
  final int? requestTimeoutSeconds;
  final int? sessionDurationMinutes;
  final bool? highContrastEnabled;
  final bool? largeTouchTargets;
  final bool? reduceMotion;
  final bool? boldText;
  final bool? revisionRemindersEnabled;
  final bool? lessonNotificationsEnabled;
  final bool? overworkAlertsEnabled;
  final bool? planAdjustmentNotificationsEnabled;
  final bool? weeklyDigestEnabled;
  final int? breakDurationSeconds;
  final int? dailyReminderHour;
  final int? dailyReminderMinute;
  final bool? firstFocusVisit;
  final bool? dailyReminderEnabled;
  final String? llmProviderName;
  final int? lastConnectionTestMs;
  final String? lastLlmError;
  final String? backupLlmProviderName;
  final String? backupApiKey;
  final String? backupBaseUrl;
  final String? backupModel;
  final String? ocrMode;
  final bool? weakTopicsEnabled;
  final int? srMinIntervalDays;
  final int? srMaxIntervalDays;
  final int? srDailyReviewLimit;
  final double? srMinEaseFactor;
  final bool? experimentalModeEnabled;
  final AppUiStyle? uiStyle;

  const SettingsUpdate({
    this.apiKey,
    this.apiBaseUrl,
    this.selectedModel,
    this.themeMode,
    this.fontSize,
    this.studyRemindersEnabled,
    this.requestTimeoutSeconds,
    this.sessionDurationMinutes,
    this.highContrastEnabled,
    this.largeTouchTargets,
    this.reduceMotion,
    this.boldText,
    this.revisionRemindersEnabled,
    this.lessonNotificationsEnabled,
    this.overworkAlertsEnabled,
    this.planAdjustmentNotificationsEnabled,
    this.weeklyDigestEnabled,
    this.breakDurationSeconds,
    this.dailyReminderHour,
    this.dailyReminderMinute,
    this.firstFocusVisit,
    this.dailyReminderEnabled,
    this.llmProviderName,
    this.lastConnectionTestMs,
    this.lastLlmError,
    this.backupLlmProviderName,
    this.backupApiKey,
    this.backupBaseUrl,
    this.backupModel,
    this.ocrMode,
    this.weakTopicsEnabled,
    this.srMinIntervalDays,
    this.srMaxIntervalDays,
    this.srDailyReviewLimit,
    this.srMinEaseFactor,
    this.experimentalModeEnabled,
    this.uiStyle,
  });

  SettingsUpdate copyWith({
    String? apiKey,
    String? apiBaseUrl,
    String? selectedModel,
    ThemeMode? themeMode,
    double? fontSize,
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
    bool? weeklyDigestEnabled,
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
    String? ocrMode,
    bool? weakTopicsEnabled,
    int? srMinIntervalDays,
    int? srMaxIntervalDays,
    int? srDailyReviewLimit,
    double? srMinEaseFactor,
    bool? experimentalModeEnabled,
    AppUiStyle? uiStyle,
  }) {
    return SettingsUpdate(
      apiKey: apiKey ?? this.apiKey,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      selectedModel: selectedModel ?? this.selectedModel,
      themeMode: themeMode ?? this.themeMode,
      fontSize: fontSize ?? this.fontSize,
      studyRemindersEnabled: studyRemindersEnabled ?? this.studyRemindersEnabled,
      requestTimeoutSeconds: requestTimeoutSeconds ?? this.requestTimeoutSeconds,
      sessionDurationMinutes: sessionDurationMinutes ?? this.sessionDurationMinutes,
      highContrastEnabled: highContrastEnabled ?? this.highContrastEnabled,
      largeTouchTargets: largeTouchTargets ?? this.largeTouchTargets,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      boldText: boldText ?? this.boldText,
      revisionRemindersEnabled: revisionRemindersEnabled ?? this.revisionRemindersEnabled,
      lessonNotificationsEnabled: lessonNotificationsEnabled ?? this.lessonNotificationsEnabled,
      overworkAlertsEnabled: overworkAlertsEnabled ?? this.overworkAlertsEnabled,
      planAdjustmentNotificationsEnabled: planAdjustmentNotificationsEnabled ?? this.planAdjustmentNotificationsEnabled,
      weeklyDigestEnabled: weeklyDigestEnabled ?? this.weeklyDigestEnabled,
      breakDurationSeconds: breakDurationSeconds ?? this.breakDurationSeconds,
      dailyReminderHour: dailyReminderHour ?? this.dailyReminderHour,
      dailyReminderMinute: dailyReminderMinute ?? this.dailyReminderMinute,
      firstFocusVisit: firstFocusVisit ?? this.firstFocusVisit,
      dailyReminderEnabled: dailyReminderEnabled ?? this.dailyReminderEnabled,
      llmProviderName: llmProviderName ?? this.llmProviderName,
      lastConnectionTestMs: lastConnectionTestMs ?? this.lastConnectionTestMs,
      lastLlmError: lastLlmError ?? this.lastLlmError,
      backupLlmProviderName: backupLlmProviderName ?? this.backupLlmProviderName,
      backupApiKey: backupApiKey ?? this.backupApiKey,
      backupBaseUrl: backupBaseUrl ?? this.backupBaseUrl,
      backupModel: backupModel ?? this.backupModel,
      ocrMode: ocrMode ?? this.ocrMode,
      weakTopicsEnabled: weakTopicsEnabled ?? this.weakTopicsEnabled,
      srMinIntervalDays: srMinIntervalDays ?? this.srMinIntervalDays,
      srMaxIntervalDays: srMaxIntervalDays ?? this.srMaxIntervalDays,
      srDailyReviewLimit: srDailyReviewLimit ?? this.srDailyReviewLimit,
      srMinEaseFactor: srMinEaseFactor ?? this.srMinEaseFactor,
      experimentalModeEnabled:
          experimentalModeEnabled ?? this.experimentalModeEnabled,
      uiStyle: uiStyle ?? this.uiStyle,
    );
  }

  /// Serializable form of the update.
  ///
  /// API keys are deliberately never emitted: they live in secure storage
  /// (see `SettingsRepository`) and a serialized update may be logged,
  /// cached or backed up. `SettingsBox.toJson()` omits them for the same
  /// reason. Callers that need a key use the typed field or secure storage.
  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (apiBaseUrl != null) map['apiBaseUrl'] = apiBaseUrl;
    if (selectedModel != null) map['selectedModel'] = selectedModel;
    if (themeMode != null) map['themeMode'] = themeMode!.index;
    if (fontSize != null) map['fontSize'] = fontSize;
    if (studyRemindersEnabled != null) map['studyRemindersEnabled'] = studyRemindersEnabled;
    if (requestTimeoutSeconds != null) map['requestTimeoutSeconds'] = requestTimeoutSeconds;
    if (sessionDurationMinutes != null) map['sessionDurationMinutes'] = sessionDurationMinutes;
    if (highContrastEnabled != null) map['highContrastEnabled'] = highContrastEnabled;
    if (largeTouchTargets != null) map['largeTouchTargets'] = largeTouchTargets;
    if (reduceMotion != null) map['reduceMotion'] = reduceMotion;
    if (boldText != null) map['boldText'] = boldText;
    if (revisionRemindersEnabled != null) map['revisionRemindersEnabled'] = revisionRemindersEnabled;
    if (lessonNotificationsEnabled != null) map['lessonNotificationsEnabled'] = lessonNotificationsEnabled;
    if (overworkAlertsEnabled != null) map['overworkAlertsEnabled'] = overworkAlertsEnabled;
    if (planAdjustmentNotificationsEnabled != null) map['planAdjustmentNotificationsEnabled'] = planAdjustmentNotificationsEnabled;
    if (weeklyDigestEnabled != null) map['weeklyDigestEnabled'] = weeklyDigestEnabled;
    if (breakDurationSeconds != null) map['breakDurationSeconds'] = breakDurationSeconds;
    if (dailyReminderHour != null) map['dailyReminderHour'] = dailyReminderHour;
    if (dailyReminderMinute != null) map['dailyReminderMinute'] = dailyReminderMinute;
    if (firstFocusVisit != null) map['firstFocusVisit'] = firstFocusVisit;
    if (dailyReminderEnabled != null) map['dailyReminderEnabled'] = dailyReminderEnabled;
    if (llmProviderName != null) map['llmProviderName'] = llmProviderName;
    if (lastConnectionTestMs != null) map['lastConnectionTestMs'] = lastConnectionTestMs;
    if (lastLlmError != null) map['lastLlmError'] = lastLlmError;
    if (backupLlmProviderName != null) map['backupLlmProviderName'] = backupLlmProviderName;
    if (backupBaseUrl != null) map['backupBaseUrl'] = backupBaseUrl;
    if (backupModel != null) map['backupModel'] = backupModel;
    if (ocrMode != null) map['ocrMode'] = ocrMode;
    if (weakTopicsEnabled != null) {
      map['weakTopicsEnabled'] = weakTopicsEnabled;
    }
    if (srMinIntervalDays != null) map['srMinIntervalDays'] = srMinIntervalDays;
    if (srMaxIntervalDays != null) map['srMaxIntervalDays'] = srMaxIntervalDays;
    if (srDailyReviewLimit != null) map['srDailyReviewLimit'] = srDailyReviewLimit;
    if (srMinEaseFactor != null) map['srMinEaseFactor'] = srMinEaseFactor;
    if (experimentalModeEnabled != null) {
      map['experimentalModeEnabled'] = experimentalModeEnabled;
    }
    if (uiStyle != null) map['uiStyle'] = uiStyle!.storageKey;
    return map;
  }
}
