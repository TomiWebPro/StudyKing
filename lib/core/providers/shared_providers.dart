// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/config/locale_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

final _sharedProvidersLogger = const Logger('shared_providers');

DatabaseService? _databaseService;

// Instance installed by [initDatabaseService] into every live
// container that already created [databaseProvider] (#2283). Riverpod
// caches a Provider's value per container, so merely replacing the
// global left early readers serving the uninitialized fallback
// forever; watching this state provider lets init swap the instance
// in-place. (A provider may not invalidate itself, hence the hop
// through a separate state provider.)
final _databaseServiceStateProvider =
    StateProvider<DatabaseService?>((ref) => null);
final _databaseSetters = <void Function(DatabaseService)>{};

final Provider<DatabaseService> databaseProvider =
    Provider<DatabaseService>((ref) {
  final injected = ref.watch(_databaseServiceStateProvider);
  // Register a setter for this container before returning, so a
  // later init reaches readers that already hold the fallback.
  void setDatabase(DatabaseService db) =>
      ref.read(_databaseServiceStateProvider.notifier).state = db;
  _databaseSetters.add(setDatabase);
  ref.onDispose(() => _databaseSetters.remove(setDatabase));
  if (injected != null) return injected;
  // Cache the fallback into the global (#2283): every pre-init reader
  // shares one instance, and init replaces it below.
  return _databaseService ??= DatabaseService(
    topicRepository: TopicRepository(),
    questionRepository: QuestionRepository(),
    attemptRepository: AttemptRepository(),
    lessonRepository: LessonRepository(),
    sessionRepository: SessionRepository(),
    subjectRepository: SubjectRepository(),
    conversationRepository: ConversationRepository(),
    tutorSessionRepository: TutorSessionRepository(),
  );
});

void initDatabaseService(DatabaseService db) {
  _databaseService = db;
  _notifySetters(_databaseSetters, db, 'databaseProvider');
}

SettingsRepository? _settingsRepo;

final _settingsRepositoryStateProvider =
    StateProvider<SettingsRepository?>((ref) => null);
final _settingsRepoSetters = <void Function(SettingsRepository)>{};

final Provider<SettingsRepository> settingsRepositoryProvider =
    Provider<SettingsRepository>((ref) {
  final injected = ref.watch(_settingsRepositoryStateProvider);
  void setRepository(SettingsRepository repo) =>
      ref.read(_settingsRepositoryStateProvider.notifier).state = repo;
  _settingsRepoSetters.add(setRepository);
  ref.onDispose(() => _settingsRepoSetters.remove(setRepository));
  if (injected != null) return injected;
  // Cache the fallback into the global (#2283), same as databaseProvider.
  return _settingsRepo ??= SettingsRepository();
});

void initSettingsRepository(SettingsRepository repo) {
  _settingsRepo = repo;
  _notifySetters(_settingsRepoSetters, repo, 'settingsRepositoryProvider');
}

/// Installs [value] into every live container that created the
/// provider behind [name], so the next read/watch yields the instance
/// just installed by init (#2283). In production init runs before
/// `runApp`, so no setters are registered yet and this is a no-op
/// there (later containers read the global directly).
void _notifySetters<T>(
  Set<void Function(T)> setters,
  T value,
  String name,
) {
  for (final setter in Set<void Function(T)>.from(setters)) {
    try {
      setter(value);
    } catch (e, stackTrace) {
      _sharedProvidersLogger.w(
        'Failed to install initialized instance into $name',
        e,
        stackTrace,
      );
    }
  }
}

/// Outcome of a settings write that was persisted.
///
/// A plain success cannot express "written, but the follow-up read (or the
/// provider save) failed". Callers that only branch on [Result.isFailure]
/// would lose that signal while the UI must keep showing the persisted
/// value, so the degraded facts travel with the success (#2679).
class SettingsUpdateOutcome {
  const SettingsUpdateOutcome({this.providerSaveError, this.reloadError});

  /// Why the LLM provider could not be saved, or null when it was.
  final String? providerSaveError;

  /// Why settings could not be reloaded after the write, or null.
  final String? reloadError;

  /// Whether the write and every follow-up step succeeded.
  bool get isFullyApplied => providerSaveError == null && reloadError == null;
}

class SettingsController extends StateNotifier<SettingsBox> {
  static final Logger _logger = const Logger('SettingsController');
  final SettingsRepository _repository;
  bool _hasLoadedOnce = false;

  Future<void>? _loadFuture;

  /// Incremented when settings are supplied explicitly, so a load that was
  /// already in flight cannot overwrite them when it eventually returns.
  int _loadGeneration = 0;

  /// Creates a controller, optionally starting from [initialSettings].
  ///
  /// Startup passes its already-loaded settings explicitly (via
  /// [initialSettings] or [applyPreloadedSettings]) instead of relying on
  /// a mutable file-global, so the preloaded values are applied
  /// deterministically regardless of whether this controller is created
  /// before or after they are loaded.
  SettingsController(this._repository, {SettingsBox? initialSettings})
      : super(initialSettings ?? SettingsBox()) {
    if (initialSettings != null) {
      _hasLoadedOnce = true;
      _loadFuture = Future.value();
    } else {
      // No explicit settings — load settings asynchronously
      loadSettings();
    }
  }

  /// Applies settings loaded during startup to this controller.
  ///
  /// Works whether the controller already exists (possibly with a load
  /// still in flight, whose result is discarded via [_loadGeneration]) or
  /// is created on demand by the caller. Later [loadSettings] calls are
  /// no-ops, matching the load-exactly-once contract.
  void applyPreloadedSettings(SettingsBox settings) {
    _loadGeneration++;
    _hasLoadedOnce = true;
    _loadFuture = Future.value();
    state = settings;
  }

  SettingsBox get currentState => state;

  /// Loads persisted settings once; concurrent and later callers await the
  /// same load instead of reading pre-load defaults. A failed load is not
  /// memoized: the next call retries it (#2017).
  Future<void> loadSettings() {
    return _loadFuture ??= _loadSettings();
  }

  Future<void> _loadSettings() async {
    if (_hasLoadedOnce) return;
    final generation = _loadGeneration;
    final result = await _repository.getSettings();
    if (generation != _loadGeneration) return;
    // The provider may have been invalidated while the load was in flight;
    // assigning state on a disposed notifier throws (#624).
    if (!mounted) return;
    if (result.isSuccess && result.data != null) {
      _hasLoadedOnce = true;
      state = result.data!;
    } else {
      _logger.w('Error loading settings: ${result.error}');
      // Drop the completed future so the next loadSettings() retries instead
      // of returning the cached failure forever (#2017).
      _loadFuture = null;
    }
  }

  Future<Result<SettingsUpdateOutcome>> updateSettings(
    SettingsUpdate update, {
    LlmProvider? llmProvider,
  }) async {
    final updateResult = await _repository.updateSettings(update);
    if (updateResult.isFailure) {
      _logger.w('Error updating settings: ${updateResult.error}');
      return Result.failure(updateResult.error);
    }

    // The write is persisted: keep the new values visible even if the
    // reload below fails, so the UI never snaps back to the old value.
    if (mounted) {
      state = state.copyWith(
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
    }

    if (llmProvider != null) {
      final providerResult = await _repository.saveProvider(llmProvider);
      if (providerResult.isFailure) {
        // #161 (merged): a failed provider write is a failure, not a soft
        // outcome - the caller must not present it as saved.
        _logger.w('Error saving provider: ${providerResult.error}');
        return Result.failure(providerResult.error ?? 'Failed to save provider');
      }
    }

    final settingsResult = await _repository.getSettings();
    if (settingsResult.isSuccess && settingsResult.data != null) {
      if (mounted) state = settingsResult.data!;
      return Result.success(const SettingsUpdateOutcome());
    }
    final reloadError = settingsResult.error ?? 'Failed to reload settings';
    _logger.w('Error loading settings after update: $reloadError');
    return Result.success(SettingsUpdateOutcome(reloadError: reloadError));
  }

  Future<Result<void>> saveApiKey(String key) async {
    final result = await _repository.saveApiKey(service: 'default', key: key);
    if (result.isFailure) {
      _logger.w('Error saving API key: ${result.error}');
      return Result.failure(result.error ?? 'Failed to save API key');
    }
    final settingsResult = await _repository.getSettings();
    if (settingsResult.isSuccess) {
      if (mounted) state = settingsResult.data!;
      return Result.success(null);
    }
    _logger.w('Error loading settings after saving API key: ${settingsResult.error}');
    return Result.failure(
      settingsResult.error ?? 'Failed to load settings after saving API key',
    );
  }

  /// Persists the daily study cap (minutes, 0 = no limit) through the
  /// settings repository and reports the write outcome to the caller.
  Future<Result<void>> setDailyCapMinutes(int minutes) =>
      _repository.setDailyCapMinutes(minutes);

  /// Persists the auto-backup interval (days, 0 = never).
  Future<Result<void>> setAutoBackupIntervalDays(int days) =>
      _repository.setAutoBackupIntervalDays(days);

  /// Persists one spaced-repetition tuning value.
  Future<Result<void>> setSpacedRepetitionValue(String key, int value) =>
      _repository.setSpacedRepetitionValue(key, value);

  Future<void> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  }) async {
    final statsResult = await _repository.updateStats(
      sessionCount: sessionCount,
      studyTimeMs: studyTimeMs,
      questions: questions,
    );
    if (statsResult.isFailure) {
      _logger.w('Error updating stats: ${statsResult.error}');
      return;
    }
    final settingsResult = await _repository.getSettings();
    if (settingsResult.isSuccess && mounted) {
      state = settingsResult.data!;
    }
  }
}

final settingsProvider = StateNotifierProvider<SettingsController, SettingsBox>((ref) {
  return SettingsController(ref.watch(settingsRepositoryProvider));
});

final llmProviderProvider = StateProvider<LlmProvider>((ref) => LlmProvider.openRouter);

String? _initialLanguageCode;

void setInitialLanguageCode(String code) {
  _initialLanguageCode = code;
}

final _localeLogger = const Logger('localeProvider');

/// Sanitises a persisted language tag at the locale boundary so every
/// consumer of [localeProvider] receives a locale that
/// `lookupAppLocalizations` understands. Logs the discarded value when the
/// saved tag is not itself a supported language code (`fr`, `es-MX`).
Locale _resolveSupportedLocale(String rawLanguageCode, String source) {
  final resolved = AppLocale.resolveSupportedLocale(rawLanguageCode);
  if (resolved.languageCode != rawLanguageCode.normalized) {
    _localeLogger.w(
      'Discarding unsupported language "$rawLanguageCode" from $source; '
      'using "${resolved.languageCode}".',
    );
  }
  return resolved;
}

final localeProvider = StateProvider<Locale>((ref) {
  try {
    if (_initialLanguageCode != null && _initialLanguageCode!.isNotEmpty) {
      return _resolveSupportedLocale(_initialLanguageCode!, 'initial language');
    }
    if (Hive.isBoxOpen(HiveBoxNames.profile)) {
      final box = Hive.box(HiveBoxNames.profile);
      final lang = box.get('language', defaultValue: '') as String;
      if (lang.isNotEmpty) {
        return _resolveSupportedLocale(lang, 'saved profile');
      }
    }
    final deviceLocale = WidgetsBinding.instance.platformDispatcher.locale;
    for (final supported in AppLocalizations.supportedLocales) {
      if (supported.languageCode == deviceLocale.languageCode) {
        return supported;
      }
    }
  } catch (e) {
    _localeLogger.w('Failed to get device locale', e);
  }
  _localeLogger.w('Falling back to en locale');
  return const Locale('en');
});

final l10nProvider = StateProvider<AppLocalizations?>((ref) => null);
