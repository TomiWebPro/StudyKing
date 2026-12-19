import 'dart:convert';

import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import '../data/models/question_model.dart';

class ValidationResult {
  final bool isCorrect;
  final String explanation;
  final double? score;
  final String? feedback;

  /// True when the deterministic validator cannot grade this answer
  /// type and the verdict must come from the LLM evaluator (or a human)
  /// instead. Such results are never correct by default.
  final bool needsManualReview;

  ValidationResult({
    required this.isCorrect,
    required this.explanation,
    this.score,
    this.feedback,
    this.needsManualReview = false,
  });
}

class AnswerValidationService {
  static final Logger _logger = const Logger('AnswerValidationService');
  final Map<String, QuestionAnswerValidator> _cache = {};
  final Map<String, String> _cacheSignatures = {};

  String _signatureFor(Markscheme markscheme) {
    return '${markscheme.correctAnswer}::${markscheme.acceptableAnswers.join('|')}::${markscheme.explanation}';
  }

  final ValidationMessages _messages;
  final LlmAnswerEvaluator? _evaluator;

  AnswerValidationService({
    required ValidationMessages messages,
    LlmAnswerEvaluator? evaluator,
  })  : _messages = messages,
        _evaluator = evaluator;

  QuestionAnswerValidator _getValidator(String questionId, Markscheme markscheme) {
    final signature = _signatureFor(markscheme);
    final cachedSignature = _cacheSignatures[questionId];

    if (cachedSignature == signature && _cache.containsKey(questionId)) {
      return _cache[questionId]!;
    }

    final validator = QuestionAnswerValidator(markscheme, messages: _messages);
    _cache[questionId] = validator;
    _cacheSignatures[questionId] = signature;
    return validator;
  }

  ValidationResult validateAnswer(String answer, QuestionType questionType, String questionId, Markscheme markscheme) {
    final validator = _getValidator(questionId, markscheme);
    return validator.validate(answer, questionType);
  }

  ValidationResult validateWithMarkscheme(String answer, QuestionType questionType, Markscheme? markscheme, {ValidationMessages? messages}) {
    return QuestionAnswerValidator.validateStatic(answer, questionType, markscheme, messages: messages ?? _messages);
  }

  ValidationResult validateAnswerForQuestion(Question question, String answer, {String? noMarkschemeMessage}) {
    final markscheme = question.markscheme;
    if (markscheme == null) {
      return ValidationResult(
        isCorrect: false,
        explanation: noMarkschemeMessage ?? _messages.markschemeUnavailable,
      );
    }
    final validator = _getValidator(question.id, markscheme);
    return validator.validate(answer, question.type);
  }

  /// Evaluates a "rich" answer (graph drawing, file upload, audio recording)
  /// using the injected [LlmAnswerEvaluator]. Rich types cannot be graded by the
  /// deterministic [validateStatic] stubs, so when no evaluator is configured the
  /// answer is flagged for manual review rather than silently marked correct.
  ///
  /// Returns a [Result] wrapping an [EvaluationResult].
  Future<Result<EvaluationResult>> evaluateRichAnswer(Question question, String answer) async {
    final type = question.type;
    if (!_isRichType(type)) {
      return Result.failure('Question type ${type.name} is not a rich evaluation type');
    }
    if (_evaluator == null) {
      _logger.w('No LLM evaluator configured; rich answer flagged for manual review');
      return Result.success(EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: _messages.specialHandlingRequired,
        needsManualReview: true,
      ));
    }
    Result<EvaluationResult> evalResult;
    switch (type) {
      case QuestionType.graphDrawing:
        evalResult = await _evaluator.evaluateGraphDrawing(answer, question.markscheme);
      case QuestionType.fileUpload:
        evalResult = await _evaluator.evaluateFileUpload(answer, question.markscheme);
      case QuestionType.audioRecording:
        evalResult = await _evaluator.evaluateAudioRecording(answer, question.markscheme);
      default:
        return Result.failure('Unsupported rich type: ${type.name}');
    }
    if (evalResult.isFailure) {
      _logger.w('Rich evaluation failed; flagging manual review', evalResult.error);
      return Result.success(EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: _messages.specialHandlingRequired,
        needsManualReview: true,
      ));
    }
    return evalResult;
  }

  bool _isRichType(QuestionType type) =>
      type == QuestionType.graphDrawing ||
      type == QuestionType.fileUpload ||
      type == QuestionType.audioRecording;

  /// Validates an answer that was produced by handwriting recognition or
  /// vision interpretation of a student's drawn/uploaded work. The recognized
  /// text is checked against the markscheme as a typed answer.
  ValidationResult validateRecognizedAnswer(Question question, String answer) {
    final markscheme = question.markscheme;
    if (markscheme == null) {
      return ValidationResult(
        isCorrect: false,
        explanation: _messages.markschemeUnavailable,
      );
    }
    return QuestionAnswerValidator.validateTypedAnswer(answer, markscheme, messages: _messages);
  }

  bool isImageData(String answer) {
    if (answer.isEmpty) return false;
    try {
      final decoded = base64Decode(answer);
      return decoded.isNotEmpty && QuestionAnswerValidator._isImageBytes(decoded);
    } catch (e, st) {
      _logger.w('Failed to validate image answer', e, st);
      return false;
    }
  }

  ValidationResult validateWithEvaluation(QuestionEvaluation evaluation, String userAnswer, {
    String? correctLabel,
    String? incorrectPrefix,
  }) {
    final answer = userAnswer.normalized;
    final correct = evaluation.correctAnswer.normalized;
    final isExactMatch = AnswerComparator.areEquivalent(userAnswer, evaluation.correctAnswer);

    bool isMatch = isExactMatch;
    if (!isMatch) {
      for (final acceptable in evaluation.acceptableAnswers) {
        if (AnswerComparator.areEquivalent(userAnswer, acceptable)) {
          isMatch = true;
          break;
        }
      }
    }

    if (!isMatch && evaluation.evaluationType == EvaluationType.fuzzyMatch) {
      isMatch = _isSimilar(answer, correct);
    }

    // partialMatch: correct only when every word of the correct answer is
    // present; otherwise award proportional partial credit (tracked in
    // partialScore so score and isCorrect never contradict each other).
    double? partialScore;
    if (!isMatch && evaluation.evaluationType == EvaluationType.partialMatch) {
      final overlap = _correctWordOverlapRatio(answer, correct);
      if (overlap >= 1.0) {
        isMatch = true;
      } else if (overlap > 0) {
        partialScore = overlap * (evaluation.maxPoints ?? 1.0);
      }
    }

    // Step scoring applies ONLY to stepBased evaluations. For any other
    // type, steps (if present) must not override the match-based score or
    // feedback — an exact/acceptable match keeps its full score even when
    // the answer contains none of the step keywords.
    final steps = evaluation.steps;
    final isStepBased = evaluation.evaluationType == EvaluationType.stepBased &&
        steps != null &&
        steps.isNotEmpty;

    double score;
    String feedback;

    if (isStepBased) {
      score = _calculateStepScore(steps, userAnswer, maxPoints: evaluation.maxPoints);
      feedback = _generateStepFeedback(steps, userAnswer);
      // For stepBased the steps are the correctness criteria: isCorrect
      // requires every step, so isCorrect=true always implies the full
      // step score (never true with score 0.0).
      final answerLower = userAnswer.normalized;
      isMatch = steps.every((step) => answerLower.contains(step.requiredAnswer.normalized));
    } else if (isMatch) {
      score = evaluation.maxPoints ?? 1.0;
      feedback = evaluation.explanation ?? (correctLabel ?? _messages.correct);
    } else {
      score = partialScore ?? 0.0;
      final prefix = incorrectPrefix ?? '${_messages.incorrect}.';
      feedback = evaluation.explanation != null
          ? '$prefix ${evaluation.explanation}'
          : '$prefix ${_messages.correctAnswerIs(evaluation.correctAnswer)}';
    }

    return ValidationResult(
      isCorrect: isMatch,
      score: score,
      feedback: feedback,
      explanation: evaluation.explanation ?? '',
    );
  }

  /// Sums the points of matched steps. When [maxPoints] is given the
  /// matched/total ratio is scaled to it; otherwise the raw matched-point
  /// sum is the score. Falls back to step-count ratio (scaled to
  /// [maxPoints] ?? 1.0) when all steps carry zero points.
  double _calculateStepScore(List<EvaluationStep> steps, String userAnswer, {double? maxPoints}) {
    if (steps.isEmpty) return maxPoints ?? 1.0;
    final userAnswerLower = userAnswer.normalized;
    var matchedPoints = 0.0;
    var matchedSteps = 0;
    for (final step in steps) {
      if (userAnswerLower.contains(step.requiredAnswer.normalized)) {
        matchedPoints += step.points;
        matchedSteps++;
      }
    }
    final totalPoints = steps.fold(0.0, (sum, step) => sum + step.points);
    if (totalPoints == 0) {
      return (matchedSteps / steps.length) * (maxPoints ?? 1.0);
    }
    if (maxPoints != null) {
      return (matchedPoints / totalPoints) * maxPoints;
    }
    return matchedPoints;
  }

  /// Fraction of the correct answer's words present in the (normalized)
  /// user answer. Used by EvaluationType.partialMatch.
  double _correctWordOverlapRatio(String normalizedAnswer, String normalizedCorrect) {
    final correctWords = normalizedCorrect
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (correctWords.isEmpty) return 0.0;
    final answerWords = normalizedAnswer.split(RegExp(r'\s+')).toSet();
    final matched = correctWords.where(answerWords.contains).length;
    return matched / correctWords.length;
  }

  String _generateStepFeedback(List<EvaluationStep> steps, String userAnswer, {
    String? allStepsFormat,
    String? partialStepsFormat,
    String? noStepsFormat,
  }) {
    final userAnswerLower = userAnswer.normalized;
    final matchedCount = steps.where((s) => userAnswerLower.contains(s.requiredAnswer.normalized)).length;
    final missingSteps = steps.where((s) => !userAnswerLower.contains(s.requiredAnswer.normalized)).map((s) => s.requiredAnswer).join(', ');
    if (matchedCount == steps.length) {
      return allStepsFormat ?? _messages.allStepsFormat(steps.length);
    } else if (matchedCount > 0) {
      return partialStepsFormat ?? _messages.partialStepsFormat(matchedCount, steps.length, missingSteps);
    } else {
      return noStepsFormat ?? _messages.noStepsFormat(steps.map((s) => s.requiredAnswer).join(', '));
    }
  }

  bool _isSimilar(String answer, String correct) {
    final answerWords = answer.split(' ');
    final correctWords = correct.split(' ');
    if (answerWords.length >= correctWords.length * 0.8) {
      final matchingRatio = answerWords.where((word) => correctWords.contains(word)).length / correctWords.length;
      return matchingRatio > 0.7;
    }
    return false;
  }
}

class ValidationMessages {
  final String markschemeUnavailable;
  final String pleaseProvideAnswer;
  final String correct;
  final String incorrect;
  final String answerTooShort;
  final String goodResponseLength;
  final String answerTooShortForCredit;
  final String noDrawingDetected;
  final String invalidDrawingData;
  final String drawingDetected;
  final String allStepsIdentified;
  final String specialHandlingRequired;
  final AppLocalizations? _l10n;

  static const ValidationMessages english = ValidationMessages._english();

  const ValidationMessages._english()
      : markschemeUnavailable = 'No markscheme available',
        pleaseProvideAnswer = 'Please provide an answer',
        correct = 'Correct!',
        incorrect = 'Incorrect.',
        answerTooShort = 'Answer is too short. Please provide more details.',
        goodResponseLength = 'Good response length.',
        answerTooShortForCredit = 'Answer too short for full credit.',
        noDrawingDetected = 'No drawing detected. Please draw something.',
        invalidDrawingData = 'Invalid drawing data. Please redraw.',
        drawingDetected = 'Drawing detected.',
        allStepsIdentified = 'All required steps identified.',
        specialHandlingRequired = 'This question type requires special handling.',
        _l10n = null;

  const ValidationMessages({
    this.markschemeUnavailable = '',
    this.pleaseProvideAnswer = '',
    this.correct = '',
    this.incorrect = '',
    this.answerTooShort = '',
    this.goodResponseLength = '',
    this.answerTooShortForCredit = '',
    this.noDrawingDetected = '',
    this.invalidDrawingData = '',
    this.drawingDetected = '',
    this.allStepsIdentified = '',
    this.specialHandlingRequired = '',
  }) : _l10n = null;

  ValidationMessages._({
    required this.markschemeUnavailable,
    required this.pleaseProvideAnswer,
    required this.correct,
    required this.incorrect,
    required this.answerTooShort,
    required this.goodResponseLength,
    required this.answerTooShortForCredit,
    required this.noDrawingDetected,
    required this.invalidDrawingData,
    required this.drawingDetected,
    required this.allStepsIdentified,
    required this.specialHandlingRequired,
    required AppLocalizations l10n,
  }) : _l10n = l10n;

  factory ValidationMessages.fromLocalizations(AppLocalizations l10n) {
    return ValidationMessages._(
      l10n: l10n,
      markschemeUnavailable: l10n.markschemeUnavailable,
      pleaseProvideAnswer: l10n.addAnswerBeforeSubmitting,
      correct: l10n.correctFeedback,
      incorrect: l10n.incorrectFeedback,
      answerTooShort: l10n.answerTooShort,
      goodResponseLength: l10n.goodResponseLength,
      answerTooShortForCredit: l10n.answerTooShortForCredit,
      noDrawingDetected: l10n.noDrawingDetected,
      invalidDrawingData: l10n.invalidDrawingData,
      drawingDetected: l10n.drawingSubmitted,
      allStepsIdentified: l10n.allStepsIdentified,
      specialHandlingRequired: l10n.specialHandlingRequired,
    );
  }

  String someAnswersIncorrect(String explanation) {
    if (_l10n != null) return _l10n.someAnswersIncorrect;
    return explanation.isNotEmpty ? explanation : 'Some answers are incorrect';
  }

  String correctAnswerIs(String answer) {
    if (_l10n != null) return _l10n.correctAnswerIs(answer);
    return 'The correct answer is: $answer';
  }

  String allStepsFormat(int count) {
    if (_l10n != null) return _l10n.allStepsFormat(count);
    return 'All $count steps identified correctly!';
  }

  String partialStepsFormat(int matched, int total, String missing) {
    if (_l10n != null) return _l10n.partialStepsFormat(matched, total, missing);
    return 'Identified $matched of $total steps. Missing: $missing';
  }

  String noStepsFormat(String steps) {
    if (_l10n != null) return _l10n.noStepsFormat(steps);
    return 'No required steps found in your answer. Key steps to include: $steps';
  }

  String allRequiredStepsMissing() {
    if (_l10n != null) return _l10n.allRequiredStepsMissing;
    return 'Some required steps missing';
  }
}

class QuestionAnswerValidator {
  final Markscheme? _markscheme;
  final ValidationMessages _messages;

  QuestionAnswerValidator(this._markscheme, {required ValidationMessages messages})
      : _messages = messages;

  ValidationResult validate(String answer, QuestionType questionType) {
    return validateStatic(answer, questionType, _markscheme, messages: _messages);
  }

  static ValidationResult validateStatic(String answer, QuestionType questionType, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    switch (questionType) {
      case QuestionType.singleChoice:
      case QuestionType.multiChoice:
        return validateMCQAnswer(answer, questionType, markscheme, messages: msgs);
      case QuestionType.typedAnswer:
        return validateTypedAnswer(answer, markscheme, messages: msgs);
      case QuestionType.mathExpression:
        return validateMathExpression(answer, markscheme, messages: msgs);
      case QuestionType.essay:
        return validateEssayAnswer(answer, markscheme, messages: msgs);
      case QuestionType.canvas:
        return validateCanvasAnswer(answer, markscheme, messages: msgs);
      case QuestionType.stepByStep:
        return validateStepByStep(answer, markscheme, messages: msgs);
      case QuestionType.graphDrawing:
        return validateGraphDrawing(answer, markscheme, messages: msgs);
      case QuestionType.fileUpload:
        return validateFileUpload(answer, markscheme, messages: msgs);
      case QuestionType.audioRecording:
        return validateAudioRecording(answer, markscheme, messages: msgs);
    }
  }

  static ValidationResult validateTypedAnswer(String userAnswer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (markscheme == null) {
      return ValidationResult(
        isCorrect: false,
        explanation: msgs.markschemeUnavailable,
      );
    }
    if (userAnswer.trim().isEmpty) {
      return ValidationResult(
        isCorrect: false,
        explanation: msgs.pleaseProvideAnswer,
      );
    }
    final normalizedUserAnswer = userAnswer.normalized;
    final normalizedCorrectAnswer = markscheme.correctAnswer.normalized;
    if (normalizedUserAnswer == normalizedCorrectAnswer) {
      return ValidationResult(
        isCorrect: true,
        explanation: (markscheme.explanation?.isNotEmpty ?? false) ? markscheme.explanation! : msgs.correct,
      );
    }
    for (final acceptable in markscheme.acceptableAnswers) {
      if (normalizedUserAnswer == acceptable.normalized) {
        return ValidationResult(
          isCorrect: true,
          explanation: (markscheme.explanation?.isNotEmpty ?? false) ? markscheme.explanation! : msgs.correct,
        );
      }
    }
    return ValidationResult(
      isCorrect: false,
      explanation: (markscheme.explanation?.isNotEmpty ?? false) ? markscheme.explanation! : msgs.incorrect,
    );
  }

  static ValidationResult validateMCQAnswer(String userAnswer, QuestionType type, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (markscheme == null) {
      return ValidationResult(isCorrect: false, explanation: msgs.markschemeUnavailable);
    }
    switch (type) {
      case QuestionType.singleChoice:
        final normalizedCorrect = markscheme.correctAnswer.normalized;
        final normalizedUser = userAnswer.normalized;
        final isCorrect = normalizedUser == normalizedCorrect;
        return ValidationResult(
          isCorrect: isCorrect,
          explanation: (markscheme.explanation?.isNotEmpty ?? false)
              ? markscheme.explanation!
              : (isCorrect ? msgs.correct : msgs.incorrect),
        );
      case QuestionType.multiChoice:
        final userAnswers = userAnswer.split(',').map((a) => a.normalized).toList();
        final correctAnswers = markscheme.correctAnswer.split(',').map((a) => a.normalized).toList();
        final isAllCorrect = userAnswers.every((a) => correctAnswers.contains(a)) &&
            correctAnswers.every((a) => userAnswers.contains(a));
        return ValidationResult(
          isCorrect: isAllCorrect,
          explanation: (markscheme.explanation?.isNotEmpty ?? false)
              ? markscheme.explanation!
              : (isAllCorrect ? msgs.correct : msgs.someAnswersIncorrect('')),
        );
      default:
        return validateTypedAnswer(userAnswer, markscheme, messages: msgs);
    }
  }

  static ValidationResult validateMathExpression(String userAnswer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (markscheme == null) {
      return ValidationResult(isCorrect: false, explanation: msgs.markschemeUnavailable);
    }
    final normalizedUser = _normalizeMathExpression(userAnswer);
    final normalizedCorrect = _normalizeMathExpression(markscheme.correctAnswer);
    return ValidationResult(
      isCorrect: normalizedUser == normalizedCorrect,
      explanation: (markscheme.explanation?.isNotEmpty ?? false) ? markscheme.explanation! : msgs.correctAnswerIs(markscheme.correctAnswer),
    );
  }

  static String _normalizeMathExpression(String expr) {
    return expr.replaceAll(' ', '').normalized.replaceAll(r'x', '*');
  }

  /// English function words that carry no answer content (#3336). Essay
  /// grading must never treat an overlap made only of these as a correct
  /// answer: "I do not know the answer" shares "the" with the markscheme
  /// "the capital of France is Paris" but says nothing about it.
  ///
  /// The app ships only this English list (same policy as the mentor search
  /// stopwords): other locales keep the language-independent tokenizer and
  /// simply match content words without filtering rather than growing
  /// per-locale tables that would break the next locale.
  static const Set<String> _essayStopwords = {
    // articles / demonstratives / pronouns
    'the', 'a', 'an', 'this', 'that', 'these', 'those', 'my', 'your', 'our',
    'their', 'his', 'her', 'its', 'me', 'you', 'we', 'they', 'us', 'it', 'i',
    'he', 'she', 'him', 'them', 'who', 'whom', 'whose', 'which', 'what',
    // prepositions / conjunctions
    'of', 'to', 'in', 'on', 'at', 'by', 'for', 'with', 'from', 'into', 'onto',
    'over', 'under', 'about', 'between', 'through', 'during', 'before',
    'after', 'above', 'below', 'up', 'down', 'out', 'off', 'and', 'or', 'but',
    'so', 'if', 'then', 'than', 'because', 'while', 'as',
    // auxiliaries / modals / negation
    'is', 'are', 'was', 'were', 'be', 'been', 'being', 'am', 'do', 'does',
    'did', 'have', 'has', 'had', 'can', 'could', 'would', 'should', 'will',
    'shall', 'may', 'might', 'must', 'not', 'no', 'nor',
    // quantifiers / generic filler
    'all', 'any', 'both', 'each', 'few', 'more', 'most', 'other', 'some',
    'such', 'only', 'own', 'same', 'too', 'very', 'just', 'also', 'there',
    'here', 'when', 'where', 'why', 'how', 'again', 'once', 'further',
    'however', 'therefore', 'thus', 'hence',
  };

  /// Unicode-aware tokenizer: anything that is not a letter or digit
  /// separates terms, so "Paris," and "Paris" are the same word and
  /// accented words stay whole.
  static final RegExp _essayTokenSeparator = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Content words of [text]: normalized, tokenized and stripped of the
  /// English function words above.
  static Set<String> _essayContentWords(String text) {
    return text
        .normalized
        .split(_essayTokenSeparator)
        .where((word) => word.isNotEmpty && !_essayStopwords.contains(word))
        .toSet();
  }

  static ValidationResult validateEssayAnswer(String userAnswer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (userAnswer.trim().isEmpty) {
      return ValidationResult(isCorrect: false, explanation: msgs.pleaseProvideAnswer);
    }
    if (markscheme == null || markscheme.correctAnswer.isEmpty) {
      return ValidationResult(
        isCorrect: false,
        explanation: msgs.specialHandlingRequired,
      );
    }
    // Compare content words only (#3336): an answer that shares just
    // function words with the markscheme ("the", "is", "of") is not an answer.
    final userContentWords = _essayContentWords(userAnswer);
    final expectedContentWords = _essayContentWords(markscheme.correctAnswer);
    if (expectedContentWords.isEmpty) {
      // The markscheme itself has no content words, so nothing can be matched
      // meaningfully: let the LLM evaluator or a human decide instead of
      // auto-correcting on function words.
      return ValidationResult(
        isCorrect: false,
        explanation: msgs.specialHandlingRequired,
        needsManualReview: true,
      );
    }
    final commonContentWords = userContentWords.intersection(expectedContentWords);
    if (commonContentWords.isEmpty) {
      return ValidationResult(
        isCorrect: false,
        explanation: msgs.incorrect,
      );
    }
    return ValidationResult(
      isCorrect: true,
      explanation: (markscheme.explanation?.isNotEmpty ?? false) ? markscheme.explanation! : msgs.correct,
    );
  }

  static ValidationResult validateCanvasDrawing(List<Map<String, dynamic>> canvasData, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (canvasData.isEmpty) {
      return ValidationResult(isCorrect: false, explanation: msgs.noDrawingDetected);
    }
    for (final point in canvasData) {
      if (point.isEmpty) {
        return ValidationResult(isCorrect: false, explanation: msgs.invalidDrawingData);
      }
    }
    return ValidationResult(isCorrect: true, explanation: msgs.drawingDetected);
  }

  static ValidationResult validateStepByStep(String answer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (markscheme == null) {
      return ValidationResult(
        isCorrect: false,
        explanation: msgs.markschemeUnavailable,
      );
    }
    final hasRequiredSteps = markscheme.steps.every((step) {
      return answer.normalized.contains(step.requiredAnswer.normalized);
    });
    return ValidationResult(
      isCorrect: hasRequiredSteps,
      explanation: hasRequiredSteps ? msgs.allStepsIdentified : msgs.allRequiredStepsMissing(),
    );
  }

  static ValidationResult validateGraphDrawing(String answer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (answer.trim().isEmpty) {
      return ValidationResult(isCorrect: false, explanation: msgs.noDrawingDetected);
    }
    try {
      final data = _decodeDrawingPayload(answer);
      if (data == null || data.isEmpty) {
        return ValidationResult(isCorrect: false, explanation: msgs.noDrawingDetected);
      }
      // The synchronous validator can only tell that *something* was
      // drawn; it cannot judge whether the drawing is correct. Never
      // auto-grade a decodable squiggle as correct: the verdict must
      // come from the LLM evaluator (see evaluateRichAnswer), so flag
      // manual review instead.
      return ValidationResult(
        isCorrect: false,
        explanation: msgs.specialHandlingRequired,
        needsManualReview: true,
      );
    } catch (e) {
      AnswerValidationService._logger.w('Error validating graph drawing', e);
      return ValidationResult(isCorrect: false, explanation: msgs.invalidDrawingData);
    }
  }

  static ValidationResult validateCanvasAnswer(String answer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (answer.trim().isEmpty) {
      return ValidationResult(isCorrect: false, explanation: msgs.noDrawingDetected);
    }
    try {
      final data = _decodeDrawingPayload(answer);
      if (data == null || data.isEmpty) {
        return ValidationResult(isCorrect: false, explanation: msgs.noDrawingDetected);
      }
      return validateCanvasDrawing(
        data.cast<Map<String, dynamic>>(),
        markscheme,
        messages: msgs,
      );
    } catch (e) {
      AnswerValidationService._logger.w('Error validating canvas drawing', e);
      return ValidationResult(isCorrect: false, explanation: msgs.invalidDrawingData);
    }
  }

  /// Whether the decoded bytes are a PNG or JPEG image.
  ///
  /// `CanvasDrawingWidget` renders drawings to PNG via `RenderRepaintBoundary`,
  /// so a legitimate canvas/graph-drawing submission is binary image data,
  /// not UTF-8 text. Detecting the magic bytes lets the decoder treat the
  /// submission as a valid (non-empty) drawing instead of letting
  /// `utf8.decode` throw and mis-classify it as "Invalid drawing data".
  static bool _isImageBytes(List<int> bytes) {
    if (bytes.length < 4) return false;
    final isPng = bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47;
    final isJpeg = bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    return isPng || isJpeg;
  }

  /// Decodes a base64-encoded drawing answer into its raw JSON list.
  ///
  /// Returns `null` when the answer is blank, decodes to empty bytes, or is
  /// not a non-empty JSON list. Decode failures (invalid base64, non-UTF-8
  /// bytes, malformed JSON) propagate to the caller, which maps them to
  /// [ValidationMessages.invalidDrawingData].
  ///
  /// PNG/JPEG image bytes (produced by `CanvasDrawingWidget`'s render-to-image
  /// save path) are recognised as a valid drawing submission and returned as a
  /// single non-empty point so callers don't mis-classify a real submission.
  static List<dynamic>? _decodeDrawingPayload(String answer) {
    if (answer.trim().isEmpty) return null;
    final decoded = base64Decode(answer);
    if (decoded.isEmpty) return null;
    if (_isImageBytes(decoded)) {
      return [{'x': 0.0, 'y': 0.0}];
    }
    final jsonStr = utf8.decode(decoded);
    final data = jsonDecode(jsonStr);
    if (data is! List || data.isEmpty) return null;
    return data;
  }

  static ValidationResult validateFileUpload(String answer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (answer.trim().isEmpty) {
      return ValidationResult(isCorrect: false, explanation: msgs.pleaseProvideAnswer);
    }
    // The answer is a file name/path reference, not readable content.
    // Matching the expected answer against the file name would grade
    // the filename instead of the uploaded work, so the synchronous
    // validator never produces a verdict here: the LLM evaluator reads
    // the file (see evaluateRichAnswer), and without it this needs
    // manual review.
    return ValidationResult(
      isCorrect: false,
      explanation: msgs.specialHandlingRequired,
      needsManualReview: true,
    );
  }

  static ValidationResult validateAudioRecording(String answer, Markscheme? markscheme, {required ValidationMessages messages}) {
    final msgs = messages;
    if (answer.trim().isEmpty) {
      return ValidationResult(isCorrect: false, explanation: msgs.pleaseProvideAnswer);
    }
    // The answer is a recording file path, not a transcript. Comparing
    // the path string with the markscheme can never grade the spoken
    // answer, and this synchronous validator has no transcription
    // engine; audio must be transcribed by the LLM evaluator (see
    // evaluateRichAnswer), so flag manual review instead.
    return ValidationResult(
      isCorrect: false,
      explanation: msgs.specialHandlingRequired,
      needsManualReview: true,
    );
  }
}
