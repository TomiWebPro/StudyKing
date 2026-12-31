import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show localeProvider, l10nProvider, settingsProvider;
import 'package:studyking/core/providers/app_providers.dart' show planOrchestratorProvider, notificationServiceProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart' show llmAgentToolsProvider;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider, modelRouterProvider;
import 'package:studyking/core/providers/idle_executor_providers.dart' show idleExecutorProvider;
import 'package:studyking/features/lessons/providers/lesson_providers.dart' show lessonAgentServiceProvider;
import '../../../core/services/plan_adherence_orchestrator.dart';
import '../../../core/services/missed_minutes_calculator.dart';
import '../../../core/services/llm/model_router.dart' show LlmTaskType;
import '../services/planner_advisor_strategy.dart';
import '../services/llm_planner_advisor_strategy.dart';
import '../../../core/utils/study_utils.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/time_utils.dart';
import '../services/pending_proposal_box.dart';
import '../services/planner_service.dart';
import 'plan_providers.dart' show planProgressProvider, planRevisionProvider;
import 'adherence_providers.dart' show adherenceSummaryProvider, todayAdherenceProvider;
import 'plan_completion.dart';
import 'syllabus_providers.dart' show syllabusProgressProvider, syllabusProgressForCardsProvider;
export 'plan_providers.dart' show PlanProgressData, DailyProgress, planProgressProvider, planRevisionProvider;
export 'syllabus_providers.dart' show SyllabusProgressData, SyllabusProgressScope, RoadmapListData, syllabusProgressProvider, syllabusProgressForCardsProvider, roadmapListProvider;
export 'adherence_providers.dart' show AdherenceSummaryData, TodayAdherenceData, adherenceSummaryProvider, todayAdherenceProvider;

final _logger = const Logger('PlannerProviders');

/// LLM-backed planner advisor: estimates workload and suggests a learning
/// pathway while a plan is generated. Wired into [plannerServiceProvider] so
/// the advisor pipeline is live and its output lands in the plan metadata
/// (`advisor_analysis`), where [PlanSummaryCard] shows it.
final plannerAdvisorProvider = Provider<PlannerAdvisorStrategy>((ref) {
  final locale = ref.watch(localeProvider);
  return LlmPlannerAdvisorStrategy(
    llmService: ref.watch(llmServiceProvider),
    modelId: ref.watch(modelRouterProvider).resolve(LlmTaskType.mentor),
    localeName: locale.languageCode,
  );
});

/// Hive-backed store for the student's availability (study days, preferred
/// hours, max sessions/day, blackout dates). Overridable in tests with an
/// in-memory fake so no Hive I/O is needed.
final studentAvailabilityRepositoryProvider =
    Provider<StudentAvailabilityRepository>((ref) {
  return StudentAvailabilityRepository();
});

final Provider<PlannerService> plannerServiceProvider =
    Provider<PlannerService>((ref) {
  final locale = ref.watch(localeProvider);
  final l10n = ref.watch(l10nProvider);
  return PlannerService(
    lessonAgentService: ref.watch(lessonAgentServiceProvider),
    idleExecutor: ref.watch(idleExecutorProvider),
    localeName: locale.languageCode,
    planOrchestrator: ref.watch(planOrchestratorProvider),
    l10n: l10n,
    notificationService: ref.watch(notificationServiceProvider),
    dailyCapMinutesProvider: () => ref.read(settingsProvider).dailyCapMinutes,
    advisor: ref.watch(plannerAdvisorProvider),
    // Read when the student accepts, and from the container: the tools watch
    // this very service, and applying switch_provider rebuilds it (#166).
    applyToolChange: (action) => PendingProposalBox.applyAccepted(
      ref.container.read(llmAgentToolsProvider),
      action,
    ),
  );
});

/// Wall-clock used by time-dependent planner providers. Overridable
/// in tests so DST-sensitive date arithmetic can be pinned to fixed
/// dates (same pattern as `clockProvider` in teaching).
final clockProvider = Provider<Clock>((ref) => SystemClock());

/// Holds the id of the currently active study plan context. Switching this
/// value drives downstream plan-scoped providers to re-bind to the new plan
/// without requiring an app restart.
final activePlanIdProvider = StateProvider<String?>((ref) => null);

/// All persisted plans for the current student. Recomputes whenever the active
/// plan id changes (plan created, switched, or deleted).
///
/// A failed read surfaces as an [AsyncError], never as an empty list:
/// `[]` means "this student has no plans", so collapsing a failure into
/// it would silently hide the plan switcher exactly like a genuine
/// empty account (architect direction on #2370
/// `failure-as-empty-provider-reads`). The switcher renders a retry
/// affordance from the error state.
final plansProvider = FutureProvider<List<PersonalLearningPlan>>((ref) async {
  ref.watch(activePlanIdProvider);
  final service = ref.watch(plannerServiceProvider);
  final result = await service.getPlans();
  if (result.isFailure) {
    final error = result.error ?? 'Failed to load plans';
    _logger.w('Failed to load plans: $error');
    throw Exception(error);
  }
  return result.data ?? [];
});

class PlannerState {
  final PersonalLearningPlan? plan;
  final List<RoadmapModel> roadmaps;
  final bool isGenerating;
  final bool isLoadingRoadmaps;
  final String? error;
  final String? successMessage;
  final List<PendingActionModel> pendingActions;

  /// Accepted actions whose result could not be confirmed (#4096).
  final List<PendingActionModel> actionsNeedingReview;
  final List<Session> scheduledLessons;
  final List<Session> missedLessons;
  final bool missedLessonsFailed;
  final AdherenceDeviation? adherenceDeviation;

  /// Calendar days (midnight, local) of the active plan whose adherence
  /// status is met. Derived from adherence records - the single source of
  /// completion - and never persisted on the plan days themselves (#566).
  final Set<DateTime> completedDays;
  final int activeTab;
  final Set<String> acceptingActionIds;

  const PlannerState({
    this.plan,
    this.roadmaps = const [],
    this.isGenerating = false,
    this.isLoadingRoadmaps = false,
    this.error,
    this.successMessage,
    this.pendingActions = const [],
    this.actionsNeedingReview = const [],
    this.scheduledLessons = const [],
    this.missedLessons = const [],
    this.missedLessonsFailed = false,
    this.adherenceDeviation,
    this.completedDays = const {},
    this.activeTab = 0,
    this.acceptingActionIds = const {},
  });

  /// Sentinel for [_replace] so `null` can mean "clear" instead of its
  /// [copyWith] meaning "keep the current value".
  static const Object _unset = Object();

  PlannerState copyWith({
    PersonalLearningPlan? plan,
    List<RoadmapModel>? roadmaps,
    bool? isGenerating,
    bool? isLoadingRoadmaps,
    String? error,
    String? successMessage,
    List<PendingActionModel>? pendingActions,
    List<PendingActionModel>? actionsNeedingReview,
    List<Session>? scheduledLessons,
    List<Session>? missedLessons,
    bool? missedLessonsFailed,
    AdherenceDeviation? adherenceDeviation,
    Set<DateTime>? completedDays,
    int? activeTab,
    Set<String>? acceptingActionIds,
  }) {
    return PlannerState(
      plan: plan ?? this.plan,
      roadmaps: roadmaps ?? this.roadmaps,
      isGenerating: isGenerating ?? this.isGenerating,
      isLoadingRoadmaps: isLoadingRoadmaps ?? this.isLoadingRoadmaps,
      // Null means "keep": an unrelated update must not wipe a message that
      // has not been shown yet (#2052). Use clearError/clearMessages to reset.
      error: error ?? this.error,
      successMessage: successMessage ?? this.successMessage,
      pendingActions: pendingActions ?? this.pendingActions,
      actionsNeedingReview: actionsNeedingReview ?? this.actionsNeedingReview,
      scheduledLessons: scheduledLessons ?? this.scheduledLessons,
      missedLessons: missedLessons ?? this.missedLessons,
      missedLessonsFailed: missedLessonsFailed ?? this.missedLessonsFailed,
      adherenceDeviation: adherenceDeviation ?? this.adherenceDeviation,
      completedDays: completedDays ?? this.completedDays,
      activeTab: activeTab ?? this.activeTab,
      acceptingActionIds: acceptingActionIds ?? this.acceptingActionIds,
    );
  }

  /// Like [copyWith], but passing `null` clears the field instead of keeping
  /// it. Only the fields that need an explicit clear are exposed.
  PlannerState _replace({
    Object? plan = _unset,
    Object? adherenceDeviation = _unset,
    Object? completedDays = _unset,
    Object? error = _unset,
    Object? successMessage = _unset,
  }) {
    return PlannerState(
      plan: identical(plan, _unset) ? this.plan : plan as PersonalLearningPlan?,
      roadmaps: roadmaps,
      isGenerating: isGenerating,
      isLoadingRoadmaps: isLoadingRoadmaps,
      error: identical(error, _unset) ? this.error : error as String?,
      successMessage: identical(successMessage, _unset)
          ? this.successMessage
          : successMessage as String?,
      pendingActions: pendingActions,
      actionsNeedingReview: actionsNeedingReview,
      scheduledLessons: scheduledLessons,
      missedLessons: missedLessons,
      missedLessonsFailed: missedLessonsFailed,
      adherenceDeviation: identical(adherenceDeviation, _unset)
          ? this.adherenceDeviation
          : adherenceDeviation as AdherenceDeviation?,
      completedDays: identical(completedDays, _unset)
          ? this.completedDays
          : completedDays as Set<DateTime>,
      activeTab: activeTab,
      acceptingActionIds: acceptingActionIds,
    );
  }

  PlannerState clearError() => _replace(error: null);

  PlannerState clearMessages() => _replace(error: null, successMessage: null);

  PlannerState clearPlan() =>
      _replace(plan: null, completedDays: const <DateTime>{});

  PlannerState clearDeviation() => _replace(adherenceDeviation: null);
}

class PlannerNotifier extends StateNotifier<PlannerState> {
  static final Logger _logger = const Logger('PlannerNotifier');
  PlannerService _service;

  /// Takes over a rebuilt service (a language switch rebuilds it) without
  /// recreating this notifier, so the planner state survives (#1735).
  set service(PlannerService value) => _service = value;
  final Ref? _ref;
  final Clock _clock;

  PlannerNotifier(this._service, [this._ref, Clock? clock])
      : _clock = clock ?? SystemClock(),
        super(const PlannerState());

  PlannerState get currentState => state;
  set currentState(PlannerState newState) => state = newState;

  /// Marks the persisted plan as changed so plan-scoped providers
  /// (`planProgressProvider`) drop their cached value and recompute. Every
  /// successful plan mutation must go through this (#2122).
  void _markPlanChanged() {
    final notifier = _ref?.read(planRevisionProvider.notifier);
    if (notifier != null) notifier.state++;
  }

  void setActiveTab(int index) {
    state = state.copyWith(activeTab: index);
  }

  void clearMessages() {
    state = state.clearMessages();
  }

  /// Drops only the error, keeping an unshown success message (#3675).
  void clearError() {
    state = state.clearError();
  }

  Future<void> loadInitialData() async {
    await loadExistingPlan();
    await loadRoadmaps();
    await _syncActivePlanId();
  }

  Future<void> _syncActivePlanId() async {
    try {
      final activeResult = await _service.getActivePlanId();
      final activeId = activeResult.data;
      if (activeId != null && activeId.isNotEmpty) {
        if (_ref?.read(activePlanIdProvider) != activeId) {
          final notifier = _ref?.read(activePlanIdProvider.notifier);
          notifier?.state = activeId;
        }
      }
    } catch (e) {
      _logger.w('Failed to sync active plan id', e);
    }
  }

  /// Switches the active study plan context, persists the selection, reloads
  /// the active plan, and re-binds downstream plan-scoped providers.
  Future<void> switchActivePlan(String planId) async {
    try {
      final result = await _service.setActivePlanId(planId);
      if (result.isFailure) {
        _logger.w('Failed to set active plan id: ${result.error}');
        state = state.copyWith(error: 'failedToSwitchPlan');
        return;
      }
      final notifier = _ref?.read(activePlanIdProvider.notifier);
      notifier?.state = planId;
      // #3759: these fields are scoped to the previously active plan. Clear
      // them before reloading so a failed read leaves empty state instead of
      // the old plan's adherence minutes (the banner's Redistribute action
      // forwards them to the newly active plan). Done before the reloads so
      // the old deviation cannot be acted on while they run.
      state = state.clearDeviation().copyWith(
            pendingActions: const [],
            actionsNeedingReview: const [],
            scheduledLessons: const [],
            missedLessons: const [],
            missedLessonsFailed: false,
          );
      await loadExistingPlan();
      await loadAdditionalData();
      _ref?.invalidate(planProgressProvider);
      _ref?.invalidate(plansProvider);
      _ref?.invalidate(syllabusProgressProvider);
      _ref?.invalidate(syllabusProgressForCardsProvider(_service.studentId));
    } catch (e) {
      _logger.w('Failed to switch active plan', e);
      state = state.copyWith(error: 'failedToSwitchPlan');
    }
  }

  Future<void> loadAdditionalData() async {
    await loadPendingActions();
    await loadScheduledLessons();
    await loadMissedLessons();
    await checkAdherence();
  }

  Future<void> loadMissedLessons() async {
    try {
      final missedResult = await _service.getMissedLessons();
      if (missedResult.isFailure) {
        // #525: a read failure must not masquerade as "no missed lessons"
        // -- the section shows an error/retry state instead of
        // "all caught up".
        _logger.w(
          'Failed to load missed lessons',
          missedResult.error,
        );
      }
      state = state.copyWith(
        missedLessons: missedResult.data ?? const [],
        missedLessonsFailed: missedResult.isFailure,
      );
    } catch (e) {
      _logger.w('Failed to load missed lessons', e);
      state = state.copyWith(missedLessonsFailed: true);
    }
  }

  /// Drops a stale banner after a successful load (#3675), keeping a failure
  /// of the other planner load: a roadmaps success says nothing about the
  /// plan, so only that load's own retry may clear its error.
  PlannerState _stateAfterSuccessfulLoad({required String otherLoadError}) {
    final error = state.error;
    if (error == null || error == otherLoadError) return state;
    return state.clearError();
  }

  Future<void> loadExistingPlan() async {
    try {
      final planResult = await _service.loadExistingPlan();
      if (planResult.isFailure) {
        // A failed read is an error, not the first-run "no plan" state
        // (#526, #2551): surface it so the screen shows a retry instead of
        // leaving stale plan state behind with no error.
        _logger.w('Failed to load existing plan', planResult.error);
        state = state.copyWith(error: 'failedToLoadPlan');
        return;
      }
      final plan = planResult.data;
      if (plan == null) {
        // No plan exists (deleted or switched away): drop the stale one
        // instead of leaving the previous plan on screen (#2052).
        state = _stateAfterSuccessfulLoad(
          otherLoadError: 'failedToLoadRoadmaps',
        ).clearPlan();
        return;
      }
      final recordsResult = await _service.getAdherenceRecords();
      if (recordsResult.isFailure) {
        // A failed adherence read is not "no records": deriving from an empty
        // list would silently wipe every completion checkmark. Keep the days
        // already marked done, show the plan, and surface the error instead
        // of lying (#2551).
        _logger.w('Failed to load adherence records', recordsResult.error);
        state = state.copyWith(plan: plan, error: 'failedToLoadPlan');
        return;
      }
      final records = recordsResult.data ?? [];
      // Completion is derived once here from the adherence records (the
      // single source) into one day lookup; the plan days themselves stay
      // exactly as stored (#566). Re-read state after the last await (via
      // _stateAfterSuccessfulLoad) so a concurrent update is not clobbered
      // by a snapshot taken before it.
      state = _stateAfterSuccessfulLoad(
        otherLoadError: 'failedToLoadRoadmaps',
      ).copyWith(
        plan: plan,
        completedDays: completedPlanDays(
          // Off-plan rows carry no adherence (#2629).
          records: records.where((m) => m.countsTowardAdherence),
          planDays: plan.dailyPlans,
          clock: _ref?.read(clockProvider),
        ),
      );
    } catch (e) {
      _logger.w('Failed to load existing plan', e);
      state = state.copyWith(error: 'failedToLoadPlan');
    }
  }

  Future<void> loadRoadmaps() async {
    state = state.copyWith(isLoadingRoadmaps: true);

    try {
      final roadmapsResult = await _service.loadRoadmaps();
      // Only a successful read dismisses a stale banner (#3675).
      final loaded = roadmapsResult.isSuccess
          ? _stateAfterSuccessfulLoad(otherLoadError: 'failedToLoadPlan')
          : state;
      // A failed read keeps what was on screen and says so; it is not an
      // empty list (#2843).
      state = loaded.copyWith(
        roadmaps: roadmapsResult.data ?? state.roadmaps,
        isLoadingRoadmaps: false,
        error: roadmapsResult.isFailure ? 'failedToLoadRoadmaps' : null,
      );
    } catch (e) {
      _logger.w('Failed to load roadmaps', e);
      state = state.copyWith(
        isLoadingRoadmaps: false,
        error: 'failedToLoadRoadmaps',
      );
    }
  }

  Future<void> loadPendingActions() async {
    try {
      final actionsResult = await _service.loadPendingActions();
      state = state.copyWith(
        pendingActions: actionsResult.data ?? state.pendingActions,
        error:
            actionsResult.isFailure ? 'failedToLoadPendingActions' : null,
      );
      final reviewResult = await _service.loadActionsNeedingReview();
      if (reviewResult.isFailure) {
        _logger.w('Failed to load actions to review', reviewResult.error);
        return;
      }
      state = state.copyWith(actionsNeedingReview: reviewResult.data);
    } catch (e) {
      _logger.w('Failed to load pending actions', e);
      state = state.copyWith(error: 'failedToLoadPendingActions');
    }
  }

  Future<void> loadScheduledLessons() async {
    try {
      final lessonsResult = await _service.getScheduledLessons();
      state = state.copyWith(scheduledLessons: lessonsResult.data ?? []);
    } catch (e) {
      _logger.w('Failed to load scheduled lessons', e);
    }
  }

  Future<List<Session>> getMissedLessons() async {
    try {
      final result = await _service.getMissedLessons();
      return result.data ?? [];
    } catch (e) {
      _logger.w('Failed to get missed lessons', e);
      return [];
    }
  }

  Future<void> dismissAllMissed(AppLocalizations l10n) async {
    try {
      final result = await _service.dismissAllMissed();
      // #367: a failed save can leave the lessons before it already
      // dismissed, so reload on both outcomes to show what persisted.
      // copyWith keeps the message fields (#2052), so clear them
      // explicitly before setting the outcome message.
      await loadMissedLessons();
      state = state.clearMessages();
      if (result.isFailure) {
        _logger.w('Failed to dismiss all missed lessons', result.error);
        state = state.copyWith(error: l10n.failedToDismissMissed);
        return;
      }
      state = state.copyWith(successMessage: l10n.missedDismissed);
    } catch (e) {
      _logger.w('Failed to dismiss all missed lessons', e);
      await loadMissedLessons();
      state = state.copyWith(error: l10n.failedToDismissMissed);
    }
  }

  Future<void> dismissMissed(String sessionId, AppLocalizations l10n) async {
    try {
      // #368: a refused or failed dismiss must not be announced as success
      // (the same bug #367/#2842 report for the dismiss-all path).
      final result = await _service.dismissMissed(sessionId);
      if (result.isFailure) {
        _logger.w('Failed to dismiss missed lesson', result.error);
        state = state.copyWith(error: l10n.failedToDismissMissed);
        return;
      }
      state = state.copyWith(successMessage: l10n.missedDismissed);
      await loadMissedLessons();
    } catch (e) {
      _logger.w('Failed to dismiss missed lesson', e);
      state = state.copyWith(error: l10n.failedToDismissMissed);
    }
  }

  Future<void> checkAdherence() async {
    try {
      final deviationResult = await _service.planOrchestrator.checkAdherence(_service.studentId);
      if (deviationResult.isFailure) {
        _logger.w('Failed to check adherence', deviationResult.error);
        // #3759: never keep a stale deviation on a failed read - it may
        // belong to another plan and drives the Redistribute action. A
        // failed check must not leave an old prompt looking current, and
        // the failure is surfaced (#1258) instead of failing silently.
        state = state.clearDeviation()
            .copyWith(error: 'failedToCheckAdherence');
        return;
      }
      final deviation = deviationResult.data;
      state = deviation == null
          ? state.clearDeviation()
          : state.copyWith(adherenceDeviation: deviation);
    } catch (e) {
      _logger.w('Failed to check adherence', e);
      state = state.clearDeviation()
          .copyWith(error: 'failedToCheckAdherence');
    }
  }

  Future<void> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    required AppLocalizations l10n,
    String? name,
    String? subjectId,
  }) async {
    // #3454: a second call while one generation is in flight would persist a
    // second plan and race the active-plan pointer; keep the first run.
    if (state.isGenerating) return;
    state = state.clearMessages().copyWith(isGenerating: true);

    try {
      final planResult = await _service.generatePlan(
        course: course,
        daysValue: daysValue,
        hoursValue: hoursValue,
        name: name ?? course,
        subjectId: subjectId,
      );
      final plan = planResult.data;
      if (plan != null) {
        state = state.copyWith(
          plan: plan,
          isGenerating: false,
          successMessage: l10n.planGeneratedSuccessfully,
        );
        await _afterPlanCreated(plan);
      } else {
        state = state.copyWith(
          isGenerating: false,
          error: planResult.error ?? l10n.failedToGeneratePlan,
        );
      }
    } catch (e) {
      _logger.w('Generate plan failed', e);
      state = state.copyWith(
        isGenerating: false,
        error: l10n.somethingWentWrong,
      );
    }
  }

  Future<void> generatePlanFromSyllabus({
    required List<SyllabusGoal> syllabusGoals,
    required int daysValue,
    required int hoursValue,
    required AppLocalizations l10n,
    String? name,
    String? existingPlanId,
  }) async {
    // #3454: same re-entry rejection as generatePlan - one run at a time.
    if (state.isGenerating) return;
    // Reject duplicate subjects within the input — same guard as
    // addSubjectToPlan (planner_providers.dart). The widget also checks
    // for immediate feedback, but this keeps the provider self-protecting.
    final subjectIds = syllabusGoals.map((g) => g.subjectId).toSet();
    if (subjectIds.length != syllabusGoals.length) {
      state = state.copyWith(error: l10n.subjectAlreadyInPlan);
      return;
    }

    state = state.clearMessages().copyWith(isGenerating: true);

    try {
      final oldPlan = state.plan;
      final oldDateRanges = oldPlan?.dailyPlans
          .where((d) => !d.isRestDay)
          .map((d) => d.date.toIso8601String())
          .toList() ?? [];

      final planResult = await _service.generatePlanFromSyllabus(
        syllabusGoals: syllabusGoals,
        daysValue: daysValue,
        hoursValue: hoursValue,
        name: name,
        existingPlanId: existingPlanId,
      );
      final plan = planResult.data;
      if (plan != null) {
        final updatedMetadata = Map<String, dynamic>.from(plan.metadata ?? {});
        if (oldDateRanges.isNotEmpty) {
          updatedMetadata['previous_plan_dates'] = oldDateRanges;
        }
        final preservedPlan = plan.copyWith(metadata: updatedMetadata);
        state = state.copyWith(
          plan: preservedPlan,
          isGenerating: false,
          successMessage: l10n.syllabusPlanGenerated,
        );
        await _afterPlanCreated(preservedPlan);
      } else {
        state = state.copyWith(
          isGenerating: false,
          error: planResult.error ?? l10n.failedToGenerateSyllabusPlan,
        );
      }
    } catch (e) {
      _logger.w('Generate plan from syllabus failed', e);
      state = state.copyWith(
        isGenerating: false,
        error: l10n.somethingWentWrong,
      );
    }
  }

  Future<void> _afterPlanCreated(PersonalLearningPlan plan) async {
    final notifier = _ref?.read(activePlanIdProvider.notifier);
    notifier?.state = plan.planId;
    _ref?.invalidate(plansProvider);
    _ref?.invalidate(planProgressProvider);
  }

  /// Creates a roadmap and reports the outcome to the caller.
  ///
  /// Returns the service's [Result] so the caller can tell a created roadmap
  /// from a failed one; the notifier state is still updated for the planner UI.
  Future<Result<RoadmapModel?>> createRoadmap({
    required String goal,
    required int days,
    required AppLocalizations l10n,
    String? subjectId,
  }) async {
    try {
      final roadmapResult = await _service.createRoadmap(
        goal: goal,
        days: days,
        l10n: l10n,
        subjectId: subjectId,
      );
      await loadRoadmaps();
      final roadmap = roadmapResult.data;
      if (roadmap != null) {
        state = state.copyWith(successMessage: l10n.roadmapCreated(roadmap.goal));
      } else if (roadmapResult.isFailure) {
        state = state.copyWith(error: l10n.failedToCreateRoadmap);
      }
      return roadmapResult;
    } catch (e) {
      _logger.w('Failed to create roadmap', e);
      state = state.copyWith(error: l10n.failedToCreateRoadmap);
      return Result.failure(e.toString());
    }
  }

  Future<void> updateRoadmap({
    required String roadmapId,
    required String goal,
    required int days,
    required AppLocalizations l10n,
    String? subjectId,
  }) async {
    try {
      final result = await _service.updateRoadmap(
        roadmapId: roadmapId,
        goal: goal,
        days: days,
        l10n: l10n,
        subjectId: subjectId,
      );
      // #367: reload first, then report the actual outcome. copyWith keeps
      // the message fields (#2052), so clear them explicitly before
      // setting the new one.
      await loadRoadmaps();
      state = state.clearMessages();
      // A successful lookup can also mean the roadmap was removed (#671).
      if (result.isFailure || result.data == null) {
        if (result.isFailure) {
          _logger.w('Failed to update roadmap', result.error);
        }
        state = state.copyWith(
          error: result.isFailure
              ? l10n.somethingWentWrong
              : l10n.errorApiNotFound,
        );
        return;
      }
      state = state.copyWith(successMessage: l10n.roadmapUpdated);
    } catch (e) {
      _logger.w('Failed to update roadmap', e);
      state = state.copyWith(error: l10n.somethingWentWrong);
    }
  }

  Future<void> deleteRoadmap(String roadmapId, AppLocalizations l10n) async {
    try {
      final result = await _service.roadmapRepo.deleteRoadmap(roadmapId);
      if (result.isFailure) {
        _logger.w('Failed to delete roadmap', result.error);
        state = state.clearMessages().copyWith(error: l10n.somethingWentWrong);
        return;
      }
      await loadRoadmaps();
      state = state.clearMessages().copyWith(
        successMessage: l10n.roadmapDeleted,
      );
    } catch (e) {
      _logger.w('Failed to delete roadmap', e);
      state = state.clearMessages().copyWith(error: l10n.somethingWentWrong);
    }
  }

  Future<void> toggleMilestoneCompletion({
    required String roadmapId,
    required String milestoneId,
    required bool isCompleted,
    required AppLocalizations l10n,
  }) async {
    try {
      final updatedResult = await _service.toggleMilestoneCompletion(
        roadmapId: roadmapId,
        milestoneId: milestoneId,
        isCompleted: isCompleted,
      );
      final updated = updatedResult.data;
      if (updated != null) {
        final idx = state.roadmaps.indexWhere((r) => r.id == roadmapId);
        if (idx >= 0) {
          final roadmaps = [...state.roadmaps];
          roadmaps[idx] = updated;
          state = state.copyWith(
            roadmaps: roadmaps,
            successMessage: l10n.milestoneUpdated,
          );
        }
      } else if (updatedResult.isFailure) {
        state = state.copyWith(error: l10n.failedToUpdateMilestone);
      }
    } catch (e) {
      _logger.w('Failed to toggle milestone completion', e);
      await loadRoadmaps();
      state = state.copyWith(error: l10n.failedToUpdateMilestone);
    }
  }

  /// Reloads every piece of state a pending action can change once it has
  /// been accepted or dismissed. The executor may book/reschedule lessons,
  /// regenerate the plan or move adherence, so reloading only the pending
  /// list left a cancelled lesson visible as active and the plan stale.
  Future<void> _reloadAfterPendingActionChange() async {
    await loadPendingActions();
    await loadScheduledLessons();
    await loadMissedLessons();
    await loadExistingPlan();
    await loadRoadmaps();
    _ref?.invalidate(planProgressProvider);
    _ref?.invalidate(adherenceSummaryProvider);
    _ref?.invalidate(todayAdherenceProvider);
  }

  Future<void> acceptPendingAction(String actionId, AppLocalizations l10n) async {
    // Drop double-taps while an accept is in flight so one action can never
    // execute twice; the service adds its own claim for the same reason.
    if (state.acceptingActionIds.contains(actionId)) return;
    state = state.copyWith(
      acceptingActionIds: {...state.acceptingActionIds, actionId},
    );
    try {
      final successResult = await _service.acceptPendingAction(actionId);
      // Switching the AI provider rebuilds the planner's providers: this
      // notifier is gone, and the screen loads its successor.
      if (!mounted) return;
      await _reloadAfterPendingActionChange();
      if (successResult.isFailure) {
        // Surface why the confirmation was refused (e.g. the active plan
        // changed since the proposal) instead of a generic failure.
        state = state.copyWith(
            error: successResult.error ?? l10n.failedToExecuteAction);
      } else if (successResult.data ?? false) {
        state = state.copyWith(successMessage: l10n.actionAccepted);
      } else {
        state = state.copyWith(error: l10n.failedToExecuteAction);
      }
    } catch (e) {
      _logger.w('Failed to accept pending action', e);
      if (!mounted) return;
      await _reloadAfterPendingActionChange();
      state = state.copyWith(error: l10n.failedToAcceptAction);
    } finally {
      // copyWith clears messages when they are not passed; preserve them.
      if (mounted) {
        final error = state.error;
        final successMessage = state.successMessage;
        state = state.copyWith(
          error: error,
          successMessage: successMessage,
          acceptingActionIds: state.acceptingActionIds
              .where((id) => id != actionId)
              .toSet(),
        );
      }
    }
  }

  Future<void> dismissPendingAction(String actionId, AppLocalizations l10n) async {
    try {
      final result = await _service.dismissPendingAction(actionId);
      // #367: a failed save can leave partial state, so reload on every
      // outcome to show what persisted. #2369/#2052: copyWith keeps the
      // message fields now, so the reload no longer resets them - clear
      // explicitly and then surface the real outcome instead of silently
      // re-rendering the still-pending card.
      await _reloadAfterPendingActionChange();
      state = state.clearMessages();
      if (result.isFailure) {
        _logger.w('Failed to dismiss pending action', result.error);
        state = state.copyWith(error: l10n.failedToDismissAction);
      } else if (!(result.data ?? false)) {
        _logger.w('Pending action $actionId was not dismissed');
        state = state.copyWith(error: l10n.failedToDismissAction);
      }
    } catch (e) {
      _logger.w('Failed to dismiss pending action', e);
      state = state.copyWith(error: l10n.failedToDismissAction);
    }
  }

  Future<bool> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    required AppLocalizations l10n,
    int durationMinutes = defaultSessionDurationMinutes,
  }) async {
    try {
      final successResult = await _service.scheduleLesson(
        topicId: topicId,
        topicTitle: topicTitle,
        subjectId: subjectId,
        scheduledTime: scheduledTime,
        durationMinutes: durationMinutes,
      );
      final success = successResult.data ?? false;
      if (success) {
        await loadScheduledLessons();
        state = state.copyWith(successMessage: l10n.lessonScheduled);
      } else if (successResult.isFailure) {
        // e.g. blocked by the daily study cap (#814): surface the failure
        // instead of silently reporting nothing happened.
        _logger.w('Failed to schedule lesson', successResult.error);
        state = state.copyWith(error: l10n.failedToScheduleLesson);
      } else {
        _logger.w('Failed to schedule lesson: service returned false');
        state = state.copyWith(error: l10n.failedToScheduleLesson);
      }
      return success;
    } catch (e) {
      _logger.w('Failed to schedule lesson', e);
      state = state.copyWith(error: l10n.failedToScheduleLesson);
      return false;
    }
  }

  Future<void> regenerateFromAdherence(AppLocalizations l10n) async {
    state = state.copyWith(isGenerating: true);
    try {
      final planResult = await _service.planOrchestrator.suggestRegeneration(studentId: _service.studentId);
      final plan = planResult.data;
      if (plan != null) {
        // The deviation the user just acted on is no longer current (#1258).
        state = state.clearDeviation().copyWith(
          plan: plan,
          isGenerating: false,
          successMessage: l10n.planRegeneratedFromAdherence,
        );
        // Otherwise the next reload resolves the previously active plan
        // again (#2289).
        await _afterPlanCreated(plan);
        _markPlanChanged();
      } else {
        state = state.copyWith(isGenerating: false, error: l10n.failedToRegeneratePlan);
      }
    } catch (e) {
      _logger.w('Regenerate plan from adherence failed', e);
      state = state.copyWith(isGenerating: false, error: l10n.somethingWentWrong);
    }
  }

  Future<bool> scheduleLessonWithConflictCheck({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    required AppLocalizations l10n,
    int durationMinutes = defaultSessionDurationMinutes,
  }) async {
    try {
      final hasConflictResult = await _service.hasSchedulingConflict(
        startTime: scheduledTime,
        durationMinutes: durationMinutes,
      );
      if (hasConflictResult.isFailure) {
        // Fail closed (#2033/#2048): an unreadable schedule is not a free
        // slot — refuse to book and surface an error.
        _logger.w(
          'Failed to check scheduling conflict before booking',
          hasConflictResult.error,
        );
        state = state.copyWith(error: l10n.failedToScheduleLesson);
        return false;
      }
      if (hasConflictResult.data ?? false) {
        state = state.copyWith(error: l10n.timeConflict);
        return false;
      }
      return await scheduleLesson(
        topicId: topicId,
        topicTitle: topicTitle,
        subjectId: subjectId,
        scheduledTime: scheduledTime,
        l10n: l10n,
        durationMinutes: durationMinutes,
      );
    } catch (e) {
      _logger.w('Failed to schedule lesson with conflict check', e);
      state = state.copyWith(error: l10n.failedToScheduleLesson);
      return false;
    }
  }

  Future<bool> cancelLesson(String sessionId, AppLocalizations l10n) async {
    try {
      final successResult = await _service.cancelLesson(sessionId);
      if (successResult.isFailure) {
        _logger.w('Failed to cancel lesson $sessionId: ${successResult.error}');
        state = state.copyWith(error: l10n.failedToScheduleLesson);
        return false;
      }
      final success = successResult.data ?? false;
      if (success) {
        await loadScheduledLessons();
        state = state.copyWith(successMessage: l10n.sessionDeleted);
      } else {
        _logger.w('Cancel lesson reported no booking for $sessionId');
        state = state.copyWith(error: l10n.failedToScheduleLesson);
      }
      return success;
    } catch (e) {
      _logger.w('Failed to cancel lesson', e);
      state = state.copyWith(error: l10n.failedToScheduleLesson);
      return false;
    }
  }

  Future<bool> rescheduleLesson({
    required String sessionId,
    required DateTime newStartTime,
    required int durationMinutes,
    required AppLocalizations l10n,
  }) async {
    try {
      final successResult = await _service.rescheduleLesson(
        sessionId: sessionId,
        newStartTime: newStartTime,
        durationMinutes: durationMinutes,
      );
      if (successResult.isFailure) {
        _logger.w('Failed to reschedule lesson $sessionId: ${successResult.error}');
        state = state.copyWith(error: l10n.failedToScheduleLesson);
        return false;
      }
      final success = successResult.data ?? false;
      if (success) {
        await loadScheduledLessons();
        state = state.copyWith(successMessage: l10n.lessonScheduled);
      } else {
        _logger.w('Reschedule reported no booking for $sessionId');
        state = state.copyWith(error: l10n.failedToScheduleLesson);
      }
      return success;
    } catch (e) {
      _logger.w('Failed to reschedule lesson', e);
      state = state.copyWith(error: l10n.failedToScheduleLesson);
      return false;
    }
  }

  /// Minutes missed on past plan days: for every day before today, the
  /// shortfall `max(0, day target - actual minutes)` using that day's OWN
  /// target and the recorded adherence actuals (a day without records counts
  /// as fully missed; rest days count as 0). Never derived from the plan's
  /// global daily target, so several missed days add up and nothing is
  /// reported when nothing was missed (#2132).
  Future<Result<int>> computeMissedMinutes() async {
    final plan = state.plan;
    if (plan == null) return Result.success(0);
    final today = _clock.now().dateOnly;
    final recordsResult = await _service.getAdherenceRecords();
    if (recordsResult.isFailure) {
      _logger.w(
        'Failed to load adherence records while computing missed minutes',
        recordsResult.error,
      );
      return Result.failure(recordsResult.error);
    }
    final records = recordsResult.data;
    if (records == null) return Result.success(0);

    // Window: every past plan day - today never counts as missed yet, future
    // days never count, rest days are neutral. The shared calculator owns the
    // per-day shortfall formula (same one the adherence orchestrator uses).
    final inputs = MissedMinutesCalculator.collapse(records);
    // A Set: several DailyPlan rows can share one calendar day (e.g. two
    // sessions planned on the same date) and the day's shortfall must be
    // counted once per day, not once per row (#2132).
    final pastDays = <DateTime>{
      for (final day in plan.dailyPlans)
        if (day.date.dateOnly.isBefore(today) && !day.isRestDay)
          day.date.dateOnly,
    };
    // Completion is derived from these records (#566), so a completed day
    // always has a record and keeps its real measured shortfall; there is
    // no stored flag to exclude days with (#2132).
    return MissedMinutesCalculator.sum(
      pastDays,
      inputs: inputs,
      planTargetByDay: {
        for (final day in plan.dailyPlans)
          day.date.dateOnly: day.targetMinutes,
      },
    );
  }

  Future<void> redistributeWorkload(int missedMinutes, AppLocalizations l10n, {String strategy = 'days:3'}) async {
    try {
      final result = await _service.planService.redistributeMissedWorkloadForStudent(_service.studentId, missedMinutes, strategy: strategy);
      if (result.isFailure) {
        _logger.w('Failed to redistribute workload', result.error);
        state = state.copyWith(error: l10n.failedToRedistributeWorkload);
        return;
      }
      await loadExistingPlan();
      _markPlanChanged();
      // Redistribution addresses the missed-workload deviation; the prompt
      // offering it must not survive the action (#1258).
      state = state.clearDeviation().copyWith(
        successMessage: l10n.missedWorkloadRedistributed,
      );
    } catch (e) {
      _logger.w('Failed to redistribute workload', e);
      state = state.copyWith(error: l10n.failedToRedistributeWorkload);
    }
  }

  Future<void> extendPlan(int extraDays, AppLocalizations l10n) async {
    final result = await _service.planService.extendPlan(_service.studentId, extraDays);
    if (result.isFailure) {
      _logger.w('Failed to extend plan: ${result.error}');
      state = state.copyWith(error: l10n.failedToExtendPlan);
      return;
    }
    await loadExistingPlan();
    _markPlanChanged();
    state = state.copyWith(successMessage: l10n.planExtended(extraDays));
  }

  Future<void> catchUpWithStrategy(String strategy, int missedDays, AppLocalizations l10n) async {
    Result<void>? result;
    if (strategy == 'extend') {
      result = await _service.planService.extendPlan(_service.studentId, missedDays);
    } else if (strategy.startsWith('redistribute:')) {
      final redistributeStrategy = strategy.split(':').last;
      final plan = state.plan;
      if (plan == null) {
        // Nothing loaded to redistribute against: tell the user instead
        // of silently reloading an unchanged plan (#2558).
        _logger.w('Cannot redistribute missed workload: no plan is loaded');
        state = state.copyWith(error: l10n.failedToCatchUp);
        return;
      }
      final missedMinutes = _unfinishedPastMinutes(plan);
      // 'all' is a first-class service strategy meaning "every
      // remaining day". Prefixing it with 'days:' would make the
      // service fall back to its 3-day default, since 'all' is
      // not a parseable day count.
      final serviceStrategy = redistributeStrategy == 'all'
          ? 'all'
          : 'days:$redistributeStrategy';
      result = await _service.planService.redistributeMissedWorkloadForStudent(_service.studentId, missedMinutes, strategy: serviceStrategy);
    } else if (strategy == 'regenerate') {
      await regenerateFromAdherence(l10n);
    } else {
      _logger.w('Unknown catch-up strategy: $strategy');
      state = state.copyWith(error: l10n.failedToCatchUp);
      return;
    }
    if (result != null && result.isFailure) {
      _logger.w('Failed to catch up: ${result.error}');
      state = state.copyWith(error: l10n.failedToCatchUp);
      return;
    }
    await loadExistingPlan();
    _markPlanChanged();
  }

  /// Minutes still pending on the past days of [plan].
  ///
  /// Uses each day's own target instead of the global daily target
  /// (#2558): rest days are 0 and redistributed/extended days differ, so
  /// `targetMinutesPerDay * missedDays` over- or under-estimates the work.
  /// Future days and days already completed contribute nothing.
  int _unfinishedPastMinutes(PersonalLearningPlan plan) {
    final today = DateTime.now().dateOnly;
    var missed = 0;
    for (final day in plan.dailyPlans) {
      if (day.isRestDay || state.completedDays.contains(day.date.dateOnly)) continue;
      if (!day.date.dateOnly.isBefore(today)) continue;
      if (day.targetMinutes > 0) missed += day.targetMinutes;
    }
    return missed;
  }

  Future<void> adjustPace(double newTargetMinutesPerDay, AppLocalizations l10n) async {
    try {
      final result = await _service.adjustPace(newTargetMinutesPerDay);
      if (result.isFailure) {
        // e.g. blocked by the daily study cap (#814) or a failed save
        // (#810): never claim the pace was adjusted.
        _logger.w('Failed to adjust plan pace', result.error);
        state = state.copyWith(error: l10n.failedToAdjustPlan);
        return;
      }
      await loadExistingPlan();
      _markPlanChanged();
      state = state.copyWith(successMessage: l10n.planAdjusted);
    } catch (e) {
      _logger.w('Failed to adjust plan pace', e);
      state = state.copyWith(error: l10n.failedToAdjustPlan);
    }
  }

  Future<void> updateSyllabusGoalHours(
    String subjectId,
    double targetHoursPerDay,
    AppLocalizations l10n,
  ) async {
    try {
      final result =
          await _service.updateSyllabusGoalHours(subjectId, targetHoursPerDay);
      if (result.isFailure) {
        _logger.w('Failed to update syllabus goal hours', result.error);
        state = state.copyWith(error: l10n.failedToAdjustPlan);
        return;
      }
      await loadExistingPlan();
      _markPlanChanged();
      state = state.copyWith(successMessage: l10n.planAdjusted);
    } catch (e) {
      _logger.w('Failed to update syllabus goal hours', e);
      state = state.copyWith(error: l10n.failedToAdjustPlan);
    }
  }

  Future<void> addSubjectToPlan(SyllabusGoal newGoal, AppLocalizations l10n) async {
    try {
      final existingPlan = state.plan;
      if (existingPlan == null) {
        state = state.copyWith(error: l10n.failedToAddSubjectToPlan);
        return;
      }

      final existingGoals = existingPlan.syllabusGoals;
      if (existingGoals.any((g) => g.subjectId == newGoal.subjectId)) {
        state = state.copyWith(error: l10n.subjectAlreadyInPlan);
        return;
      }

      state = state.clearMessages().copyWith(isGenerating: true);
      final result = await _service.addSubjectToPlan(
        newGoal: newGoal,
        existingPlan: existingPlan,
      );
      if (result.isSuccess && result.data != null) {
        final updatedPlan = result.data!;
        state = state.copyWith(
          plan: updatedPlan,
          isGenerating: false,
          successMessage: l10n.subjectAddedToPlan,
        );
        await _afterPlanCreated(updatedPlan);
        _markPlanChanged();
      } else {
        state = state.copyWith(
          isGenerating: false,
          error: l10n.failedToAddSubjectToPlan,
        );
      }
      await loadExistingPlan();
    } catch (e) {
      _logger.w('Failed to add subject to plan', e);
      state = state.copyWith(isGenerating: false, error: l10n.somethingWentWrong);
    }
  }
}

final plannerProvider =
    StateNotifierProvider<PlannerNotifier, PlannerState>((ref) {
  final notifier = PlannerNotifier(
      ref.read(plannerServiceProvider), ref, ref.read(clockProvider));
  ref.listen<PlannerService>(
      plannerServiceProvider, (_, next) => notifier.service = next);
  return notifier;
});
