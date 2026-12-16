import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/core/providers/study_progress_provider.dart' show studyProgressTrackerProvider;
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart' show mentorServiceProvider;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/core/providers/service_providers.dart';
import '../services/engagement_scheduler.dart';
import '../services/notification_service.dart';
import '../services/plan_adherence_orchestrator.dart';
import '../services/badge_service.dart';
import '../../features/dashboard/data/repositories/badge_repository.dart';

export 'shared_providers.dart';

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

final fontSizeProvider = StateProvider<double>((ref) => 16.0);

final apiKeyProvider = StateProvider<ApiCredential>((ref) => const ApiCredential(''));

final apiBaseUrlProvider = StateProvider<String>((ref) => ApiConfig.openRouterBaseUrlString);

final selectedModelProvider = StateProvider<String>((ref) => '');

final planOrchestratorProvider = Provider<PlanAdherenceOrchestrator>((ref) {
  final l10n = ref.watch(l10nProvider);
  final orchestrator = PlanAdherenceOrchestrator(
    l10n: l10n ??
        (() {
          _appProvidersLogger.w(
              'l10nProvider returned null for planOrchestratorProvider, using English fallback');
          return lookupAppLocalizations(const Locale('en'));
        })(),
    studentIdService: ref.watch(studentIdServiceProvider),
  );
  ref.listen(l10nProvider, (_, next) {
    if (next != null) orchestrator.updateLocalization(next);
  });
  return orchestrator;
});

final _appProvidersLogger = const Logger('AppProviders');

final engagementNudgeRepoProvider = Provider<EngagementNudgeRepository>((ref) {
  return EngagementNudgeRepository();
});

final engagementAdherenceRepoProvider = Provider<PlanAdherenceRepository>((ref) {
  return PlanAdherenceRepository();
});

final engagementPlannerServiceProvider = Provider<PlannerService>((ref) {
  final l10n = ref.watch(l10nProvider) ??
      lookupAppLocalizations(const Locale('en'));
  return PlannerService(
    masteryService: ref.watch(masteryGraphServiceProvider),
    planOrchestrator: ref.watch(planOrchestratorProvider),
    l10n: l10n,
  );
});

final engagementSchedulerConfigProvider =
    Provider<EngagementSchedulerConfig>((ref) {
  // Watch the initialized id (not a raw StudentIdService read) so the config
  // resolves once the persisted id is loaded instead of minting an unpersisted
  // UUID from a service whose box is not open yet.
  final id = ref.watch(studentIdValueProvider);
  return EngagementSchedulerConfig(
    studentId: id.isEmpty ? EngagementSchedulerConfig.fallbackStudentId : id,
  );
});

/// The scheduler created during app startup in `main.dart`, once it has
/// been registered via [setAppEngagementScheduler].
///
/// `main()` builds and initializes the canonical scheduler outside the
/// widget tree (it needs the startup database/settings wiring), while
/// UI code such as the settings screen's "Check nudges now" reads
/// [engagementSchedulerProvider]. Returning the registered instance
/// keeps exactly one scheduler — and, via [sharedNotificationService],
/// one notification service — per process (#2271). Previously the
/// provider built a second scheduler that was never initialized and
/// never received the user's settings, so its notification gates
/// (which pass when settings are null) always allowed notifications.
EngagementScheduler? _appEngagementScheduler;

/// Registers [scheduler] as the canonical app scheduler returned by
/// [engagementSchedulerProvider]. Called by `main.dart` at startup;
/// `main.dart` retains ownership of its lifecycle, so the provider
/// never disposes the registered instance.
void setAppEngagementScheduler(EngagementScheduler? scheduler) {
  _appEngagementScheduler = scheduler;
}

/// The canonical app scheduler registered by `main.dart`, if any.
EngagementScheduler? get appEngagementScheduler => _appEngagementScheduler;

NotificationService? _sharedNotificationService;

/// The single process-wide [NotificationService].
///
/// Startup code (`main.dart`) and every provider in this file share
/// this instance so notification state (localizations, initialization)
/// cannot diverge between callers (#2271).
NotificationService get sharedNotificationService =>
    _sharedNotificationService ??= NotificationService();

/// Applies [settings] to [scheduler], logging a failed sync instead of
/// discarding the [Result].
void _applySettingsToScheduler(
  EngagementScheduler scheduler,
  SettingsBox settings,
) {
  scheduler.updateSettings(settings).then((result) {
    if (result.isFailure) {
      _appProvidersLogger.w(
        'Failed to apply settings to EngagementScheduler: ${result.error}',
      );
    }
  });
}

/// Initializes [scheduler], logging a failed init instead of discarding
/// the [Result] (#2269). A failed init leaves the scheduler
/// uninitialized, so a later retry can still schedule its timers.
void _initEngagementScheduler(EngagementScheduler scheduler) {
  scheduler.init().then((result) {
    if (result.isFailure) {
      _appProvidersLogger.w(
        'EngagementScheduler init failed: ${result.error}',
      );
    }
  });
}

final engagementSchedulerProvider = Provider<EngagementScheduler>((ref) {
  final canonical = _appEngagementScheduler;
  if (canonical != null) {
    // main() owns this instance's init and timers; the provider only
    // keeps its settings/localization current so manual checks (e.g.
    // settings "Check nudges now") honor the user's notification
    // toggles (#2271).
    _applySettingsToScheduler(canonical, ref.read(settingsProvider));
    final currentL10n = ref.read(l10nProvider);
    if (currentL10n != null) canonical.updateLocalization(currentL10n);
    ref.listen(settingsProvider, (_, next) {
      _applySettingsToScheduler(canonical, next);
    });
    ref.listen(l10nProvider, (_, next) {
      if (next != null) canonical.updateLocalization(next);
    });
    return canonical;
  }
  final l10n = ref.watch(l10nProvider);
  final defaultL10n = l10n ?? ((){
    _appProvidersLogger.w('l10nProvider returned null for engagementSchedulerProvider, using English fallback');
    return lookupAppLocalizations(const Locale('en'));
  })();
  final studentId = ref.watch(studentIdValueProvider);
  final scheduler = EngagementScheduler(
    tracker: ref.watch(studyProgressTrackerProvider),
    masteryService: ref.watch(masteryGraphServiceProvider),
    notificationService: ref.watch(notificationServiceProvider),
    nudgeRepository: ref.watch(engagementNudgeRepoProvider),
    adherenceRepository: ref.watch(engagementAdherenceRepoProvider),
    planOrchestrator: ref.watch(planOrchestratorProvider),
    sessionRepository: ref.watch(databaseProvider).sessionRepository,
    plannerService: ref.watch(engagementPlannerServiceProvider),
    mentorService: ref.watch(mentorServiceProvider(studentId)),
    // Vision: proactive nudges/backfill/weekly digest belong to the persisted
    // student. Without this config the scheduler falls back to `'default'`,
    // so every nudge it persists is invisible to the real student.
    config: ref.watch(engagementSchedulerConfigProvider),
    // Seed the scheduler with the current settings so its notification
    // gates apply from the first check; the listener below keeps them
    // current on every settings change (#2271).
    settingsBox: ref.read(settingsProvider),
    l10n: l10n ?? defaultL10n,
  );
  if (l10n != null) scheduler.updateLocalization(l10n);
  ref.listen(l10nProvider, (_, next) {
    if (next != null) scheduler.updateLocalization(next);
  });
  ref.listen(settingsProvider, (_, next) {
    _applySettingsToScheduler(scheduler, next);
  });
  _initEngagementScheduler(scheduler);
  ref.onDispose(() {
    scheduler.dispose();
  });
  return scheduler;
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return sharedNotificationService;
});

final badgeRepositoryProvider = Provider<BadgeRepository>((ref) {
  return BadgeRepository();
});

final badgeServiceProvider = Provider<BadgeService>((ref) {
  final l10n = ref.watch(l10nProvider);
  final service = BadgeService(
    repository: ref.watch(badgeRepositoryProvider),
    // Without getStats every definition evaluates against an empty map
    // and no badge can ever unlock; wire the tracker's real stats.
    getStats: ref.watch(studyProgressTrackerProvider).getOverallStats,
    notificationService: ref.watch(notificationServiceProvider),
    l10n: l10n ?? lookupAppLocalizations(const Locale('en')),
  );
  ref.listen(l10nProvider, (_, next) {
    if (next != null) service.updateLocalization(next);
  });
  return service;
});


