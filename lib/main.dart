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
final _appInitNotifier = ValueNotifier<bool>(false);

/// Whether app initialization (Hive, DB, etc.) has completed.
/// Widgets can listen to this to switch from splash to main screen.
bool get isAppInitialized => _appInitNotifier.value;
ValueNotifier<bool> get appInitNotifier => _appInitNotifier;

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

/// Whether [provider] needs a user-supplied API key.
///
/// Ollama runs locally and is explicitly allowed an empty key (see
/// `LlmService`), so it is the keyless provider; every other provider is
/// cloud-hosted and needs a key. Mirrors the rule already applied in
/// `_buildLlmConfigFromSettings` and the API-config screen.
bool providerRequiresApiKey(LlmProvider provider) =>
    provider != LlmProvider.ollama;

/// Whether the "API key needed" banner should show (#2668).
///
/// The banner only makes sense when the active provider actually needs a
/// key: a keyless local (Ollama) user must never be asked for a key they
/// do not need, while a cloud user without a key still gets the banner.
/// The permanent-dismiss and one-week snooze rules are unchanged.
bool shouldShowApiKeyBanner({
  required LlmProvider provider,
  required bool hasApiKey,
  required bool permanentlyDismissed,
  required int? dismissedTimeMs,
  required int nowMs,
}) {
  if (!providerRequiresApiKey(provider)) return false;
  if (hasApiKey || permanentlyDismissed) return false;
  if (dismissedTimeMs == null) return true;
  return nowMs - dismissedTimeMs > Timeouts.week.inMilliseconds;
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

  SecurityConfig.enforceStartupGuards();
  AppConstants.initialize();

  await Hive.initFlutter();

  // Show splash screen immediately; run heavy init after first frame
  runApp(ProviderScope(child: StudyKingApp()));
}

Future<void> _runAppInitialization(StudyKingApp appEntry) async {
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
    if (dbInitResult.isFailure) {
      _mainLogger.w('Failed to init database: ${dbInitResult.error}');
    }
    initDatabaseService(mainDb);

    // Initialize settings repository
    final initSettingsRepo = SettingsRepository();
    initSettingsRepository(initSettingsRepo);
    final initResult = await initSettingsRepo.init();
    if (initResult.isFailure) {
      _mainLogger.w('Failed to init settings: ${initResult.error}');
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
          await initSettingsRepo.saveProfileData(
            baseProfile.copyWith(language: initialLanguage),
          );
          _mainLogger.w('Auto-saved detected language: $initialLanguage');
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
    SettingsBox? settings;
    if (settingsResult.isSuccess) {
      settings = settingsResult.data!;
      // Pre-load settings into the controller to avoid an async race where the
      // widget tree renders with default settings before _loadSettings() completes.
      preloadSettings(settings);
      final secureKey = (await secureApiKeyService.getApiKey()).data ?? '';
      final secureBackupKey =
          (await secureApiKeyService.getBackupApiKey()).data ?? '';
      _effectiveApiKey=ApiCredential(secureKey);
      _effectiveBackupApiKey=ApiCredential(secureBackupKey);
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
      // address the persisted student. On a failed/empty id read (or the
      // legacy fabricated `'default'` id) skip their creation entirely and
      // log at `.w`: falling back to `'default'` silently attributes every
      // nudge to a student that never exists (#2669).
      final studentIdResult = studentIdService.getStudentId();
      final schedulerStudentId = studentIdResult.data ?? '';
      if (!isUsableSchedulerStudentId(schedulerStudentId)) {
        _mainLogger.w(
          'Skipping EngagementScheduler/MentorService creation: no usable '
          'persisted student id (error: ${studentIdResult.error ?? 'empty id'}); '
          'refusing to mint a fallback student id',
        );
      } else {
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
        await schedulerRef.init();
        _engagementScheduler = schedulerRef;
        if (settings != null) {
          schedulerRef.updateSettings(settings);
        }
      }
    } catch (e) {
      _mainLogger.w('Failed to init EngagementScheduler: $e');
    }

    // Run auto-backup check
    _runAutoBackupCheck();

    _appInitNotifier.value = true;
  } catch (e, stackTrace) {
    _mainLogger.w('Error during initialization', e, stackTrace);
    _appInitNotifier.value = true;
  }
}

class _CloseDialogIntent extends Intent {
  const _CloseDialogIntent();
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

class StudyKingApp extends ConsumerStatefulWidget {
  const StudyKingApp({super.key});

  @override
  ConsumerState<StudyKingApp> createState() => _StudyKingAppState();
}

class _StudyKingAppState extends ConsumerState<StudyKingApp>
    with WidgetsBindingObserver {
  bool _providersInited = false;
  bool _initialized = false;
  Timer? _autoBackupTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runAppInitialization(const StudyKingApp()).then((_) {
        if (mounted) {
          setState(() => _initialized = true);
          _startAutoBackupTimer();
        }
      });
    });
  }

  void _startAutoBackupTimer() {
    _autoBackupTimer?.cancel();
    _autoBackupTimer = Timer.periodic(const Duration(hours: 1), (_) {
      _runAutoBackupCheck();
    });
  }

  @override
  void dispose() {
    _autoBackupTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _initialized) {
      _runAutoBackupCheck();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: SplashScreen(message: 'Loading...'),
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
    final locale = ref.watch(localeProvider);

    final systemBoldText = MediaQuery.boldTextOf(context) || settings.boldText;
    final systemHighContrast = MediaQuery.highContrastOf(context);

    final effectiveFontSize = settings.fontSize.clamp(
      UiConfig.minFontSize,
      UiConfig.maxFontSize,
    );

    final useHighContrast = systemHighContrast || settings.highContrastEnabled;

    return MaterialApp(
      locale: locale,
      title: AppLocalizations.of(context)?.appTitle ?? 'StudyKing',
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
      shortcuts: {
        LogicalKeySet(LogicalKeyboardKey.escape): const _CloseDialogIntent(),
      },
      actions: {
        _CloseDialogIntent: CallbackAction<_CloseDialogIntent>(
          onInvoke: (intent) {
            final navigator = Navigator.of(context, rootNavigator: true);
            if (navigator.canPop()) {
              navigator.pop();
            }
            return null;
          },
        ),
      },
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
        final settingsBox = Hive.box(HiveBoxNames.settings);
        final apiKey = ref.read(apiKeyProvider);
        final permanentlyDismissed =
            settingsBox.get(_bannerPermanentlyDismissedKey, defaultValue: false)
                as bool;
        final dismissedTime = settingsBox.get(_bannerDismissedTimeKey) as int?;
        // Keyless local providers (Ollama) never need a key, so the banner
        // must not ask their users for one (#2668). The active provider is
        // synced from persisted settings into llmProviderProvider by
        // StudyKingApp before this post-frame callback runs.
        final provider = ref.read(llmProviderProvider);
        final shouldShow = shouldShowApiKeyBanner(
          provider: provider,
          hasApiKey: apiKey.isNotEmpty,
          permanentlyDismissed: permanentlyDismissed,
          dismissedTimeMs: dismissedTime,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        );
        if (shouldShow) {
          setState(() => _showApiKeyBanner = true);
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
                setState(() => _apiKeyBannerDismissed = true);
                final box = Hive.box(HiveBoxNames.settings);
                box.put(
                  _bannerDismissedTimeKey,
                  DateTime.now().millisecondsSinceEpoch,
                );
              },
              onDontShowAgain: () {
                setState(() => _apiKeyBannerDismissed = true);
                final box = Hive.box(HiveBoxNames.settings);
                box.put(_bannerPermanentlyDismissedKey, true);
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
