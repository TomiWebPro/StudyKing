import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/services/question_validator.dart';

Question _question({
  String text = 'What is 2 + 2?',
  QuestionType type = QuestionType.singleChoice,
  List<String> options = const ['3', '4'],
  String correctAnswer = '4',
  String? explanation = 'Two plus two is four.',
}) {
  return Question(
    id: 'q1',
    text: text,
    type: type,
    subjectId: 'sub-1',
    topicId: 'topic-1',
    options: options,
    markscheme: Markscheme(
      questionId: 'q1',
      correctAnswer: correctAnswer,
      explanation: explanation,
    ),
    explanation: explanation,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  group('QuestionValidator (#2746 shared validator)', () {
    const validator = QuestionValidator();

    group('validateData (generation-time rules)', () {
      test('rejects malformed generated options without throwing', () {
        for (final options in [
          [1, 2],
          ['1', '2', null],
          '1,2',
        ]) {
          expect(
            validator.validateData({
              'text': 't',
              'type': 'singleChoice',
              'options': options,
              'correctAnswer': '1',
              'explanation': 'e',
            }),
            contains('invalid options'),
          );
        }
        expect(
          validator.validateData({'correctAnswer': 1}),
          contains('invalid correctAnswer'),
        );
      });

      test('valid single-choice data passes', () {
        expect(
          validator.validateData({
            'text': 'What is 2 + 2?',
            'type': 'singleChoice',
            'correctAnswer': '4',
            'options': ['3', '4'],
            'explanation': 'Because.',
          }),
          isEmpty,
        );
      });

      test('empty key is flagged', () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 'singleChoice',
          'correctAnswer': '',
          'options': ['3', '4'],
          'explanation': 'Because.',
        });
        expect(reasons, contains('empty correct answer'));
      });

      test('key outside options is flagged', () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 'singleChoice',
          'correctAnswer': '5',
          'options': ['3', '4'],
          'explanation': 'Because.',
        });
        expect(reasons, contains('correct answer not in options'));
      });

      test('key differing only by case/space matches an option', () {
        final reasons = validator.validateData({
          'text': 'Which organelle makes ATP?',
          'type': 'singleChoice',
          'correctAnswer': ' mitochondria ',
          'options': ['Mitochondria', 'Nucleus'],
          'explanation': 'Because.',
        });
        expect(reasons, isNot(contains('correct answer not in options')));
      });

      test('extra validator rejection is flagged', () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 'typedAnswer',
          'correctAnswer': '4',
          'explanation': 'Because.',
        }, extraValidator: (_) => false);
        expect(reasons, contains('rejected by extra validator'));
      });

      // #2156: mistyped LLM fields must be rejected by the rules, never
      // thrown out of a cast (which used to discard the whole batch).
      test('options delivered as a string are rejected, not thrown', () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 'singleChoice',
          'correctAnswer': '4',
          'options': 'A,B',
          'explanation': 'Because.',
        });
        expect(reasons, contains('fewer than 2 options'));
      });

      test('options containing non-strings are rejected, not thrown', () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 'singleChoice',
          'correctAnswer': '4',
          'options': [1, 2],
          'explanation': 'Because.',
        });
        expect(reasons, contains('fewer than 2 options'));
      });

      test('a numeric explanation is rejected, not thrown', () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 'singleChoice',
          'correctAnswer': '4',
          'options': ['3', '4'],
          'explanation': 42,
        });
        expect(reasons, contains('empty explanation'));
      });

      test('acceptable answers containing non-strings are rejected, not thrown',
          () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 'typedAnswer',
          'correctAnswer': '',
          'acceptableAnswers': ['ok', 42],
          'explanation': 'Because.',
        });
        // A list element that is not a String is not a usable answer; the
        // remaining strings are kept, so 'ok' still satisfies the key rule.
        expect(reasons, isEmpty);
      });

      test('a numeric type falls back to the default type, not a throw', () {
        final reasons = validator.validateData({
          'text': 'What is 2 + 2?',
          'type': 7,
          'correctAnswer': '4',
          'options': ['3', '4'],
          'explanation': 'Because.',
        });
        expect(reasons, isEmpty);
      });
    });

    group('validateQuestion (persisted-question rules)', () {
      test('valid persisted question passes and stays pending, never approved',
          () {
        final reasons = validator.validateQuestion(_question());
        expect(reasons, isEmpty);
        // #3309: structural validity says nothing about the answer key.
        expect(
          validator.statusForReasons(reasons),
          ValidationStatus.pending,
        );
      });

      test('empty key on a persisted question maps to needsReview', () {
        final reasons =
            validator.validateQuestion(_question(correctAnswer: ''));
        expect(reasons, contains('empty correct answer'));
        expect(
          validator.statusForReasons(reasons),
          ValidationStatus.needsReview,
        );
      });

      test('key not in options maps to needsReview', () {
        final reasons =
            validator.validateQuestion(_question(correctAnswer: '5'));
        expect(reasons, contains('correct answer not in options'));
      });

      test('key differing only by case/space is not dangling', () {
        final reasons = validator.validateQuestion(
          _question(
            options: const ['Mitochondria', 'Nucleus'],
            correctAnswer: ' mitochondria ',
          ),
        );
        expect(reasons, isNot(contains('correct answer not in options')));
      });

      test('multi-choice comma key resolving every option passes', () {
        final reasons = validator.validateQuestion(_question(
          type: QuestionType.multiChoice,
          options: const ['Alpha', 'Beta', 'Gamma'],
          correctAnswer: 'Alpha,Gamma',
        ));
        expect(reasons, isEmpty);
      });

      test('multi-choice key with a label outside options is flagged', () {
        final reasons = validator.validateQuestion(_question(
          type: QuestionType.multiChoice,
          options: const ['Alpha', 'Beta'],
          correctAnswer: 'Alpha,Delta',
        ));
        expect(reasons, contains('correct answer not in options'));
      });

      test('duplicate normalized text is flagged against the seen set', () {
        final seen = <String>{'what is 2 + 2?'};
        final reasons = validator.validateQuestion(
          _question(text: '  WHAT IS 2 + 2?  '),
          seenNormalizedTexts: seen,
        );
        expect(reasons, contains('duplicate text'));
      });

      test('whitespace-only text is flagged', () {
        final reasons = validator.validateQuestion(_question(text: '   '));
        expect(reasons, contains('empty text'));
      });

      test('typed answer with acceptable answers passes', () {
        final q = _question(
          type: QuestionType.typedAnswer,
          options: const [],
          correctAnswer: '',
        );
        // acceptableAnswers empty too -> flagged; key present -> passes.
        expect(
          validator.validateQuestion(q),
          contains('empty correct answer'),
        );
        final withKey = _question(
          type: QuestionType.typedAnswer,
          options: const [],
          correctAnswer: '4',
        );
        expect(validator.validateQuestion(withKey), isEmpty);
      });
    });
  });
}
