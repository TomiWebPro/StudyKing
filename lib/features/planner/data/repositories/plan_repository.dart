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
  /// them. Resolution:
  /// 1. the student's active plan id from [PlanContextRepository] wins;
  ///    a failure to read it fails the whole resolution instead of
  ///    silently degrading to a guess,
  /// 2. otherwise the stored plans owned by the student are collected:
  ///    exactly one resolves, none resolves to `null`, and several are
  ///    ambiguous and also resolve to `null` (the first box entry is never
  ///    picked).
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    final resolved = await _resolvePlanForStudent(studentId);
    return resolved.map((entry) => entry?.value);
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
    final resolved = await _resolvePlanForStudent(studentId);
    if (resolved.isFailure) {
      return Result.failure(
        resolved.error ?? 'Unknown error',
        errorKind: resolved.errorKind,
      );
    }
    final entry = resolved.data;
    // Nothing to delete (missing or ambiguous): never guess one of several.
    if (entry == null) return Result.success(null);
    final deleteResult = await Result.capture(() async {
      await box.delete(entry.key);
    }, context: 'deletePlan');
    if (deleteResult.isFailure) return deleteResult;
    await _clearActivePlanIdIfMatches(studentId, entry.key);
    return Result.success(null);
  }

  Future<Result<void>> deletePlanById(String planId) async {
    return super.delete(planId);
  }

  Future<Result<bool>> hasPlan(String studentId) async {
    final resolved = await _resolvePlanForStudent(studentId);
    return resolved.map((entry) => entry != null);
  }

  Future<Result<List<PersonalLearningPlan>>> getAllPlans() async {
    return super.getAll();
  }

  /// Finds the box entry for [studentId]'s active/legacy plan.
  ///
  /// Returns a failure when the box or the plan-context read fails, so an
  /// unreadable pointer never degrades into a guess. When no active pointer
  /// disambiguates several stored plans, the result is `null` (ambiguous)
  /// rather than the first box entry.
  Future<Result<MapEntry<String, PersonalLearningPlan>?>> _resolvePlanForStudent(
    String studentId,
  ) async {
    final activeIdResult = await _activePlanIdFor(studentId);
    if (activeIdResult.isFailure) {
      return Result.failure(
        activeIdResult.error ?? 'Unknown plan context error',
        errorKind: activeIdResult.errorKind,
      );
    }
    return Result.captureSync(
      () => _lookupPlan(studentId, activeIdResult.data),
      context: 'planResolution',
    );
  }

  /// Looks [studentId]'s plan up in the learning-plans box.
  ///
  /// Prefers [activeId]; a stale pointer falls back to the plans owned by
  /// the student. Returns `null` when none or several match (ambiguous).
  MapEntry<String, PersonalLearningPlan>? _lookupPlan(
    String studentId,
    String? activeId,
  ) {
    final planBox = box;
    final direct = planBox.get(studentId);

    if (activeId != null && activeId.isNotEmpty) {
      final active = planBox.get(activeId);
      if (active != null && active.studentId == studentId) {
        return MapEntry(activeId, active);
      }
      _logger.w(
        'Active plan id $activeId for $studentId does not resolve to a plan '
        'owned by that student; ignoring the stale pointer.',
      );
    }

    final matches = <String, PersonalLearningPlan>{};
    for (final entry in planBox.toMap().entries) {
      final key = entry.key.toString();
      if (entry.value.studentId == studentId) {
        matches[key] = entry.value;
      }
    }
    // Legacy plans were stored under the student id itself; keep that key
    // reachable even when it is not part of the by-student scan.
    if (direct != null) {
      matches[studentId] = direct;
    }

    if (matches.length > 1) {
      _logger.w(
        '${matches.length} plans match $studentId and no active plan id '
        'disambiguates them (${matches.keys.join(', ')}); refusing to guess.',
      );
      return null;
    }
    if (matches.isEmpty) return null;
    final only = matches.entries.first;
    return MapEntry(only.key, only.value);
  }

  /// Reads the student's active plan id.
  ///
  /// Returns a failure when the plan-context box cannot be initialised or
  /// read, so an unreadable pointer surfaces as `Result.failure` rather
  /// than silently degrading to a scan.
  Future<Result<String?>> _activePlanIdFor(String studentId) async {
    final initResult = await _planContextRepository.init();
    if (initResult.isFailure) {
      return Result.failure(
        'Plan context init failed for $studentId: ${initResult.error}',
      );
    }
    final activeResult = await _planContextRepository.getActivePlanId(
      studentId,
    );
    if (activeResult.isFailure) {
      return Result.failure(
        'Reading active plan id failed for $studentId: ${activeResult.error}',
      );
    }
    return Result.success(activeResult.data);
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
