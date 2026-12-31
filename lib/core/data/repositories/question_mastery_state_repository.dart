import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/data/storage_key.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class QuestionMasteryStateRepository extends Repository<QuestionMasteryState> {
  QuestionMasteryStateRepository() : super(boxName: HiveBoxNames.questionMasteryStates);
  static final Logger _logger = const Logger('QuestionMasteryStateRepository');

  Future<Result<void>> init() {
    return openBox(HiveBoxNames.questionMasteryStates);
  }

  Future<Result<QuestionMasteryState>> getQuestionMasteryState(
    String studentId,
    String questionId,
  ) async {
    try {
      final key = buildStorageKey([studentId, questionId]);
      final state = box.get(key);
      if (state != null) {
        return Result.success(state);
      }
      // A read miss must not persist a default record (#793): marking an
      // unattempted question as due-now erased the difference between
      // 'never studied' and 'studied and forgotten'. updateQuestionMasteryState
      // is the only write path.
      return Result.success(QuestionMasteryState.initial(
          studentId: studentId, questionId: questionId, now: DateTime.now()));
    } catch (e) {
      _logger.w('Error getting question mastery state', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGet,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<void>> updateQuestionMasteryState(
      QuestionMasteryState state) async {
    try {
      final key = buildStorageKey([state.studentId, state.questionId]);
      await box.put(key, state);
      return Result.success(null);
    } catch (e) {
      _logger.w('Error updating question mastery state', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storagePut,
        technicalDetail: e.toString(),
      ));
    }
  }

  /// Removes every student's row for [questionId] and returns the removed
  /// rows, so a deletion can be undone (#4239).
  Future<Result<List<QuestionMasteryState>>> deleteByQuestionId(
      String questionId) async {
    try {
      final opened = await ensureOpen();
      if (opened.isFailure) return Result.failure(opened.error);
      final rows = box.toMap().entries
          .where((e) => e.value.questionId == questionId)
          .toList();
      await box.deleteAll(rows.map((e) => e.key));
      return Result.success([for (final e in rows) e.value]);
    } catch (e) {
      _logger.w('Error deleting question mastery states', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageDelete,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<List<QuestionMasteryState>>> getAllForStudent(
      String studentId) async {
    try {
      final states = filterBy((s) => s.studentId, studentId);
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting all question mastery states for student', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<List<QuestionMasteryState>>> getDueQuestions(
    String studentId, {
    DateTime? asOf,
  }) async {
    try {
      final now = asOf ?? DateTime.now();
      final states = box.values
          .where((s) =>
              s.studentId == studentId &&
              s.nextReview != null &&
              s.nextReview!.isBefore(now))
          .toList();
      states.sort((a, b) =>
          (a.nextReview ?? DateTime.now())
              .compareTo(b.nextReview ?? DateTime.now()));
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting due questions', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        technicalDetail: e.toString(),
      ));
    }
  }

  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    try {
      final states = box.values
          .where((s) =>
              s.studentId == studentId && s.masteryLevel < threshold)
          .toList();
      states.sort((a, b) => a.masteryLevel.compareTo(b.masteryLevel));
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting at-risk questions', e);
      return Result.dataFailure(DataFailure(
        DataFailureCode.storageGetAll,
        technicalDetail: e.toString(),
      ));
    }
  }
}
