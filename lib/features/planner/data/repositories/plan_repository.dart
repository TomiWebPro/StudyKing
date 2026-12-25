import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';

/// Persists [PersonalLearningPlan]s under a single key space.
///
/// The one storage key is [PersonalLearningPlan.planId]: it is a UUID for
/// generated plans and equals the student id for rows created before the
/// UUID re-key, because the model defines `planId = planId ?? studentId`.
/// The student-facing helpers ([loadPlan], [deletePlan], [hasPlan]) resolve
/// that key exactly once through [PlanContextRepository] (the active plan id
/// recorded for the student) and then perform a single box read/delete.
/// There is no second key space and no `box.values` scan fallback: a plan
/// is only ever found by its plan id.
class PlanRepository extends Repository<PersonalLearningPlan> {
  static final Logger _logger = const Logger('PlanRepository');

  final PlanContextRepository _planContextRepo;

  PlanRepository({PlanContextRepository? planContextRepo})
      : _planContextRepo = planContextRepo ?? PlanContextRepository(),
        super(boxName: HiveBoxNames.learningPlans);

  Future<Result<void>> init() async {
    return Result.capture(
      () async => openBox(HiveBoxNames.learningPlans),
      context: 'PlanRepository.init',
    );
  }

  Future<Result<void>> create(PersonalLearningPlan plan) async {
    return super.put(plan.planId, plan);
  }

  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    return create(plan);
  }

  /// Loads the student-facing plan through the single key space.
  ///
  /// The plan id is resolved exactly once ([_resolvePlanId]): the active plan
  /// id recorded in [PlanContextRepository], or the legacy plan id (the
  /// student id) when no active id is recorded. The box is then read once
  /// with that key - never under a second key and never by scanning values.
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    final idResult = await _resolvePlanId(studentId);
    if (idResult.isFailure) return Result.failure(idResult.error);
    return super.get(idResult.data!);
  }

  Future<Result<PersonalLearningPlan?>> loadPlanById(String planId) async {
    return super.get(planId);
  }

  Future<Result<List<PersonalLearningPlan>>> getAllPlansForStudent(
      String studentId) async {
    // Enumeration query (list all plans of a student), not a single-plan
    // read: it is the only consumer of the box scan and is not used to
    // resolve which plan is active.
    return Result.capture(
      () async => box.values
          .where((p) => p.studentId == studentId)
          .toList(),
      context: 'getAllPlansForStudent',
    );
  }

  /// Deletes the plan the student-facing API resolves to, using the same
  /// single key resolution as [loadPlan].
  ///
  /// "Nothing resolved" is an explicit failure, never a silent success:
  /// [ResultReadX.resolveRead] only produces `Plan_not_found` from a read
  /// that actually succeeded without a value, while a pointer or storage
  /// failure keeps its original error and [ResultErrorKind].
  Future<Result<void>> deletePlan(String studentId) async {
    final idResult = await _resolvePlanId(studentId);
    if (idResult.isFailure) {
      return Result.failure(idResult.error, errorKind: idResult.errorKind);
    }
    final planId = idResult.data!;
    final planResult = (await super.get(planId)).resolveRead(
          onMissing: () =>
              'Plan_not_found: no plan stored for $studentId (resolved id: $planId)',
          logger: _logger,
          context: 'PlanRepository.deletePlan',
        );
    if (planResult.isFailure) {
      return Result.failure(planResult.error, errorKind: planResult.errorKind);
    }
    return super.delete(planId);
  }

  Future<Result<void>> deletePlanById(String planId) async {
    return super.delete(planId);
  }

  Future<Result<bool>> hasPlan(String studentId) async {
    final planResult = await loadPlan(studentId);
    return planResult.map((plan) => plan != null);
  }

  /// Resolves the single storage key for [studentId]'s plan exactly once.
  ///
  /// Returns the active plan id recorded in [PlanContextRepository] when one
  /// is set; otherwise the legacy plan id, which is the student id by the
  /// model invariant `planId = planId ?? studentId`. The context box is
  /// initialized on demand because standalone users (e.g. the session
  /// tracker) only open the plan box. A context read failure is propagated
  /// as a failure - it is never papered over by guessing a plan.
  Future<Result<String>> _resolvePlanId(String studentId) async {
    var activeResult = await _planContextRepo.getActivePlanId(studentId);
    if (activeResult.isFailure) {
      final initResult = await _planContextRepo.init();
      if (initResult.isFailure) {
        _logger.w(
          'PlanRepository: plan context unavailable, cannot resolve plan id',
          initResult.error,
        );
        return Result.failure(initResult.error);
      }
      activeResult = await _planContextRepo.getActivePlanId(studentId);
      if (activeResult.isFailure) {
        _logger.w(
          'PlanRepository: failed to read active plan id',
          activeResult.error,
        );
        return Result.failure(activeResult.error);
      }
    }
    final activeId = activeResult.data;
    if (activeId != null && activeId.isNotEmpty) return Result.success(activeId);
    return Result.success(studentId);
  }

  Future<Result<List<PersonalLearningPlan>>> getAllPlans() async {
    return super.getAll();
  }
}
