import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import '../../../../core/constants/app_api_config.dart';
import '../models/settings_box.dart';
import '../models/settings_update.dart';
import '../models/user_profile_model.dart';

/// Real implementation of settings repository using Hive storage
class SettingsRepository {
  static final _logger = const Logger('SettingsRepository');
  final SecureApiKeyService _keys;
  SettingsRepository({SecureApiKeyService? keys}):_keys=keys??SecureApiKeyService();

  Box<dynamic>? _settingsBox;
  Box<dynamic>? _profileBox;

  /// Test seam mirroring `Repository.attachBox` in the Hive-backed
  /// repositories: installs fake boxes so write/clear failure paths can
  /// be forced without closing a real Hive box (#2819).
  @visibleForTesting
  void attachBoxes({Box<dynamic>? settingsBox, Box<dynamic>? profileBox}) {
    if (settingsBox != null) _settingsBox = settingsBox;
    if (profileBox != null) _profileBox = profileBox;
  }
  static const String _currentProfileKey = 'current_profile';
  static const String _settingsKey = 'settings';

  Result<Box<dynamic>> _requireSettingsBox() {
    final box = _settingsBox;
    if (box == null || !box.isOpen) {
      return Result.failure('SettingsRepository._requireSettingsBox: not initialized');
    }
    return Result.success(box);
  }

  Result<Box<dynamic>> _requireProfileBox() {
    final box = _profileBox;
    if (box == null || !box.isOpen) {
      return Result.failure('SettingsRepository._requireProfileBox: not initialized');
    }
    return Result.success(box);
  }

  Future<Result<void>> init() async {
    try {
      _settingsBox = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      _profileBox = await HiveInitializer.box<dynamic>(HiveBoxNames.profile);
      return await _migrateCredentials(_settingsBox!);
    } catch (e) {
      _logger.w('Failed to initialize settings repository', e);
      return Result.failure('Failed to initialize settings repository: $e');
    }
  }

  Future<Result<void>> _migrateCredentials(Box<dynamic> box) async {
    final stored=box.get(_settingsKey);
    final map=stored is Map ? Map<String,dynamic>.from(stored) : <String,dynamic>{};
    bool secret(dynamic key)=>key is String && (key=='apiKey'||key=='backupApiKey'||key.startsWith('apiKey_'));
    final names=box.keys.where(secret).toList();
    if(names.isEmpty && !map.keys.any(secret) && stored is! SettingsBox) return Result.success(null);
    final values={for(final key in names)key:box.get(key),...map,
      if(stored is SettingsBox)...{'apiKey':stored.apiKey,'backupApiKey':stored.backupApiKey}};
    String read(String name) => values[name] is String && (values[name] as String).isNotEmpty
      ? values[name] as String : box.get(name) as String? ?? '';
    final result=await _keys.migrateFromHive(read('apiKey'),read('backupApiKey'),
      services:{for(final name in values.keys.whereType<String>()) if(name.startsWith('apiKey_')) name.substring(7):read(name)});
    if(result.isFailure) return result;
    if(stored is SettingsBox) await box.put(_settingsKey,stored.toJson());
    if(map.keys.any(secret)) await box.put(_settingsKey,map..removeWhere((k,v)=>secret(k)));
    await box.deleteAll(names);
    await box.compact();
    return Result.success(null);
  }

  Future<Result<void>> saveApiKey({required String service,required String key}) async {
    final ready=_requireSettingsBox();
    if(ready.isFailure) return Result.failure(ready.error);
    return _keys.saveForService(service,key);
  }

  Future<Result<String?>> getApiKey({required String service}) async {
    final ready=_requireSettingsBox();
    if(ready.isFailure) return Result.failure(ready.error);
    return _keys.getForService(service);
  }

  Future<Result<void>> saveProvider(LlmProvider provider) async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      await box.put('llmProvider', provider.name);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save provider', e);
      return Result.failure('Failed to save provider: $e');
    }
  }

  Future<Result<LlmProvider>> getProvider() async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      final stored = box.get('llmProvider', defaultValue: 'openRouter') as String;
      final provider = LlmProvider.values.firstWhere(
        (p) => p.name == stored,
        orElse: () => LlmProvider.openRouter,
      );
      return Result.success(provider);
    } catch (e) {
      _logger.w('Failed to get provider', e);
      return Result.failure('Failed to get provider: $e');
    }
  }

  Future<Result<void>> saveProfileData(UserProfile profile) async {
    final boxResult = _requireProfileBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      await box.put(profile.id, profile);
      await box.put(_currentProfileKey, profile.id);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save profile', e);
      return Result.failure('Failed to save profile: $e');
    }
  }

  Future<Result<UserProfile?>> getProfileData() async {
    final boxResult = _requireProfileBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      final currentId = box.get(_currentProfileKey);
      if (currentId is String) {
        final profile = box.get(currentId);
        if (profile is UserProfile) return Result.success(profile);
      }

      if (box.keys.isEmpty) {
        return Result.success(UserProfile(
          id: 'default_profile',
          name: '',
          // Unset language: main.dart detects and persists the device locale.
          language: '',
        ));
      }

      for (final key in box.keys) {
        final value = box.get(key);
        if (value is UserProfile) {
          await box.put(_currentProfileKey, value.id);
          return Result.success(value);
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to get profile', e);
      return Result.failure('Failed to get profile: $e');
    }
  }

  Future<Result<SettingsBox>> getSettings() async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {

      final stored = box.get(_settingsKey);
      if (stored is Map) {
        return Result.success(SettingsBox.fromJson(stored.cast<String, dynamic>()));
      }

      final legacy = SettingsBox(
        apiBaseUrl: box.get('apiBaseUrl', defaultValue: ApiConfig.openRouterBaseUrlString),
        selectedModel: box.get('selectedModel', defaultValue: ''),
        themeMode: box.get('themeMode', defaultValue: 0),
        fontSize: box.get('fontSize', defaultValue: SettingsBox.defaultFontSize),
        totalSessionCount: box.get('totalSessionCount', defaultValue: 0),
        totalStudyTimeMs: box.get('totalStudyTimeMs', defaultValue: 0),
        totalQuestions: box.get('totalQuestions', defaultValue: 0),
        studyRemindersEnabled: box.get('studyRemindersEnabled', defaultValue: true),
        requestTimeoutSeconds: box.get('requestTimeoutSeconds', defaultValue: SettingsBox.defaultRequestTimeoutSeconds),
        sessionDurationMinutes: box.get('sessionDurationMinutes', defaultValue: SettingsBox.defaultSessionDurationMinutes),
        highContrastEnabled: box.get('highContrastEnabled', defaultValue: false),
        largeTouchTargets: box.get('largeTouchTargets', defaultValue: false),
        reduceMotion: box.get('reduceMotion', defaultValue: false),
        boldText: box.get('boldText', defaultValue: false),
        revisionRemindersEnabled: box.get('revisionRemindersEnabled', defaultValue: true),
        lessonNotificationsEnabled: box.get('lessonNotificationsEnabled', defaultValue: true),
        overworkAlertsEnabled: box.get('overworkAlertsEnabled', defaultValue: true),
        planAdjustmentNotificationsEnabled:
            box.get('planAdjustmentNotificationsEnabled', defaultValue: true),
        weeklyDigestEnabled: box.get('weeklyDigestEnabled', defaultValue: true),
        breakDurationSeconds: box.get('breakDurationSeconds', defaultValue: SettingsBox.defaultBreakDurationSeconds),
        dailyReminderHour: box.get('dailyReminderHour', defaultValue: SettingsBox.defaultDailyReminderHour),
        dailyReminderMinute: box.get('dailyReminderMinute', defaultValue: 0),
        firstFocusVisit: box.get('firstFocusVisit', defaultValue: true),
        dailyReminderEnabled: box.get('dailyReminderEnabled', defaultValue: false),
        ocrMode: OcrMode.fromString(box.get('ocrMode', defaultValue: SettingsBox.defaultOcrMode)?.toString()).name,
      );
      await box.put(_settingsKey, legacy.toJson());
      return Result.success(legacy);
    } catch (e) {
      _logger.w('Failed to get settings', e);
      return Result.failure('Failed to get settings: $e');
    }
  }

  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      final currentResult = await getSettings();
      if (currentResult.isFailure) return Result.failure(currentResult.error);

      // Capture the credentials currently in secure storage before any
      // write, so a later key-save failure can restore them (#2819).
      var previousApiKey = '';
      if (update.apiKey != null) {
        final previous = await _keys.getApiKey();
        if (previous.isFailure) {
          _logger.w('Failed to read previous API key', previous.error);
        }
        previousApiKey = previous.data ?? '';
      }
      var previousBackupApiKey = '';
      if (update.backupApiKey != null) {
        final previous = await _keys.getBackupApiKey();
        if (previous.isFailure) {
          _logger.w('Failed to read previous backup API key', previous.error);
        }
        previousBackupApiKey = previous.data ?? '';
      }
      var apiKeyWritten = false;
      var backupApiKeyWritten = false;
      Future<void> rollbackAfterKeyFailure() async {
        try {
          await box.put(_settingsKey, currentResult.data!.toJson());
        } catch (e) {
          _logger.w(
            'Failed to roll back settings box after key save failure',
            e,
          );
        }
        if (apiKeyWritten) {
          final restored = await _keys.saveApiKey(previousApiKey);
          if (restored.isFailure) {
            _logger.w(
              'Failed to roll back primary API key after key save failure',
              restored.error,
            );
          }
        }
        if (backupApiKeyWritten) {
          final restored =
              await _keys.saveBackupApiKey(previousBackupApiKey);
          if (restored.isFailure) {
            _logger.w(
              'Failed to roll back backup API key after key save failure',
              restored.error,
            );
          }
        }
      }

      final updated = currentResult.data!.copyWith(
        apiBaseUrl: update.apiBaseUrl,
        selectedModel: update.selectedModel,
        llmProviderName: update.llmProviderName,
        lastConnectionTestMs: update.lastConnectionTestMs,
        lastLlmError: update.lastLlmError,
        backupLlmProviderName: update.backupLlmProviderName,
        backupBaseUrl: update.backupBaseUrl,
        backupModel: update.backupModel,
        themeModeEnum: update.themeMode,
        fontSize: update.fontSize,
        studyRemindersEnabled: update.studyRemindersEnabled,
        requestTimeoutSeconds: update.requestTimeoutSeconds,
        sessionDurationMinutes: update.sessionDurationMinutes,
        highContrastEnabled: update.highContrastEnabled,
        largeTouchTargets: update.largeTouchTargets,
        reduceMotion: update.reduceMotion,
        boldText: update.boldText,
        revisionRemindersEnabled: update.revisionRemindersEnabled,
        lessonNotificationsEnabled: update.lessonNotificationsEnabled,
        overworkAlertsEnabled: update.overworkAlertsEnabled,
        planAdjustmentNotificationsEnabled: update.planAdjustmentNotificationsEnabled,
        weeklyDigestEnabled: update.weeklyDigestEnabled,
        breakDurationSeconds: update.breakDurationSeconds,
        dailyReminderHour: update.dailyReminderHour,
        dailyReminderMinute: update.dailyReminderMinute,
        firstFocusVisit: update.firstFocusVisit,
        dailyReminderEnabled: update.dailyReminderEnabled,
        ocrMode: update.ocrMode,
      );

      // Write the recoverable settings box first (#2819): if this put
      // throws, the outer catch reports failure with every credential
      // still untouched. Only then replace the secure-storage keys,
      // rolling the box and any already-written key back if a key
      // save fails.
      await box.put(_settingsKey, updated.toJson());

      if (update.apiKey != null) {
        final saved = await _keys.saveApiKey(update.apiKey!);
        if (saved.isFailure) {
          await rollbackAfterKeyFailure();
          return saved;
        }
        apiKeyWritten = true;
      }
      if (update.backupApiKey != null) {
        final saved = await _keys.saveBackupApiKey(update.backupApiKey!);
        if (saved.isFailure) {
          await rollbackAfterKeyFailure();
          return saved;
        }
        backupApiKeyWritten = true;
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to update settings', e);
      return Result.failure('Failed to update settings: $e');
    }
  }

  Future<Result<void>> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  }) async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      final currentResult = await getSettings();
      if (currentResult.isFailure) return Result.failure(currentResult.error);

      final updated = currentResult.data!.copyWith(
        totalSessionCount: sessionCount,
        totalStudyTimeMs: studyTimeMs,
        totalQuestions: questions,
      );
      await box.put(_settingsKey, updated.toJson());
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to update stats', e);
      return Result.failure('Failed to update stats: $e');
    }
  }

  Future<Result<void>> clearSettings() async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      // Snapshot the box first so a failed key clear can be rolled
      // back (#2819). Clear the box before deleting any credential:
      // if the box clear throws, the outer catch reports failure with
      // every API key still intact.
      final snapshot = Map<dynamic, dynamic>.from(box.toMap());
      await box.clear();
      final cleared = await _keys.clearAll();
      if (cleared.isFailure) {
        try {
          await box.clear();
          for (final entry in snapshot.entries) {
            await box.put(entry.key, entry.value);
          }
        } catch (e) {
          _logger.w(
            'Failed to roll back settings box after key clear failure',
            e,
          );
        }
        return cleared;
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to clear settings', e);
      return Result.failure('Failed to clear settings: $e');
    }
  }

  Future<Result<void>> clearProfile() async {
    final boxResult = _requireProfileBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      await box.clear();
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to clear profile', e);
      return Result.failure('Failed to clear profile: $e');
    }
  }

  @override
  String toString() {
    return 'SettingsRepository()';
  }
}
