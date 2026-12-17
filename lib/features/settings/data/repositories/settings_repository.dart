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
  SettingsRepository({
    SecureApiKeyService? keys,
    Box<dynamic>? settingsBox,
    Box<dynamic>? profileBox,
  })  : _keys = keys ?? SecureApiKeyService(),
        _settingsBox = settingsBox,
        _profileBox = profileBox;

  Box<dynamic>? _settingsBox;
  Box<dynamic>? _profileBox;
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

  /// A stored [SettingsBox] object means the credential migration has not
  /// completed yet (e.g. secure storage was unavailable at init). Rewriting
  /// the settings map would silently drop the API keys embedded in it, so
  /// writers must refuse until `init()` has migrated it (#556).
  Result<void> _guardUnmigratedLegacyRecord(Box<dynamic> box) {
    if (box.get(_settingsKey) is SettingsBox) {
      _logger.w('Settings are pending legacy credential migration; refusing to overwrite');
      return Result.failure('Settings are pending legacy credential migration');
    }
    return Result.success(null);
  }

  /// Opens the settings and profile boxes (unless they were injected, e.g. by
  /// a test) and migrates legacy credentials out of the settings box.
  Future<Result<void>> init() async {
    try {
      _settingsBox ??= await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      _profileBox ??= await HiveInitializer.box<dynamic>(HiveBoxNames.profile);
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
      if (stored is SettingsBox) {
        // A failed credential migration leaves the legacy object in the box
        // (#556): return its persisted values without rebuilding defaults
        // over it. The next init() retries the migration into secure storage.
        return Result.success(SettingsBox.fromJson(stored.toJson()));
      }
      if (stored != null) {
        _logger.w('Unrecognized stored settings type ${stored.runtimeType}');
        return Result.failure(
          'Unrecognized stored settings type: ${stored.runtimeType}',
        );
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

      final guard = _guardUnmigratedLegacyRecord(box);
      if (guard.isFailure) return guard;
      // Persist the settings map first: a failed write must not leave new
      // credentials in secure storage while the UI keeps the old state (#790).
      await box.put(_settingsKey, updated.toJson());
      if (update.apiKey != null) {
        final saved = await _keys.saveApiKey(update.apiKey!);
        if (saved.isFailure) return saved;
      }
      if (update.backupApiKey != null) {
        final saved = await _keys.saveBackupApiKey(update.backupApiKey!);
        if (saved.isFailure) return saved;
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
      final guard = _guardUnmigratedLegacyRecord(box);
      if (guard.isFailure) return guard;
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
      // Clear the stored settings first: if this write fails, the credentials
      // they point at are still intact (#790).
      await box.clear();
      final cleared = await _keys.clearAll();
      if (cleared.isFailure) return cleared;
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
