import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/features/questions/services/question_variant_decoder.dart';

void main() {
  const decoder = QuestionVariantDecoder();

  group('QuestionVariantDecoder.decodeContainer', () {
    test('decodes a JSON array of variant objects', () {
      final result = decoder.decodeContainer('[{"text": "a"}, {"text": "b"}]');

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(2));
      expect(result.data!.first['text'], 'a');
    });

    test('extracts the array from surrounding prose or fences', () {
      final result = decoder.decodeContainer(
        'Here are the variants:\n```json\n[{"text": "a"}]\n```',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
    });

    test('rejects a container that is not a JSON array', () {
      final result = decoder.decodeContainer('{"text": "a"}');

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('container:'));
      expect(result.error, contains('expected a JSON array'));
    });

    test('rejects invalid JSON with a container error', () {
      final result = decoder.decodeContainer('not json at all');

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('container:'));
      expect(result.error, contains('invalid JSON'));
    });

    test('rejects an array with no object entries', () {
      final result = decoder.decodeContainer('[42, "text"]');

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('container:'));
      expect(result.error, contains('no object entries'));
    });

    test('keeps object entries of a mixed array', () {
      final result = decoder.decodeContainer('[42, {"text": "a"}]');

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
      expect(result.data!.single['text'], 'a');
    });

    test('extracts the array from an object-wrapped response', () {
      final result = decoder.decodeContainer('{"variants": [{"text": "a"}]}');

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
      expect(result.data!.single['text'], 'a');
    });

    test('skips a leading metadata object before the array', () {
      final result = decoder.decodeContainer(
        'Metadata: {"count": 2} variants: [{"text": "a"}]',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
    });

    test('keeps the array when trailing prose holds another [...]', () {
      final result = decoder.decodeContainer(
        '[{"text": "a"}] Note: option [B] is the distractor.',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
    });
  });

  group('QuestionVariantDecoder.decodeVariant', () {
    test('decodes and canonicalises a valid choice variant', () {
      final result = decoder.decodeVariant({
        'text': '  What is 3 + 4?  ',
        'options': ['6', '7', '8', 9],
        'correctAnswer': ' 7 ',
        'explanation': '3 + 4 = 7',
      }, type: QuestionType.singleChoice);

      expect(result.isSuccess, isTrue);
      final draft = result.data!;
      expect(draft.text, 'What is 3 + 4?');
      expect(draft.options, ['6', '7', '8', '9']);
      expect(draft.correctAnswer, '7');
      expect(draft.explanation, '3 + 4 = 7');
    });

    test('rejects an empty stem by field name', () {
      final result = decoder.decodeVariant({
        'text': '   ',
        'correctAnswer': 'a',
      }, type: QuestionType.typedAnswer);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('text:'));
      expect(result.error, contains('empty stem'));
    });

    test('rejects a missing stem instead of persisting a blank question', () {
      final result = decoder.decodeVariant({
        'options': ['a'],
        'correctAnswer': 'a',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('text:'));
    });

    test('rejects an empty correctAnswer by field name', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'options': ['a'],
        'correctAnswer': '',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('correctAnswer:'));
      expect(result.error, contains('empty answer'));
    });

    test('rejects a choice variant without options', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'correctAnswer': 'a',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('options:'));
      expect(result.error, contains('required for singleChoice'));
    });

    test('rejects malformed options container', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'options': 'not-a-list',
        'correctAnswer': 'a',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('options:'));
      expect(result.error, contains('expected array'));
    });

    test('rejects unsupported option entry types', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'options': [
          {'nested': true},
        ],
        'correctAnswer': 'a',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('options:'));
      expect(result.error, contains('unsupported entry at index 0'));
    });

    test('rejects blank options', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'options': ['a', '  '],
        'correctAnswer': 'a',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('options:'));
      expect(result.error, contains('blank option at index 1'));
    });

    test('rejects a choice answer that matches no option', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'options': ['a', 'b'],
        'correctAnswer': 'c',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('correctAnswer:'));
      expect(result.error, contains('matches no option exactly once'));
    });

    test('rejects an ambiguous answer that matches two options', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'options': ['A', 'a'],
        'correctAnswer': 'a',
      }, type: QuestionType.singleChoice);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('correctAnswer:'));
    });

    group('singleChoice answer stays plain (#3849)', () {
      test('persists an option containing a comma as plain text', () {
        final result = decoder.decodeVariant({
          'text': 'Which is one thousand?',
          'options': ['1,000', '10'],
          'correctAnswer': '1,000',
        }, type: QuestionType.singleChoice);

        expect(result.isSuccess, isTrue);
        expect(result.data!.correctAnswer, '1,000');
      });

      test('persists an option containing || as plain text', () {
        final result = decoder.decodeVariant({
          'text': 'q',
          'options': ['x || y', 'z'],
          'correctAnswer': 'x || y',
        }, type: QuestionType.singleChoice);

        expect(result.isSuccess, isTrue);
        expect(result.data!.correctAnswer, 'x || y');
      });

      test('persists an option starting with [ as plain text', () {
        final result = decoder.decodeVariant({
          'text': 'q',
          'options': ['[base]', 'acid'],
          'correctAnswer': '[base]',
        }, type: QuestionType.singleChoice);

        expect(result.isSuccess, isTrue);
        expect(result.data!.correctAnswer, '[base]');
      });

      test('the persisted key is the option the grader highlights', () {
        for (final option in ['1,000', 'x || y', '[base]']) {
          final result = decoder.decodeVariant({
            'text': 'q',
            'options': [option, 'other'],
            'correctAnswer': option,
          }, type: QuestionType.singleChoice);

          expect(result.isSuccess, isTrue);
          final draft = result.data!;
          expect(draft.options, contains(draft.correctAnswer));
          expect(
            AnswerComparator.areEquivalent(draft.correctAnswer, option),
            isTrue,
          );
        }
      });
    });

    test('multi-choice codec encoding still round-trips (#3849)', () {
      final result = decoder.decodeVariant({
        'text': 'q',
        'options': ['a,b', 'c'],
        'correctAnswer': '["a,b","c"]',
      }, type: QuestionType.multiChoice);

      expect(result.isSuccess, isTrue);
      final draft = result.data!;
      expect(draft.correctAnswer, '["a,b","c"]');
      expect(MultiAnswerCodec.decode(draft.correctAnswer), ['a,b', 'c']);
    });

    test('canonicalises every multi-choice answer piece', () {
      final result = decoder.decodeVariant({
        'text': 'Which are vowels?',
        'options': ['Alpha', 'Beta', 'Gamma'],
        'correctAnswer': 'beta || ALPHA',
      }, type: QuestionType.multiChoice);

      expect(result.isSuccess, isTrue);
      expect(result.data!.correctAnswer, 'Beta,Alpha');
    });

    test('accepts a non-choice variant without options', () {
      final result = decoder.decodeVariant({
        'text': 'Explain X',
        'correctAnswer': 'Because Y',
      }, type: QuestionType.typedAnswer);

      expect(result.isSuccess, isTrue);
      expect(result.data!.options, isEmpty);
      expect(result.data!.correctAnswer, 'Because Y');
    });

    test('stringifies scalar fields and treats containers as absent', () {
      final result = decoder.decodeVariant({
        'text': 42,
        'correctAnswer': true,
        'explanation': {'nested': true},
      }, type: QuestionType.typedAnswer);

      expect(result.isSuccess, isTrue);
      expect(result.data!.text, '42');
      expect(result.data!.correctAnswer, 'true');
      expect(result.data!.explanation, '');
    });

    test('decodes acceptable answers and markscheme steps', () {
      final result = decoder.decodeVariant({
        'text': 'Solve 2x = 4',
        'correctAnswer': '2',
        'acceptableAnswers': ['x = 2', ' 2 '],
        'steps': [
          {'requiredAnswer': '2', 'description': 'divide by 2'},
          {'requiredAnswer': '  ', 'description': 'blank is skipped'},
          'not-a-map',
        ],
      }, type: QuestionType.stepByStep);

      expect(result.isSuccess, isTrue);
      expect(result.data!.acceptableAnswers, ['x = 2', '2']);
      expect(result.data!.steps, hasLength(1));
      expect(result.data!.steps.single.requiredAnswer, '2');
    });

    test('rejects a stepByStep variant without steps (#2093)', () {
      final result = decoder.decodeVariant({
        'text': 'Solve 2x = 4',
        'correctAnswer': '2',
      }, type: QuestionType.stepByStep);

      expect(result.isFailure, isTrue);
      expect(result.error, startsWith('steps:'));
      expect(result.error, contains('required for stepByStep'));
    });

    test('keeps an empty steps list for non-step types', () {
      final result = decoder.decodeVariant({
        'text': 'Explain X',
        'correctAnswer': 'Because Y',
      }, type: QuestionType.typedAnswer);

      expect(result.isSuccess, isTrue);
      expect(result.data!.steps, isEmpty);
      expect(result.data!.acceptableAnswers, isEmpty);
    });
  });
}
