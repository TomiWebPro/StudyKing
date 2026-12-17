import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';

/// Aggregate result of analyzing a student's lesson feedback.
class FeedbackAnalysis {
  final String studentId;
  final int feedbackCount;
  final int reportedCount;
  final int negativeCount;
  final double averageRating;
  final List<LessonFeedbackModel> reported;
  final List<LessonFeedbackModel> negative;

  /// True when one of the two feedback reads failed, so the aggregates are
  /// built from partial data instead of a complete snapshot. Callers can
  /// still use the analysis, but must not treat it as authoritative.
  final bool isPartial;

  const FeedbackAnalysis({
    required this.studentId,
    required this.feedbackCount,
    required this.reportedCount,
    required this.negativeCount,
    required this.averageRating,
    required this.reported,
    required this.negative,
    this.isPartial = false,
  });

  /// A non-empty, human/LLM-readable note describing recurring quality issues,
  /// suitable for injecting into the tutor system prompt. Empty when there is
  /// nothing notable to surface.
  String get contextNote => _buildNote(this);

  bool get hasConcerns => reported.isNotEmpty || negative.isNotEmpty;

  static String _buildNote(FeedbackAnalysis analysis) {
    if (!analysis.hasConcerns) return '';
    final buffer = StringBuffer();
    buffer.writeln(
      'Quality feedback: the student has previously flagged some explanations as '
      'unhelpful or incorrect. Provide clearer, step-by-step explanations and '
      'double-check factual accuracy.',
    );
    final concerns = <String>[];
    for (final item in analysis.reported.take(2)) {
      if (item.comment != null && item.comment!.trim().isNotEmpty) {
        concerns.add(item.comment!.trim());
      }
    }
    for (final item in analysis.negative.take(2)) {
      if (item.comment != null && item.comment!.trim().isNotEmpty) {
        concerns.add(item.comment!.trim());
      }
    }
    if (concerns.isNotEmpty) {
      buffer.writeln('Specific concerns reported:');
      for (final concern in concerns.take(3)) {
        buffer.writeln('- $concern');
      }
    }
    return buffer.toString().trim();
  }
}

/// Analyzes lesson feedback trends and derives actionable insights that the
/// tutor can use to improve future explanations for a given student.
class FeedbackAnalyzer {
  static final Logger _logger = const Logger('FeedbackAnalyzer');
  final LessonFeedbackRepository _repository;

  FeedbackAnalyzer(this._repository);

  Future<Result<FeedbackAnalysis>> analyzeStudent(String studentId) async {
    final Result<List<LessonFeedbackModel>> allResult;
    final Result<List<LessonFeedbackModel>> reportedResult;
    try {
      allResult = await _repository.getByStudent(studentId);
      reportedResult = await _repository.getReportedByStudent(studentId);
    } catch (e) {
      _logger.w('Failed to load feedback for $studentId', e);
      return Result.failure(e.toString());
    }

    if (allResult.isFailure) {
      _logger.w('Failed to load feedback for $studentId: ${allResult.error}');
    }
    if (reportedResult.isFailure) {
      _logger.w(
        'Failed to load reported feedback for $studentId: ${reportedResult.error}',
      );
    }
    // A completely failed read pair must not masquerade as "the student has no
    // feedback" - surface it as a failure so the caller can log/skip instead
    // of losing the feedback context silently (#1349).
    if (allResult.isFailure && reportedResult.isFailure) {
      return Result.failure(
        'Failed to load feedback for $studentId: '
        '${allResult.error ?? 'unknown error'}',
      );
    }

    final all = allResult.data ?? const <LessonFeedbackModel>[];
    final reported = reportedResult.data ?? const <LessonFeedbackModel>[];
    final isPartial = allResult.isFailure || reportedResult.isFailure;

    final rated = all.where((f) => f.starRating > 0).toList();
    final averageRating = rated.isEmpty
        ? 0.0
        : rated.map((f) => f.starRating).reduce((a, b) => a + b) / rated.length;

    final negative = all
        .where((f) =>
            f.sentimentEnum == FeedbackSentiment.negative ||
            (f.starRating > 0 && f.starRating <= 2))
        .toList();

    return Result.success(FeedbackAnalysis(
      studentId: studentId,
      feedbackCount: all.length,
      reportedCount: reported.length,
      negativeCount: negative.length,
      averageRating: averageRating,
      reported: reported,
      negative: negative,
      isPartial: isPartial,
    ));
  }

  /// Convenience helper returning just the tutor-context note (empty string when
  /// there are no notable concerns). Propagates a failure Result when the
  /// feedback reads fail, so the caller can log instead of silently losing the
  /// feedback context.
  Future<Result<String>> buildTutorContextNote(String studentId) async {
    final result = await analyzeStudent(studentId);
    return result.map((analysis) => analysis.contextNote);
  }
}
