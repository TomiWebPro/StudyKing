import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/questions/presentation/question_draft_validator.dart';

void main() {
  group('QuestionDraftValidator.validate', () {
    test('accepts a complete choice draft', () {
      final validation = QuestionDraftValidator.validate(
        text: 'What is 2 + 2?',
        type: QuestionType.singleChoice,
        options: ['3', '4'],
        answerKey: '',
      );

      expect(validation.isValid, isTrue);
      expect(validation.invalidFields, isEmpty);
    });

    test('flags an empty or whitespace-only stem', () {
      final validation = QuestionDraftValidator.validate(
        text: '   ',
        type: QuestionType.typedAnswer,
        options: const [],
        answerKey: 'answer',
      );

      expect(validation.textMissing, isTrue);
      expect(validation.isValid, isFalse);
      expect(validation.invalidFields, {QuestionDraftField.text});
    });

    test('flags every blank choice option by index', () {
      final validation = QuestionDraftValidator.validate(
        text: 'q',
        type: QuestionType.multiChoice,
        options: ['a', ' ', 'b', ''],
        answerKey: 'a',
      );

      expect(validation.blankOptionIndices, {1, 3});
      expect(validation.isValid, isFalse);
      expect(validation.invalidFields, {QuestionDraftField.options});
    });

    test('does not apply option rules to non-choice types', () {
      final validation = QuestionDraftValidator.validate(
        text: 'q',
        type: QuestionType.typedAnswer,
        options: [''],
        answerKey: 'answer',
      );

      expect(validation.blankOptionIndices, isEmpty);
      expect(validation.isValid, isTrue);
    });

    test('flags a missing answer key for non-choice types', () {
      final validation = QuestionDraftValidator.validate(
        text: 'q',
        type: QuestionType.mathExpression,
        options: const [],
        answerKey: '  ',
      );

      expect(validation.answerKeyMissing, isTrue);
      expect(validation.invalidFields, {QuestionDraftField.answerKey});
    });

    test('does not require an answer key for choice types', () {
      final validation = QuestionDraftValidator.validate(
        text: 'q',
        type: QuestionType.singleChoice,
        options: ['a'],
        answerKey: '',
      );

      expect(validation.answerKeyMissing, isFalse);
      expect(validation.isValid, isTrue);
    });

    test('reports several invalid fields at once', () {
      final validation = QuestionDraftValidator.validate(
        text: '',
        type: QuestionType.typedAnswer,
        options: const [],
        answerKey: '',
      );

      expect(validation.invalidFields, {
        QuestionDraftField.text,
        QuestionDraftField.answerKey,
      });
    });
  });
}
