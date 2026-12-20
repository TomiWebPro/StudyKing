import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import '../../../../core/constants/app_api_config.dart';
import '../../../../core/constants/spaced_repetition_config.dart';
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
  static const String _currentProfileKey = 'current_profile';
  static const String _settingsKey = 'settings';

  /// Replaces the Hive boxes used by this repository.
  ///
  /// Only for tests that need a box which fails mid-write (to verify the
  /// [updateSettings] rollback, #1489); production boxes come from [init].
  @visibleForTesting
  void attachBoxes({Box<dynamic>? settings, Box<dynamic>? profile}) {
    if (settings != null) _settingsBox = settings;
    if (profile != null) _profileBox = profile;
  }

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

  /// Adopts values that older builds stored under untyped raw box keys into
  /// the typed settings record, so a configured SR bound, daily cap or
  /// auto-backup interval is not silently reset by the typed channel.
  /// One-time and value-preserving: a typed key that is already present wins.
  Future<void> _adoptLegacyRawKeys(Box<dynamic> box, Map<String, dynamic> map) async {
    const legacyKeys = <String, String>{
      'srMinIntervalDays': 'srMinIntervalDays',
      'srMaxIntervalDays': 'srMaxIntervalDays',
      'srDailyReviewLimit': 'srDailyReviewLimit',
      'dailyCapMinutes': 'dailyCapMinutes',
      'autoBackupIntervalDays': 'autoBackupIntervalDays',
    };
    var migrated = false;
    legacyKeys.forEach((rawKey, typedKey) {
      if (map.containsKey(typedKey)) return;
      final value = box.get(rawKey);
      if (value is num) {
        map[typedKey] = value.toInt();
        migrated = true;
      }
    });
    if (!migrated) return;
    try {
      await box.put(_settingsKey, map);
    } catch (e) {
      // The migrated values are still returned in-memory; the next read
      // retries the persist.
      _logger.w('Failed to persist migrated raw settings keys', e);
    }
  }

  // API keys live in secure storage, never in the settings box: these must
  // keep working when the settings box failed to open (#2082).
  Future<Result<void>> saveApiKey({required String service,required String key}) async {
    return _keys.saveForService(service,key);
  }

  Future<Result<String?>> getApiKey({required String service}) async {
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
        final map = stored.cast<String, dynamic>();
        await _adoptLegacyRawKeys(box, map);
        return Result.success(SettingsBox.fromJson(map));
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
        // Legacy raw keys for the SR/focus configuration, adopted into the
        // typed record so a pre-typed-box install keeps its values.
        srMinIntervalDays: (box.get('srMinIntervalDays') as num?)?.toInt() ??
            SrConfig.defaultMinIntervalDays,
        srMaxIntervalDays: (box.get('srMaxIntervalDays') as num?)?.toInt() ??
            SrConfig.defaultMaxIntervalDays,
        srDailyReviewLimit: (box.get('srDailyReviewLimit') as num?)?.toInt() ??
            SrConfig.defaultDailyReviewLimit,
        dailyCapMinutes: (box.get('dailyCapMinutes') as num?)?.toInt() ?? 0,
        autoBackupIntervalDays:
            (box.get('autoBackupIntervalDays') as num?)?.toInt() ?? 0,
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

      // One mapping for persistence and controller state (#2679).
      final updated = update.applyTo(currentResult.data!);

      // Write the settings record first and the API keys afterwards (#1489):
      // a failing box write must not leave the old settings paired with a new
      // key. The previous values are snapshotted so a failing key write can
      // put both sides back.
      final previousSettings = box.get(_settingsKey);
      final previousApiKey =
          update.apiKey != null ? await _keys.getApiKey() : null;
      final previousBackupApiKey =
          update.backupApiKey != null ? await _keys.getBackupApiKey() : null;

      await box.put(_settingsKey, updated.toJson());

      if (update.apiKey != null) {
        final saved = await _keys.saveApiKey(update.apiKey!);
        if (saved.isFailure) {
          await _rollbackUpdate(
            box,
            previousSettings: previousSettings,
            previousApiKey: previousApiKey,
            previousBackupApiKey: previousBackupApiKey,
          );
          return saved;
        }
      }
      if (update.backupApiKey != null) {
        final saved = await _keys.saveBackupApiKey(update.backupApiKey!);
        if (saved.isFailure) {
          await _rollbackUpdate(
            box,
            previousSettings: previousSettings,
            previousApiKey: previousApiKey,
            previousBackupApiKey: previousBackupApiKey,
          );
          return saved;
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to update settings', e);
      return Result.failure('Failed to update settings: $e');
    }
  }

  /// Best-effort rollback of a partially applied [updateSettings]: restores
  /// the settings record and any API key a failed key write had already
  /// changed. Each step is logged independently; the caller still receives
  /// the original failure.
  Future<void> _rollbackUpdate(
    Box<dynamic> box, {
    dynamic previousSettings,
    Result<String>? previousApiKey,
    Result<String>? previousBackupApiKey,
  }) async {
    try {
      if (previousSettings == null) {
        await box.delete(_settingsKey);
      } else {
        await box.put(_settingsKey, previousSettings);
      }
    } catch (e) {
      _logger.w('Failed to roll back settings after a key write failure', e);
    }
    final apiKey = previousApiKey;
    if (apiKey != null && apiKey.isSuccess) {
      final restored = await _keys.saveApiKey(apiKey.data!);
      if (restored.isFailure) {
        _logger.w('Failed to restore the previous API key', restored.error);
      }
    }
    final backupApiKey = previousBackupApiKey;
    if (backupApiKey != null && backupApiKey.isSuccess) {
      final restored = await _keys.saveBackupApiKey(backupApiKey.data!);
      if (restored.isFailure) {
        _logger.w(
          'Failed to restore the previous backup API key',
          restored.error,
        );
      }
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
      final cleared=await _keys.clearAll();
      if(cleared.isFailure) return cleared;
      await box.clear();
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
