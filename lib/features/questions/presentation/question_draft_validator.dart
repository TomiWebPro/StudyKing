import 'package:studyking/core/data/enums.dart';

/// Fields of a question draft that can carry a validation error.
enum QuestionDraftField { text, options, answerKey }

/// Field-keyed validation errors for one question draft.
///
/// Both the create and the edit dialog run the same rules through
/// [QuestionDraftValidator], so a draft accepted in one dialog is accepted in
/// the other and their error rendering cannot drift apart.
class QuestionDraftValidation {
  /// True when the question stem is empty or whitespace only.
  final bool textMissing;

  /// Indices of choice-option fields that are empty or whitespace only.
  final Set<int> blankOptionIndices;

  /// True when a non-choice draft has no answer key.
  final bool answerKeyMissing;

  const QuestionDraftValidation({
    this.textMissing = false,
    this.blankOptionIndices = const <int>{},
    this.answerKeyMissing = false,
  });

  bool get isValid =>
      !textMissing && blankOptionIndices.isEmpty && !answerKeyMissing;

  Set<QuestionDraftField> get invalidFields => {
    if (textMissing) QuestionDraftField.text,
    if (blankOptionIndices.isNotEmpty) QuestionDraftField.options,
    if (answerKeyMissing) QuestionDraftField.answerKey,
  };
}

/// Shared validator for the create and edit question dialogs (#2890).
///
/// It owns the draft invariants instead of each save path hand-writing its
/// own `if (…isEmpty) return;` branches: an empty stem, a blank choice option
/// and a missing answer key are reported per field so the dialogs can show
/// inline errors instead of silently doing nothing.
class QuestionDraftValidator {
  const QuestionDraftValidator._();

  static QuestionDraftValidation validate({
    required String text,
    required QuestionType type,
    required List<String> options,
    required String answerKey,
  }) {
    final isChoice =
        type == QuestionType.singleChoice || type == QuestionType.multiChoice;
    return QuestionDraftValidation(
      textMissing: text.trim().isEmpty,
      blankOptionIndices: isChoice
          ? {
              for (var i = 0; i < options.length; i++)
                if (options[i].trim().isEmpty) i,
            }
          : const <int>{},
      answerKeyMissing: !isChoice && answerKey.trim().isEmpty,
    );
  }
}
