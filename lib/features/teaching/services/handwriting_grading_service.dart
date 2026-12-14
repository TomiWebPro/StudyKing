import 'dart:convert';

import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart'
    as core_eval;
import 'package:studyking/core/utils/logger.dart';

/// Outcome of grading a live handwriting (canvas) submission.
///
/// Mirrors the `needsManualReview` contract from
/// `LlmAnswerEvaluator` / `MasteryRecorder.recordRichAttempt`: unevaluatable
/// input is never silently graded as correct — it is recorded as
/// `isCorrect: false` with `needsManualReview: true` so a teacher can review
/// it later.
class HandwritingGradingOutcome {
  final bool isCorrect;
  final double score;
  final String feedback;
  final String stepFeedback;
  final bool needsManualReview;

  const HandwritingGradingOutcome({
    required this.isCorrect,
    required this.score,
    required this.feedback,
    required this.stepFeedback,
    this.needsManualReview = false,
  });
}

/// Grades canvas strokes rendered to an image as inline lesson input.
///
/// The canvas widget (`CanvasDrawingWidget`) renders strokes to PNG bytes;
/// the lesson flow passes the base64 image through the tutor `processImage`
/// path for interpretation. This service adds the grading half: step-level
/// feedback plus a score that the lesson can record via `MasteryRecorder`.
///
/// All public methods return [Result] and never throw. Every unevaluatable
/// path (empty strokes, render failure, evaluator unavailable, low
/// confidence) returns a `needsManualReview: true` outcome with
/// `isCorrect: false` — never a passing grade.
class HandwritingGradingService {
  static final Logger _logger =
      const Logger('HandwritingGradingService');

  /// Score at or above which a handwriting answer counts as correct.
  ///
  /// Mirrors `ConversationManager` mastery threshold (0.7) and
  /// `EvaluatedExercise.isCorrect` so per-exercise attempts agree with the
  /// session's `questionsCorrect` total.
  static const double masteryThreshold = 0.7;

  final core_eval.LlmAnswerEvaluator? _evaluator;

  HandwritingGradingService({core_eval.LlmAnswerEvaluator? evaluator})
      : _evaluator = evaluator;

  /// Grades a base64-encoded canvas image for the current exercise step.
  ///
  /// [base64Image] is the PNG produced by the canvas save path (raw base64,
  /// with or without a `data:...;base64,` prefix). [questionText] is the
  /// exercise the student is solving; [expectedAnswer] optionally builds a
  /// markscheme so the vision grader can compare against the correct steps.
  Future<Result<HandwritingGradingOutcome>> gradeCanvasSubmission({
    required String base64Image,
    String? questionText,
    String? expectedAnswer,
  }) async {
    final normalized = _stripDataUrlPrefix(base64Image.trim());
    if (normalized.isEmpty) {
      return Result.success(
        _manualReview(
          questionText: questionText,
          reason: 'No drawing detected. Please draw your solution on canvas.',
        ),
      );
    }

    final bytes = _tryDecodeBase64(normalized);
    if (bytes == null || bytes.isEmpty) {
      _logger.w('Handwriting image could not be decoded; flagging manual review');
      return Result.success(
        _manualReview(
          questionText: questionText,
          reason: 'Handwriting could not be read; flagged for manual review.',
        ),
      );
    }
    if (!_looksLikeDrawing(bytes)) {
      _logger.w('Handwriting payload has no drawable content; flagging manual review');
      return Result.success(
        _manualReview(
          questionText: questionText,
          reason: 'No drawing detected. Please draw your solution on canvas.',
        ),
      );
    }

    final evaluator = _evaluator;
    if (evaluator == null) {
      _logger.w('No handwriting evaluator configured; flagging manual review');
      return Result.success(
        _manualReview(
          questionText: questionText,
          reason:
              'No automated evaluation available; flagged for manual review.',
        ),
      );
    }

    try {
      final markscheme = _markschemeFor(expectedAnswer);
      final evalResult = await evaluator.evaluateGraphDrawing(
        normalized,
        markscheme,
      );
      if (evalResult.isFailure) {
        _logger.w(
          'Handwriting evaluation failed; flagging manual review',
          evalResult.error,
        );
        return Result.success(
          _manualReview(questionText: questionText, reason: null),
        );
      }
      final evaluation = evalResult.data!;
      return Result.success(
        _fromEvaluation(evaluation, questionText: questionText),
      );
    } catch (e) {
      _logger.w('Unexpected error during handwriting grading', e);
      return Result.failure(e.toString());
    }
  }

  HandwritingGradingOutcome _fromEvaluation(
    core_eval.EvaluationResult evaluation, {
    String? questionText,
  }) {
    if (evaluation.needsManualReview) {
      return HandwritingGradingOutcome(
        isCorrect: false,
        score: 0.0,
        feedback: evaluation.feedback.isNotEmpty
            ? evaluation.feedback
            : 'Handwriting needs manual review.',
        stepFeedback: _stepFeedbackFor(
          score: 0.0,
          feedback: evaluation.feedback,
          questionText: questionText,
          needsManualReview: true,
        ),
        needsManualReview: true,
      );
    }
    final score = evaluation.score.clamp(0.0, 1.0).toDouble();
    final isCorrect = evaluation.isCorrect && score >= masteryThreshold;
    return HandwritingGradingOutcome(
      isCorrect: isCorrect,
      score: score,
      feedback: evaluation.feedback,
      stepFeedback: _stepFeedbackFor(
        score: score,
        feedback: evaluation.feedback,
        questionText: questionText,
        needsManualReview: false,
      ),
      needsManualReview: false,
    );
  }

  HandwritingGradingOutcome _manualReview({
    String? questionText,
    String? reason,
  }) {
    const fallback =
        'Handwriting could not be evaluated; flagged for manual review.';
    final feedback = (reason != null && reason.isNotEmpty)
        ? reason
        : fallback;
    return HandwritingGradingOutcome(
      isCorrect: false,
      score: 0.0,
      feedback: feedback,
      stepFeedback: _stepFeedbackFor(
        score: 0.0,
        feedback: feedback,
        questionText: questionText,
        needsManualReview: true,
      ),
      needsManualReview: true,
    );
  }

  String _stepFeedbackFor({
    required double score,
    required String feedback,
    String? questionText,
    required bool needsManualReview,
  }) {
    final questionPrefix = (questionText != null && questionText.isNotEmpty)
        ? 'For "${questionText.trim()}": '
        : '';
    if (needsManualReview) {
      return '${questionPrefix}I could not read every step, so I did not '
          'mark this correct. $feedback Next: re-check that each step is '
          'legible, then show the step where your working first diverges.';
    }
    if (score >= masteryThreshold) {
      return '${questionPrefix}Steps look solid. $feedback Next: try the '
          'follow-up variation to lock it in.';
    }
    return '${questionPrefix}One or more steps need work. $feedback Next: '
        're-check the first step where your working diverges and fix it '
        'before moving on.';
  }

  Markscheme? _markschemeFor(String? expectedAnswer) {
    final answer = expectedAnswer?.trim() ?? '';
    if (answer.isEmpty) return null;
    return Markscheme(
      questionId: 'live_handwriting',
      correctAnswer: answer,
      explanation: 'Live handwriting exercise step.',
      acceptableAnswers: [answer],
    );
  }

  String _stripDataUrlPrefix(String input) {
    final marker = input.indexOf('base64,');
    if (marker >= 0) {
      return input.substring(marker + 'base64,'.length).trim();
    }
    return input;
  }

  List<int>? _tryDecodeBase64(String normalized) {
    try {
      return base64Decode(normalized);
    } catch (e) {
      _logger.w('Handwriting base64 decode failed', e);
      return null;
    }
  }

  /// Heuristic that the decoded payload carries drawable content.
  ///
  /// PNG/JPEG magic bytes (the canvas render-to-image save path) are
  /// accepted outright. Otherwise the payload must decode to a non-empty
  /// JSON stroke list. Anything else is treated as unevaluatable and routed
  /// to manual review instead of being graded.
  bool _looksLikeDrawing(List<int> bytes) {
    if (_isImageBytes(bytes)) return true;
    try {
      final text = utf8.decode(bytes);
      if (text.trim().isEmpty) return false;
      final data = jsonDecode(text);
      return data is List && data.isNotEmpty;
    } catch (e) {
      _logger.w('Handwriting payload is not image or stroke JSON', e);
      return false;
    }
  }

  bool _isImageBytes(List<int> bytes) {
    if (bytes.length < 4) return false;
    final isPng = bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    return isPng || isJpeg;
  }
}
