import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/generated/app_localizations.dart';
import 'core/config/locale_config.dart';
import 'core/utils/logger.dart';
import 'core/errors/result.dart';
import 'core/utils/error_boundary.dart';
import 'core/theme/app_theme.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'core/providers/app_providers.dart';
import 'core/services/llm/llm_chat_service.dart';
import 'core/providers/llm_providers.dart';
import 'core/providers/ai_config_provider.dart';
import 'core/services/secure_api_key_service.dart';
import 'core/constants/app_constants.dart';
import 'core/utils/responsive.dart';
import 'core/data/data.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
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
import 'core/routes/tab_navigator.dart';
import 'core/services/engagement_scheduler.dart';
import 'core/services/study_progress_tracker.dart';
import 'core/services/mastery_graph_service.dart';
import 'core/services/plan_adherence_orchestrator.dart';
import 'core/data/repositories/engagement_nudge_repository.dart';
import 'core/data/repositories/plan_adherence_repository.dart';
import 'features/planner/services/planner_service.dart';
import 'features/subjects/presentation/subject_list_screen.dart';
import 'features/practice/presentation/screens/practice_screen.dart';
import 'features/mentor/presentation/mentor_screen.dart';
import 'features/mentor/services/mentor_service.dart';
import 'features/settings/data/models/settings_box.dart';
import 'features/settings/data/models/user_profile_model.dart';
import 'core/utils/string_extensions.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/focus_mode/presentation/focus_timer_screen.dart';
import 'features/onboarding/providers/onboarding_providers.dart';
import 'features/onboarding/presentation/onboarding_dialog.dart';
import 'core/widgets/splash_screen.dart';

final Logger _mainLogger = const Logger('App');

EngagementScheduler? _engagementScheduler;
ApiCredential _effectiveApiKey = const ApiCredential('');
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

final _startupStateNotifier =
    ValueNotifier<AppStartupState>(AppStartupState.initializing);

AppStartupState get startupState => _startupStateNotifier.value;
ValueNotifier<AppStartupState> get startupStateNotifier =>
    _startupStateNotifier;

/// Set when the guarded pre-`runApp` setup in [main] failed (#2268), so
/// the first frame can render the error state instead of launching an
/// initialization that is doomed to fail on unopened boxes.
bool _preRunAppFailed = false;

/// Startup work the app shell runs after the first frame. Returns a
/// [Result] so required-resource failures are reported as values, never
/// as a discarded success.
typedef StartupInitializer = Future<Result<void>> Function();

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
  StartupInitializer initializer, {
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

EngagementScheduler? getEngagementScheduler() => _engagementScheduler;

/// Resolves the initial language code at startup.
///
/// A non-empty [savedLanguage] (returning user) always wins. Otherwise
/// (first launch: no profile, or a profile whose language is still unset)
/// the device locale is mapped onto a supported [AppLocale] so it can be
/// persisted once and never re-detected.
String resolveInitialLanguageCode(String? savedLanguage, Locale deviceLocale) {
  final saved = savedLanguage?.normalized ?? '';
  if (saved.isNotEmpty) return saved;
  return AppLocale.fromLocale(deviceLocale).locale.languageCode;
}

Future<void> _runAutoBackupCheck() async {
  try {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return;
    final box = Hive.box(HiveBoxNames.settings);
    final intervalDays =
        box.get('autoBackupIntervalDays', defaultValue: 0) as int;
    if (intervalDays <= 0) return;
    final lastBackupStr =
        box.get('lastAutoBackupDate', defaultValue: '') as String;
    if (lastBackupStr.isEmpty) return;
    final lastBackup = DateTime.tryParse(lastBackupStr);
    if (lastBackup == null) return;
    final nextBackup = lastBackup.add(Duration(days: intervalDays));
    if (DateTime.now().isAfter(nextBackup)) {
      final backupService = DataBackupService();
      final boxData = backupService.collectAllBoxData();
      boxData.remove(HiveBoxNames.settings);
      if (kIsWeb) {
        box.put('lastAutoBackupDate', DateTime.now().toIso8601String());
        _mainLogger.i('Auto-backup skipped: not supported on web');
      } else {
        final result = await backupService.exportAllData(
          boxData: boxData,
          outputDir: 'persistent',
        );
        if (result.isSuccess) {
          box.put('lastAutoBackupDate', DateTime.now().toIso8601String());
          box.put('lastAutoBackupPath', result.data);
          _mainLogger.i('Auto-backup completed: ${result.data}');
        }
      }
    }
  } catch (e) {
    _mainLogger.w('Auto-backup check failed', e);
  }
}

/// Builds an [LlmConfiguration] from persisted [SettingsBox] values for
/// constructing the [MentorService] used by the [EngagementScheduler].
LlmConfiguration? _buildLlmConfigFromSettings(SettingsBox settings) {
  final apiKey = _effectiveApiKey;
  final providerName = settings.llmProviderName.isNotEmpty
      ? settings.llmProviderName
      : 'openRouter';
  final provider = LlmProvider.values.firstWhere(
    (p) => p.name == providerName,
    orElse: () => LlmProvider.openRouter,
  );
  if (apiKey.isEmpty && provider != LlmProvider.ollama) return null;
  final modelId = settings.selectedModel;
  LlmProvider? backupProvider;
  ApiCredential? backupApiKey;
  String? backupBaseUrl;
  String? backupModel;
  if (settings.backupLlmProviderName.isNotEmpty) {
    backupProvider = LlmProvider.values.firstWhere(
      (p) => p.name == settings.backupLlmProviderName,
      orElse: () => LlmProvider.openRouter,
    );
    backupApiKey = _effectiveBackupApiKey;
    backupBaseUrl = settings.backupBaseUrl;
    backupModel = settings.backupModel;
  }
  return LlmConfiguration(
    provider: provider,
    credential: apiKey,
    baseUrl: settings.apiBaseUrl,
    model: modelId,
    requestTimeout: Duration(
      seconds: settings.requestTimeoutSeconds.clamp(30, 300).toInt(),
    ),
    backupProvider: backupProvider,
    backupCredential: backupApiKey?.isNotEmpty == true ? backupApiKey : null,
    backupBaseUrl: backupBaseUrl?.isNotEmpty == true ? backupBaseUrl : null,
    backupModel: backupModel?.isNotEmpty == true ? backupModel : null,
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  ErrorWidget.builder = AppErrorWidgetBuilder.build;

  PlatformDispatcher.instance.onError = (error, stack) {
    _mainLogger.e('Unhandled platform error', error, stack);
    return true;
  };

  // Guard the pre-runApp setup (#2268): a failure here must still reach
  // runApp so the user sees the startup error state instead of a blank
  // window. The timeout keeps a hung storage init from blocking launch.
  try {
    SecurityConfig.enforceStartupGuards();
    AppConstants.initialize();
    await Hive.initFlutter().timeout(kPreRunAppTimeout);
  } catch (e, stackTrace) {
    _mainLogger.e('Pre-launch initialization failed', e, stackTrace);
    _preRunAppFailed = true;
    _startupStateNotifier.value = AppStartupState.failed;
  }

  // Show splash screen immediately; run heavy init after first frame
  runApp(ProviderScope(child: StudyKingApp()));
}

/// Runs the full startup sequence and reports the outcome as a [Result]
/// (#2268). Required resources (Hive boxes, database, settings) gate
/// success: a failure in any of them returns [Result.failure] so the
/// caller keeps the error state instead of rendering the shell on top of
/// unopened boxes. Optional subsystems (scheduler, locale persistence,
/// secure-storage reads) log their [Result] failures without failing
/// startup.
///
/// [onSettingsLoaded] receives the persisted settings as soon as they are
/// loaded, so the caller can apply them explicitly to the settings
/// controller (#1790) instead of relying on provider creation order.
Future<Result<void>> _runAppInitialization({
  void Function(SettingsBox)? onSettingsLoaded,
}) async {
  SettingsBox? settings;
  try {
    // Run database migrations and open all boxes
    await HiveInitializer.initialize();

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
    initDatabaseService(mainDb);
    if (dbInitResult.isFailure) {
      _mainLogger.w('Failed to init database: ${dbInitResult.error}');
      return Result<void>.failure(
        dbInitResult.error ?? 'Database initialization failed',
      );
    }

    // Initialize settings repository
    final initSettingsRepo = SettingsRepository();
    initSettingsRepository(initSettingsRepo);
    final initResult = await initSettingsRepo.init();
    if (initResult.isFailure) {
      _mainLogger.w('Failed to init settings: ${initResult.error}');
      return Result<void>.failure(
        initResult.error ?? 'Settings initialization failed',
      );
    }

    // Initialize secure storage for API keys
    final secureApiKeyService = SecureApiKeyService();


    // Load saved locale
    try {
      final initProfileResult = await initSettingsRepo.getProfileData();
      if (initProfileResult.isSuccess) {
        final profile = initProfileResult.data;
        final deviceLocale =
            WidgetsBinding.instance.platformDispatcher.locale;
        final initialLanguage = resolveInitialLanguageCode(
          profile?.language,
          deviceLocale,
        );
        setInitialLanguageCode(initialLanguage);
        if (profile == null || profile.language.normalized.isEmpty) {
          // First launch ("no language chosen yet"): persist the detected
          // device language so it is never re-detected.
          final baseProfile =
              profile ?? UserProfile(id: 'default_profile', name: '');
          final saveProfileResult = await initSettingsRepo.saveProfileData(
            baseProfile.copyWith(language: initialLanguage),
          );
          if (saveProfileResult.isFailure) {
            _mainLogger.w(
              'Failed to auto-save detected language: '
              '${saveProfileResult.error}',
            );
          } else {
            _mainLogger.w('Auto-saved detected language: $initialLanguage');
          }
        }
      } else {
        _mainLogger.w('Error loading profile: ${initProfileResult.error}');
      }
    } catch (e, stackTrace) {
      _mainLogger.w('Error loading profile locale', e, stackTrace);
    }

    // Initialize student ID service
    final studentIdService = StudentIdService.shared;
    await studentIdService.init();
    await studentIdService.updateLastActivity();

    // Load initial settings, reading API keys from secure storage if available
    var settingsResult = await initSettingsRepo.getSettings();
    if (settingsResult.isSuccess) {
      settings = settingsResult.data!;
      // Hand the loaded settings to the caller, which applies them
      // explicitly to the SettingsController (#1790) so startup settings
      // do not depend on provider creation order.
      onSettingsLoaded?.call(settings);
      final secureKeyResult = await secureApiKeyService.getApiKey();
      if (secureKeyResult.isFailure) {
        _mainLogger.w(
          'Failed to load API key from secure storage: '
          '${secureKeyResult.error}',
        );
      }
      final secureBackupKeyResult =
          await secureApiKeyService.getBackupApiKey();
      if (secureBackupKeyResult.isFailure) {
        _mainLogger.w(
          'Failed to load backup API key from secure storage: '
          '${secureBackupKeyResult.error}',
        );
      }
      _effectiveApiKey=ApiCredential(secureKeyResult.data ?? '');
      _effectiveBackupApiKey=ApiCredential(secureBackupKeyResult.data ?? '');
    } else {
      _mainLogger.w('Error loading initial settings: ${settingsResult.error}');
    }

    try {
      final masteryService = MasteryGraphService();
      _mainLogger.w(
        'Using English locale fallback for EngagementScheduler during startup',
      );
      final defaultL10n = lookupAppLocalizations(const Locale('en'));

      // Build LLM config + MentorService so proactive wellbeing nudges can fire
      // from the daily check timer (Vision: mentor off-period engagement).
      final config = settings != null
          ? _buildLlmConfigFromSettings(settings)
          : null;
      // Both the proactive MentorService and the EngagementScheduler must
      // address the persisted student; falling back to the scheduler's
      // `'default'` id silently attributes every nudge to a student that
      // never exists.
      final schedulerStudentId =
          studentIdService.getStudentId().data ??
          EngagementSchedulerConfig.fallbackStudentId;
      MentorService? mentorService;
      if (config != null) {
        final provider = config.provider;
        final modelId = config.model.isNotEmpty
            ? config.model
            : defaultModelForProvider(provider);
        final llmService = LlmService(config: config)
          ..setStudentId(schedulerStudentId);
        mentorService = MentorService(
          database: mainDb,
          llmService: llmService,
          masteryService: masteryService,
          progressTracker: StudyProgressTracker(
            attemptRepo: mainDb.attemptRepository,
            masteryService: masteryService,
            sessionRepo: mainDb.sessionRepository,
            questionRepo: mainDb.questionRepository,
            l10n: defaultL10n,
          ),
          modelId: modelId,
          studentId: schedulerStudentId,
          plannerService: PlannerService(l10n: defaultL10n),
          nudgeRepo: EngagementNudgeRepository(),
          sessionRepository: mainDb.sessionRepository,
          localeName: 'en',
        );
      }

      final schedulerRef = EngagementScheduler(
        tracker: StudyProgressTracker(
          attemptRepo: mainDb.attemptRepository,
          masteryService: masteryService,
          sessionRepo: mainDb.sessionRepository,
          questionRepo: mainDb.questionRepository,
          l10n: defaultL10n,
        ),
        masteryService: masteryService,
        nudgeRepository: EngagementNudgeRepository(),
        adherenceRepository: PlanAdherenceRepository(),
        planOrchestrator: PlanAdherenceOrchestrator(l10n: defaultL10n),
        sessionRepository: mainDb.sessionRepository,
        plannerService: PlannerService(l10n: defaultL10n),
        mentorService: mentorService,
        config: EngagementSchedulerConfig(studentId: schedulerStudentId),
        l10n: defaultL10n,
      );
      final schedulerInitResult = await schedulerRef.init();
      if (schedulerInitResult.isFailure) {
        _mainLogger.w(
          'Failed to init EngagementScheduler: ${schedulerInitResult.error}',
        );
        schedulerRef.dispose();
      } else {
        _engagementScheduler = schedulerRef;
        if (settings != null) {
          await schedulerRef.updateSettings(settings);
        }
      }
    } catch (e, stackTrace) {
      _mainLogger.w('Failed to init EngagementScheduler', e, stackTrace);
    }

    // Run auto-backup check
    unawaited(_runAutoBackupCheck());

    return Result<void>.success(null);
  } catch (e, stackTrace) {
    _mainLogger.w('Error during initialization', e, stackTrace);
    return Result<void>.failure(e.toString());
  }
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

  const StartupErrorScreen({super.key, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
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
              if (onRetry != null) ...[
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n?.retry ?? 'Retry'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class StudyKingApp extends ConsumerStatefulWidget {
  /// Startup work run after the first frame; defaults to the real
  /// [_runAppInitialization]. Injectable so widget tests can drive the
  /// failure/timeout paths without touching Hive (#2268).
  final StartupInitializer? startupInitializer;

  /// Budget for [startupInitializer]; exceeding it lands on
  /// [StartupErrorScreen] instead of hanging on the splash.
  final Duration startupTimeout;

  const StudyKingApp({
    super.key,
    this.startupInitializer,
    this.startupTimeout = kStartupTimeout,
  });

  @override
  ConsumerState<StudyKingApp> createState() => _StudyKingAppState();
}

class _StudyKingAppState extends ConsumerState<StudyKingApp>
    with WidgetsBindingObserver {
  bool _providersInited = false;
  bool _initialized = false;
  bool _startupLaunched = false;
  bool _startupFailed = _preRunAppFailed;
  StartupRunHandle? _startupHandle;
  Timer? _autoBackupTimer;

  @override
  void initState() {
    super.initState();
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
  /// first (e.g. a rebuild scheduling another post-frame callback).
  void _launchStartup() {
    if (_startupLaunched) return;
    _startupLaunched = true;
    _startupStateNotifier.value = AppStartupState.initializing;

    final initializer = widget.startupInitializer ??
        () => _runAppInitialization(
              onSettingsLoaded: (settings) {
                if (!mounted) return;
                ref
                    .read(settingsProvider.notifier)
                    .applyPreloadedSettings(settings);
              },
            );
    final handle = StartupRunHandle();
    _startupHandle = handle;
    final startupFuture = runStartupWithTimeout(
      initializer,
      timeout: widget.startupTimeout,
      handle: handle,
    );
    unawaited(
      startupFuture
          .then<void>((result) {
            if (!mounted) return;
            if (result.isFailure) {
              _mainLogger.w(
                'Startup initialization failed: ${result.error}',
              );
              _startupStateNotifier.value = AppStartupState.failed;
              setState(() => _startupFailed = true);
              return;
            }
            _startupStateNotifier.value = AppStartupState.ready;
            setState(() => _initialized = true);
            _startAutoBackupTimer();
          })
          .onError((Object error, StackTrace stackTrace) {
            _mainLogger.w('Startup initialization failed', error, stackTrace);
            if (!mounted) return;
            _startupStateNotifier.value = AppStartupState.failed;
            setState(() => _startupFailed = true);
          }),
    );
  }

  void _retryStartup() {
    _startupLaunched = false;
    setState(() {
      _startupFailed = false;
      _initialized = false;
    });
    _launchStartup();
  }

  void _startAutoBackupTimer() {
    _autoBackupTimer?.cancel();
    _autoBackupTimer = Timer.periodic(const Duration(hours: 1), (_) {
      _runAutoBackupCheck();
    });
  }

  @override
  void dispose() {
    _startupHandle?.cancel();
    _autoBackupTimer?.cancel();
    // The app-level scheduler owns daily/evening/lesson timers; dispose
    // is terminal and must run with the rest of app teardown (#2270).
    _engagementScheduler?.dispose();
    _engagementScheduler = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _initialized) {
      _runAutoBackupCheck();
    }
  }

  /// Splash/error [MaterialApp] carrying the same localization delegates
  /// and locale as the main app (#2273), so `AppLocalizations.of(context)`
  /// inside [SplashScreen]/[StartupErrorScreen] resolves instead of
  /// always falling back to English.
  Widget _buildStartupMaterialApp({
    required Locale locale,
    required Widget home,
  }) {
    return MaterialApp(
      locale: locale,
      debugShowCheckedModeBanner: false,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocale.supportedLocales,
      localeResolutionCallback: AppLocale.resolveLocale,
      home: home,
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);

    if (_startupFailed) {
      return _buildStartupMaterialApp(
        locale: locale,
        home: StartupErrorScreen(onRetry: _retryStartup),
      );
    }

    if (!_initialized) {
      return _buildStartupMaterialApp(
        locale: locale,
        home: const SplashScreen(),
      );
    }

    final settings = ref.watch(settingsProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _engagementScheduler?.updateSettings(settings);
      if (!_providersInited) {
        _providersInited = true;
        ref.read(apiKeyProvider.notifier).state = _effectiveApiKey;
        ref.read(apiBaseUrlProvider.notifier).state = settings.apiBaseUrl;
        ref.read(selectedModelProvider.notifier).state = settings.selectedModel;
        final providerName = settings.llmProviderName;
        if (providerName.isNotEmpty) {
          ref.read(llmProviderProvider.notifier).state = LlmProvider.values
              .firstWhere(
                (p) => p.name == providerName,
                orElse: () => LlmProvider.openRouter,
              );
        }
        final backupProviderName = settings.backupLlmProviderName;
        if (backupProviderName.isNotEmpty) {
          ref.read(backupLlmProviderProvider.notifier).state = LlmProvider
              .values
              .firstWhere(
                (p) => p.name == backupProviderName,
                orElse: () => LlmProvider.openRouter,
              );
        }
        final effectiveBackupApiKey = _effectiveBackupApiKey;
        if (effectiveBackupApiKey.isNotEmpty) {
          ref.read(backupApiKeyProvider.notifier).state = effectiveBackupApiKey;
        }
        if (settings.backupBaseUrl.isNotEmpty) {
          ref.read(backupBaseUrlProvider.notifier).state =
              settings.backupBaseUrl;
        }
        if (settings.backupModel.isNotEmpty) {
          ref.read(backupModelProvider.notifier).state = settings.backupModel;
        }
        markAiConfigReady();
      }
    });

    final systemBoldText = MediaQuery.boldTextOf(context) || settings.boldText;
    final systemHighContrast = MediaQuery.highContrastOf(context);

    final effectiveFontSize = settings.fontSize.clamp(
      UiConfig.minFontSize,
      UiConfig.maxFontSize,
    );

    final useHighContrast = systemHighContrast || settings.highContrastEnabled;

    return MaterialApp(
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
      localeResolutionCallback: AppLocale.resolveLocale,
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
            child: child!,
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
          : AppTheme.lightTheme(
              fontSize: effectiveFontSize,
              largeTouchTargets: settings.largeTouchTargets,
            ),
      darkTheme: useHighContrast
          ? AppTheme.highContrastDarkTheme(
              fontSize: effectiveFontSize,
              largeTouchTargets: settings.largeTouchTargets,
            )
          : AppTheme.darkTheme(
              fontSize: effectiveFontSize,
              largeTouchTargets: settings.largeTouchTargets,
            ),
      themeMode: settings.themeModeEnum,
      home: const MainScreen(),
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
        textScaler: MediaQuery.textScalerOf(context).clamp(
          minScaleFactor: 1.0,
          maxScaleFactor: 2.0,
        ),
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

class MainScreen extends ConsumerStatefulWidget {
  final String? fixedStudentId;

  const MainScreen({super.key, this.fixedStudentId});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  int _selectedIndex = 0;
  bool _showApiKeyBanner = false;
  bool _apiKeyBannerDismissed = false;
  static const String _bannerDismissedTimeKey = 'apiKeyBannerDismissedTime';
  static const String _bannerPermanentlyDismissedKey =
      'apiKeyBannerPermanentlyDismissed';

  final _navigatorKeys = List.generate(5, (_) => GlobalKey<NavigatorState>());
  late final List<Widget> _tabNavigators;

  @override
  void initState() {
    super.initState();
    _tabNavigators = _buildTabNavigators();
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleFirstLaunch());
  }

  /// Persists an API-key banner dismissal (#2272): guards the settings
  /// box with `Hive.isBoxOpen`, awaits the write, and logs failures
  /// instead of throwing from the tap handler or silently discarding a
  /// failed `put`. The banner hides regardless of the write outcome.
  Future<void> _persistBannerDismissal(String key, Object value) async {
    if (mounted) {
      setState(() => _apiKeyBannerDismissed = true);
    }
    try {
      if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
        _mainLogger.w(
          'Settings box is not open; cannot persist banner dismissal '
          'for key $key',
        );
        return;
      }
      await Hive.box(HiveBoxNames.settings).put(key, value);
    } catch (e, stackTrace) {
      _mainLogger.w(
        'Failed to persist banner dismissal for key $key',
        e,
        stackTrace,
      );
    }
  }

  Future<void> _handleFirstLaunch() async {
    try {
      final result = await ref
          .read(onboardingServiceProvider)
          .isOnboardingNeeded();
      final isFirst = result.data ?? false;
      if (isFirst && mounted) {
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => const OnboardingDialog(),
        );
      }

      if (mounted) {
        // Guarded banner read (#2272): a closed settings box must not
        // throw here and skip the orphaned-session / plan-extension
        // checks below. The read is isolated so its failure only skips
        // the banner decision, never the later startup checks.
        try {
          if (Hive.isBoxOpen(HiveBoxNames.settings)) {
            final settingsBox = Hive.box(HiveBoxNames.settings);
            final apiKey = ref.read(apiKeyProvider);
            final permanentlyDismissed =
                settingsBox.get(
                      _bannerPermanentlyDismissedKey,
                      defaultValue: false,
                    )
                    as bool;
            final dismissedTime =
                settingsBox.get(_bannerDismissedTimeKey) as int?;
            final shouldShow =
                apiKey.isEmpty &&
                !permanentlyDismissed &&
                (dismissedTime == null ||
                    DateTime.now().millisecondsSinceEpoch - dismissedTime >
                        Timeouts.week.inMilliseconds);
            if (shouldShow && mounted) {
              setState(() => _showApiKeyBanner = true);
            }
          } else {
            _mainLogger.w(
              'Settings box is not open; skipping API-key banner check',
            );
          }
        } catch (e, stackTrace) {
          _mainLogger.w(
            'Failed to read API-key banner state',
            e,
            stackTrace,
          );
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

  Future<void> _checkPlanAutoExtension() async {
    try {
      final daysSinceLastActivity = StudentIdService.shared
          .getDaysSinceLastActivity();
      if (daysSinceLastActivity < 7) return;

      final l10n = AppLocalizations.of(context);
      if (l10n == null) return;

      final studentId = StudentIdService.shared.getStudentId().data ?? '';
      final plannerService = PlannerService();
      final planResult = await plannerService.loadExistingPlan();
      final plan = planResult.data;
      if (plan == null) return;

      if (!mounted) return;
      final needsExtension = await showDialog<bool>(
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

      if (needsExtension == true && mounted) {
        await plannerService.planService.extendPlan(
          studentId,
          daysSinceLastActivity,
        );
      }
    } catch (e) {
      _mainLogger.w('Plan auto-extension check failed: $e');
    }
  }

  Future<void> _checkOrphanedSessions() async {
    try {
      final db = ref.read(databaseProvider);
      final activeResult = await db.tutorSessionRepository.getActiveSessions();
      final sessions = activeResult.data ?? [];
      if (sessions.isEmpty || !mounted) return;

      final session = sessions.first;
      final l10n = AppLocalizations.of(context)!;
      final timeStr = DateFormat.jm(
        l10n.localeName,
      ).format(session.startTime.toLocal());

      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.orphanedSessionFound),
          content: Text(
            l10n.orphanedSessionMessage(session.topicTitle, timeStr),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'dismiss'),
              child: Text(l10n.dismiss),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: Text(l10n.discardAndExit),
            ),
          ],
        ),
      );

      if (action == 'discard' && mounted) {
        final cancelled = session.copyWith(
          status: SessionStatus.cancelled,
          endTime: DateTime.now(),
        );
        await db.tutorSessionRepository.saveSession(cancelled);
      }
    } catch (e) {
      _mainLogger.w('Orphaned session cleanup check failed: $e');
    }
  }

  List<Widget> _buildTabNavigators() {
    return [
      TabNavigator(
        key: const ValueKey('tab_dashboard'),
        rootScreen: DashboardScreen(
          studentId: StudentIdService.shared.getStudentId().data ?? '',
        ),
        navigatorKey: _navigatorKeys[0],
      ),
      TabNavigator(
        key: const ValueKey('tab_subjects'),
        rootScreen: const SubjectListScreen(),
        navigatorKey: _navigatorKeys[1],
      ),
      TabNavigator(
        key: const ValueKey('tab_practice'),
        rootScreen: const PracticeScreen(),
        navigatorKey: _navigatorKeys[2],
      ),
      TabNavigator(
        key: const ValueKey('tab_mentor'),
        rootScreen: const MentorScreen(),
        navigatorKey: _navigatorKeys[3],
      ),
      TabNavigator(
        key: const ValueKey('tab_study'),
        rootScreen: const FocusTimerScreen(),
        navigatorKey: _navigatorKeys[4],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    final reduceMotion =
        ref.watch(settingsProvider).reduceMotion ||
        MediaQuery.disableAnimationsOf(context);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _engagementScheduler?.updateLocalization(l10n);
      ref.read(l10nProvider.notifier).state = l10n;
    });

    // Per-tab error boundary (#856): a build error inside a tab shows the
    // retryable fallback in the tab body while the shell navigation keeps
    // working. KeyedSubtree keeps the boundary per-tab (fresh on switch).
    final bodyContent = reduceMotion
        ? KeyedSubtree(
            key: ValueKey(_selectedIndex),
            child: ErrorBoundary(
              child: RepaintBoundary(child: _tabNavigators[_selectedIndex]),
            ),
          )
        : AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeIn,
            switchOutCurve: Curves.easeOut,
            child: KeyedSubtree(
              key: ValueKey(_selectedIndex),
              child: ErrorBoundary(
                child: RepaintBoundary(child: _tabNavigators[_selectedIndex]),
              ),
            ),
          );

    return StudyKingShell(
      selectedIndex: _selectedIndex,
      onSelected: (index) => setState(() => _selectedIndex = index),
      bodyContent: bodyContent,
      banner: _showApiKeyBanner && !_apiKeyBannerDismissed
          ? ApiKeyBanner(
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
                  _persistBannerDismissal(_bannerPermanentlyDismissedKey, true),
                );
              },
            )
          : null,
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
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget bodyContent;
  final Widget? banner;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isWideScreen = ResponsiveUtils.breakpointOf(context).isTablet;
    final thickness = Theme.of(context).dividerTheme.thickness ?? 1;
    return Semantics(
      explicitChildNodes: true,
      child: Scaffold(
        body: Column(
          children: [
            if (banner != null) banner!,
            Expanded(
              child: isWideScreen
                  ? Row(
                      children: [
                        NavigationRail(
                          selectedIndex: selectedIndex,
                          onDestinationSelected: onSelected,
                          scrollable: true,
                          labelType: NavigationRailLabelType.all,
                          destinations: _buildDestinations(l10n).map((d) {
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
                        VerticalDivider(width: thickness, thickness: thickness),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final media = MediaQuery.of(context);
                              return MediaQuery(
                                data: media.copyWith(
                                  size: Size(
                                    constraints.maxWidth,
                                    media.size.height,
                                  ),
                                ),
                                child: bodyContent,
                              );
                            },
                          ),
                        ),
                      ],
                    )
                  : bodyContent,
            ),
          ],
        ),
        bottomNavigationBar: isWideScreen
            ? null
            : MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.35,
                child: NavigationBar(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onSelected,
                  labelBehavior: MediaQuery.textScalerOf(context).scale(14) > 18
                      ? NavigationDestinationLabelBehavior.onlyShowSelected
                      : NavigationDestinationLabelBehavior.alwaysShow,
                  destinations: _buildDestinations(l10n).map((d) {
                    return NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      tooltip: d.tooltip,
                      label: d.label,
                    );
                  }).toList(),
                ),
              ),
      ),
    );
  }
}
