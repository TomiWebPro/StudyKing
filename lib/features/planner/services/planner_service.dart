import 'dart:async';
import 'package:flutter/widgets.dart' show Locale, visibleForTesting;
import 'package:uuid/uuid.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/prep_budget.dart' show PrepCategory;
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/student_id_service.dart';
import '../../../core/services/mastery_graph_service.dart';
import '../../../core/services/plan_adherence_orchestrator.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/secret_redaction.dart';
import '../../../core/utils/plan_text.dart';
import '../../../core/utils/study_utils.dart';
import '../../../core/utils/time_utils.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'syllabus_resolver.dart';
import 'action_executor.dart';
import 'planner_advisor_strategy.dart';
class PlannerService {
  static final Logger _logger = const Logger('PlannerService');

  /// The daily pace range the pace UI can represent (0.5-8 h/day).
  ///
  /// This is the single declaration of the pace bound: the `modify_plan`
  /// tool's JSON schema and boundary validation, [adjustPace]'s defensive
  /// guard, [updateSyllabusGoalHours] and the pace slider all consume these
  /// constants. Never re-declare the bound as a literal elsewhere (#2850).
  static const int minPaceMinutesPerDay = 30;
  static const int maxPaceMinutesPerDay = 480;

  /// Computes the plan duration (longest goal's `targetDays`) and total
  /// daily hours (sum of per-subject `targetHoursPerDay`) from a list of
  /// `SyllabusGoal`s.
  ///
  /// Goals are studied concurrently, so the plan must last as long as the
  /// longest goal — averaging silently truncates long subjects. Daily hours
  /// are summed without clamping; the caller shows a warning when the total
  /// exceeds a sensible ceiling (see `planHoursExceedsDailyCap`).
  ///
  /// Shared by `PlannerService.addSubjectToPlan` (incremental path) and
  /// `StudyPlanTab._generatePlan` (multi-create path) so both produce
  /// identical durations for identical inputs.
  static ({int days, int hours}) computeSyllabusDimensions(
    List<SyllabusGoal> goals,
  ) {
    if (goals.isEmpty) return (days: 0, hours: 0);
    var maxDays = 0;
    var sumHours = 0;
    for (final g in goals) {
      if (g.targetDays > maxDays) maxDays = g.targetDays;
      sumHours += g.targetHoursPerDay;
    }
    return (days: maxDays, hours: sumHours);
  }

  final PlanRepository planRepo;
  final MasteryGraphService masteryService;
  final MasteryGraphRepository? repository;
  final TopicRepository topicRepository;
  final RoadmapRepository roadmapRepo;
  final PersonalLearningPlanService planService;
  final SessionRepository sessionRepo;
  final PendingActionRepository pendingActionRepo;
  final PlanAdherenceOrchestrator planOrchestrator;
  final SyllabusResolver syllabusResolver;
  final PlanAdherenceRepository adherenceRepo;
  final PlanContextRepository planContextRepo;
  final LessonAgentService? lessonAgentService;

  /// Shared off-period preparation queue (Vision Next-Term §4.1). When wired,
  /// [scheduleLesson] enqueues lesson pre-generation here instead of awaiting
  /// it during the live booking turn, so prep runs off-period, respects the
  /// prep budget / quiet hours / per-subject opt-in, and is visible in the
  /// task-manager portal. When null (degraded/test path) scheduling falls back
  /// to inline generation.
  final IdleExecutor? idleExecutor;
  final PlannerAdvisorStrategy? advisor;
  final String? fixedStudentId;
  final Clock _clock;

  /// Use the same time for a mentor's proposal and the planner's conflict checks.
  DateTime get now => _clock.now();
  final String _localeName;
  final NotificationService? _notificationService;

  /// Daily study-cap source (minutes; 0 = disabled). Injectable so tests can
  /// exercise cap enforcement without opening the settings Hive box; in
  /// production it reads the student's configured cap via [SettingsService].
  final int Function() _dailyCapMinutesProvider;

  /// Effective lesson-reminder switch: the master notification toggle AND
  /// the lesson channel toggle (#314). Injectable so tests can exercise the
  /// notifications-off path without a Hive settings box; in production it
  /// reads the persisted settings record via [SettingsService].
  final bool Function() _lessonRemindersEnabledProvider;
  ActionExecutor? _actionExecutor;

  /// Applies an accepted change that an agent tool proposed (#166). The tools
  /// are built on top of this service, so they are handed in.
  final Future<Result<ActionExecutionOutcome>> Function(
    PendingActionModel action,
  )? applyToolChange;

  /// Action ids with an accept call currently in flight on this
  /// instance; a second concurrent accept is refused instead of
  /// executing the same pending action twice (double tap).
  final Set<String> _acceptingPendingActionIds = {};

  ActionExecutor get actionExecutor {
    return _actionExecutor ??= ActionExecutor(plannerService: this);
  }

  PlannerService({
    PlanRepository? planRepo,
    MasteryGraphService? masteryService,
    this.repository,
    TopicRepository? topicRepository,
    RoadmapRepository? roadmapRepo,
    PersonalLearningPlanService? planService,
    SessionRepository? sessionRepo,
    PendingActionRepository? pendingActionRepo,
    PlanAdherenceOrchestrator? planOrchestrator,
    SyllabusResolver? syllabusResolver,
    PlanAdherenceRepository? adherenceRepo,
    PlanContextRepository? planContextRepo,
    ActionExecutor? actionExecutor,
    this.lessonAgentService,
    this.idleExecutor,
    this.advisor,
    this.fixedStudentId,
    this.applyToolChange,
    String localeName = 'en',
    AppLocalizations? l10n,
    Clock? clock,
    NotificationService? notificationService,
    int Function()? dailyCapMinutesProvider,
    bool Function()? lessonRemindersEnabledProvider,
  })  : _localeName = localeName,
        _dailyCapMinutesProvider =
            dailyCapMinutesProvider ?? SettingsService.getDailyCapMinutes,
        _lessonRemindersEnabledProvider = lessonRemindersEnabledProvider ??
            SettingsService.getLessonRemindersEnabled,
        _notificationService = notificationService,
        planRepo = planRepo ?? PlanRepository(),
        masteryService = masteryService ?? MasteryGraphService(),
        topicRepository = topicRepository ?? TopicRepository(),
        roadmapRepo = roadmapRepo ?? RoadmapRepository(),
        planService = planService ??
            PersonalLearningPlanService(
              masteryService: masteryService ?? MasteryGraphService(),
              advisor: advisor,
              l10n: l10n,
              clock: clock,
        ),
        sessionRepo = sessionRepo ?? SessionRepository(),
        pendingActionRepo = pendingActionRepo ?? PendingActionRepository(),
        planOrchestrator = planOrchestrator ?? PlanAdherenceOrchestrator(clock: clock),
        syllabusResolver = syllabusResolver ?? SyllabusResolver(),
        adherenceRepo = adherenceRepo ?? PlanAdherenceRepository(),
        planContextRepo = planContextRepo ?? PlanContextRepository(),
        _actionExecutor = actionExecutor,
        _clock = clock ?? SystemClock();

  String get studentId =>
      fixedStudentId ?? (StudentIdService.shared.getStudentId().data ?? '');

  /// The student's configured daily study cap in minutes (0 = disabled).
  /// Fail-open: a broken cap source is logged and treated as disabled so a
  /// settings read failure never blocks all planning/booking.
  int _resolveDailyCapMinutes() {
    try {
      return _dailyCapMinutesProvider();
    } catch (e) {
      _logger.w('Failed to resolve daily cap minutes; treating cap as disabled', e);
      return 0;
    }
  }

  /// Whether lesson reminders may be armed (#314). Fail-open: a broken
  /// settings source is treated as enabled, which the NotificationService
  /// delivery gate may still suppress.
  bool _lessonRemindersEnabled() {
    try {
      return _lessonRemindersEnabledProvider();
    } catch (e) {
      _logger.w(
        'Failed to resolve the lesson reminder setting; treating it as enabled',
        e,
      );
      return true;
    }
  }

  /// Refuses plan generation above the student's configured daily cap (#3547).
  ///
  /// Generation is the one mutation that used to write `targetMinutesPerDay`
  /// unchecked, so a plan could be created above the cap and then refuse
  /// every later re-save, pace change or booking. Returns the refusal message,
  /// or null when generation may proceed. Same cap source and fail-open
  /// policy as [_resolveDailyCapMinutes].
  String? _dailyCapRefusal(int requestedMinutesPerDay, String operation) {
    final capMinutes = _resolveDailyCapMinutes();
    if (capMinutes <= 0 || requestedMinutesPerDay <= capMinutes) return null;
    _logger.w(
      '$operation blocked by daily cap: requested '
      '${requestedMinutesPerDay}min/day exceeds cap ${capMinutes}min/day',
    );
    return 'Creating a plan at $requestedMinutesPerDay minutes per day would '
        'exceed the daily study cap of $capMinutes minutes';
  }

  /// Minutes already planned for [day] by not-yet-completed sessions
  /// starting that calendar day (booked lessons). Completed/ended sessions
  /// are excluded: their actual minutes count separately and must not be
  /// double-counted against the cap.
  ///
  /// A failed session read is a failure, never 0 minutes: reporting an
  /// unreadable day as empty would let the daily-cap gate book on top of
  /// an unknown schedule (#2048).
  Future<Result<int>> _plannedMinutesOn(DateTime day,
      {String? excludeSessionId}) async {
    final owner = studentId;
    // Student-scoped (#1732): another student's booked lessons in the
    // shared box must never eat into this student's daily cap.
    final result = await sessionRepo.getByStudent(studentId);
    if (result.isFailure) {
      _logger.w(
        'Failed to load sessions while checking planned minutes for '
        '${day.dateOnly} (read failure, not an empty day)',
        result.error,
      );
      return Result.failure(result.error);
    }
    // Calendar days are the student's local days, whatever zone the caller's
    // instant carries (#1586).
    final target = day.toLocal().dateOnly;
    var total = 0;
    for (final s in result.data ?? const <Session>[]) {
      if (s.studentId != owner) continue;
      if (s.id == excludeSessionId) continue;
      if (s.completed ||
          s.endTime != null ||
          s.status == SessionStatus.cancelled ||
          s.status == SessionStatus.completed) {
        continue;
      }
      if (s.startTime.toLocal().dateOnly != target) continue;
      total += s.plannedDurationMinutes ?? 0;
    }
    return Result.success(total);
  }

  /// The student's configured daily study cap (0 = disabled) and the minutes
  /// already planned for [day]'s calendar date.
  ///
  /// Exposed so a caller presenting a booking refusal can attribute it to the
  /// cap with the real numbers instead of parsing the failure message text
  /// (#2840). A failed session read stays a failure, never 0 minutes.
  Future<Result<({int capMinutes, int plannedMinutes})>> dailyCapStatus(
    DateTime day,
  ) async {
    final capMinutes = _resolveDailyCapMinutes();
    final plannedResult = await _plannedMinutesOn(day);
    if (plannedResult.isFailure) {
      return Result.failure(plannedResult.error);
    }
    return Result.success((
      capMinutes: capMinutes,
      plannedMinutes: plannedResult.data ?? 0,
    ));
  }

  Future<Result<PersonalLearningPlan?>> loadExistingPlan() =>
      loadExistingPlanFor(studentId);

  /// Student-scoped variant of [loadExistingPlan]: reads [studentId]'s
  /// active/legacy plan instead of this service's own student, so a
  /// provider family keyed by student returns that student's data (#2304).
  Future<Result<PersonalLearningPlan?>> loadExistingPlanFor(
      String studentId) async {
    try {
      await planRepo.init();
      await planContextRepo.init();
      // A failed read is a failure, never "no active plan" or "no plan":
      // masking it as success(null) hides a broken storage layer behind the
      // ordinary first-run empty state (#526).
      final activeIdResult = await planContextRepo.getActivePlanId(studentId);
      if (activeIdResult.isFailure) {
        _logger.w(
            'loadExistingPlanFor(${redactIdentifier(studentId)}) '
            'failed to read the active plan id',
            activeIdResult.error);
        return Result.failure(activeIdResult.error);
      }
      final activeId = activeIdResult.data;
      if (activeId != null && activeId.isNotEmpty) {
        final byIdResult = await planRepo.loadPlanById(activeId);
        if (byIdResult.isFailure) {
          _logger.w(
              'loadExistingPlanFor(${redactIdentifier(studentId)}) failed to load active plan '
              '$activeId',
              byIdResult.error);
          return Result.failure(byIdResult.error);
        }
        if (byIdResult.data != null) {
          return Result.success(byIdResult.data);
        }
      }
      final result = await planRepo.loadPlan(studentId);
      if (result.isFailure) {
        _logger.w(
            'loadExistingPlanFor(${redactIdentifier(studentId)}) failed to load plan',
            result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data);
    } catch (e) {
      _logger.w('loadExistingPlanFor($studentId) failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<PersonalLearningPlan?>> loadPlanById(String planId) async {
    try {
      await planRepo.init();
      final result = await planRepo.loadPlanById(planId);
      if (result.isFailure) {
        _logger.w('loadPlanById($planId) failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data);
    } catch (e) {
      _logger.w('loadPlanById failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<PersonalLearningPlan>>> getPlans() async {
    try {
      await planRepo.init();
      final result = await planRepo.getAllPlansForStudent(studentId);
      if (result.isFailure) {
        _logger.w(
            'getPlans failed to load plans for '
            '${redactIdentifier(studentId)}',
            result.error);
        return Result.failure(result.error);
      }
      return Result.success(await _dropLegacyDuplicate(result.data ?? []));
    } catch (e) {
      _logger.w('getPlans failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Older builds stored every generated plan twice: under the student id and
  /// under a UUID, with the same `generatedAt`. Removes the student-id copy so
  /// the switcher lists the plan once and deleting it cannot bring it back
  /// (#660). A legacy plan without a twin is the student's only copy and stays.
  Future<List<PersonalLearningPlan>> _dropLegacyDuplicate(
      List<PersonalLearningPlan> plans) async {
    final legacy = plans.where((p) => p.planId == studentId).firstOrNull;
    if (legacy == null ||
        !plans.any((p) =>
            p.planId != studentId && p.generatedAt == legacy.generatedAt)) {
      return plans;
    }
    final deleted = await planRepo.deletePlanById(legacy.planId);
    if (deleted.isFailure) {
      _logger.w('Failed to remove the duplicate legacy plan', deleted.error);
      return plans;
    }
    return plans.where((p) => p.planId != legacy.planId).toList();
  }

  Future<Result<String?>> getActivePlanId() async {
    try {
      await planContextRepo.init();
      final result = await planContextRepo.getActivePlanId(studentId);
      if (result.isFailure) {
        _logger.w(
            'getActivePlanId failed for ${redactIdentifier(studentId)}',
            result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data);
    } catch (e) {
      _logger.w('getActivePlanId failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> setActivePlanId(String planId) async {
    try {
      final planInit = await planRepo.init();
      if (planInit.isFailure) {
        _logger.w('setActivePlanId cannot open the plans', planInit.error);
        return Result.failure(planInit.error);
      }
      await planContextRepo.init();
      final plansResult = await planRepo.getAllPlansForStudent(studentId);
      if (plansResult.isFailure) {
        _logger.w(
            'setActivePlanId failed to load plans for ${redactIdentifier(studentId)}',
            plansResult.error);
        return Result.failure(plansResult.error);
      }
      final plans = plansResult.data ?? [];
      if (!plans.any((p) => p.planId == planId)) {
        return Result.failure('Plan $planId does not belong to student');
      }
      final result = await planContextRepo.setActivePlanId(studentId, planId);
      if (result.isFailure) return Result.failure(result.error);
      return Result.success(null);
    } catch (e) {
      _logger.w('setActivePlanId failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> deletePlan(String planId) async {
    try {
      await planRepo.init();
      await planContextRepo.init();
      final plansResult = await planRepo.getAllPlansForStudent(studentId);
      if (plansResult.isFailure) {
        _logger.w(
            'deletePlan failed to load plans for $studentId',
            plansResult.error);
        return Result.failure(plansResult.error);
      }
      final plans = await _dropLegacyDuplicate(plansResult.data ?? []);
      final target = plans.where((p) => p.planId == planId).firstOrNull;
      if (target == null) {
        return Result.failure('Plan $planId does not belong to student');
      }
      // Read the active pointer before deleting anything: a read
      // failure is an error (not "not active") and must leave both
      // the plan and the pointer untouched.
      final activeIdResult = await planContextRepo.getActivePlanId(studentId);
      if (activeIdResult.isFailure) {
        _logger.w(
            'deletePlan failed to read active plan id for $studentId',
            activeIdResult.error);
        return Result.failure(activeIdResult.error);
      }
      final activeId = activeIdResult.data;
      final deleteResult = await planRepo.deletePlanById(planId);
      if (deleteResult.isFailure) {
        _logger.w(
            'deletePlan failed to delete plan $planId', deleteResult.error);
        return Result.failure(deleteResult.error);
      }
      // Only clear the active pointer after a successful delete.
      if (activeId == planId) {
        final clearResult =
            await planContextRepo.clearActivePlanId(studentId);
        if (clearResult.isFailure) {
          _logger.w(
              'deletePlan failed to clear active plan id for $studentId',
              clearResult.error);
          return Result.failure(clearResult.error);
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('deletePlan failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<PersonalLearningPlan?>> _persistGeneratedPlan(
    PersonalLearningPlan plan, {
    required String? name,
  }) async {
    try {
      final planInitResult = await planRepo.init();
      if (planInitResult.isFailure) {
        _logger.w(
          'Failed to initialize plan repository before saving generated plan',
          planInitResult.error,
        );
        return Result.failure(
          planInitResult.error ?? 'Failed to initialize plan repository',
        );
      }
      final contextInitResult = await planContextRepo.init();
      if (contextInitResult.isFailure) {
        _logger.w(
          'Failed to initialize plan context repository before saving generated plan',
          contextInitResult.error,
        );
        return Result.failure(
          contextInitResult.error ?? 'Failed to initialize plan context repository',
        );
      }
      final planId = const Uuid().v4();
      final namedPlan = plan.copyWith(
        planId: planId,
        name: name?.isNotEmpty == true ? name! : plan.name,
      );
      final saveResult = await planRepo.savePlan(namedPlan);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to save generated plan ${namedPlan.planId}',
          saveResult.error,
        );
        return Result.failure(saveResult.error ?? 'Failed to save generated plan');
      }
      final activeResult = await planContextRepo.setActivePlanId(studentId, planId);
      if (activeResult.isFailure) {
        _logger.w(
          'Failed to persist active plan id for plan $planId',
          activeResult.error,
        );
        // The plan row already exists: delete it before reporting failure so
        // the caller's retry (the pending-action claim is reverted) cannot
        // mint a second plan and leave this one orphaned (#3928).
        final cleanupResult = await planRepo.deletePlanById(planId);
        if (cleanupResult.isFailure) {
          _logger.w(
            'Failed to delete orphaned plan $planId after active plan id failure',
            cleanupResult.error,
          );
          return Result.failure(
            '${activeResult.error ?? 'Failed to persist active plan id'} '
            '(orphaned plan $planId could not be deleted: '
            '${cleanupResult.error})',
          );
        }
        return Result.failure(
          activeResult.error ?? 'Failed to persist active plan id',
        );
      }
      return Result.success(namedPlan);
    } catch (e) {
      _logger.w('Failed to persist generated plan', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    try {
      await roadmapRepo.init();
      final result = await roadmapRepo.getRoadmapsByStudent(studentId);
      if (result.isFailure) {
        _logger.w('loadRoadmaps failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? []);
    } catch (e) {
      _logger.w('loadRoadmaps failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<PendingActionModel>>> loadPendingActions() async {
    try {
      await pendingActionRepo.init();
      final result = await pendingActionRepo.getPending(studentId);
      if (result.isFailure) {
        _logger.w('loadPendingActions failed', result.error);
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? []);
    } catch (e) {
      _logger.w('loadPendingActions failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Accepted actions whose result could not be confirmed (#4096). They cannot
  /// be accepted again; the student checks the change and dismisses them.
  Future<Result<List<PendingActionModel>>> loadActionsNeedingReview() async {
    try {
      final opened = await pendingActionRepo.init();
      if (opened.isFailure) return Result.failure(opened.error);
      return await pendingActionRepo.getNeedsReview(studentId);
    } catch (e) {
      _logger.w('loadActionsNeedingReview failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<PersonalLearningPlan?>> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    String? name,
    String? subjectId,
  }) async {
    try {
      final capRefusal = _dailyCapRefusal(hoursValue * 60, 'generatePlan');
      if (capRefusal != null) return Result.failure(capRefusal);
      await planRepo.init();
      await roadmapRepo.init();

      planService.config = PlanGenerationConfig(
        persist: false,
        planDurationDays: daysValue,
        targetMinutesPerDay: (hoursValue * 60).toDouble(),
        targetQuestionsPerDay: defaultQuestionsPerDay,
      );

      final result = await planService.generatePlan(
        studentId,
        courseName: course,
        subjectId: subjectId,
      );
      if (result.isFailure) {
        return Result.failure(result.error, errorKind: result.errorKind);
      }
      if (result.data == null) {
        return Result.success(null);
      }
      final persisted = await _persistGeneratedPlan(result.data!, name: name ?? course);
      return persisted;
    } catch (e) {
      _logger.w('generatePlan failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<PersonalLearningPlan?>> generatePlanFromSyllabus({
    required List<SyllabusGoal> syllabusGoals,
    required int daysValue,
    required int hoursValue,
    String? name,
    String? existingPlanId,
  }) async {
    try {
      final capRefusal =
          _dailyCapRefusal(hoursValue * 60, 'generatePlanFromSyllabus');
      if (capRefusal != null) return Result.failure(capRefusal);
      await planRepo.init();
      await roadmapRepo.init();

      planService.config = PlanGenerationConfig(
        persist: false,
        planDurationDays: daysValue,
        targetMinutesPerDay: (hoursValue * 60).toDouble(),
        targetQuestionsPerDay: defaultQuestionsPerDay,
      );

      final result = await planService.generatePlanFromSyllabus(
        studentId: studentId,
        syllabusGoals: syllabusGoals,
      );
      if (result.isFailure) {
        return Result.failure(result.error, errorKind: result.errorKind);
      }
      if (result.data == null) {
        return Result.success(null);
      }
      if (existingPlanId != null && existingPlanId.isNotEmpty) {
        await planRepo.init();
        final existingResult = await planRepo.loadPlanById(existingPlanId);
        final existing = existingResult.data;
        final preserved = result.data!.copyWith(
          planId: existingPlanId,
          name: existing?.name.isNotEmpty == true ? existing!.name : (name ?? ''),
        );
        final saveResult = await planRepo.savePlan(preserved);
        if (saveResult.isFailure) {
          _logger.w(
            'Failed to save generated plan ${preserved.planId}',
            saveResult.error,
          );
          return Result.failure(saveResult.error ?? 'Failed to save generated plan');
        }
        await planContextRepo.init();
        final activeResult = await planContextRepo.setActivePlanId(studentId, existingPlanId);
        if (activeResult.isFailure) {
          _logger.w(
            'Failed to persist active plan id for plan $existingPlanId',
            activeResult.error,
          );
          return Result.failure(
            activeResult.error ?? 'Failed to persist active plan id',
          );
        }
        return Result.success(preserved);
      }
      final persisted = await _persistGeneratedPlan(result.data!, name: name);
      return persisted;
    } catch (e) {
      _logger.w('generatePlanFromSyllabus failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<PersonalLearningPlan?>> addSubjectToPlan({
    required SyllabusGoal newGoal,
    required PersonalLearningPlan existingPlan,
  }) async {
    try {
      final existingGoals = existingPlan.syllabusGoals;
      // The planner widget guards duplicates, but the mentor tool path
      // (add_subject_to_plan -> onAddSubject -> here) does not: appending the
      // same subject twice doubles its daily hours and duplicates its sliders
      // (#2126). Reject before touching any storage; hours for an existing
      // subject are changed through updateSyllabusGoalHours instead.
      if (existingGoals.any((g) => g.subjectId == newGoal.subjectId)) {
        _logger.w(
          'addSubjectToPlan rejected duplicate subject ${newGoal.subjectId}; '
          'already part of plan ${existingPlan.planId}',
        );
        return Result.failure(
          'Subject ${newGoal.subjectId} is already part of this plan',
        );
      }

      await planRepo.init();
      await roadmapRepo.init();
      // #2124: plans generated by the single-subject path (or by the mentor's
      // create_plan) persist no `syllabus_goals` metadata, and the getter
      // correctly reports that absence as an empty list. Rebuilding from only
      // the new goal would silently drop every existing subject, so
      // reconstruct the existing goals from the plan itself first and refuse
      // the add when nothing can be reconstructed.
      final List<SyllabusGoal> effectiveGoals;
      if (existingGoals.isEmpty) {
        final synthesized = await _synthesizeSyllabusGoals(existingPlan);
        if (synthesized.isFailure) {
          _logger.w(
            'addSubjectToPlan failed to reconstruct plan subjects',
            synthesized.error,
          );
          return Result.failure(synthesized.error ??
              'Could not reconstruct the plan subjects; nothing was changed');
        }
        effectiveGoals = synthesized.data ?? const <SyllabusGoal>[];
      } else {
        effectiveGoals = existingGoals;
      }
      if (effectiveGoals.isEmpty) {
        _logger.w(
          'addSubjectToPlan refused: plan ${existingPlan.planId} has no '
          'syllabus goals and no subject topics to reconstruct them from',
        );
        return Result.failure(
          'This plan has no per-subject goals and no subject topics to '
          'reconstruct them from. Regenerate the plan first, then add the subject.',
        );
      }
      final combinedGoals = [...effectiveGoals, newGoal];
      final dims = PlannerService.computeSyllabusDimensions(combinedGoals);

      // `adjustPace` rescales the daily targets without rewriting
      // `syllabus_goals`, so the goals alone can be stale. Adding a subject
      // must extend the plan's current pace by the new subject's hours
      // instead of recomputing the target from the goals and silently
      // discarding a pace change (#2546).
      final double targetMinutesPerDay;
      if (existingPlan.targetMinutesPerDay > 0) {
        targetMinutesPerDay =
            existingPlan.targetMinutesPerDay + newGoal.targetHoursPerDay * 60;
      } else {
        // Legacy plan without a pace target: fall back to the goals.
        targetMinutesPerDay = (dims.hours * 60).toDouble();
      }

      final capMinutes = _resolveDailyCapMinutes();
      if (capMinutes > 0 && targetMinutesPerDay > capMinutes) {
        _logger.w(
          'addSubjectToPlan blocked by daily cap: requested '
          '${targetMinutesPerDay.round()}min/day exceeds cap ${capMinutes}min/day',
        );
        return Result.failure(
          'Adding ${newGoal.subjectTitle} would raise the daily target to '
          '${targetMinutesPerDay.round()} minutes, above the daily study cap '
          'of $capMinutes minutes',
        );
      }

      planService.config = PlanGenerationConfig(
        persist: false,
        planDurationDays: dims.days.clamp(1, 365),
        targetMinutesPerDay: targetMinutesPerDay,
        targetQuestionsPerDay: defaultQuestionsPerDay,
      );

      final result = await planService.generatePlanFromSyllabus(
        studentId: studentId,
        syllabusGoals: combinedGoals,
      );

      if (result.isSuccess && result.data != null) {
        final newPlan = result.data!;
        final oldDateRanges = existingPlan.dailyPlans
            .where((d) => !d.isRestDay)
            .map((d) => d.date.toIso8601String())
            .toList();
        final updatedMetadata = Map<String, dynamic>.from(newPlan.metadata ?? {});
        updatedMetadata['previous_plan_dates'] = oldDateRanges;
        // Preserve pacing state that regeneration would otherwise discard:
        // the last redistribution marker (so catch-up work already moved onto
        // future days is not silently re-triggered) plus the student's manual
        // rest-day/completed-day flags, matched by calendar date so the
        // monthly subject-add does not reset scheduling decisions the student
        // already made. (vision §83-84: adapt plans as progress changes;
        // track actual adherence vs intended schedule.)
        final lastRedistribution =
            existingPlan.metadata?['lastRedistributionDate'];
        if (lastRedistribution != null) {
          updatedMetadata['lastRedistributionDate'] = lastRedistribution;
        }
        final mergedDailyPlans = _mergeDailyPlanState(
          existingPlan.dailyPlans, newPlan.dailyPlans);
        final preservedNewPlan = newPlan.copyWith(
          planId: existingPlan.planId,
          name: existingPlan.name,
          dailyPlans: mergedDailyPlans,
          metadata: updatedMetadata,
        );
        final saveResult = await planRepo.savePlan(preservedNewPlan);
        if (saveResult.isFailure) {
          _logger.w(
            'Failed to save plan ${preservedNewPlan.planId} with added subject',
            saveResult.error,
          );
          return Result.failure(saveResult.error ?? 'Failed to save plan');
        }
        await planContextRepo.init();
        final activeResult = await planContextRepo.setActivePlanId(studentId, existingPlan.planId);
        if (activeResult.isFailure) {
          _logger.w(
            'Failed to persist active plan id for plan ${existingPlan.planId}',
            activeResult.error,
          );
          return Result.failure(
            activeResult.error ?? 'Failed to persist active plan id',
          );
        }
        return Result.success(preservedNewPlan);
      }

      _logger.w('addSubjectToPlan plan generation failed: ${result.error}');
      return Result.failure(
        result.error ?? 'Plan could not be generated; nothing was saved',
      );
    } catch (e) {
      _logger.w('addSubjectToPlan failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Reconstructs per-subject syllabus goals for a plan persisted without
  /// `syllabus_goals` metadata (single-subject `generatePlan` or mentor
  /// `create_plan`).
  ///
  /// Groups the plan's scheduled priority topics by subject (falling back to
  /// the topic repository when a [PlannedTopic] carries no subject id),
  /// derives each subject's daily hours from its planned minutes per study
  /// day, and uses the plan's own duration as the target days. This keeps
  /// every existing subject in the regenerated plan when a subject is added
  /// (#2124) instead of rebuilding from the new goal alone. Returns an empty
  /// list when no scheduled topic resolves to a subject, so the caller can
  /// refuse rather than drop subjects; returns a failure (never a partial
  /// list) when the topics box cannot be initialized or a topic read fails,
  /// so a failed subject is never silently dropped.
  Future<Result<List<SyllabusGoal>>> _synthesizeSyllabusGoals(
    PersonalLearningPlan plan,
  ) async {
    final minutesBySubject = <String, int>{};
    final daysBySubject = <String, Set<DateTime>>{};
    var topicsInitialized = false;
    for (final day in plan.dailyPlans) {
      for (final topic in day.priorityTopics) {
        var subjectId = topic.subjectId;
        if (subjectId.isEmpty) {
          // #2124: the topics box may not be open yet on this path
          // (addSubjectToPlan only initialized plan and roadmap). Open it
          // lazily, propagating failure, before the fallback lookups.
          if (!topicsInitialized) {
            final initResult = await topicRepository.init();
            if (initResult.isFailure) {
              _logger.w(
                'Failed to initialize the topics box while reconstructing '
                'syllabus goals for plan ${plan.planId}',
                initResult.error,
              );
              return Result.failure(
                initResult.error ?? 'Failed to initialize the topics box',
              );
            }
            topicsInitialized = true;
          }
          final topicResult = await topicRepository.get(topic.topicId);
          if (topicResult.isFailure) {
            _logger.w('Failed to read topic ${topic.topicId}', topicResult.error);
            return Result.failure(
                topicResult.error ?? 'Failed to read topic ${topic.topicId}');
          }
          subjectId = topicResult.data?.subjectId ?? '';
        }
        if (subjectId.isEmpty) continue;
        minutesBySubject[subjectId] =
            (minutesBySubject[subjectId] ?? 0) + topic.estimatedMinutes;
        daysBySubject
            .putIfAbsent(subjectId, () => <DateTime>{})
            .add(day.date.dateOnly);
      }
    }
    final targetDays = plan.planDurationDays > 0 ? plan.planDurationDays : 30;
    return Result.success(minutesBySubject.entries.map((entry) {
      final studyDays = daysBySubject[entry.key]!.length;
      final perDayMinutes = studyDays > 0 ? entry.value / studyDays : 0.0;
      return SyllabusGoal(
        subjectId: entry.key,
        subjectTitle: entry.key,
        targetDays: targetDays,
        targetHoursPerDay: (perDayMinutes / 60).round().clamp(1, 8),
      );
    }).toList());
  }

  /// Carries the student's manual rest days from [previous] into
  /// [regenerated] by matching calendar dates, so a monthly subject-add does
  /// not silently reset the rest days already chosen by the student.
  ///
  /// Completion is deliberately not carried: it is derived from adherence
  /// records on load, never stored on the day, so there is no state to merge
  /// (#566).
  ///
  /// A rest day is kept target-free and topic-free: `markRestDay` writes zero
  /// targets with the rest focus, and `recordDailyAdherence` does not exclude
  /// rest days, so merging only the flag onto a regenerated day would score it
  /// against real study targets (#1472).
  ///
  /// Only matching calendar dates are touched; the regenerated plan's
  /// freshly-derived topics/exercises for the added subject are preserved on
  /// every other day. Days the student left untouched are passed through
  /// unchanged.
  List<DailyPlan> _mergeDailyPlanState(
    List<DailyPlan> previous,
    List<DailyPlan> regenerated,
  ) {
    if (previous.isEmpty) return regenerated;

    final previousByDate = <DateTime, DailyPlan>{
      for (final d in previous) d.date.dateOnly: d,
    };

    return regenerated.map((d) {
      final prev = previousByDate[d.date.dateOnly];
      if (prev == null) return d;
      if (prev.isRestDay) {
        // Rebuild the rest-day shape from the regenerated day (keeping its
        // date/day number) instead of copying the flag alone: 0 targets,
        // empty topic/review lists and the rest focus keep the day out of
        // adherence scoring.
        return DailyPlan(
          date: d.date,
          dayNumber: d.dayNumber,
          priorityTopics: const <PlannedTopic>[],
          reviewQuestionIds: const <String>[],
          stretchGoalQuestionIds: const <String>[],
          targetQuestions: 0,
          targetMinutes: 0,
          focus: prev.focus,
          isRestDay: true,
        );
      }
      return d;
    }).toList();
  }

  Future<Result<RoadmapModel?>> createRoadmap({
    required String goal,
    required int days,
    required AppLocalizations l10n,
    String? subjectId,
  }) async {
    try {
      final refusal = _roadmapDaysRefusal(days);
      if (refusal != null) {
        _logger.w('createRoadmap refused: $refusal');
        return Result.failure(refusal);
      }
      final now = _clock.now();
      final targetDate = addCalendarDays(now, days);
      final numMilestones = (days / 7).ceil().clamp(1, 52);
      final milestones = <MilestoneModel>[];

      List<String> syllabusTopicIds = [];
      if (subjectId != null) {
        final result = await syllabusResolver.resolveSyllabus(
          subjectId: subjectId,
          studentId: studentId,
          l10n: l10n,
        );
        if (result.isFailure) {
          // Without a resolved syllabus every milestone would be saved with
          // `topicsCovered: []`, so it could never be completed by
          // linkDailyPlanToRoadmap while the UI still reports success (#1262).
          _logger.w(
            'createRoadmap: syllabus resolution failed for subject '
            '$subjectId: ${result.error}',
          );
          return Result.failure(
            result.error ?? 'Failed to resolve syllabus for subject $subjectId',
          );
        }
        syllabusTopicIds = result.data!.map((n) => n.topic.id).toList();
      }

      for (var i = 0; i < numMilestones; i++) {
        final startIdx = (i * syllabusTopicIds.length / numMilestones).round();
        final endIdx = ((i + 1) * syllabusTopicIds.length / numMilestones).round();
        final milestoneTopics = syllabusTopicIds.sublist(
          startIdx.clamp(0, syllabusTopicIds.length),
          endIdx.clamp(0, syllabusTopicIds.length),
        );

        milestones.add(MilestoneModel(
          id: const Uuid().v4(),
          title: PlanText.weekNumber(i + 1),
          description: subjectId != null
              ? PlanText.syllabusTopics(milestoneTopics.length)
              : PlanText.milestoneForWeek(i + 1),
          deadline: addCalendarDays(
            now,
            ((i + 1) * days / numMilestones).round(),
          ),
          order: i + 1,
          topicsCovered: milestoneTopics,
          assessmentCriteria: subjectId != null
              ? [PlanText.masteryRequirement()]
              : [],
        ));
      }

      final roadmap = RoadmapModel(
        id: const Uuid().v4(),
        studentId: studentId,
        goal: goal,
        createdAt: now,
        targetCompletionDate: targetDate,
        milestones: milestones,
        status: 'active',
        subjectId: subjectId,
      );

      await roadmapRepo.init();
      final saveResult = await roadmapRepo.saveRoadmap(roadmap);
      if (saveResult.isFailure) {
        // A failed write is not a created roadmap (#517): the UI would
        // claim success while the roadmap was never persisted.
        _logger.w('Failed to save created roadmap', saveResult.error);
        return Result.failure(saveResult.error);
      }
      return Result.success(roadmap);
    } catch (e) {
      _logger.w('createRoadmap failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Zero or negative days would save a roadmap that is already overdue
  /// (#1745). The upper bound is the plan generator's.
  static String? _roadmapDaysRefusal(int days) => days >= 1 && days <= 365
      ? null
      : 'Roadmap days must be between 1 and 365, not $days';

  Future<Result<RoadmapModel?>> updateRoadmap({
    required String roadmapId,
    required String goal,
    required int days,
    required AppLocalizations l10n,
    String? subjectId,
  }) async {
    try {
      final refusal = _roadmapDaysRefusal(days);
      if (refusal != null) {
        _logger.w('updateRoadmap refused for $roadmapId: $refusal');
        return Result.failure(refusal);
      }
      await roadmapRepo.init();
      final existingResult = await roadmapRepo.loadRoadmap(roadmapId);
      if (existingResult.isFailure) {
        _logger.w(
          'Failed to load roadmap $roadmapId for update',
          existingResult.error,
        );
        return Result.failure(existingResult.error);
      }
      final existing = existingResult.data;
      if (existing == null) return Result.success(null);

      final now = _clock.now();
      final targetDate = addCalendarDays(now, days);
      // `copyWith` keeps the existing subject when the argument is null, so
      // the milestone regeneration must reason about that effective value.
      final effectiveSubjectId = subjectId ?? existing.subjectId;
      final subjectChanged = effectiveSubjectId != existing.subjectId;

      // #524: a changed subject must re-resolve the syllabus, otherwise the
      // milestones keep covering the old subject's topics.
      var reResolveTopics = false;
      var syllabusTopicIds = <String>[];
      if (subjectChanged && effectiveSubjectId != null) {
        final resolved = await syllabusResolver.resolveSyllabus(
          subjectId: effectiveSubjectId,
          studentId: studentId,
          l10n: l10n,
        );
        if (resolved.isSuccess) {
          reResolveTopics = true;
          syllabusTopicIds = resolved.data!.map((n) => n.topic.id).toList();
        } else {
          _logger.w(
            'Failed to resolve syllabus for subject $effectiveSubjectId while '
            'updating roadmap $roadmapId; keeping existing milestone topics',
            resolved.error,
          );
        }
      }

      final updated = existing.copyWith(
        goal: goal,
        targetCompletionDate: targetDate,
        subjectId: subjectId,
        milestones: _regenerateMilestones(
          existing: existing.milestones,
          days: days,
          now: now,
          l10n: l10n,
          subjectId: effectiveSubjectId,
          syllabusTopicIds: syllabusTopicIds,
          reResolveTopics: reResolveTopics,
        ),
      );

      final saveResult = await roadmapRepo.saveRoadmap(updated);
      if (saveResult.isFailure) {
        // #524: the edit must not be reported as applied when the write
        // failed.
        _logger.w(
          'Failed to save updated roadmap $roadmapId',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      return Result.success(updated);
    } catch (e) {
      _logger.w('updateRoadmap failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Rebuilds the milestones of an edited roadmap (#524).
  ///
  /// The week count follows the edited [days] (the same formula as
  /// [createRoadmap]), each deadline is re-anchored from [now], and topics
  /// are re-partitioned: from the re-resolved [syllabusTopicIds] when the
  /// subject changed, otherwise from the union of the existing milestones'
  /// topics. Milestone ids, completion flags and progress are preserved by
  /// index so `plannedVsActual` keeps matching and completed weeks stay
  /// completed.
  List<MilestoneModel> _regenerateMilestones({
    required List<MilestoneModel> existing,
    required int days,
    required DateTime now,
    required AppLocalizations l10n,
    required String? subjectId,
    required List<String> syllabusTopicIds,
    required bool reResolveTopics,
  }) {
    final count = (days / 7).ceil().clamp(1, 52);
    final topicIds = reResolveTopics
        ? syllabusTopicIds
        : existing.expand((m) => m.topicsCovered).toList();
    final milestones = <MilestoneModel>[];
    for (var i = 0; i < count; i++) {
      final previous = i < existing.length ? existing[i] : null;
      final startIdx = (i * topicIds.length / count).round();
      final endIdx = ((i + 1) * topicIds.length / count).round();
      final milestoneTopics = topicIds.sublist(
        startIdx.clamp(0, topicIds.length),
        endIdx.clamp(0, topicIds.length),
      );
      milestones.add(MilestoneModel(
        id: previous?.id ?? const Uuid().v4(),
        title: PlanText.weekNumber(i + 1),
        description: subjectId != null
            ? PlanText.syllabusTopics(milestoneTopics.length)
            : PlanText.milestoneForWeek(i + 1),
        deadline: addCalendarDays(now, ((i + 1) * days / count).round()),
        order: i + 1,
        topicsCovered: milestoneTopics,
        assessmentCriteria: previous?.assessmentCriteria ??
            (subjectId != null ? [PlanText.masteryRequirement()] : const <String>[]),
        isCompleted: previous?.isCompleted ?? false,
        progress: previous?.progress ?? 0.0,
      ));
    }
    return milestones;
  }

  /// Per-roadmap tails of in-flight milestone toggles (#2301). Each toggle
  /// chains onto the previous one for the same roadmap, so the
  /// load-modify-save cycle can never interleave with another toggle and
  /// drop an update.
  final Map<String, Future<void>> _milestoneToggleChains = {};

  Future<Result<RoadmapModel?>> toggleMilestoneCompletion({
    required String roadmapId,
    required String milestoneId,
    required bool isCompleted,
  }) {
    final previous =
        _milestoneToggleChains[roadmapId] ?? Future<void>.value();
    final gate = Completer<void>();
    _milestoneToggleChains[roadmapId] = gate.future;
    return previous
        .then((_) => _toggleMilestoneCompletionLocked(
              roadmapId: roadmapId,
              milestoneId: milestoneId,
              isCompleted: isCompleted,
            ))
        .whenComplete(() {
      gate.complete();
      if (identical(_milestoneToggleChains[roadmapId], gate.future)) {
        unawaited(_milestoneToggleChains.remove(roadmapId)!);
      }
    });
  }

  Future<Result<RoadmapModel?>> _toggleMilestoneCompletionLocked({
    required String roadmapId,
    required String milestoneId,
    required bool isCompleted,
  }) async {
    try {
      await roadmapRepo.init();
      final result = await roadmapRepo.loadRoadmap(roadmapId);
      final roadmap = result.data;
      if (roadmap == null) return Result.success(null);

      final now = _clock.now();
      final plannedVsActual = Map<String, double>.from(roadmap.plannedVsActual ?? {});

      final updatedMilestones = roadmap.milestones.map((m) {
        if (m.id == milestoneId) {
          if (isCompleted) {
            plannedVsActual[m.id] = now.millisecondsSinceEpoch.toDouble();
          } else {
            plannedVsActual.remove(m.id);
          }
          return m.copyWith(isCompleted: isCompleted);
        }
        return m;
      }).toList();

      final completedCount = updatedMilestones.where((m) => m.isCompleted).length;
      final newPercentage = (completedCount / updatedMilestones.length * 100);
      final updated = roadmap.copyWith(
        milestones: updatedMilestones,
        completionPercentage: newPercentage,
        status: RoadmapModel.statusFor(newPercentage, roadmap.status),
        // Always pass the map, even when empty: copyWith treats null as
        // "keep", so un-completing the last milestone would otherwise save
        // the stale completion timestamps back (#555).
        plannedVsActual: plannedVsActual,
      );

      final saveResult = await roadmapRepo.saveRoadmap(updated);
      if (saveResult.isFailure) {
        // A failed write must not look like a completed milestone toggle
        // (#517).
        _logger.w('Failed to save milestone completion', saveResult.error);
        return Result.failure(saveResult.error);
      }
      return Result.success(updated);
    } catch (e) {
      _logger.w('toggleMilestoneCompletion failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Planned end of [session]: its recorded [Session.endTime] when present,
  /// otherwise start + planned duration. Legacy sessions without a planned
  /// duration fall back to the recent-session window (1h) so their
  /// scheduled/missed classification keeps the pre-#2627 threshold.
  DateTime _plannedEnd(Session session) {
    final endTime = session.endTime;
    if (endTime != null) return endTime;
    final minutes = session.plannedDurationMinutes ??
        Timeouts.recentSessionWindow.inMinutes;
    return session.startTime.add(Duration(minutes: minutes));
  }

  /// A lesson that must never appear as scheduled/missed, block a booking,
  /// or count planned minutes: finished, ended, or cancelled (#2288).
  bool _isInactiveLesson(Session session) =>
      session.completed ||
      session.endTime != null ||
      session.status == SessionStatus.cancelled ||
      session.status == SessionStatus.completed;

  /// Whether [session] is still running at [now]: explicitly in progress,
  /// or not yet past its planned end (a long lesson must not flip to
  /// missed mid-run, #2627).
  bool _isStillRunning(Session session, DateTime now) =>
      session.status == SessionStatus.inProgress ||
      !_plannedEnd(session).isBefore(now);

  /// What a student does on their own is nothing to start or to reschedule: a
  /// focus session, or a practice session that runs or was left behind. Practice
  /// is also what a session without a type is read as, so one that is still only
  /// planned was booked. A reminder or a tutor always means a lesson.
  bool _isLesson(Session session) =>
      session.reminderScheduled ||
      session.tutorMetadata != null ||
      switch (session.type) {
        SessionType.focus => false,
        SessionType.practice => session.status == SessionStatus.planned,
        SessionType.tutoring || SessionType.manual => true,
      };

  /// Shared scheduled classification (#358): [getScheduledLessons] is the
  /// only reader of "upcoming", so it must not re-derive the conditions.
  bool _isScheduledLesson(Session session, DateTime now) =>
      _isLesson(session) &&
      !_isInactiveLesson(session) &&
      _isStillRunning(session, now);

  /// Shared missed classification (#358): [getMissedLessons] and
  /// [dismissAllMissed] must agree on exactly which lessons count as missed
  /// so the dismiss flow can never act on a lesson the read did not report.
  bool _isMissedLesson(Session session, DateTime now) =>
      _isLesson(session) &&
      !_isInactiveLesson(session) &&
      session.status != SessionStatus.inProgress &&
      _plannedEnd(session).isBefore(now);

  /// Why [durationMinutes] cannot be booked, or null when it can. A value of
  /// zero or less would pass the daily cap and never overlap anything (#2047).
  static String? _durationRefusal(int durationMinutes) =>
      durationMinutes > 0 && durationMinutes <= Duration.minutesPerDay
          ? null
          : 'Lesson duration must be between 1 and '
              '${Duration.minutesPerDay} minutes, not $durationMinutes';

  Future<Result<bool>> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    int durationMinutes = defaultSessionDurationMinutes,
  }) async {
    final refusal = _durationRefusal(durationMinutes);
    if (refusal != null) {
      _logger.w('Refusing to schedule lesson: $refusal');
      return Result.failure(refusal);
    }
    if (topicId.isEmpty || subjectId.isEmpty) {
      _logger.w(
        'Refusing to schedule lesson with empty ids: '
        'topicId="$topicId" subjectId="$subjectId"',
      );
      return Result.failure(
        'topicId and subjectId are required to schedule a lesson',
      );
    }
    // Set once the primary session save lands (#1861): from that point the
    // booking has happened, so no later secondary failure (lesson-state
    // write, reminder arming, prep enqueue) may report the booking as
    // failed — a pending action must never be revertible once its side
    // effect landed, or a retry would book a second session.
    String? savedSessionId;
    try {
      await sessionRepo.init();
      // Daily-cap gate (#814): never book workload that pushes the day's
      // already-planned minutes past the student's configured cap.
      final capMinutes = _resolveDailyCapMinutes();
      if (capMinutes > 0) {
        final plannedResult = await _plannedMinutesOn(scheduledTime);
        if (plannedResult.isFailure) {
          _logger.w(
            'scheduleLesson refused: could not read planned minutes for '
            '${scheduledTime.dateOnly}',
            plannedResult.error,
          );
          return Result.failure(
            'Failed to load sessions while checking planned minutes; '
            'booking refused: '
            '${plannedResult.error ?? 'session read failed'}',
          );
        }
        final alreadyPlanned = plannedResult.data ?? 0;
        if (alreadyPlanned + durationMinutes > capMinutes) {
          _logger.w(
            'scheduleLesson blocked by daily cap: ${alreadyPlanned}min already '
            'planned on ${scheduledTime.dateOnly} + ${durationMinutes}min new '
            'exceeds cap ${capMinutes}min',
          );
          return Result.failure(
            'Booking $durationMinutes minutes would exceed the daily study '
            'cap of $capMinutes minutes '
            '($alreadyPlanned minutes already planned that day)',
          );
        }
      }
      // Conflict gate (#2287): refuse to persist a booking that overlaps
      // an existing lesson, whatever the caller (booking sheet checks
      // up-front, but agent tools / executors call this directly). A
      // failed conflict check must not book blind, so it propagates.
      final conflictResult = await hasSchedulingConflict(
        startTime: scheduledTime,
        durationMinutes: durationMinutes,
      );
      if (conflictResult.isFailure) {
        _logger.w(
          'scheduleLesson conflict check failed; nothing was booked',
          conflictResult.error,
        );
        return Result.failure(conflictResult.error);
      }
      if (conflictResult.data ?? false) {
        _logger.w(
          'scheduleLesson blocked by scheduling conflict at '
          '${scheduledTime.toIso8601String()} for $durationMinutes minutes',
        );
        return Result.failure(
          'Scheduling conflict: a lesson already occupies '
          '${scheduledTime.toIso8601String()} for $durationMinutes minutes',
        );
      }
      final session = Session(
        id: const Uuid().v4(),
        studentId: studentId,
        subjectId: subjectId,
        topicId: topicId,
        type: SessionType.tutoring,
        startTime: scheduledTime,
        plannedDurationMinutes: durationMinutes,
        completed: false,
        tutorMetadata: TutorMetadata(topicTitle: topicTitle),
      );
      final result = await sessionRepo.save(session.id, session);
      if (!result.isSuccess) {
        _logger.w(
          'Failed to save scheduled session ${session.id}',
          result.error,
        );
        return Result.failure(result.error ?? 'Failed to save session');
      }
      savedSessionId = session.id;
      var lessonStateSaved = true;
      Session finalSession = session;
      final lessonAgent = lessonAgentService;
      if (lessonAgent != null && topicId.isNotEmpty) {
        final executor = idleExecutor;
        if (executor != null) {
          // Vision Next-Term §4.1: lesson pre-generation is preparation and
          // must run off-period through the shared IdleExecutor, not block the
          // live booking turn. Mark the session not-ready until the prep task
          // links the generated lesson back; TutorService already falls back to
          // live generation when a lesson is not ready by class time.
          finalSession = session.copyWith(lessonReady: false);
          lessonStateSaved = await _persistLessonState(
            session.id,
            finalSession,
          );
          if (lessonStateSaved) {
            await _enqueueLessonPrep(executor, finalSession);
          }
        } else {
          try {
            final lessonResult = await lessonAgent.generateLesson(
              subjectId: subjectId,
              topicId: topicId,
              topicTitle: topicTitle,
              localeName: _localeName,
              // Vision Next-Term §0/§4.1: even the degraded inline path is
              // lesson preparation. Stamp the prep category explicitly so the
              // tokens are not recorded under the live `generation` bucket
              // (`lesson_agent` would otherwise resolve to it).
              feature: PrepCategory.lessonPrep.taskTypeKey,
              taskType: PrepCategory.lessonPrep.taskTypeKey,
            );
            if (lessonResult.isFailure) {
              _logger.w(
                'Lesson generation failed',
                lessonResult.error,
              );
            }
            final lesson = lessonResult.data;
            finalSession = lesson != null
                ? session.copyWith(
                    lessonIds: [lesson.id],
                    lessonReady: true,
                  )
                : session.copyWith(lessonReady: false);
            lessonStateSaved = await _persistLessonState(
              session.id,
              finalSession,
            );
          } catch (e) {
            _logger.w('Lesson generation failed', e);
            finalSession = session.copyWith(lessonReady: false);
            lessonStateSaved = await _persistLessonState(
              session.id,
              finalSession,
            );
          }
        }
      }

      // Arm an OS-level one-shot reminder so the lesson notification
      // fires even while the app is backgrounded or terminated. A reminder
      // failure is secondary: the session is already persisted, so it must
      // not fail the booking (#1861).
      try {
        final armResult = await _armLessonReminder(finalSession);
        if (armResult.isFailure) {
          _logger.w(
            'Failed to arm lesson reminder for booked session ${session.id}',
            armResult.error,
          );
        }
      } catch (e) {
        _logger.w(
          'Failed to arm lesson reminder for booked session ${session.id}',
          e,
        );
      }

      if (!lessonStateSaved) {
        _logger.w(
          'Lesson-state write failed for booked session ${session.id}; '
          'the booking itself was already persisted, so it is reported '
          'as scheduled and must not be retried as a new booking',
        );
      }
      return Result.success(true);
    } catch (e) {
      if (savedSessionId != null) {
        // The session was already saved before this secondary failure:
        // reporting failure here would restore the pending action and a
        // retry would book a duplicate session (#1861).
        _logger.w(
          'Secondary failure after session $savedSessionId was saved; '
          'reporting the booking as scheduled instead of failing it',
          e,
        );
        return Result.success(true);
      }
      _logger.w('Failed to schedule lesson', e);
      return Result.failure(e.toString());
    }
  }

  /// Enqueues off-period lesson pre-generation for [session] on the shared
  /// [IdleExecutor] (Vision Next-Term §4.1). The task is a visible `lesson_prep`
  /// job subject to budget / quiet-hours / per-subject gates, and links the
  /// generated lesson back to the session when it finishes.
  ///
  /// A queue failure must never fail the booking itself: the session is already
  /// saved as not-ready and the tutor falls back to live generation at class
  /// time, so the failure is logged and swallowed here.
  Future<void> _enqueueLessonPrep(IdleExecutor executor, Session session) async {
    final topicTitle =
        session.tutorMetadata?.topicTitle ?? session.topicId ?? 'Lesson';
    try {
      final enqueued = await executor.enqueuePrepTool(
        'Pre-generate lesson: $topicTitle',
        () => _generateAndLinkLesson(session, topicTitle),
        requiresHeavy: true,
        feature: PrepCategory.lessonPrep.taskTypeKey,
        taskType: PrepCategory.lessonPrep.taskTypeKey,
        subjectId: session.subjectId,
        estimatedInputTokens: 8000,
        estimatedOutputTokens: 3000,
        jobId: session.id,
      );
      if (enqueued.isFailure) {
        _logger.w(
          'Failed to enqueue lesson prep for session ${session.id}: '
          '${enqueued.error}',
        );
      }
    } catch (e) {
      _logger.w('Failed to enqueue lesson prep for session ${session.id}', e);
    }
  }

  /// Generates the lesson as a prep task and links it to [session], preserving
  /// any state written concurrently (e.g. the `reminderScheduled` flag armed by
  /// [_armLessonReminder]) by re-reading the session before saving.
  Future<Map<String, dynamic>> _generateAndLinkLesson(
    Session session,
    String topicTitle,
  ) async {
    final lessonAgent = lessonAgentService;
    if (lessonAgent == null) {
      _logger.w(
        'Lesson pre-generation is not configured; skipping prep for '
        'session ${session.id}',
      );
      return {
        'success': false,
        'error': 'Lesson pre-generation is not configured',
      };
    }
    try {
      final booked = (await sessionRepo.get(session.id)).data;
      if (booked == null ||
          booked.completed ||
          booked.status == SessionStatus.cancelled ||
          booked.lessonReady == true) {
        return {'success': false, 'error': 'Session no longer needs preparation'};
      }
      final lessonResult = await lessonAgent.generateLesson(
        subjectId: session.subjectId ?? '',
        topicId: session.topicId ?? '',
        topicTitle: topicTitle,
        localeName: _localeName,
        feature: PrepCategory.lessonPrep.taskTypeKey,
        taskType: PrepCategory.lessonPrep.taskTypeKey,
      );
      if (lessonResult.isFailure || lessonResult.data == null) {
        return {
          'success': false,
          'error': lessonResult.error ?? 'Lesson generation returned no lesson',
        };
      }
      final lesson = lessonResult.data!;

      final currentResult = await sessionRepo.get(session.id);
      final current = currentResult.data;
      if (current == null ||
          current.completed ||
          current.status == SessionStatus.cancelled ||
          current.lessonReady == true) {
        return {'success': false, 'error': 'Session changed during preparation'};
      }
      final lessonIds = [...current.lessonIds];
      if (!lessonIds.contains(lesson.id)) lessonIds.add(lesson.id);
      final linked = current.copyWith(
        lessonIds: lessonIds,
        lessonReady: true,
      );
      final saveResult = await sessionRepo.save(linked.id, linked);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to link prepared lesson ${lesson.id} to session ${session.id}',
          saveResult.error,
        );
        return {'success': false, 'error': saveResult.error};
      }

      final ns = _notificationService;
      if (ns != null) {
        final notifResult = await ns.showLessonReady(
          id: NotificationService.lessonReadyNotificationId(lesson.id),
          topicTitle: topicTitle,
          lessonId: lesson.id,
        );
        if (notifResult.isFailure) {
          _logger.w(
            'Failed to show lesson-ready notification for ${lesson.id}',
            notifResult.error,
          );
        }
      }
      return {'success': true, 'lessonId': lesson.id};
    } catch (e) {
      _logger.w('Scheduled lesson prep failed for session ${session.id}', e);
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Runs the lesson-prep task body for [session]: generates the lesson and
  /// links it back. Exposed for tests because the production caller runs it
  /// inside the [IdleExecutor] closure, so the missing-[lessonAgentService]
  /// guard in [_generateAndLinkLesson] is unreachable through the public API.
  @visibleForTesting
  Future<Map<String, dynamic>> runLessonPrep(
    Session session,
    String topicTitle,
  ) => _generateAndLinkLesson(session, topicTitle);

  Future<bool> _persistLessonState(String sessionId, Session session) async {
    final saveResult = await sessionRepo.save(sessionId, session);
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to save lesson state for session $sessionId',
        saveResult.error,
      );
    }
    return saveResult.isSuccess;
  }

  /// Arms an OS-level upcoming-lesson reminder for [session] via
  /// [NotificationService.scheduleLessonReminder]. Sets the persisted
  /// `reminderScheduled` flag on successful scheduling so the foreground
  /// `EngagementScheduler` can skip the lesson and avoid double-firing.
  /// Past lessons are skipped — they are handled by the missed-lessons
  /// flow, not upcoming reminders.
  ///
  /// Returns success(true) when the OS alarm was armed, success(false) when
  /// it was skipped (no notification service, or the lesson already
  /// started), and failure when the alarm could not be scheduled.
  Future<Result<bool>> _armLessonReminder(Session session) async {
    final ns = _notificationService;
    if (ns == null) return Result.success(false);
    if (!_lessonRemindersEnabled()) {
      // #314: the lesson channel (or the master switch) is off. Never arm an
      // OS alarm the user disabled; reconcileLessonReminders cancels any
      // stale one instead.
      return Result.success(false);
    }
    if (!session.startTime.isAfter(_clock.now())) return Result.success(false);
    final result = await ns.scheduleLessonReminder(
      sessionId: session.id,
      lessonTitle:
          session.tutorMetadata?.topicTitle ?? session.topicId ?? 'Lesson',
      startTime: session.startTime,
    );
    if (result.isFailure) {
      _logger.w(
        'Failed to arm OS lesson reminder for session ${session.id}',
        result.error,
      );
      return Result.failure(result.error);
    }
    if (result.data == null) {
      // The delivery gate suppressed the alarm (notifications disabled):
      // do not persist reminderScheduled, or the scheduler would skip the
      // lesson forever although no OS alarm exists (#1221).
      return Result.success(false);
    }
    // Re-read before writing so a concurrent prep task that linked a lesson
    // (lessonReady/lessonIds) is not overwritten by this stale snapshot.
    final currentResult = await sessionRepo.get(session.id);
    if (currentResult.isFailure) {
      // Never persist the stale snapshot on a failed re-read: it would
      // clobber a concurrent lessonReady/lessonIds write unobserved (#1578).
      _logger.w(
        'Failed to re-read session ${session.id} after arming its reminder; '
        'disarming it',
        currentResult.error,
      );
      return _disarmUnrecordedReminder(session.id, currentResult.error);
    }
    final current = currentResult.data;
    if (current == null) {
      _logger.w(
        'Session ${session.id} disappeared after arming its reminder; '
        'disarming it',
      );
      return _disarmUnrecordedReminder(session.id, 'Session disappeared');
    }
    final updated = current.copyWith(reminderScheduled: true);
    final saveResult = await sessionRepo.save(updated.id, updated);
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to persist reminderScheduled flag for session ${session.id}',
        saveResult.error,
      );
      return _disarmUnrecordedReminder(session.id, saveResult.error);
    }
    return Result.success(true);
  }

  /// An alarm without its `reminderScheduled` flag would be followed by a
  /// second, foreground reminder, so it is taken back (#883).
  Future<Result<bool>> _disarmUnrecordedReminder(
      String sessionId, Object? cause) async {
    final cancelled = await cancelLessonReminderFor(sessionId);
    if (cancelled.isFailure) {
      _logger.w('Reminder for session $sessionId stayed armed', cancelled.error);
    }
    return Result.failure(cause?.toString() ?? 'Failed to record the reminder');
  }

  /// Cancels the OS-level lesson reminder armed for [sessionId] without
  /// touching the session itself.
  ///
  /// Used when a booked lesson is completed: its reminder must not fire
  /// afterwards, but the session row is still a completed lesson rather than
  /// a cancelled one. Returns `true` when a reminder was cancelled, `false`
  /// when no notification service is wired.
  Future<Result<bool>> cancelLessonReminderFor(String sessionId) async {
    final ns = _notificationService;
    if (ns == null) return Result.success(false);
    final result = await ns.cancelLessonReminder(sessionId);
    if (result.isFailure) {
      _logger.w(
        'Failed to cancel OS lesson reminder for session $sessionId',
        result.error,
      );
      return Result.failure(result.error);
    }
    return Result.success(true);
  }

  /// Persists [reminderScheduled] on the stored row for [lessonId],
  /// re-reading it first so a concurrent lesson-prep link
  /// (`lessonIds`/`lessonReady`) is not clobbered by a stale snapshot
  /// (#1578). Returns false (logged) when the row cannot be read or saved.
  Future<bool> _persistReminderFlag(
    String lessonId,
    bool reminderScheduled,
  ) async {
    final currentResult = await sessionRepo.get(lessonId);
    if (currentResult.isFailure) {
      _logger.w(
        'Failed to re-read session $lessonId before persisting its reminder '
        'flag',
        currentResult.error,
      );
      return false;
    }
    final current = currentResult.data;
    if (current == null) {
      _logger.w(
        'Session $lessonId disappeared before its reminder flag could be '
        'persisted',
      );
      return false;
    }
    if (current.reminderScheduled == reminderScheduled) return true;
    final updated = current.copyWith(reminderScheduled: reminderScheduled);
    final saveResult = await sessionRepo.save(updated.id, updated);
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to persist reminderScheduled=$reminderScheduled for '
        '$lessonId',
        saveResult.error,
      );
      return false;
    }
    return true;
  }

  /// Reconciles lesson OS alarms and their persisted `reminderScheduled`
  /// flags with the OS pending set and the effective notification setting
  /// (#314, #476).
  ///
  /// - Notifications off: every lesson still carrying an armed alarm is
  ///   cancelled and its flag cleared, so switching the toggle off takes
  ///   effect immediately instead of leaving OS alarms that still fire.
  /// - Notifications on: a flag whose OS alarm is gone is cleared so the
  ///   foreground fallback can remind again (#476); an OS alarm whose flag is
  ///   missing gets the flag persisted so the foreground timer does not
  ///   double-fire; an upcoming lesson with neither is armed again, so
  ///   switching the toggle back on restores reminders for lessons booked
  ///   while it was off.
  ///
  /// Returns the number of lesson reminders changed (armed, cancelled or
  /// flag repaired).
  Future<Result<int>> reconcileLessonReminders() async {
    final ns = _notificationService;
    if (ns == null) return Result.success(0);
    try {
      final enabled = _lessonRemindersEnabled();
      Set<int> pending = const {};
      final pendingResult = await ns.pendingNotificationIds();
      if (pendingResult.isFailure) {
        if (enabled) {
          _logger.w(
            'Failed to read pending notifications for lesson reminder reconciliation',
            pendingResult.error,
          );
          return Result.failure(pendingResult.error);
        }
        // Cancelling by flag is still safe with an unreadable pending set:
        // never leave disabled alarms armed because of a read failure.
        _logger.w(
          'Failed to read pending notifications while cancelling lesson '
          'reminders; cancelling flagged lessons only',
          pendingResult.error,
        );
      } else {
        pending = pendingResult.data!;
      }
      final lessonsResult = await getScheduledLessons();
      if (lessonsResult.isFailure) {
        _logger.w(
          'Failed to load lessons for reminder reconciliation',
          lessonsResult.error,
        );
        return Result.failure(lessonsResult.error);
      }
      var changed = 0;
      for (final lesson in lessonsResult.data ?? const <Session>[]) {
        final notificationId =
            NotificationService.lessonNotificationId(lesson.id);
        final osArmed = pending.contains(notificationId);
        if (!enabled) {
          if (!lesson.reminderScheduled && !osArmed) continue;
          final cancelResult = await ns.cancelLessonReminder(lesson.id);
          if (cancelResult.isFailure) {
            _logger.w(
              'Failed to cancel lesson reminder for ${lesson.id} while '
              'notifications are off',
              cancelResult.error,
            );
            continue;
          }
          if (lesson.reminderScheduled) {
            if (!await _persistReminderFlag(lesson.id, false)) continue;
          }
          changed++;
          continue;
        }
        if (lesson.reminderScheduled) {
          if (osArmed) continue;
          if (!await _persistReminderFlag(lesson.id, false)) continue;
          changed++;
          continue;
        }
        if (osArmed) {
          // The OS alarm exists but its flag was lost (e.g. a failed flag
          // write): persist it so the foreground timer does not double-fire.
          if (!await _persistReminderFlag(lesson.id, true)) continue;
          changed++;
          continue;
        }
        final armResult = await _armLessonReminder(lesson);
        if (armResult.isFailure) {
          _logger.w(
            'Failed to arm lesson reminder for ${lesson.id} during '
            'reconciliation',
            armResult.error,
          );
          continue;
        }
        if (armResult.data == true) changed++;
      }
      return Result.success(changed);
    } catch (e) {
      _logger.w('Failed to reconcile lesson reminders', e);
      return Result.failure(e.toString());
    }
  }

  /// Cancels the planned lesson [sessionId].
  ///
  /// A read or save failure is a [Result.failure] (#2053): it must never be
  /// reported as `success(false)`, which is reserved for the genuine
  /// not-found no-op documented here.
  Future<Result<bool>> cancelLesson(String sessionId) async {
    try {
      await sessionRepo.init();
      final result = await sessionRepo.get(sessionId);
      if (result.isFailure) {
        _logger.w(
          'Failed to read lesson $sessionId for cancellation',
          result.error,
        );
        return Result.failure(result.error);
      }
      // Genuine not-found: there is nothing to cancel, so this is a
      // business no-op, not a failure.
      if (result.data == null) return Result.success(false);
      // Persist as cancelled, not completed (#2288): completed sessions
      // are credited in today's stats/history, so a cancelled lesson
      // must record completed:false with SessionStatus.cancelled.
      // The canonical streak rule (#351) excludes cancelled sessions
      // by status, so it does not rely on the legacy `completed` flag.
      final cancelled = result.data!.copyWith(
        completed: false,
        status: SessionStatus.cancelled,
        // The lesson is over: never leave the OS-armed flag behind, or the
        // engagement timer keeps treating its reminder as handled (#476).
        reminderScheduled: false,
      );
      final saveResult = await sessionRepo.save(cancelled.id, cancelled);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to persist cancelled lesson ${cancelled.id}',
          saveResult.error,
        );
        return Result.failure(
          saveResult.error ?? 'Failed to persist cancelled lesson',
        );
      }
      // Only after the save: a lesson that is still booked keeps its alarm
      // (#1256).
      final ns = _notificationService;
      if (ns != null) {
        final cancelResult = await ns.cancelLessonReminder(cancelled.id);
        if (cancelResult.isFailure) {
          _logger.w('Failed to cancel OS lesson reminder for session ${cancelled.id}', cancelResult.error);
        }
      }
      return Result.success(true);
    } catch (e) {
      _logger.w('Failed to cancel lesson', e);
      return Result.failure(e.toString());
    }
  }

  /// Moves the lesson [sessionId] to [newStartTime].
  ///
  /// A read or save failure is a [Result.failure] (#2053); `success(false)`
  /// is reserved for the genuine not-found no-op.
  Future<Result<bool>> rescheduleLesson({
    required String sessionId,
    required DateTime newStartTime,
    int durationMinutes = defaultSessionDurationMinutes,
    DateTime? expectedStartTime,
  }) async {
    try {
      final refusal = _durationRefusal(durationMinutes);
      if (refusal != null) {
        _logger.w('Refusing to reschedule lesson $sessionId: $refusal');
        return Result.failure(refusal);
      }
      await sessionRepo.init();
      final result = await sessionRepo.get(sessionId);
      if (result.isFailure) {
        _logger.w(
          'Failed to read lesson $sessionId for reschedule',
          result.error,
        );
        return Result.failure(result.error);
      }
      // Genuine not-found: nothing to move, so this is a business
      // no-op, not a failure.
      if (result.data == null) return Result.success(false);
      // Stale-original guard (#363): the confirmation may be accepted long
      // after it was proposed. Refuse to move a session that was completed,
      // cancelled or already moved elsewhere, so the student never loses
      // the lesson they actually had. `expectedStartTime` is the start the
      // proposal was based on; absent only for legacy actions.
      final session = result.data!;
      if (session.completed ||
          session.status == SessionStatus.completed ||
          session.status == SessionStatus.cancelled) {
        _logger.w(
          'rescheduleLesson refused for $sessionId: session is already '
          '${session.status.name}',
        );
        return Result.failure(
          'Session $sessionId is already ${session.status.name}; '
          'it can no longer be rescheduled',
        );
      }
      if (expectedStartTime != null &&
          !session.startTime.isAtSameMomentAs(expectedStartTime)) {
        _logger.w(
          'rescheduleLesson refused for $sessionId: session moved from '
          '${expectedStartTime.toIso8601String()} to '
          '${session.startTime.toIso8601String()} after the proposal',
        );
        return Result.failure(
          'Session $sessionId changed since this reschedule was proposed; '
          'nothing was moved',
        );
      }
      // Daily-cap gate (#814): the moved lesson must not push the target
      // day past the cap (its own current minutes are excluded).
      final capMinutes = _resolveDailyCapMinutes();
      if (capMinutes > 0) {
        final plannedResult = await _plannedMinutesOn(
          newStartTime,
          excludeSessionId: sessionId,
        );
        if (plannedResult.isFailure) {
          _logger.w(
            'rescheduleLesson refused: could not read planned minutes for '
            '${newStartTime.dateOnly}',
            plannedResult.error,
          );
          return Result.failure(
            'Failed to load sessions while checking planned minutes; '
            'reschedule refused: '
            '${plannedResult.error ?? 'session read failed'}',
          );
        }
        final alreadyPlanned = plannedResult.data ?? 0;
        if (alreadyPlanned + durationMinutes > capMinutes) {
          _logger.w(
            'rescheduleLesson blocked by daily cap: ${alreadyPlanned}min '
            'already planned on ${newStartTime.dateOnly} + '
            '${durationMinutes}min rescheduled exceeds cap ${capMinutes}min',
          );
          return Result.failure(
            'Rescheduling $durationMinutes minutes would exceed the daily '
            'study cap of $capMinutes minutes '
            '($alreadyPlanned minutes already planned that day)',
          );
        }
      }
      // Conflict gate (#2287): the moved lesson must not land on top of
      // another lesson (its own current slot is excluded, so an
      // idempotent retry to the same time still succeeds). On conflict
      // the original booking is left untouched.
      final conflictResult = await hasSchedulingConflict(
        startTime: newStartTime,
        durationMinutes: durationMinutes,
        excludeSessionId: sessionId,
      );
      if (conflictResult.isFailure) {
        _logger.w(
          'rescheduleLesson conflict check failed for $sessionId; '
          'original booking untouched',
          conflictResult.error,
        );
        return Result.failure(conflictResult.error);
      }
      if (conflictResult.data ?? false) {
        _logger.w(
          'rescheduleLesson blocked by scheduling conflict for $sessionId '
          'at ${newStartTime.toIso8601String()} for $durationMinutes minutes',
        );
        return Result.failure(
          'Scheduling conflict: a lesson already occupies '
          '${newStartTime.toIso8601String()} for $durationMinutes minutes',
        );
      }
      final rescheduled = result.data!.copyWith(
        startTime: newStartTime,
        plannedDurationMinutes: durationMinutes,
        reminderScheduled: false,
      );
      final saveResult = await sessionRepo.save(rescheduled.id, rescheduled);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to persist rescheduled lesson ${rescheduled.id}',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      // Cancel the old OS alarm (same notification id since the
      // session id is unchanged) and re-arm for the new start time.
      final ns = _notificationService;
      var cancelFailed = false;
      if (ns != null) {
        final cancelResult = await ns.cancelLessonReminder(rescheduled.id);
        if (cancelResult.isFailure) {
          cancelFailed = true;
          _logger.w(
            'Failed to cancel old OS lesson reminder for session '
            '${rescheduled.id}',
            cancelResult.error,
          );
        }
      }
      final armResult = await _armLessonReminder(rescheduled);
      if (cancelFailed && armResult.data != true) {
        // The old alarm is still armed and the re-arm did not replace it
        // (same notification id), so it would fire at the old time. Report
        // the inconsistent reminder state instead of hiding it (#1578).
        return Result.failure(
          'Old lesson reminder for $sessionId could not be cancelled and '
          'the new one was not armed; the stale alarm may still fire',
        );
      }
      return Result.success(true);
    } catch (e) {
      _logger.w('Failed to reschedule lesson', e);
      return Result.failure(e.toString());
    }
  }

  /// Returns the planner [Session] with [sessionId], or null when absent.
  ///
  /// Mentor reschedule flows pass planner `Session` ids (see
  /// `getScheduledLessons`); they must be resolved against this planner
  /// repository, not the tutor-sessions box, whose `TutorSession` ids are
  /// minted independently (`tutor_<ms>` vs `Uuid().v4()`) and never coincide.
  Future<Result<Session?>> getSession(String sessionId) async {
    try {
      await sessionRepo.init();
      return await sessionRepo.get(sessionId);
    } catch (e) {
      _logger.w('Failed to get session $sessionId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Session>>> getScheduledLessons() async {
    try {
      await sessionRepo.init();
      final result = await sessionRepo.getByStudent(studentId);
      if (result.isFailure) {
        // #525: a failed read is not "no lessons" -- reporting success
        // empty hides the error behind an "all caught up" UI.
        _logger.w(
          'Failed to read sessions for scheduled lessons',
          result.error,
        );
        return Result.failure(result.error);
      }
      final now = _clock.now();
      // Classify by the planned end, not the start (#2627): a lesson is
      // scheduled until its end passes, so a 120-minute lesson started
      // 70 minutes ago is still scheduled (and an in-progress lesson
      // stays scheduled however long it runs).
      final lessons = result.data!
          .where((s) => _isScheduledLesson(s, now))
          .toList()
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      return Result.success(lessons);
    } catch (e) {
      _logger.w('Failed to get scheduled lessons', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Session>>> getMissedLessons() async {
    try {
      await sessionRepo.init();
      final result = await sessionRepo.getByStudent(studentId);
      if (result.isFailure) {
        // #525: propagate the read failure so the planner can show an
        // error/retry state instead of a false "all caught up", and so
        // dismissAllMissed's failure check can actually fire.
        _logger.w('Failed to read sessions for missed lessons', result.error);
        return Result.failure(result.error);
      }
      final now = _clock.now();
      // Missed only once the planned end has passed and the lesson is
      // not in progress (#2627): in-progress sessions are never missed,
      // even if they overrun their planned end.
      final lessons = result.data!
          .where((s) => _isMissedLesson(s, now))
          .toList()
        ..sort((a, b) => b.startTime.compareTo(a.startTime));
      return Result.success(lessons);
    } catch (e) {
      _logger.w('Failed to get missed lessons', e);
      return Result.failure(e.toString());
    }
  }

  /// Restores the booked lesson linked to [tutorSessionId] to `planned` when
  /// its tutor session is discarded as an orphan (#3662).
  ///
  /// A crashed lesson leaves the booked row `inProgress`; `_isStillRunning`
  /// then treats it as running forever and `_isMissedLesson` excludes it, so
  /// the student can never reschedule it. Restoring it to `planned` (with no
  /// end time) puts it back under the shared missed/scheduled classification.
  /// Returns the number of restored rows.
  Future<Result<int>> restoreBookedLessonForTutorSession(
    String tutorSessionId,
  ) async {
    if (tutorSessionId.isEmpty) return Result.success(0);
    try {
      await sessionRepo.init();
      final allResult = await sessionRepo.getAll();
      if (allResult.isFailure) {
        _logger.w(
          'Failed to read sessions while restoring the booked lesson for '
          'discarded tutor session $tutorSessionId',
          allResult.error,
        );
        return Result.failure(allResult.error);
      }
      var restored = 0;
      for (final session in allResult.data ?? const <Session>[]) {
        if (session.tutorSessionId != tutorSessionId) continue;
        if (session.status != SessionStatus.inProgress) continue;
        final restoredSession = session.copyWith(
          status: SessionStatus.planned,
          completed: false,
          clearEndTime: true,
        );
        final saveResult = await sessionRepo.save(
          restoredSession.id,
          restoredSession,
        );
        if (saveResult.isFailure) {
          _logger.w(
            'Failed to restore booked lesson ${session.id} after discarding '
            'tutor session $tutorSessionId',
            saveResult.error,
          );
          return Result.failure(saveResult.error);
        }
        restored++;
      }
      if (restored > 0) {
        _logger.i(
          'Restored $restored booked lesson(s) to planned after discarding '
          'tutor session $tutorSessionId',
        );
      }
      return Result.success(restored);
    } catch (e) {
      _logger.w(
        'Failed to restore the booked lesson for discarded tutor session '
        '$tutorSessionId',
        e,
      );
      return Result.failure(e.toString());
    }
  }

  /// Persists one dismissed lesson (#2288/#2627). Shared by
  /// [dismissMissed] and [dismissAllMissed] so the two paths cannot drift:
  /// dismissed lessons did not happen, so they are persisted cancelled with
  /// completed:false, never completed:true. The canonical streak rule (#351)
  /// excludes cancelled sessions by status.
  Future<Result<void>> _dismissSession(Session session) async {
    final dismissed = session.copyWith(
      completed: false,
      status: SessionStatus.cancelled,
    );
    final saveResult = await sessionRepo.save(dismissed.id, dismissed);
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to dismiss missed lesson ${dismissed.id}',
        saveResult.error,
      );
      return Result.failure(saveResult.error);
    }
    return Result.success(null);
  }

  /// Dismisses a single missed lesson (#368). Refuses anything the shared
  /// missed predicate does not classify as missed, so a stale card can
  /// never cancel a lesson that is still running or was already handled.
  Future<Result<void>> dismissMissed(String sessionId) async {
    try {
      await sessionRepo.init();
      final sessionResult = await sessionRepo.get(sessionId);
      if (sessionResult.isFailure) {
        return Result.failure(sessionResult.error);
      }
      final session = sessionResult.data;
      if (session == null) {
        return Result.failure('Session not found: $sessionId');
      }
      // Defense in depth (#2627/#358): the card may be stale by the time
      // the student taps dismiss.
      if (!_isMissedLesson(session, _clock.now())) {
        _logger.w(
          'Refusing to dismiss lesson that is not missed: $sessionId',
        );
        return Result.failure('Lesson is not missed: $sessionId');
      }
      return await _dismissSession(session);
    } catch (e) {
      _logger.w('Failed to dismiss missed lesson', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> dismissAllMissed() async {
    try {
      await sessionRepo.init();
      final missedResult = await getMissedLessons();
      if (missedResult.isFailure) return Result.failure(missedResult.error);
      final missed = missedResult.data!;
      final now = _clock.now();
      for (final session in missed) {
        // Defence in depth (#1732): re-verify ownership immediately
        // before mutating, so a stale/unscoped list can never
        // complete another student's lesson.
        if (session.studentId != studentId) {
          _logger.w(
            'dismissAllMissed skipped lesson ${session.id} owned by '
            'another student',
          );
          continue;
        }
        // Defense in depth (#2627/#358): never dismiss a session the
        // shared missed predicate no longer classifies as missed (e.g. a
        // still-running lesson that somehow reached the missed list).
        if (!_isMissedLesson(session, now)) {
          _logger.w(
            'Skipping dismiss for lesson that is no longer missed: ${session.id}',
          );
          continue;
        }
        final saveResult = await _dismissSession(session);
        if (saveResult.isFailure) return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to dismiss missed lessons', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> acceptPendingAction(String actionId) async {
    if (!_acceptingPendingActionIds.add(actionId)) {
      _logger.w(
          'Pending action $actionId is already being accepted; refusing duplicate execution');
      return Result.success(false);
    }
    try {
      await pendingActionRepo.init();
      final actionResult = await pendingActionRepo.get(actionId);
      if (actionResult.isFailure) {
        _logger.w(
          'Failed to load pending action $actionId',
          actionResult.error,
        );
        return Result.failure(actionResult.error);
      }
      final action = actionResult.data;
      if (action == null) return Result.success(false);
      if (action.studentId != studentId) {
        _logger.w(
          'Pending action $actionId belongs to another student; '
          'refusing to execute it for $studentId',
        );
        return Result.failure(
          'Pending action $actionId does not belong to the current student',
        );
      }
      if (action.status != 'pending') {
        _logger.w(
            'Pending action $actionId is ${action.status}, not pending; refusing to execute again');
        return Result.success(false);
      }
      // Claim the action (pending -> executing) BEFORE executing, so a
      // concurrent/second accept can never execute it twice and a
      // failed completion write cannot leave an already-executed
      // action pending for replay.
      final claimResult = await pendingActionRepo.markExecuting(actionId);
      if (claimResult.isFailure) {
        _logger.w(
          'Failed to claim pending action $actionId for execution',
          claimResult.error,
        );
        return Result.failure(claimResult.error);
      }

      // This method is the student's explicit UI confirmation event (the
      // Planner's Pending Actions accept button), so this is where a
      // create-plan proposal reconciles the plan it was bound to (#2781/#166):
      // re-read the active plan and reject the action when it changed. Tool
      // results never carry a consumable token, so nothing else can commit
      // the proposal. A tool change of the plan is bound the same way.
      final createsPlan =
          action.actionType == PendingActionType.createPlan.name;
      if (createsPlan || action.payload.containsKey('expectedActivePlanId')) {
        final l10n = lookupAppLocalizations(Locale(_localeName));
        final expected =
            action.payload['expectedActivePlanId']?.toString().trim() ?? '';
        await planContextRepo.init();
        final activeResult = await planContextRepo.getActivePlanId(studentId);
        if (activeResult.isFailure) {
          _logger.w(
            'Failed to re-read the active plan for pending action $actionId',
            activeResult.error,
          );
          // Nothing was created: allow a retry once the plan store is readable.
          final revertResult = await pendingActionRepo.markPending(actionId);
          if (revertResult.isFailure) {
            _logger.w(
              'Failed to revert pending action $actionId to pending after unreadable active plan',
              revertResult.error,
            );
          }
          return Result.failure(activeResult.error);
        }
        final current = activeResult.data?.trim() ?? '';
        if (current != expected) {
          _logger.w(
            'Active plan changed since the proposal '
            '("$expected" -> "$current"); rejecting pending action $actionId',
          );
          // The action was claimed (executing) before this check, and a
          // dismiss/reject only applies to a pending action: revert the
          // claim first so the rejection is a legal transition and an
          // in-flight execution is never overwritten as rejected.
          final revertResult = await pendingActionRepo.markPending(actionId);
          if (revertResult.isFailure) {
            _logger.w(
              'Failed to revert pending action $actionId before rejecting it after plan change',
              revertResult.error,
            );
            return Result.failure(revertResult.error);
          }
          final rejectResult = await pendingActionRepo.markRejected(actionId);
          if (rejectResult.isFailure) {
            _logger.w(
              'Failed to mark pending action $actionId rejected after plan change',
              rejectResult.error,
            );
          }
          return Result.failure(createsPlan
              ? l10n.planChangedSinceProposal
              : l10n.planChangedSinceChangeProposal);
        }
      }

      // A reschedule or cancellation is bound to the session start it was
      // proposed for.
      // Once that session moved, completed or was cancelled, every retry is
      // refused by the same guard in rescheduleLesson, so reverting to
      // `pending` would keep re-serving a stale time forever (#3834). Reject
      // it instead - but only for the permanent refusals; a session read
      // failure stays pending so a genuine retry is still possible.
      final staleReschedule = await _staleRescheduleReason(action);
      if (staleReschedule != null) {
        _logger.w(
          'Reschedule action $actionId can never succeed unchanged; '
          'rejecting it instead of reverting to pending: $staleReschedule',
        );
        // The action was claimed (executing) above, and rejection only
        // applies to a pending action: revert the claim first so the
        // rejection is a legal transition.
        final revertResult = await pendingActionRepo.markPending(actionId);
        if (revertResult.isFailure) {
          _logger.w(
            'Failed to revert stale reschedule action $actionId to pending',
            revertResult.error,
          );
          return Result.failure(revertResult.error);
        }
        final rejectResult = await pendingActionRepo.markRejected(actionId);
        if (rejectResult.isFailure) {
          _logger.w(
            'Failed to mark stale reschedule action $actionId rejected',
            rejectResult.error,
          );
        }
        return Result.failure(staleReschedule);
      }

      final executedResult = await actionExecutor.execute(
          action.copyWith(status: 'executing'));
      if (executedResult.isFailure) {
        _logger.w('Failed to execute pending action: ${executedResult.error}');
        // Nothing was booked: revert the claim so the user can retry.
        final revertResult = await pendingActionRepo.markPending(actionId);
        if (revertResult.isFailure) {
          _logger.w(
            'Failed to revert pending action $actionId to pending after failed execution',
            revertResult.error,
          );
        }
        return Result.failure(executedResult.error);
      }
      final outcome =
          executedResult.data ?? ActionExecutionOutcome.notExecuted;
      if (outcome == ActionExecutionOutcome.executedUnconfirmed) {
        // The side effects already happened (e.g. the lesson was moved) but
        // a secondary step could not be confirmed (the OS reminder was not
        // re-armed). Handing the claim back would execute the action twice,
        // so park it in the terminal manual-resolution state instead.
        final unconfirmedResult =
            await pendingActionRepo.markExecutedUnconfirmed(actionId);
        if (unconfirmedResult.isFailure) {
          _logger.w(
            'Pending action $actionId was executed but could not be marked '
            'executed-unconfirmed; it stays non-pending: '
            '${unconfirmedResult.error}',
          );
          return Result.failure(
            'Pending action $actionId was executed but its final state could '
            'not be saved; it is left non-pending for manual review: '
            '${unconfirmedResult.error}',
          );
        }
        _logger.w(
          'Pending action $actionId was executed but its confirmation failed; '
          'it is left executed-unconfirmed for manual review',
        );
        return Result.success(true);
      }
      if (outcome == ActionExecutionOutcome.executed) {
        final completedResult =
            await pendingActionRepo.markCompleted(actionId);
        if (completedResult.isFailure) {
          // The side effects already happened, so the claim must never be
          // handed back (a retry would execute the action twice). Move it
          // to the terminal `executed-unconfirmed` state instead and
          // surface the error for manual resolution.
          final unconfirmedResult =
              await pendingActionRepo.markExecutedUnconfirmed(actionId);
          if (unconfirmedResult.isFailure) {
            _logger.w(
              'Pending action $actionId was executed but neither marked completed '
              'nor executed-unconfirmed; it stays executing: ${unconfirmedResult.error}',
            );
          }
          _logger.w(
            'Pending action $actionId was executed but failed to mark completed '
            '(left non-pending so it cannot be executed again): ${completedResult.error}',
          );
          return Result.failure(
            'Pending action $actionId was executed but its completion could not '
            'be saved; it is left non-pending for manual review: '
            '${completedResult.error}',
          );
        }
      } else {
        // Executor ran but reported no booking; restore pending so a
        // later retry is still possible.
        final revertResult = await pendingActionRepo.markPending(actionId);
        if (revertResult.isFailure) {
          _logger.w(
            'Failed to revert pending action $actionId to pending',
            revertResult.error,
          );
        }
      }
      return Result.success(outcome == ActionExecutionOutcome.executed);
    } catch (e) {
      _logger.w('Failed to accept pending action', e);
      return Result.failure(e.toString());
    } finally {
      _acceptingPendingActionIds.remove(actionId);
    }
  }

  /// Localized reason a pending reschedule or cancellation (the actions that
  /// carry `originalSessionStart`) can never succeed unchanged, or
  /// null when it is still valid, is a legacy action without
  /// `originalSessionStart`, or the session cannot be read right now.
  ///
  /// Mirrors the stale-original guard in [rescheduleLesson] (#363): the
  /// proposal is bound to the session start it was made for. A read failure
  /// is deliberately classified as retryable (null) so a transient Hive error
  /// never discards the student's pending reschedule.
  Future<String?> _staleRescheduleReason(PendingActionModel action) async {
    final originalStr = action.payload['originalSessionStart'] as String?;
    if (originalStr == null || originalStr.isEmpty) return null;
    final original = DateTime.tryParse(originalStr);
    if (original == null) return null;
    final sessionId =
        action.sessionId ?? action.payload['sessionId']?.toString();
    if (sessionId == null || sessionId.isEmpty) return null;
    final l10n = lookupAppLocalizations(Locale(_localeName));
    try {
      await sessionRepo.init();
      final result = await sessionRepo.get(sessionId);
      if (result.isFailure) return null;
      final session = result.data;
      if (session == null) {
        return action.actionType == PendingActionType.reschedule.name
            ? l10n.mentorRescheduleNotFound
            : l10n.cancelChangedSinceProposal;
      }
      if (session.completed ||
          session.status == SessionStatus.completed ||
          session.status == SessionStatus.cancelled ||
          !session.startTime.isAtSameMomentAs(original)) {
        return action.actionType == PendingActionType.reschedule.name
            ? l10n.rescheduleChangedSinceProposal
            : l10n.cancelChangedSinceProposal;
      }
      return null;
    } catch (e) {
      _logger.w(
        'Failed to read session $sessionId while classifying pending action ${action.id}',
        e,
      );
      return null;
    }
  }

  Future<Result<bool>> dismissPendingAction(String actionId) async {
    // An accept already in flight owns this action (#2302): dismissing it
    // would reject an action whose lesson cancellation has already run.
    if (_acceptingPendingActionIds.contains(actionId)) {
      _logger.w(
        'Pending action $actionId is being accepted; refusing to dismiss it',
      );
      return Result.failure(
        'Pending action $actionId is being accepted; refusing to dismiss it',
      );
    }
    try {
      await pendingActionRepo.init();
      final actionResult = await pendingActionRepo.get(actionId);
      if (actionResult.isFailure) {
        _logger.w(
          'Failed to load pending action $actionId before dismissing it',
          actionResult.error,
        );
        return Result.failure(actionResult.error);
      }
      final action = actionResult.data;
      // Nothing left to dismiss: the action is already gone.
      if (action == null) return Result.success(true);
      if (action.studentId != studentId) {
        _logger.w(
          'Pending action $actionId belongs to another student; '
          'refusing to dismiss it for $studentId',
        );
        return Result.failure(
          'Pending action $actionId does not belong to the current student',
        );
      }
      final rejectedResult = await pendingActionRepo.markRejected(actionId);
      if (rejectedResult.isFailure) {
        _logger.w(
          'Failed to mark pending action rejected: $actionId',
          rejectedResult.error,
        );
        return Result.failure(rejectedResult.error);
      }
      return Result.success(true);
    } catch (e) {
      _logger.w('Failed to dismiss pending action', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> hasSchedulingConflict({
    required DateTime startTime,
    required int durationMinutes,
    String? excludeSessionId,
  }) async {
    try {
      await sessionRepo.init();
      final owner = studentId;
      final refusal = _durationRefusal(durationMinutes);
      if (refusal != null) return Result.failure(refusal);
      // Student-scoped (#1732): another student's sessions must not
      // produce conflicts for this student.
      final result = await sessionRepo.getByStudent(studentId);
      if (result.isFailure) {
        _logger.w(
          'Failed to load sessions while checking scheduling conflicts; '
          'refusing to report the slot as free',
          result.error,
        );
        return Result.failure(result.error);
      }
      final sessions = result.data!;
      final proposedEnd = startTime.add(Duration(minutes: durationMinutes));
      for (final session in sessions) {
        if (session.studentId != owner) continue;
        if (_isInactiveLesson(session)) continue;
        if (session.id == excludeSessionId) continue;
        final plannedDur = session.plannedDurationMinutes ?? durationMinutes;
        final sessionEnd = session.startTime
            .add(Duration(minutes: plannedDur));
        if (startTime.isBefore(sessionEnd) && proposedEnd.isAfter(session.startTime)) {
          return Result.success(true);
        }
      }
      return Result.success(false);
    } catch (e) {
      _logger.w('hasSchedulingConflict failed', e);
      return Result.failure(e.toString());
    }
  }

  /// The active plan's id for [forStudentId], or null when no plan is
  /// active (student-wide legacy read). Resolution failures fall through
  /// to the next source instead of failing the adherence read: a broken
  /// plan-context box must not blank the dashboard.
  Future<String?> _resolveActivePlanId(String forStudentId) async {
    try {
      await planContextRepo.init();
      final activeResult =
          await planContextRepo.getActivePlanId(forStudentId);
      final activeId = activeResult.data;
      if (activeId != null && activeId.isNotEmpty) return activeId;
    } catch (e) {
      _logger.w('Failed to resolve active plan id from plan context', e);
    }
    try {
      final planResult = await loadExistingPlanFor(forStudentId);
      final planId = planResult.data?.planId;
      if (planId != null && planId.isNotEmpty) return planId;
    } catch (e) {
      _logger.w('Failed to resolve active plan id from existing plan', e);
    }
    return null;
  }

  /// Adherence records for the active plan only (#1800), plus legacy
  /// rows with no plan id. Falls back to the student-wide read when no
  /// plan is active so pre-plan histories stay visible.
  Future<Result<List<PlanAdherenceModel>>> _scopedAdherenceRecords(
      String forStudentId) async {
    final planId = await _resolveActivePlanId(forStudentId);
    if (planId != null) {
      return adherenceRepo.getByPlan(forStudentId, planId);
    }
    return adherenceRepo.getByStudent(forStudentId);
  }

  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() =>
      getAdherenceRecordsFor(studentId);

  /// Student-scoped variant of [getAdherenceRecords]: reads [studentId]'s
  /// records instead of this service's own student, so a provider family
  /// keyed by student returns that student's data (#2304).
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecordsFor(
      String studentId) async {
    try {
      await adherenceRepo.init();
      return await _scopedAdherenceRecords(studentId);
    } catch (e) {
      _logger.w('getAdherenceRecordsFor($studentId) failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<Map<String, int>>> getAdherenceMetrics() =>
      getAdherenceMetricsFor(studentId);

  /// Student-scoped variant of [getAdherenceMetrics]: aggregates
  /// [studentId]'s records instead of this service's own student (#2304).
  Future<Result<Map<String, int>>> getAdherenceMetricsFor(
      String studentId) async {
    try {
      await adherenceRepo.init();
      final recordsResult = await _scopedAdherenceRecords(studentId);
      if (recordsResult.isFailure) {
        _logger.w(
          'getAdherenceMetrics failed to read adherence records',
          recordsResult.error,
        );
        return Result.failure(
          recordsResult.error ?? 'Failed to read adherence records',
        );
      }
      final records = recordsResult.data ?? [];
      final now = _clock.now();
      final todayStart = now.dateOnly;

      int actualMinutesToday = 0;
      int actualQuestionsToday = 0;
      for (final r in records) {
        final rDay = r.date.dateOnly;
        if (rDay == todayStart) {
          actualMinutesToday += r.actualMinutes;
          actualQuestionsToday += r.actualQuestions;
        }
      }
      return Result.success({
        'actualMinutesToday': actualMinutesToday,
        'actualQuestionsToday': actualQuestionsToday,
      });
    } catch (e) {
      _logger.w('getAdherenceMetrics failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> adjustPace(double newTargetMinutesPerDay, {bool recalculateDuration = false}) async {
    try {
      // Single defensive guard against the shared pace bound (#2850): the
      // tool schema and its requireRange already reject out-of-range values,
      // but every caller funnels through here, so the bound is enforced once
      // against the same constants instead of per-surface literals.
      if (newTargetMinutesPerDay < minPaceMinutesPerDay ||
          newTargetMinutesPerDay > maxPaceMinutesPerDay) {
        _logger.w(
          'adjustPace rejected out-of-range target: $newTargetMinutesPerDay '
          '(allowed $minPaceMinutesPerDay-$maxPaceMinutesPerDay min/day)',
        );
        return Result.failure(
          'newTargetMinutesPerDay must be between $minPaceMinutesPerDay and '
          '$maxPaceMinutesPerDay minutes per day '
          '(got ${newTargetMinutesPerDay.round()})',
        );
      }
      // Daily-cap gate (#814): pacing the plan above the student's
      // configured daily cap is blocked before anything is written.
      final capMinutes = _resolveDailyCapMinutes();
      if (capMinutes > 0 && newTargetMinutesPerDay > capMinutes) {
        _logger.w(
          'adjustPace blocked by daily cap: requested '
          '${newTargetMinutesPerDay}min/day exceeds cap ${capMinutes}min/day',
        );
        return Result.failure(
          'Pacing to ${newTargetMinutesPerDay.round()} minutes per day would '
          'exceed the daily study cap of $capMinutes minutes',
        );
      }
      await planRepo.init();
      final result = await planRepo.loadPlan(studentId);
      final plan = result.data;
      if (plan == null) {
        _logger.w('adjustPace found no plan for student $studentId; nothing was written');
        return Result.failure('No plan found for student $studentId');
      }

      final rescaled = _rescalePlan(
        plan,
        newTargetMinutesPerDay,
        recalculateDuration: recalculateDuration,
      );
      if (rescaled.isFailure) return Result.failure(rescaled.error);
      final updatedPlan = rescaled.data!;

      final saveResult = await planRepo.savePlan(updatedPlan);
      if (saveResult.isFailure) {
        _logger.w(
          'adjustPace failed to save plan ${updatedPlan.planId}',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('adjustPace failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Rescales [plan]'s daily targets to [newTargetMinutesPerDay] in memory.
  ///
  /// Pure computation, no writes: shared by [adjustPace] and
  /// [updateSyllabusGoalHours] so the latter can persist the goal metadata
  /// and the rescaled daily plans in ONE `savePlan` write. A failed rescale
  /// therefore leaves both the stored goals and the stored daily targets
  /// untouched (#2045). With [recalculateDuration] a plan whose total
  /// workload compresses into fewer days is re-dated onto consecutive
  /// calendar days.
  Result<PersonalLearningPlan> _rescalePlan(
    PersonalLearningPlan plan,
    double newTargetMinutesPerDay, {
    bool recalculateDuration = false,
  }) {
    final oldTarget = plan.targetMinutesPerDay;
    if (oldTarget <= 0) {
      _logger.w(
        'Cannot rescale plan ${plan.planId}: invalid targetMinutesPerDay '
        '$oldTarget; nothing was written',
      );
      return Result.failure(
        'Plan ${plan.planId} has invalid targetMinutesPerDay $oldTarget',
      );
    }

    final ratio = newTargetMinutesPerDay / oldTarget;

    // #544: derive the current workload from the daily plans, never the
    // stored summary -- a summary left stale by an earlier mutation would
    // compress the plan to the wrong number of days.
    final currentTotalMinutes =
        plan.dailyPlans.fold<int>(0, (sum, day) => sum + day.targetMinutes);

    if (recalculateDuration && currentTotalMinutes > 0) {
      final newTotalDays = (currentTotalMinutes / newTargetMinutesPerDay).ceil();
      final oldNonRestDays = plan.dailyPlans.where((d) => !d.isRestDay).length;
      if (newTotalDays < oldNonRestDays && newTotalDays > 0) {
        // Anchor the compressed plan at today (never before the plan's
        // first day), taken from the injected clock: compressing an old
        // plan must not rebuild it entirely in the past (#2046).
        final today = _clock.now().dateOnly;
        final firstDay = plan.dailyPlans.first.date.dateOnly;
        final anchor = today.isAfter(firstDay) ? today : firstDay;

        // Keep only the study days still ahead of the student; when the
        // whole plan is already in the past, keep every study day so the
        // remaining topics are re-planned instead of silently lost.
        final remainingStudyDays = plan.dailyPlans
            .where((d) => !d.isRestDay && !d.date.dateOnly.isBefore(today))
            .toList();
        final sourceDays = remainingStudyDays.isNotEmpty
            ? remainingStudyDays
            : plan.dailyPlans.where((d) => !d.isRestDay).toList();

        // Never stretch: when fewer study days remain than the new pace
        // needs, build one day per remaining study day instead of empty
        // days.
        final daysToBuild = newTotalDays.clamp(1, sourceDays.length);
        final step = sourceDays.length / daysToBuild;

        // Rest days still ahead survive inside the new horizon at their
        // calendar dates instead of being dropped by the rebuild.
        final restDaysByDate = <DateTime, DailyPlan>{
          for (final d in plan.dailyPlans)
            if (d.isRestDay && !d.date.dateOnly.isBefore(anchor))
              d.date.dateOnly: d,
        };

        final newPlans = <DailyPlan>[];
        var dayOffset = 0;
        var builtDays = 0;
        while (builtDays < daysToBuild) {
          final date = addCalendarDays(anchor, dayOffset);
          dayOffset++;
          final restDay = restDaysByDate.remove(date);
          if (restDay != null) {
            newPlans.add(restDay.copyWith(dayNumber: newPlans.length + 1));
            continue;
          }
          final startIdx = (builtDays * step).round();
          final endIdx = ((builtDays + 1) * step).round().clamp(0, sourceDays.length);
          final chunk = sourceDays.sublist(startIdx, endIdx);
          newPlans.add(DailyPlan(
            date: date,
            dayNumber: newPlans.length + 1,
            priorityTopics: chunk.expand((d) => d.priorityTopics).toList(),
            reviewQuestionIds:
                chunk.expand((d) => d.reviewQuestionIds).toSet().toList(),
            stretchGoalQuestionIds:
                chunk.expand((d) => d.stretchGoalQuestionIds).toSet().toList(),
            targetQuestions: newTargetMinutesPerDay.toInt() ~/ 4,
            targetMinutes: newTargetMinutesPerDay.round(),
            focus: 'Adjusted pace',
            // Completion is not stored on the merged day: it is derived
            // from adherence records on load (#566).
          ));
          builtDays++;
        }
        return Result.success(plan.copyWith(
          targetMinutesPerDay: newTargetMinutesPerDay,
          targetQuestionsPerDay: (plan.targetQuestionsPerDay * ratio).round().clamp(5, 50),
          dailyPlans: newPlans,
          planDurationDays: newPlans.length,
          // #544: the summary totals must follow the compressed days.
          summary: PersonalLearningPlanService.summaryWithTotalsFrom(
            plan.summary,
            newPlans,
          ),
        ));
      }
    }

    final updatedPlans = plan.dailyPlans.map((day) {
      if (day.isRestDay) return day;
      final newMinutes = (day.targetMinutes * ratio).round().clamp(0, (newTargetMinutesPerDay * 2).round());
      final newQuestions = (day.targetQuestions * ratio).round().clamp(0, 50);
      return day.copyWith(
        targetMinutes: newMinutes,
        targetQuestions: newQuestions,
      );
    }).toList();

    final newTargetQuestions = (plan.targetQuestionsPerDay * ratio).round().clamp(5, 50);
    return Result.success(plan.copyWith(
      targetMinutesPerDay: newTargetMinutesPerDay,
      targetQuestionsPerDay: newTargetQuestions,
      dailyPlans: updatedPlans,
      // #544: rescaling the days must rescale the summary totals too.
      summary: PersonalLearningPlanService.summaryWithTotalsFrom(
        plan.summary,
        updatedPlans,
      ),
    ));
  }

  /// Sets the plan's daily question target to [newTargetQuestionsPerDay]
  /// and persists it (#1864), in the header and in every study day (#4109):
  /// adherence and the plan totals read the days, so a header alone would
  /// leave the student measured against the old number. Mirrors [adjustPace]'s
  /// load/copyWith/save path for minutes, but touches only questions so a
  /// questions-only change (or the exact question half of a combined
  /// change, applied after [adjustPace] has rescaled proportionally) is
  /// actually written instead of merely reported.
  Future<Result<void>> updateTargetQuestionsPerDay(
    int newTargetQuestionsPerDay,
  ) async {
    try {
      if (newTargetQuestionsPerDay <= 0) {
        _logger.w(
          'updateTargetQuestionsPerDay rejected non-positive target: '
          '$newTargetQuestionsPerDay',
        );
        return Result.failure('newTargetQuestionsPerDay must be positive');
      }
      await planRepo.init();
      final result = await planRepo.loadPlan(studentId);
      final plan = result.data;
      if (plan == null) {
        _logger.w(
          'updateTargetQuestionsPerDay found no plan for student '
          '$studentId; nothing was written',
        );
        return Result.failure('No plan found for student $studentId');
      }

      final updatedDays = [
        for (final day in plan.dailyPlans)
          day.isRestDay
              ? day
              : day.copyWith(targetQuestions: newTargetQuestionsPerDay),
      ];
      final updatedPlan = plan.copyWith(
        targetQuestionsPerDay: newTargetQuestionsPerDay,
        dailyPlans: updatedDays,
        summary: PersonalLearningPlanService.summaryWithTotalsFrom(
          plan.summary,
          updatedDays,
        ),
      );
      final saveResult = await planRepo.savePlan(updatedPlan);
      if (saveResult.isFailure) {
        _logger.w(
          'updateTargetQuestionsPerDay failed to save plan '
          '${updatedPlan.planId}',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('updateTargetQuestionsPerDay failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Restores [plan] as the persisted active plan (#2844).
  ///
  /// Used to roll back a multi-write change whose later write failed, so the
  /// student is never left with half a change while being told it failed.
  /// The caller decides what to report when this rollback itself fails.
  Future<Result<void>> restorePlan(PersonalLearningPlan plan) async {
    try {
      await planRepo.init();
      final saveResult = await planRepo.savePlan(plan);
      if (saveResult.isFailure) {
        _logger.w(
          'restorePlan failed to save plan ${plan.planId}',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('restorePlan failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Updates a single [SyllabusGoal.targetHoursPerDay] for [subjectId] and
  /// recomputes the plan's global daily target as the sum of all per-subject
  /// goals (the same convention used at plan creation), rescaling daily plans
  /// through the shared pace-adjustment path.
  Future<Result<void>> updateSyllabusGoalHours(
    String subjectId,
    double targetHoursPerDay,
  ) async {
    try {
      await planRepo.init();
      final result = await planRepo.loadPlan(studentId);
      final plan = result.data;
      if (plan == null) {
        return Result.failure('No plan found for student $studentId');
      }

      final goals = plan.syllabusGoals;
      if (goals.isEmpty) {
        return Result.failure('Plan ${plan.planId} has no syllabus goals');
      }

      var matched = false;
      final updatedGoals = goals.map((goal) {
        if (goal.subjectId != subjectId) return goal;
        matched = true;
        return SyllabusGoal(
          subjectId: goal.subjectId,
          subjectTitle: goal.subjectTitle,
          syllabusCode: goal.syllabusCode,
          targetDays: goal.targetDays,
          // Clamp into the validated per-subject range so no caller
          // can persist a goal the pace slider cannot represent.
          targetHoursPerDay: targetHoursPerDay.round().clamp(1, 8),
        );
      }).toList();

      if (!matched) {
        return Result.failure('No syllabus goal for subject $subjectId');
      }

      final totalMinutes = updatedGoals.fold<double>(
        0,
        (sum, goal) => sum + goal.targetHoursPerDay * 60,
      );

      // Shared pace bound (#2850): the summed per-subject target is the
      // plan-wide pace [adjustPace] will receive below, so validate it here
      // BEFORE persisting the goals. Otherwise adjustPace would reject the
      // total after the goals were already written, leaving the stored goals
      // and the pace out of sync.
      if (totalMinutes < minPaceMinutesPerDay ||
          totalMinutes > maxPaceMinutesPerDay) {
        _logger.w(
          'updateSyllabusGoalHours blocked by the pace range: summed target '
          '${totalMinutes.round()}min/day is outside '
          '$minPaceMinutesPerDay-${maxPaceMinutesPerDay}min/day',
        );
        return Result.failure(
          'Syllabus goals totalling ${totalMinutes.round()} minutes per day '
          'are outside the supported pace range of $minPaceMinutesPerDay to '
          '$maxPaceMinutesPerDay minutes per day',
        );
      }

      // Daily-cap gate (#814): the summed per-subject target must not exceed
      // the cap. Checked before any write so a blocked change leaves both
      // the stored goals and the daily plans untouched.
      final capMinutes = _resolveDailyCapMinutes();
      if (capMinutes > 0 && totalMinutes > capMinutes) {
        _logger.w(
          'updateSyllabusGoalHours blocked by daily cap: summed target '
          '${totalMinutes.round()}min/day exceeds cap ${capMinutes}min/day',
        );
        return Result.failure(
          'Syllabus goals totalling ${totalMinutes.round()} minutes per day '
          'would exceed the daily study cap of $capMinutes minutes',
        );
      }

      final metadata = Map<String, dynamic>.from(plan.metadata ?? {});
      metadata['syllabus_goals'] = updatedGoals.map((g) => g.toJson()).toList();

      // #2045: rescale the daily plans in memory FIRST and persist the goals
      // and the rescaled days in one savePlan write. Saving the goals before a
      // rescale that can fail left the stored goals and the stored daily
      // targets disagreeing whenever the new total was rejected (invalid old
      // target, save failure, ...).
      final rescaled = _rescalePlan(
        plan.copyWith(metadata: metadata),
        totalMinutes,
      );
      if (rescaled.isFailure) {
        _logger.w(
          'updateSyllabusGoalHours could not rescale plan ${plan.planId}; '
          'nothing was written',
          rescaled.error,
        );
        return Result.failure(rescaled.error);
      }

      final saveResult = await planRepo.savePlan(rescaled.data!);
      if (saveResult.isFailure) {
        _logger.w(
          'updateSyllabusGoalHours failed to save plan ${plan.planId}',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('updateSyllabusGoalHours failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> extendPlan(int extraDays) async {
    return planService.extendPlan(studentId, extraDays);
  }

  Future<Result<void>> redistributeMissedWorkload(
    int missedMinutes, {
    String strategy = 'days:3',
  }) {
    return planService.redistributeMissedWorkloadForStudent(
      studentId,
      missedMinutes,
      strategy: strategy,
    );
  }

  /// Lessons still booked on [date]'s calendar day.
  ///
  /// The single definition of "booked" shared by [markRestDay] and the
  /// `schedule_rest_day` tool: a lesson that is neither finished, ended nor
  /// cancelled, and not explicitly running. A failed read is a failure, never
  /// an empty day (same rule as [_plannedMinutesOn], #2048): treating an
  /// unreadable schedule as free would mark a rest day on top of lessons.
  ///
  /// A lesson whose planned time has passed but that is still open counts as
  /// booked: it is still an open commitment, so cancelling it stays a
  /// decision the student must confirm.
  Future<Result<List<Session>>> bookedLessonsOn(DateTime date) async {
    try {
      final initResult = await sessionRepo.init();
      if (initResult.isFailure) {
        _logger.w('Failed to initialize sessions for booked lessons', initResult.error);
        return Result.failure(initResult.error);
      }
      final result = await sessionRepo.getByDate(studentId, date.dateOnly);
      if (result.isFailure || result.data == null) {
        _logger.w(
          'Failed to load booked lessons for ${date.dateOnly} '
          '(read failure, not an empty day)',
          result.error,
        );
        return Result.failure(result.error ?? 'Booked lessons unavailable');
      }
      final booked = result.data!
          .where((s) =>
              _isLesson(s) &&
              !_isInactiveLesson(s) &&
              s.status != SessionStatus.inProgress)
          .toList()
        // Stable order: the confirmed set is compared by id, but the proposal
        // and the refusal text should be reproducible for equal start times.
        ..sort((a, b) {
          final byStart = a.startTime.compareTo(b.startTime);
          return byStart != 0 ? byStart : a.id.compareTo(b.id);
        });
      return Result.success(booked);
    } catch (e) {
      _logger.w('bookedLessonsOn failed', e);
      return Result.failure(e.toString());
    }
  }

  /// `id at HH:MM` label for a booked lesson, used in refusals so the mentor
  /// can name exactly which lesson blocks the rest day.
  static String _bookedLessonLabel(Session lesson) {
    // Sessions restored from a backup can be UTC; the student reads local time.
    final t = lesson.startTime.toLocal();
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '${lesson.id} at $hh:$mm';
  }

  /// Cancels one booked lesson for [markRestDay], refusing when the row
  /// changed since the booked snapshot was read.
  ///
  /// `cancelLesson` would still cancel a lesson that was completed or moved
  /// in the meantime (it overwrites the status with cancelled and clears
  /// `completed`), and it swallows a failed OS reminder cancel. Neither is
  /// acceptable on the rest-day path: the snapshot's start time is the guard,
  /// and a reminder that cannot be cancelled is reported instead of being
  /// forgotten while the day is still marked rest (#4080).
  Future<Result<void>> _cancelBookedLessonForRestDay(Session booked) async {
    final currentResult = await sessionRepo.get(booked.id);
    if (currentResult.isFailure) {
      return Result.failure(currentResult.error ?? 'session read failed');
    }
    final current = currentResult.data;
    if (current == null ||
        _isInactiveLesson(current) ||
        current.status == SessionStatus.inProgress ||
        current.startTime.millisecondsSinceEpoch !=
            booked.startTime.millisecondsSinceEpoch) {
      return Result.failure(
        'lesson ${booked.id} changed since it was read; nothing was cancelled',
      );
    }
    final ns = _notificationService;
    if (ns != null) {
      final reminderResult = await ns.cancelLessonReminder(current.id);
      if (reminderResult.isFailure) {
        _logger.w(
          'Failed to cancel OS lesson reminder for session ${current.id}',
          reminderResult.error,
        );
        return Result.failure(
          'could not cancel the reminder for ${current.id}: '
          '${reminderResult.error ?? 'unknown error'}',
        );
      }
    }
    final cancelled = current.copyWith(
      completed: false,
      status: SessionStatus.cancelled,
      reminderScheduled: false,
    );
    final saveResult = await sessionRepo.save(cancelled.id, cancelled);
    if (saveResult.isFailure) {
      return Result.failure(saveResult.error ?? 'session save failed');
    }
    return Result.success(null);
  }

  /// Marks the daily plan for [date] (matched by calendar day) as a rest day.
  ///
  /// Rest days carry no study targets and are excluded from adherence and
  /// workload aggregation (see `adjustPace` and `MentorContextBuilder`). This
  /// backs the `schedule_rest_day` agent tool so the mentor can protect the
  /// student from overwork (Vision Next-Term §3.1,
  /// `scenario_overworked_student`). It is an explicit agent action — the
  /// mentor only calls it after the student confirms — so it never silently
  /// alters the plan.
  ///
  /// Lessons already booked on that day are commitments too, so they are
  /// never left behind (the reminder would still fire on a rest day and
  /// adherence gives the study no credit): without [confirmedLessonIds] the
  /// call fails and names them; with the exact current set confirmed, each is
  /// cancelled (status cancelled, reminder flag cleared, OS reminder
  /// cancelled) before the rest day is written. A changed set fails without
  /// mutating anything.
  Future<Result<bool>> markRestDay(
    DateTime date, {
    AppLocalizations? l10n,
    List<String>? confirmedLessonIds,
  }) async {
    try {
      await planRepo.init();
      await planContextRepo.init();
      final result = await planRepo.loadPlan(studentId);
      final plan = result.data;
      if (plan == null) {
        return Result.failure('No plan found for student $studentId');
      }

      final target = date.dateOnly;
      if (target.isBefore(_clock.now().dateOnly)) {
        // What happened on an elapsed day is history (#2290): clearing its
        // targets would count a missed day as completed.
        _logger.w('markRestDay refused elapsed day $target');
        return Result.failure('A rest day cannot be set for a past date');
      }
      final matches = plan.dailyPlans.where((d) => d.date.dateOnly == target);
      if (matches.isEmpty) {
        // No daily plan exists for that calendar day (plan ended or date out
        // of range). Report success:false so the agent surfaces a clear
        // message instead of silently doing nothing.
        return Result.success(false);
      }

      final bookedResult = await bookedLessonsOn(target);
      if (bookedResult.isFailure) {
        return Result.failure(bookedResult.error);
      }
      final booked = bookedResult.data!;
      final targetLabel = target.toIso8601String().split('T').first;
      if (booked.isNotEmpty) {
        final bookedIds = booked.map((s) => s.id).toList();
        if (confirmedLessonIds == null) {
          return Result.failure(
            '${booked.length} lesson(s) still booked on $targetLabel: '
            '${booked.map(_bookedLessonLabel).join(', ')}',
          );
        }
        final confirmed = confirmedLessonIds.toSet();
        if (confirmed.length != bookedIds.length ||
            !bookedIds.every(confirmed.contains)) {
          return Result.failure(
            'Booked lessons on $targetLabel changed since the proposal; '
            'nothing was changed',
          );
        }
        // Cancels are individual writes, so a later failure cannot be undone;
        // name exactly what was already cancelled instead of losing it
        // silently. A retry then sees no booked lesson and can mark the day.
        final alreadyCancelled = <String>[];
        for (final lesson in booked) {
          final cancelResult = await _cancelBookedLessonForRestDay(lesson);
          if (cancelResult.isFailure) {
            _logger.w(
              'markRestDay could not cancel lesson ${lesson.id}; '
              'rest day not marked',
              cancelResult.error,
            );
            final already = alreadyCancelled.isEmpty
                ? ''
                : ' (already cancelled: ${alreadyCancelled.join(', ')})';
            return Result.failure(
              'Could not cancel lesson ${lesson.id}: '
              '${cancelResult.error}$already',
            );
          }
          alreadyCancelled.add(lesson.id);
        }
      } else if (confirmedLessonIds != null && confirmedLessonIds.isNotEmpty) {
        return Result.failure(
          'Lessons confirmed for cancellation are no longer booked on '
          '$targetLabel; nothing was changed',
        );
      }

      // Re-load immediately before the write: the cancellations above are
      // awaits, and a concurrent plan mutation in between must not be
      // reverted by saving the snapshot loaded before them.
      final freshResult = await planRepo.loadPlan(studentId);
      final freshPlan = freshResult.data;
      if (freshPlan == null) {
        return Result.failure('No plan found for student $studentId');
      }
      if (!freshPlan.dailyPlans.any((d) => d.date.dateOnly == target)) {
        return Result.success(false);
      }

      final restFocus = PlanText.planFocusRestAndReview();
      final updatedPlans = freshPlan.dailyPlans.map((d) {
        if (d.date.dateOnly == target) {
          return d.copyWith(
            isRestDay: true,
            targetMinutes: 0,
            targetQuestions: 0,
            focus: restFocus,
          );
        }
        return d;
      }).toList();

      final saveResult = await planRepo.savePlan(freshPlan.copyWith(
        dailyPlans: updatedPlans,
        // #544: a rest day zeroes that day's targets, so the summary totals
        // must be recomputed from the updated days before saving.
        summary: PersonalLearningPlanService.summaryWithTotalsFrom(
          freshPlan.summary,
          updatedPlans,
        ),
      ));
      if (saveResult.isFailure) {
        // #810: never report a rest day as applied when the write failed;
        // callers (e.g. ScheduleRestDayTool) read success from this Result.
        _logger.w(
          'markRestDay failed to save rest day for plan ${freshPlan.planId} on $target',
          saveResult.error,
        );
        return Result.failure(saveResult.error);
      }
      return Result.success(true);
    } catch (e) {
      _logger.w('markRestDay failed', e);
      return Result.failure(e.toString());
    }
  }
}
