import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/untrusted_content.dart';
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

  const FeedbackAnalysis({
    required this.studentId,
    required this.feedbackCount,
    required this.reportedCount,
    required this.negativeCount,
    required this.averageRating,
    required this.reported,
    required this.negative,
  });

  /// A non-empty, human/LLM-readable note describing recurring quality issues,
  /// suitable for injecting into the tutor system prompt. Empty when there is
  /// nothing notable to surface.
  String get contextNote => _buildNote(this);

  /// Longest part of one comment that reaches the prompt (#1891).
  static const int maxCommentChars = 300;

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
      // This note goes into the system prompt, so the student's own words are
      // fenced and capped, with the rule beside them (#1891).
      buffer.writeln('Specific concerns reported:');
      buffer.writeln(
        untrustedContentBlock(
          'student feedback',
          concerns
              .take(3)
              .map((concern) => '- ${cappedLine(concern, maxCommentChars)}')
              .join('\n'),
        ),
      );
      buffer.writeln(untrustedContentDirective);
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

    // A failed read must not masquerade as "the student has no feedback", and a
    // one-sided failure must not be returned as a successful analysis of
    // partial data that no caller can tell apart from a complete one (#1349,
    // architect-marker: failure-as-empty @ bbe34c70). Aggregate only when both
    // reads succeeded; otherwise propagate the failure.
    final failures = <String>[
      if (allResult.isFailure)
        'feedback: ${allResult.error ?? 'unknown error'}',
      if (reportedResult.isFailure)
        'reported feedback: ${reportedResult.error ?? 'unknown error'}',
    ];
    if (failures.isNotEmpty) {
      final message =
          'Failed to load feedback for $studentId: ${failures.join('; ')}';
      _logger.w(message);
      return Result.failure(message);
    }

    // Both reads succeeded above, so their payloads are present.
    final all = allResult.data!;
    final reported = reportedResult.data!;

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
