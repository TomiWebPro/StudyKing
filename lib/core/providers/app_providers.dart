// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart'
    show topicRepositoryProvider;
import 'package:studyking/core/providers/study_progress_provider.dart' show studyProgressTrackerProvider;
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart' show mentorServiceProvider;
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/data/box_memory_owner.dart';
import 'package:studyking/core/providers/idle_executor_providers.dart' show idleExecutorProvider;
import 'package:studyking/core/providers/llm_providers.dart' show llmUsageMeterProvider;
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show bulkIngestionServiceProvider;
import '../services/engagement_scheduler.dart';
import '../services/display_name_resolver.dart';
import '../services/notification_service.dart';
import '../services/plan_adherence_orchestrator.dart';
import '../services/badge_service.dart';
import '../../features/dashboard/data/repositories/badge_repository.dart';

export 'shared_providers.dart';

/// Tabs of the app shell, in the order of `_buildDestinations` in
/// `main.dart`. Shared so any feature can switch tabs (#3393).
enum ShellTab { home, subjects, practice, mentor, focus }

/// Currently selected shell tab. Owned by the shell's state so features
/// (e.g. the getting-started checklist) can navigate between tabs.
final shellTabProvider = StateProvider<ShellTab>((ref) => ShellTab.home);

/// Asks the shell for the first page of a tab. [shellTabProvider] alone brings
/// back whatever was left open there, which is not what an entry like
/// "Start practice" promises. Every request is a new object, so the same one
/// can be made twice.
class ShellTabRequest {
  ShellTabRequest(this.tab);

  final ShellTab tab;
}

final shellTabRequestProvider = StateProvider<ShellTabRequest?>((ref) => null);

/// Tells the first page of a tab that its tab was chosen again while the page
/// was open, so that it can go back to its top.
final shellTabReselectedProvider = StateProvider<ShellTabRequest?>(
  (ref) => null,
);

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
    dailyCapMinutesProvider: () => ref.read(settingsProvider).dailyCapMinutes,
    // Without a NotificationService the startup/resume lesson-reminder
    // reconcile is a no-op, silently leaving stale lesson alarms armed
    // (#314, #3365).
    notificationService: ref.watch(notificationServiceProvider),
  );
});

final engagementSchedulerConfigProvider =
    Provider<EngagementSchedulerConfig>((ref) {
  // Watch the initialized id (not a raw StudentIdService read) so the config
  // resolves once the persisted id is loaded instead of minting an unpersisted
  // UUID from a service whose box is not open yet.
  final id = ref.watch(studentIdValueProvider);
  if (!isUsableSchedulerStudentId(id)) {
    _appProvidersLogger.w(
      'engagementSchedulerConfigProvider: no usable persisted student id '
      'yet (empty or \'default\'); the scheduler will refuse to create '
      'nudges until the real id loads',
    );
  }
  return EngagementSchedulerConfig(studentId: id);
});

/// Resolves entity ids to display names for user-facing nudge and
/// notification text: ids stay the identity (targeting, payloads), the
/// resolved title is display-only.
final displayNameResolverProvider = Provider<DisplayNameResolver>((ref) {
  return DisplayNameResolver(
    topicRepository: ref.watch(topicRepositoryProvider),
  );
});

/// The single EngagementScheduler owned by this provider.
///
/// The widget tree must use this configured instance for manual
/// "check nudges now" runs: a second, lazily-created scheduler never receives
/// settings or `init()`, so it would ignore the notification toggles and
/// reuse notification ids / timestamp nudge ids owned by the real scheduler.
///
/// Nothing that follows the language or the AI settings is watched here: a
/// rebuild disposes the scheduler that is running, timers included, and leaves
/// one behind that nobody started (#3911). Those are read once and kept up to
/// date by the listeners below.
final engagementSchedulerProvider = Provider<EngagementScheduler>((ref) {
  final l10n = ref.read(l10nProvider);
  final defaultL10n = l10n ?? ((){
    _appProvidersLogger.w('l10nProvider returned null for engagementSchedulerProvider, using English fallback');
    return lookupAppLocalizations(const Locale('en'));
  })();
  final studentId = ref.watch(studentIdValueProvider);
  final scheduler = EngagementScheduler(
    dailyCapMinutes: () => ref.read(settingsProvider).dailyCapMinutes,
    tracker: ref.read(studyProgressTrackerProvider),
    masteryService: ref.watch(masteryGraphServiceProvider),
    notificationService: ref.watch(notificationServiceProvider),
    nudgeRepository: ref.watch(engagementNudgeRepoProvider),
    adherenceRepository: ref.watch(engagementAdherenceRepoProvider),
    planOrchestrator: ref.read(planOrchestratorProvider),
    sessionRepository: ref.watch(databaseProvider).sessionRepository,
    displayNameResolver: ref.watch(displayNameResolverProvider),
    plannerService: ref.read(engagementPlannerServiceProvider),
    mentorService: ref.read(mentorServiceProvider(studentId)),
    // Without this the scheduler cannot resolve its proactive triggers
    // (streak/revision/pre-lesson) and every proactive entry point is a
    // silent no-op in the shipped app.
    spacedRepetitionService: ref.watch(spacedRepetitionServiceProvider),
    // Vision: proactive nudges/backfill/weekly digest belong to the persisted
    // student. Without this config the scheduler has no usable student id
    // and refuses to persist any nudge, so nothing is silently attributed
    // to a student that does not exist.
    config: ref.watch(engagementSchedulerConfigProvider),
    // Seed the current settings so the notification gates apply from the
    // first check; the settings listener below keeps them current (#2271).
    // Without this the scheduler's settings are null, its gates pass, and
    // a manual "check nudges now" could fire notifications the user has
    // disabled.
    settingsBox: ref.read(settingsProvider),
    l10n: l10n ?? defaultL10n,
    isQuietHours: (now) => ref
        .read(prepBudgetSettingsProvider)
        .shouldDeferForQuietHours(now),
  );
  if (l10n != null) scheduler.updateLocalization(l10n);
  ref.listen(l10nProvider, (_, next) {
    if (next != null) scheduler.updateLocalization(next);
  });
  ref.listen(
    mentorServiceProvider(studentId),
    (_, next) => unawaited(scheduler.updateMentorService(next)),
  );
  ref.listen(settingsProvider, (_, next) {
    unawaited(scheduler.updateSettings(next).then(
      (result) {
        if (result.isFailure) {
          _appProvidersLogger.w(
            'Failed to apply settings to EngagementScheduler: ${result.error}',
          );
        }
      },
      onError: (Object e) {
        _appProvidersLogger.w(
          'Failed to apply settings to EngagementScheduler: $e',
        );
      },
    ));
  });
  ref.onDispose(() {
    scheduler.dispose();
  });
  return scheduler;
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService(
    // #1221: the master "Enable Notifications" switch must gate every
    // delivery path, not only the scheduler's per-channel checks. Read
    // lazily so toggling the switch takes effect without rebuilding the
    // service (and so construction touches no Hive box).
    isDeliveryEnabled: () => ref.read(settingsProvider).studyRemindersEnabled,
  );
  // Read, not watched: a new service would also replace the study timer that
  // uses it, and a session may be running there. The listener below keeps the
  // texts up to date.
  service.setAppLocalizations(ref.read(l10nProvider) ?? (() {
    _appProvidersLogger.w(
        'l10nProvider returned null for notificationServiceProvider, using English fallback');
    return lookupAppLocalizations(const Locale('en'));
  })());
  ref.listen(l10nProvider, (_, next) {
    if (next != null) service.setAppLocalizations(next);
  });
  return service;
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

/// Owners of box-backed in-memory mirrors that must be quiesced before an
/// external mutation (sign-out clear, backup restore) touches their boxes
/// (#3773).
///
/// Lives in this wiring hub (not in a feature provider) so no feature needs to
/// import another feature just to compose the backup service. The owners are
/// only read when a clear/restore actually runs, so ordinary settings reads
/// and widget tests never build the executor/ingestion services.
final boxMemoryOwnersProvider = Provider<List<BoxMemoryOwner>>((ref) => [
      ref.read(llmUsageMeterProvider),
      ref.read(idleExecutorProvider),
      ref.read(bulkIngestionServiceProvider),
    ]);
