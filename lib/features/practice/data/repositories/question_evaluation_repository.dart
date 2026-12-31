import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

class QuestionEvaluationRepository extends Repository<QuestionEvaluation> {
  QuestionEvaluationRepository() : super(boxName: HiveBoxNames.questionEvaluations);
  static final Logger _logger = const Logger('QuestionEvaluationRepository');

  Future<Result<void>> init() async {
    final result = await openBox(HiveBoxNames.questionEvaluations);
    if (result.isFailure) {
      _logger.w('Failed to initialize question evaluations box', result.error);
    }
    return result;
  }

  Future<Result<QuestionEvaluation>> getEvaluation(String questionId) async {
    try {
      final evaluation = box.get(questionId);
      if (evaluation != null) {
        return Result.success(evaluation);
      }
      return Result.failure('not_found');
    } catch (e) {
      _logger.w('Error getting evaluation', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> saveEvaluation(QuestionEvaluation evaluation) async {
    try {
      await box.put(evaluation.questionId, evaluation);
      return Result.success(null);
    } catch (e) {
      _logger.w('Error saving evaluation', e);
      return Result.failure(e.toString());
    }
  }

  /// Removes the evaluation for [questionId] and returns it, so a deletion
  /// can be undone (#4239).
  Future<Result<QuestionEvaluation?>> deleteByQuestionId(
      String questionId) async {
    try {
      final opened = await ensureOpen();
      if (opened.isFailure) return Result.failure(opened.error);
      final existing = box.get(questionId);
      await box.delete(questionId);
      return Result.success(existing);
    } catch (e) {
      _logger.w('Error deleting evaluation', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> migrateFromLegacy({
    required String questionId,
    String? markscheme,
    String? correctAnswer,
    String? explanation,
  }) async {
    try {
      final existing = box.get(questionId);
      // A real evaluation wins; an empty placeholder may still be upgraded
      // by a later migration that carries the actual markscheme.
      if (existing != null && existing.correctAnswer.normalized.isNotEmpty) {
        return Result.success(null);
      }

      // Legacy MCQ `options` are the choices, not correct answers, so they
      // are never migrated as acceptable answers. Without any answer data
      // there is nothing worth persisting.
      final hasLegacyData = (markscheme?.normalized.isNotEmpty ?? false) ||
          (correctAnswer?.normalized.isNotEmpty ?? false) ||
          (explanation?.normalized.isNotEmpty ?? false);
      if (!hasLegacyData) {
        return Result.success(null);
      }

      final evaluation = QuestionEvaluation.fromLegacy(
        questionId: questionId,
        markscheme: markscheme,
        correctAnswer: correctAnswer,
        explanation: explanation,
      );
      await box.put(questionId, evaluation);
      return Result.success(null);
    } catch (e) {
      _logger.w('Error migrating legacy evaluation', e);
      return Result.failure(e.toString());
    }
  }
}
