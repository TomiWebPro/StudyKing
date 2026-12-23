import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';

/// Persists the "active plan id" selection per student so that switching the
/// active study plan context survives app restarts.
class PlanContextRepository {
  static final Logger _logger = const Logger('PlanContextRepository');
  Box<String>? _box;

  Result<Box<String>> _requireBox() {
    final box = _box;
    if (box == null) {
      return Result.failure('PlanContextRepository not initialized');
    }
    return Result.success(box);
  }

  Future<Result<void>> init() async {
    try {
      if (Hive.isBoxOpen(HiveBoxNames.planContext)) {
        _box = Hive.box<String>(HiveBoxNames.planContext);
      } else {
        _box = await HiveInitializer.box<String>(HiveBoxNames.planContext);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to initialize plan context repository', e);
      return Result.failure('Failed to initialize plan context repository: $e');
    }
  }

  Future<Result<String?>> getActivePlanId(String studentId) async {
    final boxResult = _requireBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    try {
      final value = boxResult.data!.get(studentId);
      return Result.success(value);
    } catch (e) {
      _logger.w('Failed to read active plan id', e);
      return Result.failure('Failed to read active plan id: $e');
    }
  }

  Future<Result<void>> setActivePlanId(String studentId, String planId) async {
    final boxResult = _requireBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    try {
      await boxResult.data!.put(studentId, planId);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to set active plan id', e);
      return Result.failure('Failed to set active plan id: $e');
    }
  }

  Future<Result<void>> clearActivePlanId(String studentId) async {
    final boxResult = _requireBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    try {
      await boxResult.data!.delete(studentId);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to clear active plan id', e);
      return Result.failure('Failed to clear active plan id: $e');
    }
  }

  /// Reconciles the stored active-plan pointers against the plans that exist
  /// after a restore (#3341).
  ///
  /// A restore can bring back a pointer whose plan did not come back with it
  /// (selective restore, skipped record, overwrite by an older plan set):
  /// every plan read then reports "no plan" while plans exist. A pointer that
  /// is not in [existingPlanIds] is reverted to [previous] when that one still
  /// resolves, otherwise dropped so the legacy student-id key can resolve
  /// instead.
  Future<Result<void>> reconcileActivePlanIds({
    required Set<String> existingPlanIds,
    Map<String, String>? previous,
  }) async {
    final boxResult = _requireBox();
    if (boxResult.isFailure) return Result.failure(boxResult.error);
    final box = boxResult.data!;
    try {
      for (final key in box.keys.toList()) {
        final studentId = key as String;
        final planId = box.get(studentId);
        if (planId == null ||
            planId.isEmpty ||
            existingPlanIds.contains(planId)) {
          continue;
        }
        final fallback = previous?[studentId];
        if (fallback != null &&
            fallback.isNotEmpty &&
            existingPlanIds.contains(fallback)) {
          await box.put(studentId, fallback);
          _logger.w(
            'Restored active plan $planId for ${redactIdentifier(studentId)} '
            'does not exist; kept previous plan $fallback',
          );
        } else {
          await box.delete(studentId);
          _logger.w(
            'Dropped restored active plan $planId for '
            '${redactIdentifier(studentId)}: plan does not exist after restore',
          );
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to reconcile active plan ids', e);
      return Result.failure('Failed to reconcile active plan ids: $e');
    }
  }
}
