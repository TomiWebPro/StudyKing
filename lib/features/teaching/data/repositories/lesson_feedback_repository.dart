import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:uuid/uuid.dart';

class LessonFeedbackRepository extends Repository<LessonFeedbackModel> {
  static final Logger _logger = const Logger('LessonFeedbackRepository');
  final Uuid _uuid;

  LessonFeedbackRepository({Uuid? uuid})
      : _uuid = uuid ?? const Uuid(),
        super(boxName: HiveBoxNames.lessonFeedback);

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.lessonFeedback);
    }, context: 'LessonFeedbackRepository.init');
  }

  Future<Result<void>> saveFeedback(LessonFeedbackModel feedback) async {
    try {
      if (!isOpen) {
        _logger.w('lessonFeedback box not open; attempting lazy open');
        final initResult = await init();
        if (initResult.isFailure) {
          _logger.w(
            'Failed to initialize lessonFeedback box',
            initResult.error,
          );
          return Result.failure(
            'Failed to save lesson feedback: ${initResult.error}',
          );
        }
      }
      if (!isOpen) {
        return Result.failure('Lesson feedback box unavailable');
      }
      return await put(feedback.id, feedback);
    } catch (e) {
      _logger.w('Failed to save lesson feedback: $e', e);
      return Result.failure('Failed to save lesson feedback: $e');
    }
  }

  Future<Result<String>> submitFeedback({
    required String studentId,
    required String targetType,
    String? lessonId,
    String? messageId,
    String sentiment = 'none',
    int starRating = 0,
    String? comment,
    bool reportedIncorrect = false,
  }) async {
    // One rating per message: if this message was already rated, return
    // the existing row instead of storing a duplicate (or a contradictory
    // thumbs-up followed by thumbs-down) (#1749).
    if (messageId != null && messageId.isNotEmpty) {
      final existing = await getByMessage(messageId);
      if (existing.isSuccess &&
          existing.data != null &&
          existing.data!.isNotEmpty) {
        _logger.i(
          'Feedback already recorded for message $messageId; ignoring duplicate',
        );
        return Result.success(existing.data!.first.id);
      }
      if (existing.isFailure) {
        _logger.w(
          'Failed to check existing feedback for message $messageId: ${existing.error}',
        );
      }
    }
    final id = _uuid.v4();
    final feedback = LessonFeedbackModel(
      id: id,
      studentId: studentId,
      targetType: targetType,
      lessonId: lessonId,
      messageId: messageId,
      sentiment: sentiment,
      starRating: starRating,
      comment: comment,
      reportedIncorrect: reportedIncorrect,
    );
    final result = await saveFeedback(feedback);
    if (result.isFailure) {
      _logger.w('saveFeedback failed for $studentId: ${result.error}');
      return Result.failure(result.error);
    }
    return Result.success(id);
  }

  Future<Result<List<LessonFeedbackModel>>> getByStudent(
      String studentId) async {
    if (!isOpen) {
      _logger.w('Lesson feedback box unavailable');
      return Result.failure('Lesson feedback box unavailable');
    }
    return Result.capture(() async {
      final all = filterBy((f) => f.studentId, studentId)
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return all;
    }, context: 'getByStudent');
  }

  Future<Result<List<LessonFeedbackModel>>> getByLesson(
      String lessonId) async {
    if (!isOpen) {
      _logger.w('Lesson feedback box unavailable');
      return Result.failure('Lesson feedback box unavailable');
    }
    return Result.capture(() async {
      final all = filterBy((f) => f.lessonId, lessonId)
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return all;
    }, context: 'getByLesson');
  }

  Future<Result<List<LessonFeedbackModel>>> getByMessage(
      String messageId) async {
    if (!isOpen) {
      _logger.w('Lesson feedback box unavailable');
      return Result.failure('Lesson feedback box unavailable');
    }
    return Result.capture(() async {
      final all = filterBy((f) => f.messageId, messageId)
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return all;
    }, context: 'getByMessage');
  }

  /// All reported feedback across every student. Unscoped by design for
  /// an explicit global/admin view only (#2818); user-facing providers
  /// must use [getReportedByStudent] for the active student instead.
  Future<Result<List<LessonFeedbackModel>>> getReported() async {
    if (!isOpen) {
      _logger.w('Lesson feedback box unavailable');
      return Result.failure('Lesson feedback box unavailable');
    }
    return Result.capture(() async {
      final all = box.values
          .where((f) => f.reportedIncorrect)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return all;
    }, context: 'getReported');
  }

  Future<Result<List<LessonFeedbackModel>>> getReportedByStudent(
      String studentId) async {
    if (!isOpen) {
      _logger.w('Lesson feedback box unavailable');
      return Result.failure('Lesson feedback box unavailable');
    }
    return Result.capture(() async {
      final all = box.values
          .where((f) => f.reportedIncorrect && f.studentId == studentId)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return all;
    }, context: 'getReportedByStudent');
  }

  Future<Result<void>> deleteFeedback(String id) async {
    if (!isOpen) return Result.failure('Lesson feedback box unavailable');
    return delete(id);
  }
}
