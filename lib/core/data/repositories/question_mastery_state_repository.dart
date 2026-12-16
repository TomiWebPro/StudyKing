import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class QuestionMasteryStateRepository extends Repository<QuestionMasteryState> {
  QuestionMasteryStateRepository() : super(boxName: HiveBoxNames.questionMasteryStates);
  static final Logger _logger = const Logger('QuestionMasteryStateRepository');

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.questionMasteryStates);
    }, context: 'QuestionMasteryStateRepository.init');
  }

  Future<Result<QuestionMasteryState>> getQuestionMasteryState(
    String studentId,
    String questionId,
  ) async {
    try {
      final key = '${studentId}_$questionId';
      final stateResult = await get(key);
      if (stateResult.isFailure) {
        return Result.failure(stateResult.error);
      }
      final state = stateResult.data;
      if (state != null) {
        return Result.success(state);
      }
      // Read-only: a getter must never persist. `QuestionMasteryState.initial`
      // has `nextReview == now`, so a saved initial row would immediately count
      // as due, and the put could clobber a concurrent update. Callers persist
      // through updateQuestionMasteryState instead.
      return Result.success(QuestionMasteryState.initial(
          studentId: studentId, questionId: questionId, now: DateTime.now()));
    } catch (e) {
      _logger.w('Error getting question mastery state', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> updateQuestionMasteryState(
      QuestionMasteryState state) async {
    final key = '${state.studentId}_${state.questionId}';
    // Same write path as MasteryStateRepository.updateMasteryState so both
    // repositories surface box failures as Result failures identically.
    final result = await save(key, state);
    if (result.isFailure) {
      _logger.w('Error updating question mastery state', result.error);
    }
    return result;
  }

  Future<Result<List<QuestionMasteryState>>> getAllForStudent(
      String studentId) async {
    try {
      final states = filterBy((s) => s.studentId, studentId);
      return Result.success(states);
    } catch (e) {
      _logger.w('Error getting all question mastery states for student', e);
      return Result.failure(e.toString());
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
      return Result.failure(e.toString());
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
      return Result.failure(e.toString());
    }
  }
}
