import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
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

/// Canonical spaced-repetition due count for the scheduler's revision nudge
/// (#2882): sums the SR service's per-subject due counts (the same signal the
/// dashboard reads) instead of re-scanning raw question boxes or inventing a
/// second due definition from mastery urgency.
final engagementDueReviewCountProvider =
    Provider<Future<Result<int>> Function()>((ref) {
  final subjectRepo = ref.watch(subjectRepositoryProvider);
  final srService = ref.watch(spacedRepetitionServiceProvider);
  return () => sumSpacedRepetitionDueCounts(
        subjectRepository: subjectRepo,
        spacedRepetitionService: srService,
      );
});

final engagementSchedulerProvider = Provider<EngagementScheduler>((ref) {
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
    // Canonical quiet-hours predicate (#2881): the same PrepBudget rule that
    // defers background prep holds proactive notifications, read live so a
    // settings change applies without rebuilding the scheduler.
    shouldDeferForQuietHours: (now) =>
        ref.read(prepBudgetSettingsProvider).shouldDeferForQuietHours(now),
    getDueReviewCount: ref.watch(engagementDueReviewCountProvider),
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


