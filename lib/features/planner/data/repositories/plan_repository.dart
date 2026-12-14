import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';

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

  /// Loads the student-facing plan. Plans are keyed by [planId] (a UUID for
  /// generated plans), so the active plan id is resolved first via
  /// [PlanContextRepository], then the legacy key (`studentId`), then a
  /// `studentId` scan for legacy/multi rows (most recently generated wins).
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    final activeId = await _resolveActivePlanId(studentId);
    if (activeId != null && activeId.isNotEmpty) {
      final byIdResult = await super.get(activeId);
      if (byIdResult.isFailure) return byIdResult;
      if (byIdResult.data != null) return byIdResult;
    }
    final directResult = await super.get(studentId);
    if (directResult.isFailure) return directResult;
    if (directResult.data != null) return directResult;
    return Result.capture(
      () async {
        final matches = box.values
            .where((p) => p.studentId == studentId)
            .toList();
        if (matches.isEmpty) return null;
        matches.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
        return matches.first;
      },
      context: 'PlanRepository.loadPlan',
    );
  }

  Future<Result<PersonalLearningPlan?>> loadPlanById(String planId) async {
    return super.get(planId);
  }

  Future<Result<List<PersonalLearningPlan>>> getAllPlansForStudent(String studentId) async {
    return Result.capture(
      () async => box.values
          .where((p) => p.studentId == studentId)
          .toList(),
      context: 'getAllPlansForStudent',
    );
  }

  Future<Result<void>> deletePlan(String studentId) async {
    final planResult = await loadPlan(studentId);
    if (planResult.isFailure) return Result.failure(planResult.error);
    final plan = planResult.data;
    if (plan == null) {
      // No resolved plan: still clear a possible legacy key. Deleting a
      // missing Hive key is a no-op success.
      return super.delete(studentId);
    }
    if (plan.planId != studentId) {
      // Clear a stale legacy duplicate under the studentId key, if any.
      await super.delete(studentId);
    }
    return super.delete(plan.planId);
  }

  Future<Result<void>> deletePlanById(String planId) async {
    return super.delete(planId);
  }

  Future<Result<bool>> hasPlan(String studentId) async {
    final planResult = await loadPlan(studentId);
    return planResult.map((plan) => plan != null);
  }

  /// Resolves the active plan id for [studentId], initializing the context
  /// box on demand (standalone users such as the session tracker only open
  /// the plan box). Returns null when no active id is recorded or the
  /// context store is unavailable; callers fall back to the scan.
  Future<String?> _resolveActivePlanId(String studentId) async {
    var activeResult = await _planContextRepo.getActivePlanId(studentId);
    if (activeResult.isSuccess) return activeResult.data;
    final initResult = await _planContextRepo.init();
    if (initResult.isFailure) {
      _logger.w(
        'PlanRepository: plan context unavailable, using scan fallback',
        initResult.error,
      );
      return null;
    }
    activeResult = await _planContextRepo.getActivePlanId(studentId);
    if (activeResult.isFailure) {
      _logger.w(
        'PlanRepository: failed to read active plan id',
        activeResult.error,
      );
      return null;
    }
    return activeResult.data;
  }

  Future<Result<List<PersonalLearningPlan>>> getAllPlans() async {
    return super.getAll();
  }
}
