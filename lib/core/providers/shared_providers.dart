import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart'
    show TaskModelConfig;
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

SettingsBox? _preloadedSettings;

/// Eagerly pre-load settings before the [SettingsController] is created.
/// This eliminates the async race where the widget tree renders with default
/// settings while [SettingsController._loadSettings] is still in flight.
void preloadSettings(SettingsBox settings) {
  _preloadedSettings = settings;
}

/// Aggregates the study-analytics counters (`totalSessionCount`,
/// `totalStudyTimeMs`, `totalQuestions`) from the real tracking source
/// (persisted sessions). Injected into [SettingsController] by
/// `settingsProvider` so completing a session is reflected in Settings
/// instead of the counters staying at their initial 0 forever (#991).
typedef SettingsStatsSource = Future<
        Result<
            ({
              int sessionCount,
              int studyTimeMs,
              int questions,
            })>> Function();

class SettingsController extends StateNotifier<SettingsBox> {
  static final Logger _logger = const Logger('SettingsController');
  final SettingsRepository _repository;
  final SettingsStatsSource? _statsSource;
  bool _hasLoadedOnce = false;

  Future<void>? _loadFuture;

  SettingsController(this._repository, {SettingsStatsSource? statsSource})
      : _statsSource = statsSource,
        super(_preloadedSettings ?? SettingsBox()) {
    final hadPreloadedData = _preloadedSettings != null;
    _preloadedSettings = null; // consume the preloaded value
    if (hadPreloadedData) {
      _loadFuture = Future.value();
    } else {
      // No preloaded data — load settings asynchronously
      loadSettings();
    }
  }

  SettingsBox get currentState => state;

  /// Loads persisted settings exactly once; concurrent and later callers
  /// await the same load instead of reading pre-load defaults.
  Future<void> loadSettings() {
    return _loadFuture ??= _loadSettings();
  }

  Future<void> _loadSettings() async {
    if (_hasLoadedOnce) return;
    _hasLoadedOnce = true;
    final result = await _repository.getSettings();
    if (result.isSuccess && result.data != null) {
      state = result.data!;
      // Settings load is the sanctioned refresh trigger for the analytics
      // counters: recompute them from the real session aggregates so the
      // tiles never stay at a stale 0 after sessions were completed (#991).
      final statsResult = await refreshStats();
      if (statsResult.isFailure) {
        _logger.w(
          'Error refreshing study-analytics counters on settings load: ${statsResult.error}',
        );
      }
    } else {
      _logger.w('Error loading settings: ${result.error}');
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

  /// Writes the study-analytics counters and reloads state. Failures are
  /// returned (never swallowed into a silent 0) so callers can surface
  /// them (#991).
  Future<Result<void>> updateStats({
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
      return Result.failure(statsResult.error);
    }
    final settingsResult = await _repository.getSettings();
    if (settingsResult.isSuccess && settingsResult.data != null) {
      state = settingsResult.data!;
      return Result.success(null);
    }
    _logger.w('Error loading settings after updating stats: ${settingsResult.error}');
    return Result.failure(settingsResult.error);
  }

  /// Recomputes the analytics counters from the injected tracking source
  /// and persists them when they changed. A source/repository failure is
  /// returned as [Result.failure] (and logged) instead of overwriting the
  /// displayed counters with 0 (#991). Without a wired source (direct
  /// construction in tests) this is a successful no-op.
  Future<Result<void>> refreshStats() async {
    final source = _statsSource;
    if (source == null) return Result.success(null);
    final aggregatesResult = await source();
    if (aggregatesResult.isFailure || aggregatesResult.data == null) {
      _logger.w(
        'Error refreshing study-analytics counters: ${aggregatesResult.error}',
      );
      return Result.failure(
        aggregatesResult.error ?? 'Study-analytics source returned no data',
      );
    }
    final aggregates = aggregatesResult.data!;
    if (aggregates.sessionCount == state.totalSessionCount &&
        aggregates.studyTimeMs == state.totalStudyTimeMs &&
        aggregates.questions == state.totalQuestions) {
      return Result.success(null);
    }
    return updateStats(
      sessionCount: aggregates.sessionCount,
      studyTimeMs: aggregates.studyTimeMs,
      questions: aggregates.questions,
    );
  }

  /// Persists a per-task model configuration (#1072). The JSON form is
  /// stored on [SettingsBox.taskModelConfigJson] so it survives a restart;
  /// callers that also own the router state must sync
  /// `taskModelConfigProvider` after a successful result.
  Future<Result<void>> updateTaskModelConfig(TaskModelConfig config) {
    return updateSettings(SettingsUpdate(taskModelConfig: config));
  }
}

final settingsProvider = StateNotifierProvider<SettingsController, SettingsBox>((ref) {
  final sessionRepository = ref.watch(databaseProvider).sessionRepository;
  return SettingsController(
    ref.watch(settingsRepositoryProvider),
    // Feed the analytics counters from the real persisted sessions (#991):
    // every stored session contributes its count, recorded duration and
    // answered questions, mirroring StudyProgressTracker.getOverallStats.
    statsSource: () async {
      try {
        final sessionsResult = await sessionRepository.getAll();
        if (sessionsResult.isFailure || sessionsResult.data == null) {
          return Result.failure(sessionsResult.error);
        }
        final sessions = sessionsResult.data!;
        return Result.success((
          sessionCount: sessions.length,
          studyTimeMs: sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs),
          questions: sessions.fold<int>(0, (sum, s) => sum + s.questionsAnswered),
        ));
      } catch (e) {
        // SettingsController.refreshStats logs the returned failure.
        return Result.failure('Failed to aggregate study sessions: $e');
      }
    },
  );
});

final llmProviderProvider = StateProvider<LlmProvider>((ref) => LlmProvider.openRouter);

String? _initialLanguageCode;

void setInitialLanguageCode(String code) {
  _initialLanguageCode = code;
}

final _localeLogger = const Logger('localeProvider');

final localeProvider = StateProvider<Locale>((ref) {
  try {
    if (_initialLanguageCode != null && _initialLanguageCode!.isNotEmpty) {
      return Locale(_initialLanguageCode!);
    }
    if (Hive.isBoxOpen(HiveBoxNames.profile)) {
      final box = Hive.box(HiveBoxNames.profile);
      final lang = box.get('language', defaultValue: '') as String;
      if (lang.isNotEmpty) {
        return Locale(lang);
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
