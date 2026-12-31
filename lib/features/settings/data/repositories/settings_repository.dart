import 'package:studyking/core/data/atomic_box_batch.dart';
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
import '../../services/auto_backup_settings.dart';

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

  static bool _isSecretKey(dynamic key) =>
      SecureApiKeyService.isLegacySecretKey(key);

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

  /// Reads a stored value as [T], keeping absent and corrupt apart.
  ///
  /// An absent value (`null`) returns [fallback]. A value of another type is
  /// logged under [key] and returned as a failure instead of being coerced: a
  /// corrupt provider or secret must be surfaced, never silently replaced by
  /// a default (#1162).
  Result<T> _readSetting<T>(String key, Object? raw, {required T fallback}) {
    if (raw == null) return Result.success(fallback);
    if (raw is T) return Result.success(raw as T);
    final message = 'Corrupt setting "$key": expected $T, got ${raw.runtimeType}';
    _logger.w(message);
    return Result.failure(message);
  }

  /// A stored [SettingsBox] object means the credential migration has not
  /// completed yet (e.g. secure storage was unavailable at init). Rewriting
  /// the settings map would silently drop the API keys embedded in it, so
  /// writers must refuse until the migration has run (#556). Writers call
  /// [_retryCredentialMigration] first; the guard only fires when that
  /// retry still could not convert the record (master's #1839 merge path
  /// for raw-map records is unaffected).
  Result<void> _guardUnmigratedLegacyRecord(Box<dynamic> box) {
    if (box.get(_settingsKey) is SettingsBox) {
      _logger.w(
        'Settings are pending legacy credential migration; refusing to '
        'overwrite',
      );
      return Result.failure('Settings are pending legacy credential migration');
    }
    return Result.success(null);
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
        return migrated;
      }
      return await _dropLegacyProviderKey(_settingsBox!);
    } catch (e) {
      _logger.w('Failed to initialize settings repository', e);
      return Result.failure('Failed to initialize settings repository: $e');
    }
  }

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
    var map=<String,dynamic>{};
    if(stored is Map){
      try {
        map=Map<String,dynamic>.from(stored);
      } catch (e) {
        _logger.w('Settings record has non-String keys; treating it as empty', e);
        map=<String,dynamic>{};
      }
    }
    final names=box.keys.where(_isSecretKey).toList();
    if(names.isEmpty && !map.keys.any(_isSecretKey) && stored is! SettingsBox) return Result.success(null);
    final values={for(final key in names)key:box.get(key),...map,
      if(stored is SettingsBox)...{'apiKey':stored.apiKey,'backupApiKey':stored.backupApiKey}};
    // Merge precedence stays settings map / SettingsBox over top-level keys. A
    // corrupt value is logged and read as empty (skipped), never coerced.
    final reads=<String,Result<String>>{
      for(final name in values.keys.whereType<String>())
        name:_readSetting<String>(name,values[name],fallback:''),
    };
    // Per-key corrupt values are skipped (logged by _readSetting) and
    // migrate as empty, while the remaining keys still migrate (#1162);
    // the isFailure branch names that deliberate fallback explicitly.
    String read(String name){
      final value=reads[name];
      if(value==null) return '';
      if(value.isFailure){ _logger.w('Skipping corrupt setting "$name" during credential migration: ${value.error}'); return ''; }
      return value.data ?? '';
    }
    final result=await _keys.migrateFromHive(read('apiKey'),read('backupApiKey'),
      services:{for(final name in reads.keys) if(name.startsWith('apiKey_')) name.substring(7):read(name)});
    if(result.isFailure) return result;
    if(!_keys.isDurable){
      // The Hive entries are the only copy that survives a reload: keep them.
      // A SettingsBox object still becomes a map so writes are not refused.
      if(stored is SettingsBox){
        await box.put(_settingsKey,{...stored.toJson(),
          if(stored.apiKey.isNotEmpty)'apiKey':stored.apiKey,
          if(stored.backupApiKey.isNotEmpty)'backupApiKey':stored.backupApiKey});
      }
      return Result.success(null);
    }
    // Secure storage now holds every secret, so the plaintext Hive copies are
    // removed as one atomic batch (#331): a failing write must not leave the
    // settings record half-rewritten. Master's #1162 filtering is preserved:
    // corrupt secret entries stay in the record, and only a top-level secret
    // whose own value was the migrated one is removed.
    final sanitizedMap=map.keys.any(_isSecretKey)
      ? (Map<String,dynamic>.from(map)..removeWhere((key,_)=>_isSecretKey(key)&&reads[key]?.isSuccess==true)) : null;
    final removableNames=names.where((name)=>reads[name]?.isSuccess==true && values[name]==box.get(name)).toList();
    final target=BoxAtomicTarget(box);
    final cleanup = <AtomicBoxStep>[
      if(stored is SettingsBox)
        AtomicBoxStep(HiveBoxNames.settings,target,()=>box.put(_settingsKey,stored.toJson())),
      if(sanitizedMap!=null)
        AtomicBoxStep(HiveBoxNames.settings,target,()=>box.put(_settingsKey,sanitizedMap)),
      if(removableNames.isNotEmpty)
        AtomicBoxStep(HiveBoxNames.settings,target,()=>box.deleteAll(removableNames)),
    ];
    final failure = await runAtomicBoxBatch(cleanup);
    if(failure!=null){
      // The rollback restored the pre-state, which may still hold plaintext
      // secrets (embedded in the record and/or top-level). The secure write
      // succeeded, so retry the whole cleanup together; a second failure is
      // logged without masking the original one.
      final retry = await runAtomicBoxBatch(cleanup);
      if (retry != null) {
        _logger.w('Could not remove plaintext credentials after a failed migration batch', retry.error);
      }
      _logger.w('Failed to migrate credentials atomically', failure.error);
      return Result.failure(failure.message);
    }
    await box.compact();
    return Result.success(null);
  }

  /// Persists [settings] by merging it over the stored record instead of
  /// replacing it. Raw entries the [SettingsBox] model does not own (legacy
  /// `apiKey`/`apiKey_*` left behind by a failed secure-storage migration,
  /// `prepBudgetCaps`, ...) must survive an unrelated settings write (#1839).
  Future<void> _writeSettings(Box<dynamic> box, SettingsBox settings) async {
    final stored = box.get(_settingsKey);
    var existing = <String, dynamic>{};
    if (stored is Map) {
      try {
        existing = Map<String, dynamic>.from(stored);
      } catch (e) {
        _logger.w('Settings record has non-String keys; not merging it', e);
      }
    }
    final merged = <String, dynamic>{
      ...existing,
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
        stored is SettingsBox;
    if (!pending) return;
    final retried = await _migrateCredentials(box);
    if (retried.isFailure) {
      _logger.w(
        'Credential migration still failing; keeping legacy secret entries '
        'in the settings box: ${retried.error}',
      );
    }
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
      'srMinEaseFactor': 'srMinEaseFactor',
      'dailyCapMinutes': 'dailyCapMinutes',
      'autoBackupIntervalDays': 'autoBackupIntervalDays',
    };
    var migrated = false;
    final migratedRawKeys = <String>[];
    legacyKeys.forEach((rawKey, typedKey) {
      final value = box.get(rawKey);
      if (map.containsKey(typedKey)) {
        // Typed value already in the record wins; an SR raw key is a stale
        // shadow and is dropped below (#2773). Non-SR auxiliary keys
        // (dailyCapMinutes, autoBackupIntervalDays) stay readable through
        // readAuxiliaryValue, so they are left in place.
        if (value is num && rawKey.startsWith('sr')) migratedRawKeys.add(rawKey);
        return;
      }
      if (value is num) {
        map[typedKey] =
            typedKey == 'srMinEaseFactor' ? value.toDouble() : value.toInt();
        migrated = true;
        if (rawKey.startsWith('sr')) migratedRawKeys.add(rawKey);
      }
    });
    if (!migrated && migratedRawKeys.isEmpty) return;
    try {
      if (migrated) await box.put(_settingsKey, map);
      // The record is now the single source (#2773): drop migrated raw
      // keys so a stale raw value can never shadow the typed record.
      for (final rawKey in migratedRawKeys) {
        await box.delete(rawKey);
      }
    } catch (e) {
      // The migrated values are still returned in-memory; the next read
      // retries the persist.
        _logger.w('Failed to persist migrated raw settings keys', e);
    }
  }
  /// Runs the plaintext-credential migration against [box] so a test can
  /// inject a box that fails mid-write (#331); [init] runs it on the real one.
  @visibleForTesting
  Future<Result<void>> migrateCredentials(Box<dynamic> box) =>
      _migrateCredentials(box);

  // API keys live in secure storage, never in the settings box: these must
  // keep working when the settings box failed to open (#2082).
  Future<Result<void>> saveApiKey({required String service,required String key}) async {
    final saved = await _keys.saveForService(service,key);
    final box = _settingsBox;
    if (saved.isFailure || _keys.isDurable || box == null || !box.isOpen) {
      return saved;
    }
    // The kept legacy copy would otherwise bring the old key back after a
    // reload (#1791).
    final name = service == 'default' ? 'apiKey' : 'apiKey_$service';
    return _settingsWriteQueue.run(_settingsQueueKey, () => Result.capture(() async {
      await box.delete(name);
      final stored = box.get(_settingsKey);
      if (stored is Map && stored.containsKey(name)) {
        await box.put(_settingsKey, Map<String, dynamic>.from(stored)..remove(name));
      }
    }, context: 'removeLegacyApiKey'));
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
        // A failed credential migration leaves legacy API keys in the raw
        // settings map; retry it and merge instead of replacing the map, or a
        // provider switch erases every un-migrated key (#1839).
        await _retryCredentialMigration(box);
        final guard = _guardUnmigratedLegacyRecord(box);
        if (guard.isFailure) return guard;
        await _writeSettings(
          box,
          currentResult.data!.copyWith(llmProviderName: provider.name),
        );
        return Result.success(null);
      } catch (e) {
        _logger.w('Failed to save provider', e);
        return Result.failure('Failed to save provider: $e');
      }
    });
  }

  /// Persists an API-key banner dismissal flag through the repository
  /// (#1706), so UI callbacks no longer write the settings box directly
  /// and a failed write is reported instead of silently dropped.
  Future<Result<void>> saveApiKeyBannerDismissal(
    String key,
    Object value,
  ) async {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    try {
      await boxResult.data!.put(key, value);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save API-key banner dismissal for $key', e);
      return Result.failure('Failed to save API-key banner dismissal: $e');
    }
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
      // #977 made the settings record the single source of truth: getSettings()
      // migrates the legacy 'llmProvider' key (read without a cast) into the
      // record and deletes it, and an unknown stored name fails closed here
      // instead of silently selecting the paid default. The pre-#977 unguarded
      // cast this PR guarded no longer exists on master (#1162 stays covered
      // by _readSetting in _migrateCredentials).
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
    return _profileSaveQueue.run(
      _currentProfileKey,
      () => _writeProfile(box, profile),
    );
  }

  /// Applies [language] to the profile as stored *when the write runs*, inside
  /// the same serialized queue as [saveProfileData].
  ///
  /// The caller may have captured its merge base before an await, while a
  /// full-profile save was still queued. Re-reading here (instead of writing
  /// such a stale snapshot) keeps that save from being silently overwritten
  /// (#418): whole-record writes are last-write-wins otherwise.
  ///
  /// [fallback] is used only when no profile is stored yet.
  Future<Result<UserProfile>> updateProfileLanguage(
    String language, {
    UserProfile? fallback,
  }) {
    final boxResult = _requireProfileBox();
    if (boxResult.isFailure) {
      return Future.value(Result.failure(boxResult.error));
    }
    final box = boxResult.data;
    if (box == null) {
      _logger.w('Settings box unavailable (null payload)');
      return Future.value(Result.failure('Settings box unavailable'));
    }
    return _profileSaveQueue.run(_currentProfileKey, () async {
      try {
        UserProfile? current;
        final currentId = box.get(_currentProfileKey);
        if (currentId is String) {
          final stored = box.get(currentId);
          if (stored is UserProfile) current = stored;
        }
        if (current == null) {
          for (final key in box.keys) {
            final value = box.get(key);
            if (value is UserProfile) {
              current = value;
              break;
            }
          }
        }
        final base = current ??
            fallback ??
            UserProfile(id: 'default_profile', name: '');
        final updated = base.copyWith(language: language);
        final writeResult = await _writeProfile(box, updated);
        if (writeResult.isFailure) return Result.failure(writeResult.error);
        return Result.success(updated);
      } catch (e, stackTrace) {
        _logger.w('Failed to update profile language', e, stackTrace);
        return Result.failure('Failed to update profile language: $e');
      }
    });
  }

  /// Writes [profile] as the current record: record first, then pointer, with
  /// a compensating rollback if the pointer write fails. Callers must already
  /// hold [_profileSaveQueue] for [_currentProfileKey].
  Future<Result<void>> _writeProfile(Box<dynamic> box, UserProfile profile) async {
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
        final map = stored.cast<String, dynamic>();
        await _adoptLegacyRawKeys(box, map);
        return Result.success(SettingsBox.fromJson(map));
      }
      if (stored is SettingsBox) {
        // A failed credential migration leaves the legacy object in the box
        // (#556): return its persisted values without rebuilding defaults
        // over it. The next init()/writer retry re-runs the migration into
        // secure storage.
        return Result.success(SettingsBox.fromJson(stored.toJson()));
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
        // Legacy raw keys for the SR/focus configuration, adopted into the
        // typed record so a pre-typed-box install keeps its values.
        srMinIntervalDays: (box.get('srMinIntervalDays') as num?)?.toInt() ??
            SrConfig.defaultMinIntervalDays,
        srMaxIntervalDays: (box.get('srMaxIntervalDays') as num?)?.toInt() ??
            SrConfig.defaultMaxIntervalDays,
        srDailyReviewLimit: (box.get('srDailyReviewLimit') as num?)?.toInt() ??
            SrConfig.defaultDailyReviewLimit,
        srMinEaseFactor: (box.get('srMinEaseFactor') as num?)?.toDouble() ??
            SrConfig.defaultMinEaseFactor,
        dailyCapMinutes: (box.get('dailyCapMinutes') as num?)?.toInt() ?? 0,
        autoBackupIntervalDays:
            (box.get('autoBackupIntervalDays') as num?)?.toInt() ?? 0,
      );
      await _writeSettings(box, legacy);
      await box.delete('llmProvider');
      // The typed record now owns the legacy raw SR keys (#2773): drop
      // them so they cannot shadow the record on a later read. Non-SR
      // auxiliary keys stay readable through readAuxiliaryValue.
      for (final rawKey in const [
        'srMinIntervalDays',
        'srMaxIntervalDays',
        'srDailyReviewLimit',
        'srMinEaseFactor',
      ]) {
        if (box.containsKey(rawKey)) await box.delete(rawKey);
      }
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
      final requestTimeout = update.requestTimeoutSeconds;
      if (requestTimeout != null &&
          (requestTimeout < SettingsBox.minRequestTimeoutSeconds ||
              requestTimeout > SettingsBox.maxRequestTimeoutSeconds)) {
        // The request-timeout control can only represent this range; reject
        // out-of-range writes at the boundary instead of persisting them
        // (#2705). Out-of-range stored values stay readable as data.
        return Result.failure(
          'requestTimeoutSeconds must be between '
          '${SettingsBox.minRequestTimeoutSeconds} and '
          '${SettingsBox.maxRequestTimeoutSeconds} (got $requestTimeout)',
          errorKind: ResultErrorKind.invalidValue,
        );
      }
      final boxResult = _requireSettingsBox();
      if (boxResult.isFailure) return Result.failure(boxResult.error);
      final box = boxResult.data!;
      try {
        final currentResult = await getSettings();
        if (currentResult.isFailure) return Result.failure(currentResult.error);

        await _retryCredentialMigration(box);
        final guard = _guardUnmigratedLegacyRecord(box);
        if (guard.isFailure) return guard;

        // One mapping for persistence and controller state (#2679): master's
        // explicit copyWith list is fully covered by SettingsUpdate.applyTo,
        // which also carries the typed SR/focus fields this PR adds.
        final updated = update.applyTo(currentResult.data!);

      // The settings record and the API keys live in two stores; apply them
      // as one transaction so a failed half is never left behind (#1489,
      // #2819, architect marker persistence-atomicity). Serialized by the
      // settings write queue above (#2611).
      return await _twoStoreTransaction(
        box: box,
        touchesApiKey: update.apiKey != null,
        touchesBackupApiKey: update.backupApiKey != null,
        apply: () async {
          // An explicit key update supersedes any legacy copy still stuck in
          // the raw map after a failed migration: leaving it would let the
          // next migration resurrect a revoked key (#1839).
          if (update.apiKey != null || update.backupApiKey != null) {
            final stored = box.get(_settingsKey);
            if (stored is Map) {
              final cleaned = Map<String, dynamic>.from(stored);
              if (update.apiKey != null) cleaned.remove('apiKey');
              if (update.backupApiKey != null) cleaned.remove('backupApiKey');
              await box.put(_settingsKey, cleaned);
            }
            // Older layouts kept the secrets as separate top-level entries;
            // _migrateCredentials reads those too, so revoke them here as
            // well. The transaction snapshot restores them if this update
            // fails (#1839).
            if (update.apiKey != null) await box.delete('apiKey');
            if (update.backupApiKey != null) await box.delete('backupApiKey');
          }
          await _writeSettings(box, updated);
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

  /// Date and stored path of the last automatic backup; either is null when
  /// missing or malformed (#1143).
  Result<({DateTime? date, String? path})> lastAutoBackup() {
    final boxResult = _requireSettingsBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    return Result.success((
      date: AutoBackupSettings.lastBackupDate(box),
      path: AutoBackupSettings.lastBackupPath(box),
    ));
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

        await _retryCredentialMigration(box);
        final guard = _guardUnmigratedLegacyRecord(box);
        if (guard.isFailure) return guard;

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
