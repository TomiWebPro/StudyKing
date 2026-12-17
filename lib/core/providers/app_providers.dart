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

/// The single [EngagementScheduler] owned by the startup sequence.
///
/// Startup has to build the scheduler before any provider is readable: it
/// needs the freshly opened database and the persisted student id. Widgets
/// (the settings screen's "Check nudges now", the shell's localization and
/// settings pushes) read the scheduler back through
/// [engagementSchedulerProvider], so this holder is the one hand-off point.
/// Without it two schedulers ran with separate timers, dedupe state and
/// notification-id counters (#1551).
EngagementScheduler? _startupEngagementScheduler;

/// The startup-owned scheduler, or null before startup installed one.
EngagementScheduler? get startupEngagementScheduler =>
    _startupEngagementScheduler;

/// Installs the startup-owned scheduler; [engagementSchedulerProvider]
/// returns it instead of building a second instance. Disposal stays with the
/// app lifecycle that installed it.
void installStartupEngagementScheduler(EngagementScheduler scheduler) {
  _startupEngagementScheduler = scheduler;
}

/// Drops the holder on app teardown (after the owner disposed the scheduler).
void clearStartupEngagementScheduler() {
  _startupEngagementScheduler = null;
}

final engagementSchedulerProvider = Provider<EngagementScheduler>((ref) {
  // Reuse the startup instance when it exists: it owns the timers and has the
  // loaded settings box, so notification toggles are honored by the instance
  // that actually fires and a manual check cannot duplicate its reminders.
  final startupScheduler = _startupEngagementScheduler;
  if (startupScheduler != null) return startupScheduler;

  // Fallback for widget tests and early reads that run without a started app.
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
    l10n: l10n ?? defaultL10n,
  );
  if (l10n != null) scheduler.updateLocalization(l10n);
  ref.listen(l10nProvider, (_, next) {
    if (next != null) scheduler.updateLocalization(next);
  });
  ref.onDispose(() {
    scheduler.dispose();
  });
  return scheduler;
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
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


