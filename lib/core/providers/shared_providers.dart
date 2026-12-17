import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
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
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

DatabaseService? _databaseService;

final databaseProvider = Provider<DatabaseService>((ref) {
  return _databaseService ?? DatabaseService(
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
}

SettingsRepository? _settingsRepo;

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  if (_settingsRepo != null) return _settingsRepo!;
  return SettingsRepository();
});

void initSettingsRepository(SettingsRepository repo) {
  _settingsRepo = repo;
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

  Future<Result<void>> updateSettings(SettingsUpdate update, {LlmProvider? llmProvider}) async {
    final updateResult = await _repository.updateSettings(update);
    if (updateResult.isFailure) {
      _logger.w('Error updating settings: ${updateResult.error}');
      return Result.failure(updateResult.error);
    }
    if (llmProvider != null) {
      await _repository.saveProvider(llmProvider);
    }
    final settingsResult = await _repository.getSettings();
    if (settingsResult.isSuccess) {
      state = settingsResult.data!;
      return Result.success(null);
    } else {
      _logger.w('Error loading settings after update: ${settingsResult.error}');
      return Result.failure(settingsResult.error);
    }
  }

  Future<void> saveApiKey(String key) async {
    final result = await _repository.saveApiKey(service: 'default', key: key);
    if (result.isFailure) {
      _logger.w('Error saving API key: ${result.error}');
      return;
    }
    final settingsResult = await _repository.getSettings();
    if (settingsResult.isSuccess) {
      state = settingsResult.data!;
    } else {
      _logger.w('Error loading settings after saving API key: ${settingsResult.error}');
    }
  }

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
    if (settingsResult.isSuccess) {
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

/// Returns the supported [Locale] matching [languageCode], or null when the
/// code is empty or not in [AppLocalizations.supportedLocales].
///
/// This is the single validation boundary for locale resolution: the
/// initial code, the persisted profile language and the device locale all
/// pass through it so downstream consumers never see an unsupported locale
/// (#1817).
Locale? _supportedLocaleFor(String languageCode) {
  final code = languageCode.normalized;
  if (code.isEmpty) return null;
  for (final supported in AppLocalizations.supportedLocales) {
    if (supported.languageCode == code) return supported;
  }
  return null;
}

final localeProvider = StateProvider<Locale>((ref) {
  try {
    final initialCode = _initialLanguageCode;
    if (initialCode != null && initialCode.isNotEmpty) {
      final initialLocale = _supportedLocaleFor(initialCode);
      if (initialLocale != null) return initialLocale;
      _localeLogger.w('Ignoring unsupported initial language code "$initialCode"');
    }
    if (Hive.isBoxOpen(HiveBoxNames.profile)) {
      final box = Hive.box(HiveBoxNames.profile);
      final currentProfileId = box.get(SettingsRepository.currentProfileKey);
      final storedProfile =
          currentProfileId is String ? box.get(currentProfileId) : null;
      final language =
          storedProfile is UserProfile ? storedProfile.language : '';
      final profileLocale = _supportedLocaleFor(language);
      if (profileLocale != null) return profileLocale;
    }
    final deviceLocale = WidgetsBinding.instance.platformDispatcher.locale;
    final deviceSupported = _supportedLocaleFor(deviceLocale.languageCode);
    if (deviceSupported != null) return deviceSupported;
  } catch (e) {
    _localeLogger.w('Failed to resolve locale', e);
  }
  _localeLogger.w('Falling back to en locale');
  return const Locale('en');
});

final l10nProvider = StateProvider<AppLocalizations?>((ref) => null);
