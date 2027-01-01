// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:io' show Directory;
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'dart:ui' show PlatformDispatcher;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:path_provider/path_provider.dart';
import 'l10n/generated/app_localizations.dart';
import 'core/config/locale_config.dart';
import 'core/utils/countdown.dart';
import 'core/utils/logger.dart';
import 'core/utils/log_file_sink.dart';
import 'core/errors/result.dart';
import 'core/utils/date_utils.dart';
import 'core/utils/error_boundary.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_ui_style.dart';
import 'core/theme/n77_style.dart';
import 'core/theme/r99_han.dart';
import 'core/theme/r99_style.dart';
import 'core/theme/room_behind.dart';
import 'core/widgets/app_messenger.dart';
import 'core/widgets/n77/n77_nav.dart';
import 'core/widgets/n77/n77_room.dart';
import 'core/widgets/r99/r99_conductor.dart';
import 'core/widgets/r99/r99_cover.dart';
import 'core/widgets/r99/r99_nav.dart';
import 'core/widgets/r99/r99_page_turn.dart';
import 'core/widgets/r99/r99_room.dart';
import 'core/widgets/r99/r99_stage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'core/providers/app_providers.dart';
import 'core/providers/idle_executor_providers.dart';
import 'core/services/llm/llm_chat_service.dart'
    show LlmConfiguration, LlmProvider;
import 'core/services/llm/model_pricing_store.dart';
import 'core/providers/llm_providers.dart';
import 'core/services/llm/model_router.dart' show TaskModelConfig;
import 'core/services/jev_document_service.dart';
import 'core/services/secure_api_key_service.dart';
import 'core/constants/app_constants.dart';
import 'core/utils/responsive.dart';
import 'core/data/data.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/features/settings/services/auto_backup_settings.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/services/bulk_ingestion_service.dart'
    show BulkIngestionJob;
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

import 'core/routes/app_router.dart';
import 'core/routes/notification_payload_router.dart';
import 'core/routes/tab_navigator.dart';
import 'core/utils/time_utils.dart';
import 'core/services/engagement_scheduler.dart';
import 'core/services/notification_service.dart';
import 'features/planner/providers/day_boundary_providers.dart'
    show dayBoundaryProvider;
import 'features/planner/providers/planner_providers.dart'
    show plannerServiceProvider;
import 'features/teaching/data/models/tutor_session_model.dart';
import 'features/subjects/presentation/subject_list_screen.dart';
import 'features/practice/presentation/screens/practice_screen.dart';
import 'features/mentor/presentation/mentor_screen.dart';
import 'features/mentor/providers/mentor_providers.dart'
    show mentorServiceProvider;
import 'features/mentor/services/mentor_service.dart';
import 'features/settings/data/models/settings_box.dart';
import 'features/settings/data/models/user_profile_model.dart';
import 'core/utils/string_extensions.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/focus_mode/presentation/focus_timer_screen.dart';
import 'features/focus_mode/providers/focus_mode_providers.dart';
import 'features/onboarding/providers/onboarding_providers.dart';
import 'features/onboarding/presentation/onboarding_dialog.dart';
import 'core/widgets/settings_load_error_banner.dart';
import 'core/widgets/splash_screen.dart';

final Logger _mainLogger = const Logger('App');

ApiCredential _effectiveApiKey = const ApiCredential('');
ApiCredential _effectiveJevApiKey = const ApiCredential('');
ApiCredential _effectiveBackupApiKey = const ApiCredential('');

/// Bounded budget for the whole post-launch startup sequence (#2268).
/// A startup that exceeds it lands on the visible error state instead of
/// hanging forever on the splash screen.
const Duration kStartupTimeout = Duration(seconds: 30);

/// Bounded budget for the pre-`runApp` Hive setup (#2268).
const Duration kPreRunAppTimeout = Duration(seconds: 15);

/// Lifecycle of app startup. [failed] is terminal for the current launch
/// attempt: initialization is only reported [ready] when every required
/// resource (Hive boxes, database, settings) initialized successfully.
enum AppStartupState { initializing, ready, failed }

final _startupStateNotifier = ValueNotifier<AppStartupState>(
  AppStartupState.initializing,
);

AppStartupState get startupState => _startupStateNotifier.value;
ValueNotifier<AppStartupState> get startupStateNotifier =>
    _startupStateNotifier;

/// Runs the pre-`runApp` setup under a guard and a bounded timeout
/// (#2268, #1435): a failure here must still reach `runApp` so the user
/// sees the startup error/retry screen instead of a blank window, and the
/// retry can re-attempt exactly this stage. [hiveInit] is injectable so a
/// test can drive the throwing path without touching real storage.
@visibleForTesting
Future<Result<void>> initializePreRunApp({
  Future<void> Function()? hiveInit,
}) async {
  try {
    // Persist warn/error logs for release builds (#2285) before anything
    // else runs, so startup failures leave a trail too. A missing sink is
    // not fatal: the app keeps running with console-only logging.
    try {
      final supportDir = await getApplicationSupportDirectory().timeout(
        kPreRunAppTimeout,
      );
      Logger.configurePersistentSink(
        LogFileSink(directory: Directory('${supportDir.path}/logs')),
      );
    } catch (e, stackTrace) {
      _mainLogger.w('Persistent log sink unavailable', e, stackTrace);
    }

    SecurityConfig.enforceStartupGuards();
    AppConstants.initialize();
    await (hiveInit ?? Hive.initFlutter)().timeout(kPreRunAppTimeout);
    return Result<void>.success(null);
  } catch (e, stackTrace) {
    _mainLogger.e('Pre-launch initialization failed', e, stackTrace);
    return startupFailureFor(e);
  }
}

/// Startup work the app shell runs after the first frame. Receives the
/// shell's guarded settings callback so a run can report freshly loaded
/// settings; returns a [Result] so required-resource failures are
/// reported as values, never as a discarded success.
typedef StartupInitializer =
    Future<Result<void>> Function({
      void Function(SettingsBox)? onSettingsLoaded,
    });

/// Cancellation handle for a startup run started by
/// [runStartupWithTimeout]. Cancelling disarms the timeout timer so it
/// does not outlive the widget that launched startup; the initializer's
/// late result is then dropped by the (never-completing) race.
class StartupRunHandle {
  Timer? _timer;

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Runs [initializer] bounded by [timeout], converting a timeout or a
/// thrown error into a failure [Result] (and logging it) instead of
/// letting startup hang or die silently (#2268). Pass a [handle] to
/// disarm the timeout timer when the launching widget is disposed.
Future<Result<void>> runStartupWithTimeout(
  Future<Result<void>> Function() initializer, {
  required Duration timeout,
  StartupRunHandle? handle,
}) async {
  // Explicit Completer/Timer race instead of Future.timeout: a
  // never-completing initializer typed as Future<Never> makes
  // Future.timeout's onTimeout a runtime type error, and may never
  // complete at all. The timer completes the race with a failure; a
  // late initializer result/error is consumed and dropped.
  final completer = Completer<Result<void>>();
  final timer = Timer(timeout, () {
    if (!completer.isCompleted) {
      completer.complete(
        Result<void>.failure('Startup timed out after $timeout'),
      );
    }
  });
  handle?._timer = timer;
  try {
    unawaited(
      initializer().then<void>(
        (result) {
          if (!completer.isCompleted) completer.complete(result);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
      ),
    );
    return await completer.future;
  } catch (e, stackTrace) {
    _mainLogger.w('Startup initialization failed', e, stackTrace);
    return Result<void>.failure(e.toString());
  } finally {
    timer.cancel();
  }
}

/// Resolves the initial language code at startup.
///
/// A non-empty [savedLanguage] (returning user) wins, but only after it is
/// sanitised against [AppLocale.supportedLocales]: region variants resolve
/// to their base language (`es-MX` → `es`) and unsupported/malformed values
/// fall back to English with a warning naming the discarded value, so no
/// consumer of [localeProvider] can ever receive an unusable locale.
/// Otherwise (first launch: no profile, or a profile whose language is
/// still unset) the device locale is mapped onto a supported [AppLocale] so
/// it can be persisted once and never re-detected.
String resolveInitialLanguageCode(String? savedLanguage, Locale deviceLocale) {
  final saved = savedLanguage?.normalized ?? '';
  if (saved.isNotEmpty) {
    final resolved = AppLocale.resolveSupportedLocale(saved);
    if (resolved.languageCode != saved) {
      _mainLogger.w(
        'Discarding unsupported saved language "$saved"; '
        'using "${resolved.languageCode}".',
      );
    }
    return resolved.languageCode;
  }
  return AppLocale.fromLocale(deviceLocale).locale.languageCode;
}

/// Persists the first-launch detected language and reports the outcome
/// truthfully (#1434): a failed profile write is logged as an error and
/// never announced as saved, while a successful write is logged at info
/// level.
@visibleForTesting
Future<void> persistDetectedLanguage(
  SettingsRepository repository,
  UserProfile baseProfile,
  String language,
) async {
  final saveProfileResult = await repository.saveProfileData(
    baseProfile.copyWith(language: language),
  );
  if (saveProfileResult.isFailure) {
    _mainLogger.w(
      'Failed to auto-save detected language: ${saveProfileResult.error}',
    );
  } else {
    _mainLogger.i('Auto-saved detected language: $language');
  }
}

/// Runs one auto-backup check: when the configured interval has elapsed
/// since the last recorded backup, exports all study data to the persistent
/// directory and records the backup date/path.
///
/// This is the one canonical due-predicate for auto-backup (#416, #433):
///
/// - A missing or unreadable `lastAutoBackupDate` counts as "never backed
///   up" and is due exactly once, so enabling Daily/Weekly on a fresh
///   install arms the first backup without a manual export first.
/// - The interval is measured in calendar days ([calendarDaysBetween]) via
///   the shared date utils, not elapsed 24h multiples, so a week means a
///   week across DST transitions.
/// - `lastAutoBackupDate` is written only after a successful export: a
///   failed or partial export logs with `.w` and retries next check, and
///   the web build never advances the date because it cannot write a
///   backup at all (it used to pretend one happened).
///
/// [settingsBox], [backupService], [now] and [isWeb] are injectable for
/// tests.
@visibleForTesting
Future<void> runAutoBackupCheck({
  Box? settingsBox,
  DataBackupService? backupService,
  DateTime? now,
  bool isWeb = kIsWeb,
}) {
  // Startup, the hourly timer and app-resume all fire this unawaited; without
  // a shared in-flight future two runs would race on the same backup file and
  // `lastAutoBackupDate` (#2085). Overlapping triggers await the running one.
  final inFlight = _autoBackupInFlight;
  if (inFlight != null) return inFlight;
  late final Future<void> run;
  run =
      _performAutoBackupCheck(
        settingsBox: settingsBox,
        backupService: backupService,
        now: now,
        isWeb: isWeb,
      ).whenComplete(() {
        if (identical(_autoBackupInFlight, run)) _autoBackupInFlight = null;
      });
  _autoBackupInFlight = run;
  return run;
}

Future<void>? _autoBackupInFlight;

/// Clears the in-flight auto-backup future between tests (#2085).
@visibleForTesting
void resetAutoBackupInFlight() => _autoBackupInFlight = null;

Future<void> _performAutoBackupCheck({
  Box? settingsBox,
  DataBackupService? backupService,
  DateTime? now,
  bool isWeb = kIsWeb,
}) async {
  try {
    var box = settingsBox;
    if (box == null) {
      if (!Hive.isBoxOpen(HiveBoxNames.settings)) return;
      box = Hive.box(HiveBoxNames.settings);
    }
    final intervalDays = AutoBackupSettings.intervalDays(box);
    if (intervalDays <= 0) return;
    final current = now ?? DateTime.now();
    final lastBackup = AutoBackupSettings.lastBackupDate(box);
    // Missing date => due once; otherwise compare whole calendar days.
    final isDue =
        lastBackup == null ||
        calendarDaysBetween(current, lastBackup) >= intervalDays;
    if (!isDue) return;
    // Web has no persistent backup directory: never advance the stored
    // date there, or the app claims a backup that never happened and stops
    // checking forever (#416).
    if (isWeb) {
      _mainLogger.i('Auto-backup skipped: not supported on web');
      return;
    }
    final service = backupService ?? DataBackupService();
    // The settings box is included (preferences + prep budget) with its
    // credential material and bookkeeping stripped (#1568, #2077).
    final snapshot = service.collectAutoBackupBoxData();
    if (snapshot.isFailure) {
      _mainLogger.w('Auto-backup aborted: ${snapshot.error}');
      return;
    }
    final boxData = snapshot.data!.boxData;
    if (!snapshot.data!.isComplete) {
      // A partial snapshot would overwrite the last good auto-backup with
      // an incomplete one; keep the old file and retry on the next check.
      _mainLogger.w(
        'Auto-backup aborted: unavailable boxes '
        '${snapshot.data!.skippedBoxes.join(', ')}',
      );
      return;
    }
    if (snapshot.data!.hasUnreadableRecords) {
      // A corrupt record can never heal by retrying, and retention keeps the
      // previous generations: back up everything readable instead of
      // aborting every future backup (#3326).
      _mainLogger.w(
        'Auto-backup continues without unreadable records '
        '${snapshot.data!.unreadableRecords}',
      );
    }
    final result = await service.exportAllData(
      boxData: boxData,
      outputDir: BackupDirectory.persistent,
    );
    if (result.isSuccess) {
      // Await both stamp writes (#604): dropped futures hide write errors and
      // the timestamp might not be persisted before shutdown. Path first:
      // the date is the due-predicate, so a failed write must leave the next
      // check due instead of skipping the missing path forever.
      try {
        await box.put('lastAutoBackupPath', result.data);
        await box.put('lastAutoBackupDate', current.toIso8601String());
        _mainLogger.i('Auto-backup completed: ${result.data}');
      } catch (e) {
        _mainLogger.w('Auto-backup timestamp write failed', e);
      }
    } else {
      _mainLogger.w('Auto-backup export failed: ${result.error}');
    }
  } catch (e) {
    _mainLogger.w('Auto-backup check failed', e);
  }
}

Future<void> _runAutoBackupCheck() => runAutoBackupCheck();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  ErrorWidget.builder = AppErrorWidgetBuilder.build;

  PlatformDispatcher.instance.onError = (error, stack) {
    _mainLogger.e('Unhandled platform error', error, stack);
    return true;
  };

  final preRunAppResult = await initializePreRunApp();
  final preRunAppFailed = preRunAppResult.isFailure;
  if (preRunAppFailed) {
    _startupStateNotifier.value = AppStartupState.failed;
  }

  // Show splash screen immediately; run heavy init after first frame
  runApp(ProviderScope(child: StudyKingApp(preRunAppFailed: preRunAppFailed)));
}

@visibleForTesting
typedef StartupRepositoryPair = ({
  DatabaseService database,
  SettingsRepository settings,
});

/// A timeout can leave repository setup in progress. Retry shares that work,
/// including credential migration, and only the current run installs the
/// successfully initialized repositories (#3841, #3384).
@visibleForTesting
class StartupRepositories {
  /// Set by [_prepare] when an interrupted restore could not be completed
  /// or only partially migrated at startup (#3929); the caller turns it
  /// into the one-shot shell warning.
  bool restoreRecoveryWarning = false;

  Future<Result<StartupRepositoryPair>>? _initialization;
  bool _installed = false;

  Future<Result<SettingsRepository>> initialize({
    required bool Function() isCurrent,
    @visibleForTesting
    Future<Result<StartupRepositoryPair>> Function()? prepare,
  }) async {
    final initialization = _initialization ??= (prepare ?? _prepare)();
    Result<StartupRepositoryPair>? result;
    try {
      result = await initialization;
    } finally {
      // A failure or exception must leave the next Retry free to start over.
      if (result?.isSuccess != true &&
          identical(_initialization, initialization)) {
        _initialization = null;
      }
    }
    if (!isCurrent()) return _supersededStartupResult();
    if (result.isFailure) {
      return Result.failure(result.error, errorKind: result.errorKind);
    }
    final repositories = result.data!;
    if (!_installed) {
      // Publish only after successful init (#1550).
      initDatabaseService(repositories.database);
      initSettingsRepository(repositories.settings);
      _installed = true;
    }
    return Result.success(repositories.settings);
  }

  Future<Result<StartupRepositoryPair>> _prepare() async {
    // Run database migrations and open all boxes
    await HiveInitializer.initialize();

    // Complete a restore a previous launch started but a kill interrupted,
    // before any repository reads the boxes (#3929). A failure is not fatal:
    // the app must stay usable so the user can restore their backup again;
    // the journal is kept and retried on the next launch.
    final recovery = await DataBackupService().recoverPendingRestore();
    if (recovery.isFailure) {
      _mainLogger.w(
        'Could not recover an interrupted restore: ${recovery.error}',
      );
      restoreRecoveryWarning = true;
    } else if (recovery.data?.migrationError != null) {
      _mainLogger.w(
        'Interrupted restore completed, but session migration failed: '
        '${recovery.data!.migrationError}',
      );
      restoreRecoveryWarning = true;
    }

    // Initialize all repositories through DatabaseService
    final mainDb = DatabaseService(
      topicRepository: TopicRepository(),
      questionRepository: QuestionRepository(),
      attemptRepository: AttemptRepository(),
      lessonRepository: LessonRepository(),
      sessionRepository: SessionRepository(),
      subjectRepository: SubjectRepository(),
      conversationRepository: ConversationRepository(),
      tutorSessionRepository: TutorSessionRepository(),
    );
    final dbInitResult = await mainDb.init();
    if (dbInitResult.isFailure) {
      _mainLogger.w('Failed to init database: ${dbInitResult.error}');
      return Result<StartupRepositoryPair>.failure(
        dbInitResult.error ?? 'Database initialization failed',
      );
    }
    // Initialize settings repository
    final initSettingsRepo = SettingsRepository();
    final initResult = await initSettingsRepo.init();
    if (initResult.isFailure) {
      _mainLogger.w('Failed to init settings: ${initResult.error}');
      return Result<StartupRepositoryPair>.failure(
        initResult.error ?? 'Settings initialization failed',
      );
    }
    return Result.success((database: mainDb, settings: initSettingsRepo));
  }
}

/// Runs the full startup sequence and reports the outcome as a [Result]
/// (#2268). Required resources (Hive boxes, database, settings) gate
/// success: a failure in any of them returns [Result.failure] so the
/// caller keeps the error state instead of rendering the shell on top of
/// unopened boxes. A [HiveKeyUnavailableException] is rethrown instead of
/// flattened to a message, so the app shell can read its
/// [HiveKeyUnavailableException.kind] (#3403). Optional subsystems
/// (scheduler, locale persistence, secure-storage reads) log their
/// [Result] failures without failing startup.
///
/// [onSettingsLoaded] receives the persisted settings as soon as they are
/// loaded, so the caller can apply them explicitly to the settings
/// controller (#1790) instead of relying on provider creation order.
///
/// [isCurrent] reports whether this run is still the newest startup run:
/// a retry supersedes the previous run, and the superseded one must stop
/// before installing singletons or applying settings (#3384).
///
/// [notificationService] lets the caller share one service instance with the
/// rest of the app so a tap handler installed here is not replaced by a
/// later `init()` from another instance (#309). [onNotificationTap] receives
/// every notification payload (tap while running or cold-start launch).
Future<Result<void>> _runAppInitialization({
  void Function(SettingsBox)? onSettingsLoaded,
  void Function()? onRestoreRecoveryWarning,
  required bool Function() isCurrent,
  required StartupRepositories repositories,
  NotificationService? notificationService,
  Function(String?)? onNotificationTap,
}) async {
  // A retried startup supersedes this run (#3384): once a newer run has
  // started, stop before installing singletons or applying settings so
  // the late run cannot overwrite the fresh run's state.
  bool superseded() => !isCurrent();
  SettingsBox? settings;
  try {
    final initialized = await repositories.initialize(isCurrent: isCurrent);
    if (initialized.isFailure) {
      return Result<void>.failure(
        initialized.error,
        errorKind: initialized.errorKind,
      );
    }
    final initSettingsRepo = initialized.data!;
    if (repositories.restoreRecoveryWarning) {
      onRestoreRecoveryWarning?.call();
    }

    // Restore the model prices learned from catalogs in earlier runs: the
    // pricing table is process-local, so without this every launch forgot
    // them and non-built-in models fell back to the meter's default price
    // (#393). Best-effort: a missing or unreadable entry keeps the defaults.
    final restoredModelPrices = ModelPricingStore.restore();
    if (restoredModelPrices > 0) {
      _mainLogger.d('Restored $restoredModelPrices learned model prices');
    }

    // Initialize secure storage for API keys
    final secureApiKeyService = SecureApiKeyService();

    // Load saved locale. Resolved outside the profile read so the #3739
    // source reconciliation below can still render its reason in the user's
    // language when the profile cannot be loaded.
    final deviceLocale = WidgetsBinding.instance.platformDispatcher.locale;
    var initialLanguage = AppLocale.fromLocale(
      deviceLocale,
    ).locale.languageCode;
    try {
      final initProfileResult = await initSettingsRepo.getProfileData();
      if (initProfileResult.isSuccess) {
        final profile = initProfileResult.data;
        initialLanguage = resolveInitialLanguageCode(
          profile?.language,
          deviceLocale,
        );
        if (superseded()) return _supersededStartupResult();
        setInitialLanguageCode(initialLanguage);
        if (profile == null || profile.language.normalized.isEmpty) {
          // First launch ("no language chosen yet"): persist the detected
          // device language so it is never re-detected.
          final baseProfile =
              profile ?? UserProfile(id: 'default_profile', name: '');
          await persistDetectedLanguage(
            initSettingsRepo,
            baseProfile,
            initialLanguage,
          );
        }
      } else {
        _mainLogger.w('Error loading profile: ${initProfileResult.error}');
      }
    } catch (e, stackTrace) {
      _mainLogger.w('Error loading profile locale', e, stackTrace);
    }

    // #3739: a source left mid-processing by a killed process would show
    // "in progress" forever - no finally path runs on process death and
    // nothing reads those rows on the next launch. Nothing can still be
    // processing them at startup, so reconcile them once, here, before the
    // shell (and any restored prep job) can run: they become failed, which
    // is exactly the retry affordance the library already renders.
    final l10n = lookupAppLocalizations(
      AppLocale.resolveSupportedLocale(initialLanguage),
    );
    final interruptedSources = await SourceRepository()
        .reconcileInterruptedSources(
          keepSourceIds: Hive.isBoxOpen(HiveBoxNames.bulkIngestionJobs)
              ? BulkIngestionJob.queuedSourceIds(
                  Hive.box(HiveBoxNames.bulkIngestionJobs).values,
                )
              : const {},
          reason: l10n.sourceProcessingInterrupted,
        );
    if (interruptedSources.isFailure) {
      _mainLogger.w(
        'Failed to reconcile interrupted sources: '
        '${interruptedSources.error}',
      );
    } else if ((interruptedSources.data ?? 0) > 0) {
      _mainLogger.i(
        'Marked ${interruptedSources.data} interrupted source(s) as failed',
      );
    }

    // Initialize student ID service. Deliberately NOT recording
    // activity at launch: absence gates (welcome-back banner, plan
    // auto-extension) must measure against the previous session's
    // timestamp. Activity is recorded on app resume, on session
    // completion, and by the periodic in-use heartbeat instead.
    final studentIdService = StudentIdService.shared;
    final identity = await studentIdService.init();
    if (identity.isFailure) return identity;

    // Load initial settings, reading API keys from secure storage if available
    final settingsResult = await initSettingsRepo.getSettings();
    if (settingsResult.isFailure) {
      // Settings are a required startup resource: continuing with a default
      // SettingsBox rendered the shell as if the user's preferences had
      // loaded when they had not (#1550).
      _mainLogger.w('Error loading initial settings: ${settingsResult.error}');
      return Result<void>.failure(
        settingsResult.error ?? 'Settings could not be loaded',
      );
    }
    final loadedSettings = settingsResult.data;
    if (loadedSettings == null) {
      // A success without a payload is the same lie as a failure: the shell
      // would run on defaults (#1550).
      _mainLogger.w('Error loading initial settings: null payload');
      return Result<void>.failure('Settings could not be loaded');
    }
    settings = loadedSettings;
    // Hand the loaded settings to the caller, which applies them
    // explicitly to the SettingsController (#1790) so startup settings
    // do not depend on provider creation order.
    if (superseded()) return _supersededStartupResult();
    onSettingsLoaded?.call(settings);
    final secureKeyResult = await secureApiKeyService.getApiKey();
    if (secureKeyResult.isFailure) {
      _mainLogger.w(
        'Failed to load API key from secure storage: '
        '${secureKeyResult.error}',
      );
    }
    // One shared notification service: the tap handler installed here is
    // the one the plugin keeps calling, and the scheduler/settings reuse
    // this instance instead of re-initializing the plugin with an
    // unwired callback (#309).
    final appNotificationService = notificationService ?? NotificationService();
    appNotificationService.setAppLocalizations(l10n);
    if (onNotificationTap != null) {
      final notifInitResult = await appNotificationService.init(
        onNotificationTap: onNotificationTap,
      );
      if (notifInitResult.isFailure) {
        _mainLogger.w(
          'Failed to init NotificationService with tap handler: '
          '${notifInitResult.error}',
        );
      }
    }
    final secureBackupKeyResult = await secureApiKeyService.getBackupApiKey();
    if (secureBackupKeyResult.isFailure) {
      _mainLogger.w(
        'Failed to load backup API key from secure storage: '
        '${secureBackupKeyResult.error}',
      );
    }
    final jevKey = await secureApiKeyService.getForService(
      JevClassifierDescriptor.credentialService,
    );
    if (jevKey.isFailure) {
      _mainLogger.w('Could not load Jev key. Using LLM topic classification.');
    }
    if (superseded()) return _supersededStartupResult();
    _effectiveJevApiKey = ApiCredential.resolve(jevKey, _effectiveJevApiKey);
    _effectiveApiKey = ApiCredential.resolve(secureKeyResult, _effectiveApiKey);
    _effectiveBackupApiKey = ApiCredential.resolve(
      secureBackupKeyResult,
      _effectiveBackupApiKey,
    );

    // Run auto-backup check
    if (superseded()) return _supersededStartupResult();
    unawaited(_runAutoBackupCheck());

    return Result<void>.success(null);
  } on HiveKeyUnavailableException catch (e) {
    // Rethrown so the app shell can read [HiveKeyUnavailableException.kind]
    // and gate its recovery action on it (#3403); the shell converts it
    // back into the same message-only failure the user sees today.
    _mainLogger.w('Hive key unavailable during initialization', e);
    rethrow;
  } catch (e, stackTrace) {
    _mainLogger.w('Error during initialization', e, stackTrace);
    return startupFailureFor(e);
  }
}

/// Outcome of a startup run that a retry superseded (#3384): the newer run
/// owns the app state, so the old one stops without surfacing a
/// user-visible failure.
Result<T> _supersededStartupResult<T>() =>
    Result<T>.failure('Superseded by a newer startup run');

/// Maps a startup [error] to the failure [Result] shown on the startup error
/// screen.
///
/// Exceptions that already carry a user-facing message (a key-vault failure,
/// or a database written by a newer app version) keep it verbatim; anything
/// else falls back to its string form (#1698, #2417).
@visibleForTesting
Result<void> startupFailureFor(Object error) {
  if (error is HiveKeyUnavailableException) {
    return Result<void>.failure(error.message);
  }
  if (error is UnsupportedDatabaseVersionException) {
    return Result<void>.failure(error.message);
  }
  return Result<void>.failure(error.toString());
}

class _CloseDialogIntent extends Intent {
  const _CloseDialogIntent();
}

/// App keyboard shortcuts: [WidgetsApp.defaultShortcuts] merged with the
/// Escape close-dialog binding (#2075). Passing only Escape would replace
/// the entire default table, dropping Tab traversal and activation.
Map<ShortcutActivator, Intent> studyKingShortcuts() => {
  ...WidgetsApp.defaultShortcuts,
  LogicalKeySet(LogicalKeyboardKey.escape): const _CloseDialogIntent(),
};

/// App keyboard actions: [WidgetsApp.defaultActions] merged with the
/// Escape handler, so supplying the custom map does not drop the default
/// focus-traversal/activation actions (#2075). The Escape handler must
/// not capture the [StudyKingApp] build context: that context sits above
/// `MaterialApp`, so it has no `Navigator` ancestor and `Navigator.of`
/// would throw (#2072). Resolve the Navigator from the primary-focus
/// context instead.
Map<Type, Action<Intent>> studyKingActions() => {
  ...WidgetsApp.defaultActions,
  _CloseDialogIntent: CallbackAction<_CloseDialogIntent>(
    onInvoke: (_) => _closeTopRouteFromFocus(),
  ),
};

Object? _closeTopRouteFromFocus() {
  final focusContext = FocusManager.instance.primaryFocus?.context;
  if (focusContext == null) {
    _mainLogger.w('Escape pressed with no focused context; nothing to close');
    return null;
  }
  final navigator = Navigator.maybeOf(focusContext, rootNavigator: true);
  if (navigator == null || !navigator.canPop()) return null;
  navigator.pop();
  return null;
}

class DestinationData {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String tooltip;

  const DestinationData({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.tooltip,
  });
}

List<DestinationData> _buildDestinations(AppLocalizations l10n) {
  final all = [
    DestinationData(
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard,
      label: l10n.homeTab,
      tooltip: l10n.dashboard,
    ),
    DestinationData(
      icon: Icons.school_outlined,
      selectedIcon: Icons.school,
      label: l10n.subjectsTab,
      tooltip: l10n.subjects,
    ),
    DestinationData(
      icon: Icons.play_arrow_outlined,
      selectedIcon: Icons.play_arrow,
      label: l10n.practice,
      tooltip: l10n.practice,
    ),
    DestinationData(
      icon: Icons.auto_awesome_outlined,
      selectedIcon: Icons.auto_awesome,
      label: l10n.mentor,
      tooltip: l10n.mentor,
    ),
    DestinationData(
      icon: Icons.menu_book_outlined,
      selectedIcon: Icons.menu_book,
      label: l10n.focusTab,
      tooltip: l10n.focusMode,
    ),
  ];
  return all;
}

/// Visible error state for a failed or timed-out startup (#2268), so a
/// broken launch never leaves the user on a dead splash or blank window.
/// Strings come from the localization delegates installed by the splash
/// [MaterialApp] in [_StudyKingAppState.build].
class StartupErrorScreen extends StatelessWidget {
  final VoidCallback? onRetry;

  /// Destructive recovery offered only for permanent storage-key
  /// failures (#3403): deletes the unusable local key and encrypted box
  /// files, then retries startup. Null for transient failures, where the
  /// key may still become readable and nothing may be deleted (#1698).
  final VoidCallback? onResetLocalData;

  /// True while [onResetLocalData] is running: both actions are disabled
  /// so the reset cannot be started twice.
  final bool isResetting;

  /// True when the last reset attempt failed: the error screen stays up
  /// with a localized explanation instead of a raw exception string.
  final bool resetFailed;

  /// User-facing reason for the failure, when the startup code produced
  /// one (e.g. an unreadable storage key, #1698). Kept short: the full
  /// technical error stays in the logs.
  final String? detail;

  const StartupErrorScreen({
    super.key,
    this.onRetry,
    this.onResetLocalData,
    this.isResetting = false,
    this.resetFailed = false,
    this.detail,
  });

  /// Asks for an explicit typed confirmation before deleting local data.
  ///
  /// The confirm button stays disabled until the field matches
  /// [AppLocalizations.resetLocalDataConfirmWord] exactly, so the
  /// destructive path can never be triggered by a stray tap.
  Future<void> _confirmResetLocalData(BuildContext context) async {
    final confirmWord =
        AppLocalizations.of(context)?.resetLocalDataConfirmWord ?? 'RESET';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ResetLocalDataDialog(confirmWord: confirmWord),
    );
    if (!context.mounted) return;
    if (confirmed == true) onResetLocalData?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 64,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n?.somethingWentWrong ?? 'Something went wrong',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n?.errorOccurred ?? 'An error occurred. Please try again.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (detail != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    detail!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (resetFailed) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n?.resetLocalDataFailed ??
                        'Could not reset local data. Try again or restart '
                            'the app.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (onRetry != null) ...[
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: isResetting ? null : onRetry,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n?.retry ?? 'Retry'),
                  ),
                ],
                if (onResetLocalData != null) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: isResetting
                        ? null
                        : () => _confirmResetLocalData(context),
                    icon: isResetting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delete_forever_outlined),
                    label: Text(l10n?.resetLocalData ?? 'Reset local data'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Typed-confirmation dialog for the destructive local-data reset
/// (#3403). Owns its controller so it is disposed with the dialog route,
/// not while the route is still animating out.
class _ResetLocalDataDialog extends StatefulWidget {
  final String confirmWord;

  const _ResetLocalDataDialog({required this.confirmWord});

  @override
  State<_ResetLocalDataDialog> createState() => _ResetLocalDataDialogState();
}

class _ResetLocalDataDialogState extends State<_ResetLocalDataDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final matches = _controller.text.trim() == widget.confirmWord;
    return AlertDialog(
      title: Text(l10n?.resetLocalDataTitle ?? 'Reset local data?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n?.resetLocalDataBody ??
                  'This deletes the unusable local storage key and every '
                      'local data file. It cannot be undone. Export or '
                      'locate a backup first if you have one.',
            ),
            const SizedBox(height: 16),
            Text(
              l10n?.resetLocalDataTypeToConfirm(widget.confirmWord) ??
                  'Type ${widget.confirmWord} to confirm.',
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(hintText: widget.confirmWord),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n?.cancel ?? 'Cancel'),
        ),
        FilledButton(
          onPressed: matches ? () => Navigator.pop(context, true) : null,
          child: Text(l10n?.resetLocalData ?? 'Reset'),
        ),
      ],
    );
  }
}

class StudyKingApp extends ConsumerStatefulWidget {
  /// Startup work run after the first frame; defaults to the real
  /// [_runAppInitialization]. Injectable so widget tests can drive the
  /// failure/timeout paths without touching Hive (#2268).
  final StartupInitializer? startupInitializer;

  /// Re-runs the pre-`runApp` setup when the error screen's retry is pressed
  /// after that stage failed (#1435); defaults to [initializePreRunApp].
  final Future<Result<void>> Function()? preRunAppInitializer;

  /// Whether the pre-`runApp` setup (security guards, constants, Hive) has
  /// already failed for this launch, so the first frame shows the
  /// error/retry state instead of launching a doomed initialization
  /// (#1435).
  final bool preRunAppFailed;

  /// Budget for [startupInitializer]; exceeding it lands on
  /// [StartupErrorScreen] instead of hanging on the splash.
  final Duration startupTimeout;

  /// Deletes the local storage key and every encrypted box file; used by
  /// the confirmed recovery action on [StartupErrorScreen] (#3403).
  /// Defaults to [HiveInitializer.clearStorageKey]; injectable so widget
  /// tests never touch real secure storage.
  final Future<void> Function()? storageResetter;

  const StudyKingApp({
    super.key,
    this.startupInitializer,
    this.preRunAppInitializer,
    this.preRunAppFailed = false,
    this.startupTimeout = kStartupTimeout,
    this.storageResetter,
  });

  @override
  ConsumerState<StudyKingApp> createState() => _StudyKingAppState();
}

class _StudyKingAppState extends ConsumerState<StudyKingApp>
    with WidgetsBindingObserver {
  bool _providersInited = false;
  bool _initialized = false;
  bool _startupLaunched = false;
  bool _preRunAppFailed = false;
  bool _startupFailed = false;

  /// Known soon after the start: the splash then looks like the app will.
  SettingsBox? _splashSettings;
  String? _startupErrorDetail;

  /// Generation of the active startup run (#3384). A retry starts a new run,
  /// incrementing this so the previous run's late settings callback and
  /// completion are ignored instead of overwriting the fresh run's state.
  int _startupGeneration = 0;

  /// A second tap must not repeat pre-launch setup while Retry awaits it.
  bool _retryingStartup = false;

  /// Kind of the last storage-key failure, when there was one: gates the
  /// destructive reset action on [StartupErrorScreen] (#3403).
  HiveKeyFailureKind? _startupKeyFailureKind;

  /// True while the confirmed local-data reset runs; disables both
  /// startup actions so it cannot run twice.
  bool _resettingLocalData = false;

  /// True when the last reset failed: the error screen explains it in the
  /// user's language and keeps Retry available.
  bool _resetLocalDataFailed = false;

  /// The underlying reset future while it outlives [kStartupTimeout]. A
  /// Dart timeout abandons the future but cannot cancel it, so startup must
  /// not retry (and reopen boxes) until it settles (#3975).
  Future<void>? _pendingStorageReset;

  /// Set when a startup that followed a local-data reset succeeds: the
  /// shell then offers the existing backup import (#3403).
  bool _restoreEntryPending = false;

  /// Set when an interrupted restore could not be completed (or only
  /// partially migrated) at startup: the shell warns the user once so the
  /// mixed state is never silent (#3929).
  bool _restoreRecoveryWarning = false;
  StartupRunHandle? _startupHandle;
  var _repositories = StartupRepositories();
  Timer? _autoBackupTimer;

  // The single EngagementScheduler owned by engagementSchedulerProvider.
  // Tracked so init runs once per instance (including after a provider
  // invalidation) and so dispose does not construct a scheduler just to
  // tear it down.
  EngagementScheduler? _scheduler;

  /// Root navigator handle used by notification taps (#309).
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  /// Payload tapped before the main app was on screen (cold start); it is
  /// routed once the navigator exists.
  String? _pendingNotificationPayload;

  /// Routes a notification payload to its screen (#309). Called for taps
  /// while running and for the launch payload read during startup.
  void _handleNotificationPayload(String? payload) {
    final route = notificationRouteForPayload(payload);
    if (route == null) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      _pendingNotificationPayload = payload;
      return;
    }
    unawaited(navigator.pushNamed(route));
  }

  @override
  void initState() {
    super.initState();
    _preRunAppFailed = widget.preRunAppFailed;
    _startupFailed = _preRunAppFailed;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_preRunAppFailed) {
        _launchStartup();
      }
    });
  }

  /// Launches the bounded startup future with an explicit error handler
  /// (#2268): a failure [Result], a thrown error, or a timeout all land
  /// on [StartupErrorScreen]; only a successful result flips the app to
  /// ready. [_startupLaunched] prevents a second launch from racing the
  /// first (e.g. a rebuild scheduling another post-frame callback), and
  /// [_startupGeneration] marks the run as superseded once a retry starts
  /// a newer one (#3384).
  void _launchStartup() {
    if (_startupLaunched) return;
    _startupLaunched = true;
    final generation = ++_startupGeneration;
    bool isCurrent() => mounted && generation == _startupGeneration;
    _startupStateNotifier.value = AppStartupState.initializing;

    var restoreRecoveryWarning = false;
    final StartupInitializer innerInitializer =
        widget.startupInitializer ??
        ({onSettingsLoaded}) => _runAppInitialization(
          onSettingsLoaded: onSettingsLoaded,
          onRestoreRecoveryWarning: () => restoreRecoveryWarning = true,
          isCurrent: isCurrent,
          repositories: _repositories,
          notificationService: ref.read(notificationServiceProvider),
          onNotificationTap: _handleNotificationPayload,
        );
    // The real initializer rethrows a storage-key failure (#3403). Turn it
    // back into the message-only failure the screen already showed, while
    // remembering its kind so only permanent cases offer the reset action.
    HiveKeyFailureKind? keyFailureKind;
    Future<Result<void>> initializer() async {
      try {
        return await innerInitializer(
          onSettingsLoaded: (settings) {
            if (!isCurrent()) return;
            _applySavedLanguage();
            setState(() => _splashSettings = settings);
            ref
                .read(settingsProvider.notifier)
                .applyPreloadedSettings(settings);
          },
        );
      } on HiveKeyUnavailableException catch (e) {
        keyFailureKind = e.kind;
        return Result<void>.failure(e.message);
      }
    }

    _startupHandle?.cancel();
    final handle = StartupRunHandle();
    _startupHandle = handle;
    final startupFuture = runStartupWithTimeout(
      () async {
        final result = await initializer();
        if (result.isFailure) return result;
        // #1156: the box-backed LLM core services init is fired by their
        // synchronous providers; await it here so the shell only flips
        // ready once it settled, and surface a failed init as a startup
        // failure instead of running with services that cannot persist.
        try {
          await ref.read(llmCoreServicesReadyProvider.future);
        } catch (error) {
          final message = error is StateError ? error.message : '$error';
          return Result<void>.failure(message);
        }
        return result;
      },
      timeout: widget.startupTimeout,
      handle: handle,
    );
    unawaited(
      startupFuture
          .then<void>((result) {
            if (!isCurrent()) return;
            if (result.isFailure) {
              _mainLogger.w('Startup initialization failed: ${result.error}');
              _startupStateNotifier.value = AppStartupState.failed;
              setState(() {
                _startupFailed = true;
                _startupErrorDetail = result.error;
                _startupKeyFailureKind = keyFailureKind;
              });
              return;
            }
            _applySavedLanguage();
            _startupStateNotifier.value = AppStartupState.ready;
            // Startup resolves the persisted locale through
            // SettingsRepository.getProfileData() after the first frame has
            // already read the device fallback; refresh the single locale
            // source so the persisted language wins without visiting the
            // Profile screen.
            ref.invalidate(localeProvider);
            _seedProviders();
            setState(() {
              _initialized = true;
              _startupKeyFailureKind = null;
              _restoreRecoveryWarning = restoreRecoveryWarning;
            });
            _startAutoBackupTimer();
          })
          .onError((Object error, StackTrace stackTrace) {
            _mainLogger.w('Startup initialization failed', error, stackTrace);
            if (!isCurrent()) return;
            _startupStateNotifier.value = AppStartupState.failed;
            setState(() {
              _startupFailed = true;
              _startupKeyFailureKind = keyFailureKind;
            });
          }),
    );
  }

  /// The splash is built before the profile is read, and with it
  /// [localeProvider], from the language of the device. A saved language has
  /// to be handed over, or it is forgotten at every start (#3339).
  void _applySavedLanguage() {
    final code = initialLanguageCode;
    if (code == null || code.isEmpty) return;
    ref.read(localeProvider.notifier).state = AppLocale.resolveSupportedLocale(
      code,
    );
  }

  Future<void> _retryStartup() async {
    // A reset that outlived its timeout may still be closing and deleting
    // boxes; reopening them now would let the late reset tear the fresh
    // startup down (#3975).
    if (_pendingStorageReset != null || _retryingStartup) return;
    _retryingStartup = true;
    try {
      _startupLaunched = false;
      // #1156: a failed LLM core init must be re-attempted on retry; without
      // invalidation the ready provider would replay the cached error.
      ref.invalidate(llmCoreServicesReadyProvider);
      setState(() {
        _startupFailed = false;
        _initialized = false;
        _startupErrorDetail = null;
        _startupKeyFailureKind = null;
        _resetLocalDataFailed = false;
      });
      // A failure before the first frame (security guards, Hive) is not
      // re-attempted by the post-first-frame startup path, so redo that stage
      // here before relaunching (#1435).
      if (_preRunAppFailed) {
        _startupStateNotifier.value = AppStartupState.initializing;
        final preRunApp =
            await (widget.preRunAppInitializer ?? initializePreRunApp)();
        if (!mounted) return;
        if (preRunApp.isFailure) {
          _startupStateNotifier.value = AppStartupState.failed;
          setState(() {
            _startupFailed = true;
            _startupErrorDetail = preRunApp.error;
          });
          return;
        }
        _preRunAppFailed = false;
      }
      if (!mounted) return;
      _launchStartup();
    } finally {
      _retryingStartup = false;
    }
  }

  /// One-time seeding of the AI configuration providers from the values
  /// loaded during startup (#1436). Runs from the mounted-guarded startup
  /// completion instead of [build]'s post-frame callback, so a disposed
  /// state can never write providers; the done flag is set only after every
  /// write succeeded, so a partial failure is retried rather than marked
  /// done.
  void _seedProviders() {
    if (_providersInited) return;
    try {
      final settings = ref.read(settingsProvider);
      ref.read(apiKeyProvider.notifier).state = _effectiveApiKey;
      ref.read(apiBaseUrlProvider.notifier).state = settings.apiBaseUrl;
      ref.read(selectedModelProvider.notifier).state = settings.selectedModel;
      ref.read(taskModelConfigProvider.notifier).state = TaskModelConfig.decode(
        settings.taskModelConfigJson,
      );
      final providerName = settings.llmProviderName;
      if (providerName.isNotEmpty) {
        final provider = LlmProvider.tryParse(providerName);
        if (provider != null) {
          ref.read(llmProviderProvider.notifier).state = provider;
        } else {
          _mainLogger.w(
            'Unknown LLM provider "$providerName" in settings; '
            'keeping the current provider instead of guessing',
          );
          ref.read(llmProviderNameErrorProvider.notifier).state = providerName;
        }
      }
      final backupProviderName = settings.backupLlmProviderName;
      if (backupProviderName.isNotEmpty) {
        final backupProvider = LlmProvider.tryParse(backupProviderName);
        if (backupProvider != null) {
          ref.read(backupLlmProviderProvider.notifier).state = backupProvider;
        } else {
          _mainLogger.w(
            'Unknown backup LLM provider "$backupProviderName" in settings; '
            'keeping the current backup provider instead of guessing',
          );
          ref.read(llmProviderNameErrorProvider.notifier).state =
              backupProviderName;
        }
      }
      ref.read(jevApiKeyProvider.notifier).state = _effectiveJevApiKey;
      final effectiveBackupApiKey = _effectiveBackupApiKey;
      if (effectiveBackupApiKey.isNotEmpty) {
        ref.read(backupApiKeyProvider.notifier).state = effectiveBackupApiKey;
      }
      if (settings.backupBaseUrl.isNotEmpty) {
        ref.read(backupBaseUrlProvider.notifier).state = settings.backupBaseUrl;
      }
      if (settings.backupModel.isNotEmpty) {
        ref.read(backupModelProvider.notifier).state = settings.backupModel;
      }
      _providersInited = true;
    } catch (e, stackTrace) {
      _mainLogger.w('Failed to seed AI configuration providers', e, stackTrace);
    }
  }

  /// Confirmed destructive recovery for a permanent storage-key failure:
  /// delete the unusable key and box files exactly once, then retry
  /// startup. A failed clear keeps the error screen visible with the error
  /// and deletes nothing further (#3403).
  Future<void> _resetLocalData() async {
    if (_resettingLocalData || !mounted) return;
    setState(() {
      _resettingLocalData = true;
      _resetLocalDataFailed = false;
    });
    final Future<void> reset;
    try {
      reset = (widget.storageResetter ?? HiveInitializer.clearStorageKey)();
    } catch (e, stackTrace) {
      // A synchronous throw from the resetter is a failure like any other:
      // keep the error screen and re-enable both actions.
      _mainLogger.w('Failed to reset local storage', e, stackTrace);
      if (!mounted) return;
      setState(() {
        _resettingLocalData = false;
        _resetLocalDataFailed = true;
      });
      return;
    }
    var resetSucceeded = false;
    try {
      // Bounded like startup itself: the storage layer that just failed is
      // exactly the one that could hang here, and the screen must not stay
      // disabled forever (#3403). The bound only ends the *waiting*: a
      // reset that overruns it is still awaited below before anything may
      // reopen boxes (#3975).
      await reset.timeout(kStartupTimeout);
      resetSucceeded = true;
    } on TimeoutException catch (e, stackTrace) {
      _mainLogger.w('Local storage reset timed out', e, stackTrace);
      // The timeout abandons the future but does not stop the reset: it
      // keeps closing and deleting boxes. Wait for it to settle before any
      // startup may reopen them (#3975); both actions stay disabled
      // meanwhile because [_resettingLocalData] is still true.
      _pendingStorageReset = reset;
      try {
        await reset;
        resetSucceeded = true;
      } catch (lateError, lateStackTrace) {
        _mainLogger.w(
          'Timed-out local storage reset failed',
          lateError,
          lateStackTrace,
        );
      } finally {
        _pendingStorageReset = null;
      }
    } catch (e, stackTrace) {
      _mainLogger.w('Failed to reset local storage', e, stackTrace);
    }
    if (!mounted) return;
    if (!resetSucceeded) {
      setState(() {
        _resettingLocalData = false;
        _resetLocalDataFailed = true;
      });
      return;
    }
    setState(() {
      _resettingLocalData = false;
      // Fresh, empty installation: offer the existing backup import once
      // startup succeeds.
      _repositories = StartupRepositories();
      _restoreEntryPending = true;
    });
    // Fire-and-forget like master's void _retryStartup(): on this branch
    // _retryStartup is async because it re-attempts the pre-runApp stage
    // (#1435), and the reset UI must not wait on that storage layer again.
    unawaited(_retryStartup());
  }

  void _startAutoBackupTimer() {
    _autoBackupTimer?.cancel();
    _autoBackupTimer = Timer.periodic(const Duration(hours: 1), (_) {
      _runAutoBackupCheck();
      // Periodic in-use heartbeat: a long-running session must keep
      // lastActivityAt fresh so absence gates measure real days
      // since activity, not days since the app was launched.
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) {
        unawaited(StudentIdService.shared.updateLastActivity());
      }
    });
  }

  @override
  void dispose() {
    _startupHandle?.cancel();
    _autoBackupTimer?.cancel();
    // The app-level scheduler owns daily/evening/lesson timers; dispose
    // is terminal and must run with the rest of app teardown (#2270).
    final scheduler = _scheduler;
    _scheduler = null;
    scheduler?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Checkpoint the off-period prep queue before the OS may kill the
      // process (issue #2172). IdleExecutor.dispose only *schedules* its final
      // save and Riverpod's onDispose cannot await it, so the pause is the
      // last point where the write can actually be kicked off while the box
      // is still open. `exists` avoids instantiating the queue just to flush.
      if (ref.exists(idleExecutorProvider)) {
        unawaited(ref.read(idleExecutorProvider).flush());
      }
      return;
    }
    if (state == AppLifecycleState.resumed && _initialized) {
      // Timers sleep with the app: the day may have changed meanwhile.
      if (ref.exists(dayBoundaryProvider)) {
        ref.read(dayBoundaryProvider.notifier).refresh();
      }
      _runAutoBackupCheck();
      // Resuming the app is real activity: refresh lastActivityAt
      // so the welcome-back banner and absence gates clear instead
      // of staying frozen at their launch-time values.
      unawaited(StudentIdService.shared.updateLastActivity());
      // Catch up the daily nudge batch when the app returns to the
      // foreground after the check time on a day it has not run yet.
      _scheduler?.runDailyCheckCatchUpIfDue();
      // Re-apply the settings so a timezone change while the app was
      // running re-arms the daily reminder in the new zone (#1576). The
      // applied-spec dedupe keeps this a no-op when nothing changed.
      final settings = ref.read(settingsProvider);
      final scheduler = _scheduler;
      if (scheduler != null) {
        unawaited(
          scheduler.updateSettings(settings).then((result) {
            if (result.isFailure) {
              _mainLogger.w(
                'Failed to sync engagement reminder settings: ${result.error}',
              );
            }
          }),
        );
      }
    }
  }

  /// Splash/error [MaterialApp] carrying the same localization delegates
  /// and locale as the main app (#2273), so `AppLocalizations.of(context)`
  /// inside [SplashScreen]/[StartupErrorScreen] resolves instead of
  /// always falling back to English.
  Widget _buildStartupMaterialApp({
    required Locale locale,
    required Widget home,
    ThemeMode themeMode = ThemeMode.system,
  }) {
    return MaterialApp(
      locale: locale,
      debugShowCheckedModeBanner: false,
      // The splash/error screens render before settings are loaded, so the
      // app theme is applied with its defaults following the platform
      // brightness (#440). Without this the whole init window painted in
      // Flutter's default M3 purple and a dark-mode device got a light
      // splash.
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      themeMode: themeMode,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocale.supportedLocales,
      localeListResolutionCallback: AppLocale.resolveLocaleList,
      // The documented 1.0-2.0 text-scale clamp (docs/core/theme.md) must
      // hold on the startup path too: the splash/error screens render
      // before the settings-backed [AppMediaQueryOverrides] exist (#2525).
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(minScaleFactor: 1.0, maxScaleFactor: 2.0),
        ),
        child: child!,
      ),
      home: home,
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);

    if (_startupFailed) {
      // Destructive recovery only when retrying can never succeed: a
      // transient Keystore read/write failure must stay Retry-only
      // (#1698, #3403).
      final canResetLocalData = _startupKeyFailureKind?.isPermanent ?? false;
      return _buildStartupMaterialApp(
        locale: locale,
        home: StartupErrorScreen(
          onRetry: _retryStartup,
          onResetLocalData: canResetLocalData ? _resetLocalData : null,
          isResetting: _resettingLocalData,
          resetFailed: _resetLocalDataFailed,
          detail: _startupErrorDetail,
        ),
      );
    }

    if (!_initialized) {
      return _buildStartupMaterialApp(
        locale: locale,
        home: SplashScreen(
          pending: _splashSettings == null && widget.startupInitializer == null,
          interface:
              (_splashSettings?.highContrastEnabled ?? true) ||
                  MediaQuery.highContrastOf(context)
              ? AppUiStyle.standard
              : _splashSettings!.effectiveUiStyle,
        ),
        themeMode: _splashSettings?.themeModeEnum ?? ThemeMode.system,
      );
    }

    final settings = ref.watch(settingsProvider);
    // Live proactive-mentor source (#1127): `mentorServiceProvider`
    // rebuilds whenever the LLM config (key/provider/base URL/model)
    // changes, so watching it here re-pushes the current mentor into the
    // startup scheduler below instead of leaving it on the launch-time
    // API-key snapshot.
    final liveStudentId = ref.watch(studentIdValueProvider);
    final MentorService? liveMentorService = liveStudentId.isNotEmpty
        ? ref.watch(mentorServiceProvider(liveStudentId))
        : null;
    // The scheduler's only mentor use is the local wellbeing check, which
    // needs no LLM. Hand it the live mentor even without a usable key so
    // keyless students still get late-night/streak/inactivity nudges
    // (#3343); LLM-backed mentor chat gates itself on `hasApiKey` at its
    // own call sites.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // engagementSchedulerProvider owns the single EngagementScheduler:
      // apply settings before init() (init delivers the weekly digest and
      // runs the first lesson check, #474), then init once per instance.
      final scheduler = ref.read(engagementSchedulerProvider);
      final settingsResult = await scheduler.updateSettings(settings);
      if (settingsResult.isFailure) {
        _mainLogger.w(
          'Failed to sync engagement reminder settings: ${settingsResult.error}',
        );
      }
      if (!identical(_scheduler, scheduler)) {
        final initResult = await scheduler.init();
        if (initResult.isFailure) {
          _mainLogger.w(
            'Failed to init EngagementScheduler: ${initResult.error}',
          );
        } else {
          _scheduler = scheduler;
        }
      }
      if (liveStudentId.isNotEmpty) {
        scheduler.updateMentorService(liveMentorService);
      }
      // Arm the periodic proactive-trigger evaluation (streak/revision/
      // pre-lesson) so nudges fire while the app runs without opening chat.
      // Idempotent: an existing timer is replaced, and a disposed scheduler
      // is a no-op.
      await scheduler.startProactiveTriggerChecks();
    });

    // A payload tapped during startup (cold start from a notification) is
    // delivered once the root navigator is mounted (#309).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = _pendingNotificationPayload;
      if (pending != null && _navigatorKey.currentState != null) {
        _pendingNotificationPayload = null;
        _handleNotificationPayload(pending);
      }
    });

    final systemBoldText = MediaQuery.boldTextOf(context) || settings.boldText;
    final systemHighContrast = MediaQuery.highContrastOf(context);

    final effectiveFontSize = settings.fontSize.clamp(
      UiConfig.minFontSize,
      UiConfig.maxFontSize,
    );

    final useHighContrast = systemHighContrast || settings.highContrastEnabled;
    // High contrast wins: an accessibility setting must not lose to a
    // decorative one.
    final uiStyle = useHighContrast
        ? AppUiStyle.standard
        : settings.effectiveUiStyle;
    // Radii are read outside ThemeData too, so the switch is set before the
    // tree below rebuilds with the new theme.
    AppRadius.squareCorners = uiStyle != AppUiStyle.standard;
    if (settings.experimentalModeEnabled &&
        locale.languageCode == AppLocale.zh.locale.languageCode) {
      unawaited(R99Han.load());
    }

    ThemeData themeFor(Brightness brightness) => switch (uiStyle) {
      AppUiStyle.archive1999 => AppTheme.archive1999Theme(
        brightness: brightness,
        fontSize: effectiveFontSize,
        largeTouchTargets: settings.largeTouchTargets,
      ),
      AppUiStyle.city2077 => AppTheme.city2077Theme(
        brightness: brightness,
        fontSize: effectiveFontSize,
        largeTouchTargets: settings.largeTouchTargets,
      ),
      AppUiStyle.standard =>
        brightness == Brightness.light
            ? AppTheme.lightTheme(
                fontSize: effectiveFontSize,
                largeTouchTargets: settings.largeTouchTargets,
              )
            : AppTheme.darkTheme(
                fontSize: effectiveFontSize,
                largeTouchTargets: settings.largeTouchTargets,
              ),
    };

    return MaterialApp(
      navigatorKey: _navigatorKey,
      locale: locale,
      // onGenerateTitle's context sits below this MaterialApp, inside its
      // localization delegates, so appTitle resolves in the active
      // locale instead of always falling back to English (#2273). The
      // previous `title:` read AppLocalizations from the StudyKingApp
      // element above the MaterialApp, where it is always null.
      onGenerateTitle: (context) =>
          AppLocalizations.of(context)?.appTitle ?? 'StudyKing',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocale.supportedLocales,
      localeListResolutionCallback: AppLocale.resolveLocaleList,
      builder: (context, child) {
        // App-root error boundary (#856): a build error below falls back
        // here with retry instead of a dead global error widget; the
        // per-tab boundary in MainScreen catches first for tab content.
        return ErrorBoundary(
          child: AppMediaQueryOverrides(
            boldText: systemBoldText,
            highContrast: useHighContrast,
            disableAnimations:
                settings.reduceMotion ||
                MediaQuery.disableAnimationsOf(context),
            child: AppMessenger(child: R99Stage(child: child!)),
          ),
        );
      },
      scrollBehavior: const _AppScrollBehavior(),
      shortcuts: studyKingShortcuts(),
      actions: studyKingActions(),
      theme: useHighContrast
          ? AppTheme.highContrastLightTheme(
              fontSize: effectiveFontSize,
              largeTouchTargets: settings.largeTouchTargets,
            )
          : themeFor(Brightness.light),
      darkTheme: useHighContrast
          ? AppTheme.highContrastDarkTheme(
              fontSize: effectiveFontSize,
              largeTouchTargets: settings.largeTouchTargets,
            )
          : themeFor(Brightness.dark),
      themeMode: settings.themeModeEnum,
      home: MainScreen(
        restoreBackupPrompt: _restoreEntryPending,
        onRestorePromptShown: () {
          if (_restoreEntryPending && mounted) {
            setState(() => _restoreEntryPending = false);
          }
        },
        restoreRecoveryWarning: _restoreRecoveryWarning,
        onRestoreRecoveryWarningShown: () {
          if (_restoreRecoveryWarning && mounted) {
            setState(() => _restoreRecoveryWarning = false);
          }
        },
      ),
      onGenerateRoute: (settings) =>
          onGenerateRoute(settings, ref.read(studentIdServiceProvider)),
    );
  }
}

/// Propagates app-level accessibility overrides into [MediaQuery] for the
/// whole subtree, so widgets branching on e.g. [MediaQuery.highContrastOf]
/// see the in-app setting, not only the system value.
class AppMediaQueryOverrides extends StatelessWidget {
  final bool boldText;
  final bool highContrast;
  final bool disableAnimations;
  final Widget child;

  const AppMediaQueryOverrides({
    super.key,
    required this.boldText,
    required this.highContrast,
    required this.disableAnimations,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        boldText: boldText,
        highContrast: highContrast,
        disableAnimations: disableAnimations,
        // Documented contract (docs/core/theme.md): the combined system
        // text scale is clamped to the 1.0–2.0 range.
        textScaler: MediaQuery.textScalerOf(
          context,
        ).clamp(minScaleFactor: 1.0, maxScaleFactor: 2.0),
      ),
      child: child,
    );
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return child;
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return Scrollbar(controller: details.controller, child: child);
    }
  }

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.unknown,
  };
}

Future<bool?> showPlanExtensionDialog(
  BuildContext context,
  AppLocalizations l10n,
  int daysSinceLastActivity,
) => showDialog<bool>(
  context: context,
  builder: (ctx2) => AlertDialog(
    title: Text(l10n.absenceDetectedTitle),
    content: Text(l10n.welcomeBackDays(daysSinceLastActivity)),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx2, false),
        child: Text(l10n.noThanks),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(ctx2, true),
        child: Text(l10n.catchUpExtend(daysSinceLastActivity)),
      ),
    ],
  ),
);

Future<String?> showOrphanedSessionDialog(
  BuildContext context,
  AppLocalizations l10n,
  String topicTitle,
  String timeStr,
) => showDialog<String>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(l10n.orphanedSessionFound),
    content: Text(l10n.orphanedSessionMessage(topicTitle, timeStr)),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx, 'dismiss'),
        child: Text(l10n.dismiss),
      ),
      TextButton(
        onPressed: () => Navigator.pop(ctx, 'discard'),
        child: Text(l10n.discardAndExit),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(ctx, 'resume'),
        child: Text(l10n.resume),
      ),
    ],
  ),
);

class MainScreen extends ConsumerStatefulWidget {
  final String? fixedStudentId;

  /// Offers the existing backup import after a startup that followed a
  /// confirmed local-data reset (#3403). One-shot: shown once from
  /// [_MainScreenState.initState]'s first-launch work, then reported
  /// through [onRestorePromptShown] so the owner clears its flag.
  final bool restoreBackupPrompt;

  /// Called right after the restore prompt is shown, so the owning app
  /// state can consume its pending flag.
  final VoidCallback? onRestorePromptShown;

  /// Warns once that an interrupted restore could not be completed (or only
  /// partially migrated) at startup, so the user knows a backup restore may
  /// be needed (#3929). One-shot like [restoreBackupPrompt].
  final bool restoreRecoveryWarning;

  /// Called right after the recovery warning is shown, so the owning app
  /// state can consume its pending flag.
  final VoidCallback? onRestoreRecoveryWarningShown;

  const MainScreen({
    super.key,
    this.fixedStudentId,
    this.restoreBackupPrompt = false,
    this.onRestorePromptShown,
    this.restoreRecoveryWarning = false,
    this.onRestoreRecoveryWarningShown,
  });

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  /// Whether the API-key banner is eligible to show at all (persisted
  /// dismissal prefs allow it). Actual visibility is derived in [build]
  /// from the live API key, so saving a key hides the banner immediately
  /// and removing it brings the banner back (#994).
  bool _apiKeyBannerEligible = false;
  bool _apiKeyBannerDismissed = false;
  static const String _bannerDismissedTimeKey = 'apiKeyBannerDismissedTime';
  static const String _bannerPermanentlyDismissedKey =
      'apiKeyBannerPermanentlyDismissed';

  /// Settings-box key holding the ids of interrupted lessons the student
  /// chose to dismiss, so the orphan dialog does not re-prompt them every
  /// launch (#4156).
  static const String _orphanedSessionDismissedIdsKey =
      'orphanedSessionDismissedIds';

  final _navigatorKeys = List.generate(5, (_) => GlobalKey<NavigatorState>());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // First-launch work may open the onboarding dialog (a fresh install
      // after a reset has no profile); the restore prompts must come after
      // it, or their snackbars would expire behind the modal barrier.
      await _handleFirstLaunch();
      if (!mounted) return;
      if (widget.restoreRecoveryWarning) {
        _showRestoreRecoveryWarning();
        widget.onRestoreRecoveryWarningShown?.call();
      }
      if (!widget.restoreBackupPrompt) return;
      _showRestoreBackupPrompt();
      widget.onRestorePromptShown?.call();
    });
  }

  /// Locale last seeded into [l10nProvider]. The seed is deferred to a
  /// post-frame and only runs when the locale actually changed (#2201),
  /// instead of registering a new callback on every build.
  String? _seededLocaleName;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    final localeName = l10n.localeName;
    if (_seededLocaleName == localeName) return;
    _seededLocaleName = localeName;
    // The engagement scheduler already listens to l10nProvider
    // (app_providers.dart), so seeding the provider is enough.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(l10nProvider.notifier).state = l10n;
    });
  }

  /// Persists an API-key banner dismissal through the settings repository
  /// (#1706) instead of writing Hive directly from the tap handler. The
  /// banner is hidden only after the write actually succeeded; a failed
  /// write is logged and keeps it visible, so the dismissal is retried
  /// instead of silently reappearing on the next launch.
  Future<void> _persistBannerDismissal(String key, Object value) async {
    final result = await ref
        .read(settingsProvider.notifier)
        .setApiKeyBannerDismissed(key, value);
    if (result.isFailure) {
      _mainLogger.w(
        'Failed to persist banner dismissal for key $key: ${result.error}',
      );
      return;
    }
    if (mounted) {
      setState(() => _apiKeyBannerDismissed = true);
    }
  }

  Future<void> _handleFirstLaunch() async {
    if (!mounted) return;
    try {
      final result = await ref
          .read(onboardingServiceProvider)
          .isOnboardingNeeded();
      final isFirst = result.data ?? false;
      if (isFirst && mounted) {
        // Onboarding pops with `true` on completion; stay on this
        // shell (its dashboard tab is already underneath) instead of
        // pushing a second Dashboard route.
        await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const OnboardingDialog(),
        );
        // Shown with the first launch only; onboarding is not repeated (#3992).
        if (mounted) {
          await showDialog<void>(
            context: context,
            builder: (_) => const LocalDataNotice(),
          );
        }
      }

      if (mounted) {
        // Guarded banner read (#2272): a closed settings box must not
        // throw here and skip the orphaned-session / plan-extension
        // checks below. The read is isolated so its failure only skips
        // the banner decision, never the later startup checks.
        try {
          if (Hive.isBoxOpen(HiveBoxNames.settings)) {
            final settingsBox = Hive.box(HiveBoxNames.settings);
            final permanentlyDismissed =
                settingsBox.get(
                      _bannerPermanentlyDismissedKey,
                      defaultValue: false,
                    )
                    as bool;
            final dismissedTime =
                settingsBox.get(_bannerDismissedTimeKey) as int?;
            // Not keyed on the current API key: `build` derives visibility
            // from the live key, so this one-shot check only resolves the
            // persisted dismissal prefs (#994).
            final eligible =
                !permanentlyDismissed &&
                (dismissedTime == null ||
                    DateTime.now().millisecondsSinceEpoch - dismissedTime >
                        Timeouts.week.inMilliseconds);
            if (eligible && mounted) {
              setState(() => _apiKeyBannerEligible = true);
            }
          } else {
            _mainLogger.w(
              'Settings box is not open; skipping API-key banner check',
            );
          }
        } catch (e, stackTrace) {
          _mainLogger.w('Failed to read API-key banner state', e, stackTrace);
        }
      }

      if (mounted) {
        await _checkOrphanedSessions();
      }

      if (mounted) {
        await _checkPlanAutoExtension();
      }
    } catch (e) {
      _mainLogger.w('_handleFirstLaunch failed', e);
    }
  }

  /// Startup warning for an interrupted restore that could not be completed
  /// (#3929): points the user at the backup import instead of letting a
  /// possibly mixed data state stay silent.
  void _showRestoreRecoveryWarning() {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          l10n?.restoreRecoveryIncomplete ??
              'An interrupted restore could not be completed. Some data may '
                  'be missing - restore your latest backup from Settings if '
                  'needed.',
        ),
        duration: const Duration(seconds: 15),
        action: SnackBarAction(
          label: l10n?.restoreBackup ?? 'Restore backup',
          onPressed: () => Navigator.pushNamed(
            context,
            AppRoutes.settings,
            arguments: const SettingsScreenArgs(openBackupImport: true),
          ),
        ),
      ),
    );
  }

  /// Post-reset restore entry (#3403): reuses the Settings screen's
  /// existing Backup & Restore import through a route argument instead of
  /// reimplementing the importer here.
  void _showRestoreBackupPrompt() {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          l10n?.localDataResetRestoreHint ??
              'Local data was reset. You can restore a backup if you have '
                  'one.',
        ),
        duration: const Duration(seconds: 15),
        action: SnackBarAction(
          label: l10n?.restoreBackup ?? 'Restore backup',
          onPressed: () => Navigator.pushNamed(
            context,
            AppRoutes.settings,
            arguments: const SettingsScreenArgs(openBackupImport: true),
          ),
        ),
      ),
    );
  }

  Future<void> _checkPlanAutoExtension() async {
    try {
      // The absence gate needs the persisted device activity tracked by
      // StudentIdService. A forced [MainScreen.fixedStudentId] is a test
      // seam with no such history, so skip the check rather than reach the
      // singleton the seam exists to avoid (#1566).
      final fixedStudentId = widget.fixedStudentId;
      if (fixedStudentId != null && fixedStudentId.isNotEmpty) return;

      final daysSinceLastActivity = ref
          .read(studentIdServiceProvider)
          .getDaysSinceLastActivity();
      if (daysSinceLastActivity < 7) return;

      final l10n = AppLocalizations.of(context);
      if (l10n == null) return;

      final studentId = _resolveStudentId();
      if (studentId.trim().isEmpty) {
        _mainLogger.w('Skipping plan extension without a student id'); // #602
        return;
      }
      // The provider-built service carries the app's locale, clock and
      // repository wiring; a bare `PlannerService()` would silently drop
      // them (#2649).
      final plannerService = ref.read(plannerServiceProvider);
      final planResult = await plannerService.loadExistingPlan();
      if (planResult.isFailure) {
        _mainLogger.w('Failed to load plan for extension: ${planResult.error}');
        return;
      }
      final plan = planResult.data;
      if (plan == null) return;

      if (!mounted) return;
      final needsExtension = await showPlanExtensionDialog(
        context,
        l10n,
        daysSinceLastActivity,
      );

      if (needsExtension == true && mounted) {
        // extendPlan reports "no daily plans" / failed save as a failure
        // Result; discarding it made a failed catch-up look successful
        // (#2649).
        final extendResult = await plannerService.planService.extendPlan(
          studentId,
          daysSinceLastActivity,
        );
        if (extendResult.isFailure) {
          _mainLogger.w('Failed to extend plan: ${extendResult.error}');
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(l10n.failedToExtendPlan)));
          }
        }
      }
    } catch (e) {
      _mainLogger.w('Plan auto-extension check failed: $e');
    }
  }

  Future<void> _checkOrphanedSessions() async {
    try {
      final db = ref.read(databaseProvider);
      // Honor the fixed-id seam instead of always resolving the singleton:
      // tests pass fixedStudentId precisely so no Hive-backed service is
      // touched (#1566). Use the shell's student-id seam like the
      // neighbouring checks: reading studentIdProvider here aborted the
      // check on a closed settings box (#2272) and ignored
      // MainScreen.fixedStudentId in widget tests (#2647).
      final studentId = _resolveStudentId();
      final activeResult = await db.tutorSessionRepository.getActiveSessions(
        studentId,
      );
      // A failed lookup is not an empty recovery list (#601).
      if (activeResult.isFailure) {
        _mainLogger.w('Failed to query active sessions: ${activeResult.error}');
        if (!mounted) return;
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.somethingWentWrong),
            action: SnackBarAction(
              label: l10n.retry,
              onPressed: _checkOrphanedSessions,
            ),
          ),
        );
        return;
      }
      final activeSessions = activeResult.data ?? [];
      if (activeSessions.isEmpty || !mounted) return;

      // Hide the sessions the student already dismissed and prune dismissals
      // whose session is no longer active, so the stored list stays bounded.
      final activeIds = activeSessions.map((s) => s.id).toSet();
      final storedDismissed = _readDismissedOrphanSessionIds();
      final dismissed = storedDismissed
          .where(activeIds.contains)
          .toList(growable: false);
      if (dismissed.length != storedDismissed.length) {
        await _writeDismissedOrphanSessionIds(dismissed);
      }
      final sessions = activeSessions
          .where((s) => !dismissed.contains(s.id))
          .toList();
      if (sessions.isEmpty || !mounted) return;

      // Several sessions can be in progress; pick the newest deterministically
      // instead of trusting list order (box order is insertion order).
      final session = newestBy(sessions, at: (s) => s.startTime);
      if (session == null) return;
      final l10n =
          AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('en'));
      final timeStr = DateFormat.jm(
        l10n.localeName,
      ).format(session.startTime.toLocal());

      final action = await showOrphanedSessionDialog(
        context,
        l10n,
        session.topicTitle,
        timeStr,
      );

      if (!mounted) return;
      switch (action) {
        case 'resume':
          // No longer dismissed once the student resumes it.
          if (dismissed.contains(session.id)) {
            await _writeDismissedOrphanSessionIds(
              dismissed.where((id) => id != session.id).toList(),
            );
          }
          if (!mounted) return;
          await Navigator.of(context).pushNamed(
            AppRoutes.tutor,
            arguments: TutorArgs(
              topicId: session.topicId,
              topicTitle: session.topicTitle,
              subjectId: session.subjectId,
              durationMinutes: session.plannedDurationMinutes,
              lessonId: session.lessonId,
              resumeSessionId: session.id,
            ),
          );
        case 'dismiss':
          // Persist the dismissal so the same lesson is not offered again on
          // every launch (#4156).
          await _writeDismissedOrphanSessionIds([...dismissed, session.id]);
        case 'discard':
          await _cancelOrphanedSession(
            db.tutorSessionRepository,
            session,
            l10n,
          );
      }
    } catch (e) {
      _mainLogger.w('Orphaned session cleanup check failed: $e');
    }
  }

  /// Ids of interrupted lessons the student dismissed, read from the settings
  /// box so the orphan dialog stops re-prompting them every launch (#4156).
  List<String> _readDismissedOrphanSessionIds() {
    final result = ref
        .read(settingsRepositoryProvider)
        .readAuxiliaryValue(
          _orphanedSessionDismissedIdsKey,
          defaultValue: const <dynamic>[],
        );
    if (result.isFailure) {
      _mainLogger.w(
        'Failed to read dismissed orphan session ids: ${result.error}',
      );
      return const [];
    }
    return (result.data ?? const <dynamic>[]).whereType<String>().toList();
  }

  Future<void> _writeDismissedOrphanSessionIds(List<String> ids) async {
    final result = await ref
        .read(settingsRepositoryProvider)
        .saveAuxiliaryValue(_orphanedSessionDismissedIdsKey, ids);
    if (result.isFailure) {
      _mainLogger.w(
        'Failed to persist dismissed orphan session ids: ${result.error}',
      );
    }
  }

  /// Persists the discard of an orphaned session and keeps the dialog state
  /// honest: a failed write is surfaced with a retry instead of silently
  /// coming back as the same "Incomplete Lesson Found" dialog on the next
  /// launch (#2650).
  Future<void> _cancelOrphanedSession(
    TutorSessionRepository repository,
    TutorSession session,
    AppLocalizations l10n,
  ) async {
    final cancelled = session.copyWith(
      status: SessionStatus.cancelled,
      endTime: DateTime.now(),
    );
    final saveResult = await repository.saveSession(cancelled);
    if (saveResult.isSuccess) {
      // The booked planner row is a separate record (#3662): restore it so
      // the lost lesson is reschedulable instead of staying inProgress
      // forever now that its tutor session is discarded.
      final plannerService = ref.read(plannerServiceProvider);
      final restoreResult = await plannerService
          .restoreBookedLessonForTutorSession(session.id);
      if (restoreResult.isFailure) {
        _mainLogger.w(
          'Failed to restore the booked lesson for discarded tutor session '
          '${session.id}',
          restoreResult.error,
        );
      }
      return;
    }
    _mainLogger.w(
      'Failed to persist orphaned session cancel: ${saveResult.error}',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.failedToSaveSession(saveResult.error ?? '')),
        action: SnackBarAction(
          label: l10n.retry,
          onPressed: () => _cancelOrphanedSession(repository, session, l10n),
        ),
      ),
    );
  }

  /// The student id for this shell: the [MainScreen.fixedStudentId] test
  /// seam wins, otherwise the shared service through its provider. A
  /// failed read is logged and yields '' instead of being swallowed as a
  /// silent empty id (#2647).
  String _resolveStudentId() {
    final fixed = widget.fixedStudentId;
    if (fixed != null && fixed.isNotEmpty) return fixed;
    final result = ref.read(studentIdServiceProvider).getStudentId();
    if (result.isFailure) {
      _mainLogger.w('Failed to read student id: ${result.error}');
      return '';
    }
    return result.data ?? '';
  }

  void _openFirstPage(ShellTab tab) {
    final navigator = _navigatorKeys[tab.index].currentState;
    if (ref.read(shellTabProvider) == tab) {
      if (navigator == null) return;
      if (_topOf(navigator)?.isFirst ?? false) {
        ref.read(shellTabReselectedProvider.notifier).state = ShellTabRequest(
          tab,
        );
      } else {
        unawaited(_popToFirst(navigator));
      }
      return;
    }
    // Nobody sees the hidden tab, so its pages just go. One that asks before
    // it is left, like a running session, stays.
    while (navigator != null) {
      final top = _topOf(navigator);
      if (top == null ||
          top.isFirst ||
          top.popDisposition == RoutePopDisposition.doNotPop) {
        break;
      }
      navigator.removeRoute(top);
    }
    ref.read(shellTabProvider.notifier).state = tab;
  }

  Future<void> _popToFirst(NavigatorState navigator) async {
    while (navigator.mounted && navigator.canPop()) {
      final top = _topOf(navigator);
      await navigator.maybePop();
      // It asks first, or has refused.
      if (!navigator.mounted || _topOf(navigator) == top) return;
    }
  }

  Route<dynamic>? _topOf(NavigatorState navigator) {
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  List<Widget> _buildTabNavigators(int selectedIndex) {
    return [
      TabNavigator(
        key: const ValueKey('tab_dashboard'),
        rootScreen: DashboardScreen(studentId: _resolveStudentId()),
        navigatorKey: _navigatorKeys[0],
        isActive: selectedIndex == 0,
      ),
      TabNavigator(
        key: const ValueKey('tab_subjects'),
        rootScreen: const SubjectListScreen(),
        navigatorKey: _navigatorKeys[1],
        isActive: selectedIndex == 1,
      ),
      TabNavigator(
        key: const ValueKey('tab_practice'),
        rootScreen: const PracticeScreen(),
        navigatorKey: _navigatorKeys[2],
        isActive: selectedIndex == 2,
      ),
      TabNavigator(
        key: const ValueKey('tab_mentor'),
        rootScreen: const MentorScreen(),
        navigatorKey: _navigatorKeys[3],
        isActive: selectedIndex == 3,
      ),
      TabNavigator(
        key: const ValueKey('tab_study'),
        rootScreen: const FocusTimerScreen(),
        navigatorKey: _navigatorKeys[4],
        isActive: selectedIndex == 4,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = ref.watch(shellTabProvider).index;
    // Rebuilt per frame so each TabNavigator knows whether it is the active
    // tab (#3366); the GlobalKeys keep every tab's NavigatorState alive.
    final tabNavigators = _buildTabNavigators(selectedIndex);
    ref.listen(shellTabRequestProvider, (_, request) {
      if (request != null) _openFirstPage(request.tab);
    });

    // Derived live from the key provider (#994): the banner disappears as
    // soon as a key is saved and reappears if it is removed again, instead
    // of staying up until manually dismissed. The capability decision comes
    // from the configuration so keyless local providers (Ollama) never see
    // the banner (#419).
    final apiKey = ref.watch(apiKeyProvider);
    final providerConfig = LlmConfiguration(
      provider: ref.watch(llmProviderProvider),
      credential: apiKey,
      baseUrl: ref.watch(apiBaseUrlProvider),
    );

    // Keep every tab's Navigator mounted (#2635): replacing the child (the
    // old AnimatedSwitcher/KeyedSubtree) disposed the outgoing tab's stack
    // after the switch animation, so a route pushed in tab A was lost once
    // the user visited tab B and came back. Offstage hides without
    // unmounting, TickerMode parks animation work in hidden tabs, and
    // ExcludeFocus keeps hidden tabs out of the focus tree (the same
    // semantics IndexedStack applies). This trades the 200 ms switch
    // animation for stack preservation.
    final bodyContent = Builder(
      builder: (context) {
        // Where there is a room the old tab stays until it is turned away.
        final shown = R99PageTurn.shownOf(context) ?? {selectedIndex};
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < tabNavigators.length; i++)
              Offstage(
                offstage: !shown.contains(i),
                child: TickerMode(
                  enabled: shown.contains(i),
                  child: ExcludeFocus(
                    excluding: i != selectedIndex,
                    child: IgnorePointer(
                      ignoring: i != selectedIndex,
                      child: R99Place(
                        cover: i == ShellTab.home.index,
                        page: i,
                        // Per-tab error boundary (#856): a build error
                        // inside a tab shows the retryable fallback in the
                        // tab body while the shell navigation keeps working.
                        child: ErrorBoundary(
                          child: RepaintBoundary(child: tabNavigators[i]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );

    final focusRemaining = hasRoomBehind(context)
        ? ref.watch(focusCountdownProvider)
        : null;
    final settingsLoadState = ref.watch(settingsLoadStateProvider);
    return ValueListenableBuilder<SettingsLoadState>(
      valueListenable: settingsLoadState,
      builder: (context, loadState, _) => StudyKingShell(
        selectedIndex: selectedIndex,
        onSelected: (index) {
          // The tab that is open already goes back to its first page.
          if (index == selectedIndex) {
            _openFirstPage(ShellTab.values[index]);
          } else {
            ref.read(shellTabProvider.notifier).state = ShellTab.values[index];
          }
        },
        bodyContent: bodyContent,
        focusRemaining: focusRemaining,
        // A failed settings load (#2646) renders above the API-key banner:
        // running on defaults is the more fundamental problem, and both can
        // be active at once.
        banner:
            loadState.isError ||
                (_apiKeyBannerEligible &&
                    !_apiKeyBannerDismissed &&
                    !providerConfig.canUseProvider)
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SettingsLoadErrorBanner(),
                  if (_apiKeyBannerEligible &&
                      !_apiKeyBannerDismissed &&
                      !providerConfig.canUseProvider)
                    ApiKeyBanner(
                      onDismiss: () {
                        unawaited(
                          _persistBannerDismissal(
                            _bannerDismissedTimeKey,
                            DateTime.now().millisecondsSinceEpoch,
                          ),
                        );
                      },
                      onDontShowAgain: () {
                        unawaited(
                          _persistBannerDismissal(
                            _bannerPermanentlyDismissedKey,
                            true,
                          ),
                        );
                      },
                    ),
                ],
              )
            : null,
      ),
    );
  }
}

/// Shared navigation chrome. Destinations use the same indices at all widths.
class StudyKingShell extends StatelessWidget {
  const StudyKingShell({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.bodyContent,
    this.banner,
    this.focusRemaining,
    this.clock = DateTime.now,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget bodyContent;
  final Widget? banner;

  /// What is left of a running focus session. Only an interface with a room
  /// shows it outside the page of the timer.
  final Countdown? focusRemaining;

  /// Local wall clock; injected by golden tests so rooms and rails are
  /// deterministic.
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) => R99Cover(builder: _build);

  /// The names of the destinations with their icons.
  static List<N77Item> _keys(List<DestinationData> destinations) => [
    for (final d in destinations)
      (icon: d.icon, selectedIcon: d.selectedIcon, label: d.label),
  ];

  /// `entered` says whether a page lies over home.
  Widget _build(BuildContext context, bool entered) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final thickness = Theme.of(context).dividerTheme.thickness ?? 1;
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    final plain = archive == null && city == null;
    final isWideScreen =
        ResponsiveUtils.breakpointOf(context).isTablet ||
        plain && ResponsiveUtils.isShortLandscape(context);
    final roomy = hasRoomBehind(context);
    final destinations = _buildDestinations(l10n);
    // Only home is a cover. The other tabs are read, beside their figure, and
    // so are the pages opened on home.
    final page = selectedIndex == ShellTab.home.index && !entered
        ? R99Page.cover
        : R99Page.sheet;
    final railWidth = !isWideScreen
        ? 0.0
        : city != null
        ? N77Rail.widthIn(context)
        : R99Rail.widthIn(context);
    final running = switch (focusRemaining) {
      final left? => (ShellTab.focus.index, left),
      null => null,
    };
    final media = MediaQuery.of(context);
    final aside = R99Room.asideIn(media.size, railWidth);
    final band = R99Room.bandIn(
      media.size,
      railWidth,
      typing: media.viewInsets.bottom > 0,
    );
    // The banner lies on the sheet as well, so then it makes the space.
    final tab = R99Plan(
      active: roomy,
      rail: railWidth,
      aside: aside,
      band: band == 0 || banner != null ? 0 : band + media.padding.top,
      child: R99PageTurn(
        page: roomy ? selectedIndex : null,
        cover: entered ? null : ShellTab.home.index,
        aside: aside,
        child: bodyContent,
      ),
    );
    final chrome = Semantics(
      explicitChildNodes: true,
      child: Scaffold(
        // With the banner visible it is the first child of the body, so it
        // must consume the top inset itself; SafeArea also removes that
        // inset from the subtree, so the tab AppBars below do not add the
        // status-bar height a second time (#2667). Without a banner the
        // inset is left for each tab's AppBar, as before.
        body: SafeArea(
          top: banner != null,
          bottom: false,
          left: false,
          right: false,
          child: Column(
            children: [
              if (banner != null) ...[
                SizedBox(height: !roomy || page == R99Page.cover ? 0 : band),
                banner!,
              ],
              Expanded(
                child: isWideScreen
                    ? Row(
                        children: [
                          if (archive != null)
                            R99Rail(
                              style: archive,
                              selectedIndex: selectedIndex,
                              onSelected: onSelected,
                              year: clock().year,
                              running: running,
                              items: [for (final d in destinations) d.label],
                            )
                          else if (city != null)
                            N77Rail(
                              style: city,
                              selectedIndex: selectedIndex,
                              onSelected: onSelected,
                              running: running,
                              items: _keys(destinations),
                              clock: clock,
                            )
                          else
                            NavigationRail(
                              selectedIndex: selectedIndex,
                              onDestinationSelected: onSelected,
                              scrollable: true,
                              labelType: NavigationRailLabelType.all,
                              destinations: destinations.map((d) {
                                return NavigationRailDestination(
                                  icon: Icon(d.icon),
                                  selectedIcon: Icon(d.selectedIcon),
                                  label: Tooltip(
                                    message: d.tooltip,
                                    child: SizedBox(
                                      width: MediaQuery.textScalerOf(
                                        context,
                                      ).scale(96).clamp(96, 156),
                                      child: Text(
                                        d.label,
                                        maxLines: 2,
                                        textAlign: TextAlign.center,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          // Nothing divides the rail from the room it is in.
                          if (!roomy)
                            VerticalDivider(
                              width: thickness,
                              thickness: thickness,
                            ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                var media = MediaQuery.of(context);
                                // The rail already keeps clear of the notch.
                                if (plain) {
                                  final rtl =
                                      Directionality.of(context) ==
                                      TextDirection.rtl;
                                  media = media.removePadding(
                                    removeLeft: !rtl,
                                    removeRight: rtl,
                                  );
                                }
                                return MediaQuery(
                                  data: media.copyWith(
                                    size: Size(
                                      constraints.maxWidth,
                                      media.size.height,
                                    ),
                                  ),
                                  child: tab,
                                );
                              },
                            ),
                          ),
                        ],
                      )
                    : tab,
              ),
            ],
          ),
        ),
        bottomNavigationBar: isWideScreen
            ? null
            // The same edge the rail has, on the side facing the page (#295).
            : DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                      width: Theme.of(context).dividerTheme.thickness ?? 1,
                    ),
                  ),
                ),
                // Flutter caps the labels of the bar at 1.3x, so they can all
                // stay (#266). The name shown on a long press is not capped
                // (#3422).
                child: _withLight(
                  city,
                  destinations.length,
                  NavigationBar(
                    selectedIndex: selectedIndex,
                    onDestinationSelected: onSelected,
                    labelBehavior:
                        NavigationDestinationLabelBehavior.alwaysShow,
                    destinations: [
                      for (final (index, d) in destinations.indexed)
                        NavigationDestination(
                          icon: _withRemaining(index, Icon(d.icon)),
                          selectedIcon: _withRemaining(
                            index,
                            Icon(d.selectedIcon),
                          ),
                          tooltip: d.tooltip,
                          label: d.label,
                        ),
                    ],
                  ),
                ),
              ),
      ),
    );
    // The page keeps its place in the tree when the interface changes.
    final sunk = R99Cover.maybeOf(context)?.sunk;
    return R99Conductor(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (archive != null)
            R99Room(
              style: archive,
              plate: R99Plate.values[selectedIndex],
              page: page,
              railWidth: railWidth,
              remaining: focusRemaining,
              sunk: sunk,
              clock: clock,
            )
          else if (city != null)
            N77Room(
              style: city,
              thing: selectedIndex,
              page: page,
              railWidth: railWidth,
              remaining: focusRemaining,
              sunk: sunk,
              pose: R99Cover.maybeOf(context)?.pose,
              stand: R99Cover.maybeOf(context)?.stand,
              foot: R99Cover.maybeOf(context)?.foot,
              clock: clock,
            ),
          KeyedSubtree(key: const ValueKey('shell-chrome'), child: chrome),
        ],
      ),
    );
  }

  /// The bottom bar, which tells the room when a finger lies on it.
  Widget _withLight(N77Style? city, int count, Widget bar) => R99Touch(
    child: city == null
        ? bar
        : N77BarLight(
            style: city,
            index: selectedIndex,
            count: count,
            child: bar,
          ),
  );

  /// The minutes that are left, on the icon of the focus tab.
  Widget _withRemaining(int index, Widget icon) {
    final focusRemaining = this.focusRemaining;
    if (focusRemaining == null || index != ShellTab.focus.index) return icon;
    return ValueListenableBuilder(
      valueListenable: focusRemaining,
      builder: (context, left, child) {
        final archive = R99Style.maybeOf(context);
        final city = N77Style.maybeOf(context);
        if (left == null || archive == null && city == null) return child!;
        return Badge(
          backgroundColor: archive?.accent ?? city?.signal,
          textColor: archive?.onAccent ?? city?.onSignal,
          // Beside the icon, which stays whole.
          alignment: AlignmentDirectional.topEnd,
          offset: const Offset(16, -5),
          label: Text(
            AppLocalizations.of(
              context,
            )!.minutesShort((left.inSeconds / 60).ceil()),
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: TextScaleRole.label.maxScaleFactor),
          ),
          child: child,
        );
      },
      child: icon,
    );
  }
}
