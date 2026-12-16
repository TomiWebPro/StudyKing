import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';

class PlanRepository extends Repository<PersonalLearningPlan> {
  static final Logger _logger = const Logger('PlanRepository');

  final PlanContextRepository _planContextRepository;

  PlanRepository({PlanContextRepository? planContextRepository})
    : _planContextRepository = planContextRepository ?? PlanContextRepository(),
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

  /// Resolves the plan owned by [studentId].
  ///
  /// Plans are stored under their `planId` (a UUID once the planner
  /// re-keys a generated plan), so a plain `box.get(studentId)` misses
  /// them. Resolution order:
  /// 1. the student's active plan id from [PlanContextRepository],
  /// 2. the legacy direct key (`planId == studentId`),
  /// 3. a scan of stored plans by `plan.studentId` (fallback when no
  ///    active pointer exists).
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    return Result.capture(
      () async => (await _resolvePlanForStudent(studentId))?.value,
      context: 'loadPlan',
    );
  }

  Future<Result<PersonalLearningPlan?>> loadPlanById(String planId) async {
    return super.get(planId);
  }

  Future<Result<List<PersonalLearningPlan>>> getAllPlansForStudent(
    String studentId,
  ) async {
    return Result.capture(
      () async => box.values.where((p) => p.studentId == studentId).toList(),
      context: 'getAllPlansForStudent',
    );
  }

  /// Deletes the plan resolved for [studentId] (see [loadPlan]), or the
  /// plan stored under [studentId] when it is itself a plan id.
  Future<Result<void>> deletePlan(String studentId) async {
    return Result.capture(() async {
      final resolved = await _resolvePlanForStudent(studentId);
      if (resolved == null) return;
      await box.delete(resolved.key);
      await _clearActivePlanIdIfMatches(studentId, resolved.key);
    }, context: 'deletePlan');
  }

  Future<Result<void>> deletePlanById(String planId) async {
    return super.delete(planId);
  }

  Future<Result<bool>> hasPlan(String studentId) async {
    return Result.capture(
      () async => (await _resolvePlanForStudent(studentId)) != null,
      context: 'hasPlan',
    );
  }

  Future<Result<List<PersonalLearningPlan>>> getAllPlans() async {
    return super.getAll();
  }

  /// Finds the box entry for [studentId]'s active/legacy plan.
  ///
  /// Throws whatever the underlying box throws; callers wrap this in
  /// `Result.capture` so failures surface as `Result.failure`.
  Future<MapEntry<String, PersonalLearningPlan>?> _resolvePlanForStudent(
    String studentId,
  ) async {
    final planBox = box;
    // Touch the plan box first so an unopened/throwing box fails fast,
    // before any plan-context I/O.
    final direct = planBox.get(studentId);

    final activeId = await _activePlanIdFor(studentId);
    if (activeId != null && activeId.isNotEmpty) {
      final active = planBox.get(activeId);
      if (active != null && active.studentId == studentId) {
        return MapEntry(activeId, active);
      }
    }

    if (direct != null) {
      return MapEntry(studentId, direct);
    }

    for (final entry in planBox.toMap().entries) {
      if (entry.value.studentId == studentId) {
        return MapEntry<String, PersonalLearningPlan>(
          entry.key.toString(),
          entry.value,
        );
      }
    }
    return null;
  }

  Future<String?> _activePlanIdFor(String studentId) async {
    final initResult = await _planContextRepository.init();
    if (initResult.isFailure) {
      _logger.w(
        'loadPlan: plan context init failed for $studentId: ${initResult.error}',
      );
      return null;
    }
    final activeResult = await _planContextRepository.getActivePlanId(
      studentId,
    );
    if (activeResult.isFailure) {
      _logger.w(
        'loadPlan: reading active plan id failed for $studentId: ${activeResult.error}',
      );
      return null;
    }
    return activeResult.data;
  }

  Future<void> _clearActivePlanIdIfMatches(
    String studentId,
    String deletedKey,
  ) async {
    final activeResult = await _planContextRepository.getActivePlanId(
      studentId,
    );
    if (activeResult.isSuccess && activeResult.data == deletedKey) {
      final clearResult = await _planContextRepository.clearActivePlanId(
        studentId,
      );
      if (clearResult.isFailure) {
        _logger.w(
          'deletePlan: clearing active plan id failed for $studentId: ${clearResult.error}',
        );
      }
    }
  }
}
