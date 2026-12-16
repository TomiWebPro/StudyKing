import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/utils/answer_key_codec.dart';

void main() {
  group('AnswerKeyCodec.canonicalKey', () {
    test('returns empty for a null markscheme', () {
      expect(AnswerKeyCodec.canonicalKey(null), isEmpty);
    });

    test('lists the correct answer first, then acceptable alternatives', () {
      final key = AnswerKeyCodec.canonicalKey(Markscheme(
        correctAnswer: 'Paris',
        acceptableAnswers: ['The capital', 'City of Light'],
      ));

      expect(key, ['Paris', 'The capital', 'City of Light']);
    });

    test('deduplicates by normalized form and keeps the first spelling', () {
      final key = AnswerKeyCodec.canonicalKey(Markscheme(
        correctAnswer: 'Paris',
        acceptableAnswers: [' paris ', 'PARIS', 'The capital'],
      ));

      expect(key, ['Paris', 'The capital']);
    });

    test('skips empty entries', () {
      final key = AnswerKeyCodec.canonicalKey(Markscheme(
        correctAnswer: '',
        acceptableAnswers: ['  ', 'The capital'],
      ));

      expect(key, ['The capital']);
    });
  });

  group('AnswerKeyCodec.isAccepted', () {
    final markscheme = Markscheme(
      correctAnswer: 'Paris',
      acceptableAnswers: ['The capital'],
    );

    test('accepts the canonical answer', () {
      expect(AnswerKeyCodec.isAccepted('Paris', markscheme), isTrue);
    });

    test('accepts an acceptable alternative', () {
      expect(AnswerKeyCodec.isAccepted('The capital', markscheme), isTrue);
    });

    test('ignores case and surrounding whitespace', () {
      expect(AnswerKeyCodec.isAccepted('  the CAPITAL ', markscheme), isTrue);
    });

    test('rejects an answer outside the key', () {
      expect(AnswerKeyCodec.isAccepted('London', markscheme), isFalse);
    });

    test('never accepts an empty answer', () {
      expect(AnswerKeyCodec.isAccepted('', markscheme), isFalse);
      expect(AnswerKeyCodec.isAccepted('   ', markscheme), isFalse);
    });

    test('returns false without a markscheme', () {
      expect(AnswerKeyCodec.isAccepted('Paris', null), isFalse);
    });
  });

  group('AnswerKeyCodec.gradeSingleAnswer', () {
    final markscheme = Markscheme(
      correctAnswer: 'Paris',
      acceptableAnswers: ['The capital'],
    );
    const options = ['Paris', 'The capital', 'London'];

    test('reports the matched acceptable answer for an alternative', () {
      final outcome = AnswerKeyCodec.gradeSingleAnswer(
        markscheme: markscheme,
        submittedAnswer: 'The capital',
        options: options,
      );

      expect(outcome.isCorrect, isTrue);
      expect(outcome.matchedAcceptedAnswer, 'The capital');
      expect(outcome.submittedAnswer, 'The capital');
      expect(outcome.acceptedAnswers, ['Paris', 'The capital']);
    });

    test('marks every accepted option correct and the wrong pick incorrect', () {
      final outcome = AnswerKeyCodec.gradeSingleAnswer(
        markscheme: markscheme,
        submittedAnswer: 'London',
        options: options,
      );

      expect(outcome.isCorrect, isFalse);
      expect(outcome.matchedAcceptedAnswer, isNull);
      expect(outcome.verdictFor('Paris'), AnswerOptionVerdict.correct);
      expect(outcome.verdictFor('The capital'), AnswerOptionVerdict.correct);
      expect(outcome.verdictFor('London'), AnswerOptionVerdict.incorrect);
      expect(outcome.verdictFor('Unknown option'), AnswerOptionVerdict.neutral);
    });

    test('unselected non-key options stay neutral when correct', () {
      final outcome = AnswerKeyCodec.gradeSingleAnswer(
        markscheme: markscheme,
        submittedAnswer: 'Paris',
        options: options,
      );

      expect(outcome.isCorrect, isTrue);
      expect(outcome.verdictFor('London'), AnswerOptionVerdict.neutral);
    });

    test('no option is judged incorrect without an answer key', () {
      final outcome = AnswerKeyCodec.gradeSingleAnswer(
        markscheme: null,
        submittedAnswer: 'A',
        options: ['A', 'B'],
      );

      expect(outcome.isCorrect, isFalse);
      expect(outcome.hasAcceptedAnswers, isFalse);
      expect(outcome.verdictFor('A'), AnswerOptionVerdict.neutral);
    });
  });
}
