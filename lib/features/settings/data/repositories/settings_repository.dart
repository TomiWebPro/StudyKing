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
  static const String _currentProfileKey = 'current_profile';
  static const String _settingsKey = 'settings';

  static bool _isSecretKey(dynamic key) =>
      key is String &&
      (key == 'apiKey' || key == 'backupApiKey' || key.startsWith('apiKey_'));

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
      final migrated = await _migrateCredentials(_settingsBox!);
      if (migrated.isFailure) {
        _logger.w(
          'Credential migration failed at startup: ${migrated.error}. '
          'Legacy secrets stay in the settings box and are retried on the '
          'next settings write.',
        );
      }
      return migrated;
    } catch (e) {
      _logger.w('Failed to initialize settings repository', e);
      return Result.failure('Failed to initialize settings repository: $e');
    }
  }

  Future<Result<void>> _migrateCredentials(Box<dynamic> box) async {
    final stored=box.get(_settingsKey);
    final map=stored is Map ? Map<String,dynamic>.from(stored) : <String,dynamic>{};
    final names=box.keys.where(_isSecretKey).toList();
    if(names.isEmpty && !map.keys.any(_isSecretKey) && stored is! SettingsBox) return Result.success(null);
    final values={for(final key in names)key:box.get(key),...map,
      if(stored is SettingsBox)...{'apiKey':stored.apiKey,'backupApiKey':stored.backupApiKey}};
    String read(String name) => values[name] is String && (values[name] as String).isNotEmpty
      ? values[name] as String : box.get(name) as String? ?? '';
    final result=await _keys.migrateFromHive(read('apiKey'),read('backupApiKey'),
      services:{for(final name in values.keys.whereType<String>()) if(name.startsWith('apiKey_')) name.substring(7):read(name)});
    if(result.isFailure) return result;
    if(stored is SettingsBox) await box.put(_settingsKey,stored.toJson());
    if(map.keys.any(_isSecretKey)) await box.put(_settingsKey,map..removeWhere((k,v)=>_isSecretKey(k)));
    await box.deleteAll(names);
    await box.compact();
    return Result.success(null);
  }

  /// Persists [settings] by merging it over the stored record instead of
  /// replacing it. Raw entries the [SettingsBox] model does not own (legacy
  /// `apiKey`/`apiKey_*` left behind by a failed secure-storage migration,
  /// `prepBudgetCaps`, ...) must survive an unrelated settings write (#1839).
  Future<void> _writeSettings(Box<dynamic> box, SettingsBox settings) async {
    final stored = box.get(_settingsKey);
    final merged = <String, dynamic>{
      if (stored is Map) ...Map<String, dynamic>.from(stored),
      if (stored is SettingsBox) ...{
        ...stored.toJson(),
        if (stored.apiKey.isNotEmpty) 'apiKey': stored.apiKey,
        if (stored.backupApiKey.isNotEmpty) 'backupApiKey': stored.backupApiKey,
      },
      ...settings.toJson(),
    };
    await box.put(_settingsKey, merged);
  }

  /// Retries a credential migration that failed earlier (e.g. a locked
  /// Keystore) before a settings write. The failure is logged, not fatal:
  /// the write that follows merges instead of replacing, so the un-migrated
  /// secret is never destroyed by a retry that cannot complete (#1839).
  Future<void> _retryCredentialMigration(Box<dynamic> box) async {
    final stored = box.get(_settingsKey);
    final pending = box.keys.any(_isSecretKey) ||
        (stored is Map && stored.keys.any(_isSecretKey)) ||
        (stored is SettingsBox &&
            (stored.apiKey.isNotEmpty || stored.backupApiKey.isNotEmpty));
    if (!pending) return;
    final retried = await _migrateCredentials(box);
    if (retried.isFailure) {
      _logger.w(
        'Credential migration still failing; keeping legacy secret entries '
        'in the settings box: ${retried.error}',
      );
    }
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
      await _writeSettings(box, legacy);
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

      await _retryCredentialMigration(box);

      if(update.apiKey!=null){
        final saved=await _keys.saveApiKey(update.apiKey!);
        if(saved.isFailure) return saved;
      }
      if(update.backupApiKey!=null){
        final saved=await _keys.saveBackupApiKey(update.backupApiKey!);
        if(saved.isFailure) return saved;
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

      await _writeSettings(box, updated);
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

      await _retryCredentialMigration(box);

      final updated = currentResult.data!.copyWith(
        totalSessionCount: sessionCount,
        totalStudyTimeMs: studyTimeMs,
        totalQuestions: questions,
      );
      await _writeSettings(box, updated);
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
