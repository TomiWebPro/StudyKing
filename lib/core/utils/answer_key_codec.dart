import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Verdict for one selectable option of a single-answer question.
enum AnswerOptionVerdict { correct, incorrect, neutral }

/// Structured grading outcome for one single-answer submission.
///
/// Produced by [AnswerKeyCodec] and rendered as-is by the presentation layer:
/// the UI looks options up in [optionVerdicts] instead of re-deriving
/// acceptance from a single `correctAnswer` string.
class AnswerKeyOutcome {
  /// Canonical answer key: the correct answer followed by every acceptable
  /// alternative, de-duplicated in normalized form, original spelling kept.
  final List<String> acceptedAnswers;

  /// The [acceptedAnswers] entry the submission matched, or null when the
  /// submission was not accepted.
  final String? matchedAcceptedAnswer;

  /// The answer that was graded.
  final String? submittedAnswer;

  /// Whether [submittedAnswer] is accepted by the answer key.
  final bool isCorrect;

  /// Verdict per exact option string (options absent here are neutral).
  final Map<String, AnswerOptionVerdict> optionVerdicts;

  const AnswerKeyOutcome({
    required this.acceptedAnswers,
    required this.matchedAcceptedAnswer,
    required this.submittedAnswer,
    required this.isCorrect,
    required this.optionVerdicts,
  });

  bool get hasAcceptedAnswers => acceptedAnswers.isNotEmpty;

  AnswerOptionVerdict verdictFor(String option) =>
      optionVerdicts[option] ?? AnswerOptionVerdict.neutral;
}

/// Single source of truth for "is this answer accepted?".
///
/// Both the validation layer and the presentation layer use this codec, so a
/// displayed verdict can never contradict the graded one. Matching is exact
/// after [StringExtension.normalized] (trim + lower case); no fuzzy or
/// substring acceptance.
class AnswerKeyCodec {
  const AnswerKeyCodec._();

  /// Canonical answer key of [markscheme]: correct answer first, then the
  /// acceptable alternatives, empty entries skipped and duplicates removed
  /// by normalized form.
  static List<String> canonicalKey(Markscheme? markscheme) {
    if (markscheme == null) return const [];
    final key = <String>[];
    final seen = <String>{};
    for (final candidate in <String>[
      markscheme.correctAnswer,
      ...markscheme.acceptableAnswers,
    ]) {
      final normalized = candidate.normalized;
      if (normalized.isEmpty || !seen.add(normalized)) continue;
      key.add(candidate);
    }
    return key;
  }

  /// Whether [answer] is accepted by [markscheme]'s canonical answer key.
  static bool isAccepted(String? answer, Markscheme? markscheme) =>
      matchedAcceptedAnswer(answer, markscheme) != null;

  /// The canonical key entry [answer] matches, or null.
  static String? matchedAcceptedAnswer(
    String? answer,
    Markscheme? markscheme,
  ) =>
      _firstMatch(answer, canonicalKey(markscheme));

  /// Grades a single-answer (one-of-N) submission against [markscheme].
  ///
  /// [options] are the selectable option strings; each gets a verdict so the
  /// widget can render by identity lookup only.
  static AnswerKeyOutcome gradeSingleAnswer({
    required Markscheme? markscheme,
    required String? submittedAnswer,
    List<String> options = const [],
  }) {
    final acceptedAnswers = canonicalKey(markscheme);
    final matched = _firstMatch(submittedAnswer, acceptedAnswers);
    final isCorrect = matched != null;
    final optionVerdicts = <String, AnswerOptionVerdict>{};
    for (final option in options) {
      if (_firstMatch(option, acceptedAnswers) != null) {
        optionVerdicts[option] = AnswerOptionVerdict.correct;
      } else if (!isCorrect &&
          acceptedAnswers.isNotEmpty &&
          option == submittedAnswer) {
        optionVerdicts[option] = AnswerOptionVerdict.incorrect;
      } else {
        optionVerdicts[option] = AnswerOptionVerdict.neutral;
      }
    }
    return AnswerKeyOutcome(
      acceptedAnswers: acceptedAnswers,
      matchedAcceptedAnswer: matched,
      submittedAnswer: submittedAnswer,
      isCorrect: isCorrect,
      optionVerdicts: optionVerdicts,
    );
  }

  static String? _firstMatch(String? answer, List<String> acceptedAnswers) {
    if (answer == null || answer.normalized.isEmpty) return null;
    for (final accepted in acceptedAnswers) {
      if (AnswerComparator.areEquivalent(answer, accepted)) return accepted;
    }
    return null;
  }
}
