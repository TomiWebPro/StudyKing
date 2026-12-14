import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/ingestion/services/question_bank_gift_parser.dart';

void main() {
  group('QuestionBankGiftParser.parse round-trip', () {
    test('parses singleChoice, multiChoice, true/false and short answer', () {
      const gift = '::Capitals:: The capital of France is { ~London =Paris ~Berlin # Paris is correct. }\n'
          '\n'
          '::Primes:: Select primes { =2 =3 ~4 =5 # Primes explained. }\n'
          '\n'
          '::Sky:: The sky is blue. {T # True, by daylight.}\n'
          '\n'
          '::Photo:: Photosynthesis converts {=light energy # In chloroplasts.}';

      final result = QuestionBankGiftParser.parse(gift);

      expect(result.isSuccess, isTrue);
      final questions = result.data!;
      expect(questions, hasLength(4));

      final single = questions[0];
      expect(single.title, 'Capitals');
      expect(single.text, 'The capital of France is');
      expect(single.type, QuestionType.singleChoice);
      expect(single.correctAnswer, 'Paris');
      expect(single.options, containsAll(['Paris', 'London', 'Berlin']));
      expect(single.explanation, 'Paris is correct.');

      // Behavioral: multiple = answers become multiChoice with the first as
      // correctAnswer and the rest as acceptableAnswers.
      final multi = questions[1];
      expect(multi.type, QuestionType.multiChoice);
      expect(multi.correctAnswer, '2');
      expect(multi.acceptableAnswers, containsAll(['3', '5']));
      expect(multi.options, containsAll(['2', '3', '4', '5']));

      final tf = questions[2];
      expect(tf.type, QuestionType.singleChoice);
      expect(tf.options, ['True', 'False']);
      expect(tf.correctAnswer, 'True');
      expect(tf.explanation, 'True, by daylight.');

      final short = questions[3];
      expect(short.type, QuestionType.typedAnswer);
      expect(short.correctAnswer, 'light energy');
      expect(short.explanation, 'In chloroplasts.');
    });

    test('parses essay from empty answer block with feedback', () {
      const gift = '::Essay:: Explain Newton\'s first law. { # An object stays at rest unless acted on. }';

      final result = QuestionBankGiftParser.parse(gift);

      expect(result.isSuccess, isTrue);
      final essay = result.data!.single;
      expect(essay.type, QuestionType.essay);
      expect(essay.correctAnswer, isNotEmpty);
      expect(essay.explanation, contains('object stays at rest'));
    });

    test('looksLikeGiftBank detects GIFT and rejects prose', () {
      expect(
        QuestionBankGiftParser.looksLikeGiftBank('::Q1:: Stem { =a ~b # c }'),
        isTrue,
      );
      expect(
        QuestionBankGiftParser.looksLikeGiftBank('Just some lecture notes.'),
        isFalse,
      );
      expect(QuestionBankGiftParser.looksLikeGiftBank(''), isFalse);
    });
  });

  group('QuestionBankGiftParser.parse failure paths', () {
    test('fails on empty input', () {
      final result = QuestionBankGiftParser.parse('   ');
      expect(result.isFailure, isTrue);
    });

    test('fails when the answer block is missing', () {
      final result = QuestionBankGiftParser.parse('::Q:: A stem with no block');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('missing {answer} block'));
    });

    test('fails when the stem is missing', () {
      final result = QuestionBankGiftParser.parse('{ =a ~b # c }');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('missing question stem'));
    });

    test('fails when no correct answer is marked', () {
      final result = QuestionBankGiftParser.parse('::Q:: Stem { ~a ~b # c }');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('no correct'));
    });

    test('fails when feedback is missing', () {
      final result = QuestionBankGiftParser.parse('::Q:: Stem { =a ~b }');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('missing # feedback'));
    });

    test('fails on essay without feedback', () {
      final result = QuestionBankGiftParser.parse('::Q:: Write an essay. {}');
      expect(result.isFailure, isTrue);
    });
  });

  group('QuestionBankGiftParser coverage branches', () {
    test('fails when every block is a comment', () {
      final result =
          QuestionBankGiftParser.parse('// just a comment\n\n// another');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('has no questions'));
    });

    test('fails a true/false question without feedback', () {
      final result =
          QuestionBankGiftParser.parse('::Q:: The sky is blue. {T}');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('true/false question missing # feedback'));
    });

    test('positive-weight distractor becomes an acceptable answer', () {
      const gift =
          '::Cap:: Capital of France? { =Paris ~%50%Lyon ~Berlin # Because. }';
      final result = QuestionBankGiftParser.parse(gift);
      expect(result.isSuccess, isTrue);
      final q = result.data!.single;
      // Behavioral: a positively-weighted partial option is credited as
      // acceptable instead of becoming a plain wrong option.
      expect(q.type, QuestionType.singleChoice);
      expect(q.correctAnswer, 'Paris');
      expect(q.acceptableAnswers, ['Lyon']);
      expect(q.options, containsAll(['Paris', 'Lyon', 'Berlin']));
    });

    test('fails when an answer token has no = or ~ marker', () {
      final result = QuestionBankGiftParser.parse(
        '::Q:: Stem? { banana =a ~b # c }',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('must start with = or ~'));
    });

    test('fails when a choice block ends up with fewer than 2 options', () {
      final result = QuestionBankGiftParser.parse(
        '::Q:: Stem? { ~%50%only # feedback }',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('at least 2 options'));
    });
  });
}
