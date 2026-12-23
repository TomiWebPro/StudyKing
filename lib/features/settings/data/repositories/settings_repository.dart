import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/serialized_write_queue.dart';
import 'package:studyking/core/utils/logger.dart';
import '../../../../core/constants/app_api_config.dart';
import '../../../../core/constants/app_runtime_config.dart';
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

  // Serializes profile record + active-pointer saves so two concurrent
  // saves cannot interleave their writes (record, record, pointer, pointer).
  // Static so all repository instances in the isolate share one queue, like
  // [_settingsWriteQueue] (#2611) - the guarantee must hold across instances.
  static final SerializedWriteQueue _profileSaveQueue = SerializedWriteQueue();
  static const String _currentProfileKey = 'current_profile';
  static const String _settingsKey = 'settings';

  /// Serializes every write to the settings box (the settings map and the
  /// auxiliary top-level keys) so overlapping read-modify-write calls cannot
  /// discard each other's fields (#2611). Static so all repository instances
  /// in the isolate share one queue.
  static final SerializedWriteQueue _settingsWriteQueue = SerializedWriteQueue();
  static const String _settingsQueueKey = 'settings_box';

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
      final migrated = await _migrateCredentials(_settingsBox!);
      if (migrated.isFailure) return migrated;
      return await _dropLegacyProviderKey(_settingsBox!);
    } catch (e) {
      _logger.w('Failed to initialize settings repository', e);
      return Result.failure('Failed to initialize settings repository: $e');
    }
  }

  /// Raw settings-box SR values written by builds that predate the SR
  /// fields of the settings record (#2773). Empty when none are present.
  Map<String, dynamic> _readLegacySrSettings(Box<dynamic> box) {
    final values = <String, dynamic>{};
    for (final key in _legacySrKeys) {
      final value = box.get(key);
      if (value != null) values[key] = value;
    }
    return values;
  }

  /// Removes the pre-record raw SR keys once they are part of the settings
  /// record, so the record stays the single source of truth (#2773).
  Future<void> _deleteLegacySrSettings(Box<dynamic> box) async {
    for (final key in _legacySrKeys) {
      if (box.containsKey(key)) await box.delete(key);
    }
  }

  static const List<String> _legacySrKeys = [
    SrConfig.keyMinIntervalDays,
    SrConfig.keyMaxIntervalDays,
    SrConfig.keyDailyReviewLimit,
    SrConfig.keyMinEaseFactor,
  ];

  /// Removes the legacy `llmProvider` key once the settings record exists.
  ///
  /// Older builds kept the LLM provider under a separate Hive key and every
  /// reader picked its own fallback order (#977). The settings record is now
  /// the single source of truth: when it is present the legacy key is stale
  /// and deleted; when it is absent [getSettings] materializes the record
  /// from the legacy keys (including the provider) and deletes the key then.
  Future<Result<void>> _dropLegacyProviderKey(Box<dynamic> box) async {
    try {
      if (box.get(_settingsKey) != null && box.containsKey('llmProvider')) {
        await box.delete('llmProvider');
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to remove the legacy LLM provider key', e);
      return Result.failure('Failed to remove the legacy LLM provider key: $e');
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

  // API keys live in secure storage, never in the settings box: these must
  // keep working when the settings box failed to open (#2082).
  Future<Result<void>> saveApiKey({required String service,required String key}) async {
    return _keys.saveForService(service,key);
  }

  Future<Result<String?>> getApiKey({required String service}) async {
    return _keys.getForService(service);
  }

  /// Reads a value stored outside the settings map (daily cap, SR config,
  /// backup metadata). Returns [defaultValue] when the box is unavailable or
  /// the stored value does not match [T].
  Result<T> readAuxiliaryValue<T>(String key, {required T defaultValue}) {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) {
      return Result.failure(boxResult.error);
    }
    try {
      final stored = boxResult.data!.get(key, defaultValue: defaultValue);
      return Result.success(stored is T ? stored : defaultValue);
    } catch (e) {
      _logger.w('Failed to read auxiliary settings value "$key"', e);
      return Result.failure('Failed to read auxiliary settings value: $e');
    }
  }

  /// Writes a value stored outside the settings map (daily cap, SR config,
  /// backup metadata) through the same serialized write path as the map.
  Future<Result<void>> saveAuxiliaryValue(String key, dynamic value) {
    return _settingsWriteQueue.run(_settingsQueueKey, () async {
      final boxResult = _requireSettingsBox();
      if (boxResult.isFailure) return Result.failure(boxResult.error);
      try {
        await boxResult.data!.put(key, value);
        return Result.success(null);
      } catch (e) {
        _logger.w('Failed to save auxiliary settings value "$key"', e);
        return Result.failure('Failed to save auxiliary settings value: $e');
      }
    });
  }

  Future<Result<void>> saveProvider(LlmProvider provider) async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data;
    if (box == null) {
      _logger.w('Settings box unavailable (null payload)');
      return Result.failure('Settings box unavailable');
    }
    // Read and write under the queue the other settings writes use, or a
    // concurrent update is lost (#568).
    return _settingsWriteQueue.run(_settingsQueueKey, () async {
      try {
        // The settings record is the single source of truth: startup and
        // getProvider() both read llmProviderName from it (#977).
        final currentResult = await getSettings();
        if (currentResult.isFailure) {
          return Result.failure(currentResult.error);
        }
        await box.put(
          _settingsKey,
          currentResult.data!.copyWith(llmProviderName: provider.name).toJson(),
        );
        return Result.success(null);
      } catch (e) {
        _logger.w('Failed to save provider', e);
        return Result.failure('Failed to save provider: $e');
      }
    });
  }

  Future<Result<LlmProvider>> getProvider() async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    // Defensive only: _requireSettingsBox() succeeds only with an open box,
    // so the null payload cannot be produced by the current helper.
    final box = boxResult.data;
    if (box == null) {
      _logger.w('Settings box unavailable (null payload)');
      return Result.failure('Settings box unavailable');
    }
    try {
      final settingsResult = await getSettings();
      if (settingsResult.isFailure) return Result.failure(settingsResult.error);
      final provider =
          LlmProvider.tryParse(settingsResult.data!.llmProviderName);
      if (provider == null) {
        // Fail closed: an unknown stored name must not silently select the
        // paid default (#977).
        return Result.failure(
          'Unknown stored LLM provider: '
          '${settingsResult.data!.llmProviderName}',
        );
      }
      return Result.success(provider);
    } catch (e) {
      _logger.w('Failed to get provider', e);
      return Result.failure('Failed to get provider: $e');
    }
  }

  Future<Result<void>> saveProfileData(UserProfile profile) {
    final boxResult = _requireProfileBox();
    if (boxResult.isFailure) {
      return Future.value(Result.failure(boxResult.error));
    }
    final box = boxResult.data;
    if (box == null) {
      _logger.w('Settings box unavailable (null payload)');
      return Future.value(Result.failure('Settings box unavailable'));
    }
    // Serialized: the record + pointer pair commits atomically relative to
    // other saves, with a compensating rollback if the pointer write fails.
    return _profileSaveQueue.run(_currentProfileKey, () async {
      try {
        final existed = box.containsKey(profile.id);
        final previousProfile = existed ? box.get(profile.id) : null;
        await box.put(profile.id, profile);
        try {
          await box.put(_currentProfileKey, profile.id);
        } catch (e, stackTrace) {
          // Roll back the record so no orphan remains behind a stale pointer.
          try {
            if (previousProfile != null) {
              await box.put(profile.id, previousProfile);
            } else {
              await box.delete(profile.id);
            }
          } catch (compensationError, compensationStack) {
            _logger.w(
              'Failed to roll back profile record after pointer write failure',
              compensationError,
              compensationStack,
            );
          }
          _logger.w('Failed to save profile', e, stackTrace);
          return Result.failure('Failed to save profile: $e');
        }
        return Result.success(null);
      } catch (e, stackTrace) {
        _logger.w('Failed to save profile', e, stackTrace);
        return Result.failure('Failed to save profile: $e');
      }
    });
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

      // Read-only fallback: never persist the adopted pointer here. Reads
      // must not change identity state; saveProfileData owns the pointer.
      for (final key in box.keys) {
        final value = box.get(key);
        if (value is UserProfile) {
          _logger.w(
            'Current profile pointer is missing or dangling; returning '
            'stored profile ${value.id} without persisting the pointer',
          );
          return Result.success(value);
        }
      }
      if (box.keys.every((key) => key == _currentProfileKey)) {
        return Result.success(null);
      }
      // Records exist but none is a profile: reporting "no profile" would
      // start the app as a fresh install and orphan them (#653).
      _logger.w('Profile box holds no readable profile');
      return Result.failure('Profile data unreadable');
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
        final json = stored.cast<String, dynamic>();
        final legacySr = _readLegacySrSettings(box);
        if (legacySr.isEmpty) {
          return Result.success(SettingsBox.fromJson(json));
        }
        // Fold raw-box SR values written by older builds into the record,
        // then drop them so the record stays the single source (#2773).
        final merged = {...json};
        for (final entry in legacySr.entries) {
          merged.putIfAbsent(entry.key, () => entry.value);
        }
        final settings = SettingsBox.fromJson(merged);
        await box.put(_settingsKey, settings.toJson());
        await _deleteLegacySrSettings(box);
        return Result.success(settings);
      }

      final legacy = SettingsBox(
        apiBaseUrl: box.get('apiBaseUrl', defaultValue: ApiConfig.openRouterBaseUrlString),
        selectedModel: box.get('selectedModel', defaultValue: ''),
        themeMode: box.get('themeMode', defaultValue: 0),
        fontSize: ((box.get('fontSize', defaultValue: SettingsBox.defaultFontSize) as num?)
                ?.toDouble() ??
            SettingsBox.defaultFontSize)
            .clamp(UiConfig.minFontSize, UiConfig.maxFontSize)
            .toDouble(),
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
        weakTopicsEnabled: box.get('weakTopicsEnabled', defaultValue: true),
        experimentalModeEnabled:
            box.get('experimentalModeEnabled', defaultValue: false),
        uiStyle: AppUiStyle.fromStorage(box.get('uiStyle')).storageKey,
        breakDurationSeconds: box.get('breakDurationSeconds', defaultValue: SettingsBox.defaultBreakDurationSeconds),
        dailyReminderHour: box.get('dailyReminderHour', defaultValue: SettingsBox.defaultDailyReminderHour),
        dailyReminderMinute: box.get('dailyReminderMinute', defaultValue: 0),
        firstFocusVisit: box.get('firstFocusVisit', defaultValue: true),
        dailyReminderEnabled: box.get('dailyReminderEnabled', defaultValue: false),
        // Older builds saved the provider only under 'llmProvider';
        // migrate it into the settings record startup reads, then drop the
        // legacy key so the record stays the single source (#977).
        llmProviderName: box.get('llmProviderName', defaultValue: box.get('llmProvider', defaultValue: 'openRouter')).toString(),
        ocrMode: OcrMode.fromString(box.get('ocrMode', defaultValue: SettingsBox.defaultOcrMode)?.toString()).name,
        srMinIntervalDays: (box.get(SrConfig.keyMinIntervalDays) as num?)?.toInt() ??
            SrConfig.defaultMinIntervalDays,
        srMaxIntervalDays: (box.get(SrConfig.keyMaxIntervalDays) as num?)?.toInt() ??
            SrConfig.defaultMaxIntervalDays,
        srDailyReviewLimit: (box.get(SrConfig.keyDailyReviewLimit) as num?)?.toInt() ??
            SrConfig.defaultDailyReviewLimit,
        srMinEaseFactor: (box.get(SrConfig.keyMinEaseFactor) as num?)?.toDouble() ??
            SrConfig.defaultMinEaseFactor,
      );
      await box.put(_settingsKey, legacy.toJson());
      await box.delete('llmProvider');
      await _deleteLegacySrSettings(box);
      return Result.success(legacy);
    } catch (e) {
      _logger.w('Failed to get settings', e);
      return Result.failure('Failed to get settings: $e');
    }
  }

  Future<Result<void>> updateSettings(SettingsUpdate update) {
    // Re-read inside the critical section: read-modify-write of the whole
    // settings map must not interleave with another writer (#2611).
    return _settingsWriteQueue.run(_settingsQueueKey, () async {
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
          weakTopicsEnabled: update.weakTopicsEnabled,
          srMinIntervalDays: update.srMinIntervalDays,
          srMaxIntervalDays: update.srMaxIntervalDays,
          srDailyReviewLimit: update.srDailyReviewLimit,
          srMinEaseFactor: update.srMinEaseFactor,
          experimentalModeEnabled: update.experimentalModeEnabled,
          uiStyle: update.uiStyle?.storageKey,
        );

      // The settings record and the API keys live in two stores; apply them
      // as one transaction so a failed half is never left behind (#1489,
      // #2819, architect marker persistence-atomicity). Serialized by the
      // settings write queue above (#2611).
      return await _twoStoreTransaction(
        box: box,
        touchesApiKey: update.apiKey != null,
        touchesBackupApiKey: update.backupApiKey != null,
        apply: () async {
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
        },
      );
      } catch (e) {
        _logger.w('Failed to update settings', e);
        return Result.failure('Failed to update settings: $e');
      }
    });
  }

  /// Applies [apply] as one transaction across the settings box and the
  /// secure-storage credentials (architect marker persistence-atomicity).
  ///
  /// Both stores are snapshotted before [apply] runs. A snapshot read that
  /// fails aborts the transaction before any write: a credential that could
  /// not be read is never restored to a guessed default. When [apply] fails
  /// or throws, the snapshots are restored in reverse write order -
  /// credentials first, then the settings box - and the original failure is
  /// returned so callers keep its cause.
  Future<Result<void>> _twoStoreTransaction({
    required Box<dynamic> box,
    required Future<Result<void>> Function() apply,
    bool touchesApiKey = false,
    bool touchesBackupApiKey = false,
  }) async {
    final boxSnapshot = Map<dynamic, dynamic>.from(box.toMap());
    String? previousApiKey;
    String? previousBackupApiKey;
    if (touchesApiKey) {
      final read = await _keys.getApiKey();
      if (read.isFailure) {
        _logger.w(
          'Aborted settings transaction: previous API key unreadable',
          read.error,
        );
        return Result.failure(
            read.error ?? 'Failed to read the previous API key');
      }
      previousApiKey = read.data;
    }
    if (touchesBackupApiKey) {
      final read = await _keys.getBackupApiKey();
      if (read.isFailure) {
        _logger.w(
          'Aborted settings transaction: previous backup API key unreadable',
          read.error,
        );
        return Result.failure(
            read.error ?? 'Failed to read the previous backup API key');
      }
      previousBackupApiKey = read.data;
    }

    Result<void> applied;
    try {
      applied = await apply();
    } catch (e) {
      _logger.w('Settings transaction failed', e);
      applied = Result.failure('Settings transaction failed: $e');
    }
    if (applied.isSuccess) return applied;

    // Reverse write order: restore the credentials first, then the box.
    if (previousBackupApiKey != null) {
      final restored = await _keys.saveBackupApiKey(previousBackupApiKey);
      if (restored.isFailure) {
        _logger.w(
            'Failed to restore the previous backup API key', restored.error);
      }
    }
    if (previousApiKey != null) {
      final restored = await _keys.saveApiKey(previousApiKey);
      if (restored.isFailure) {
        _logger.w('Failed to restore the previous API key', restored.error);
      }
    }
    try {
      // Put the snapshot back before deleting anything: a failing restore
      // must not destroy rows that are still intact.
      for (final entry in boxSnapshot.entries) {
        await box.put(entry.key, entry.value);
      }
      final current = box.toMap();
      for (final key in current.keys) {
        if (!boxSnapshot.containsKey(key)) {
          await box.delete(key);
        }
      }
    } catch (e) {
      _logger.w('Failed to roll back the settings box', e);
    }
    return applied;
  }

  Future<Result<void>> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  }) {
    // Same critical section as updateSettings: stats and settings share the
    // one settings map, so one must never overwrite the other (#2611).
    return _settingsWriteQueue.run(_settingsQueueKey, () async {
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
    });
  }

  Future<Result<void>> clearSettings() {
    return _settingsWriteQueue.run(_settingsQueueKey, () async {
      final boxResult = _requireSettingsBox();
      if (boxResult.isFailure) return Result.failure(boxResult.error);
      final box = boxResult.data!;
      try {
        return await _twoStoreTransaction(
          box: box,
          touchesApiKey: true,
          touchesBackupApiKey: true,
          apply: () async {
            // Clear the box before the credentials: if the box clear throws,
            // every key is still intact. The transaction restores both stores
            // when the credential clear fails.
            await box.clear();
            return await _keys.clearAll();
          },
        );
      } catch (e) {
        _logger.w('Failed to clear settings', e);
        return Result.failure('Failed to clear settings: $e');
      }
    });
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
