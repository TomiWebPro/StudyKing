import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';

void main() {
  group('MultiAnswerCodec', () {
    test('encodes plain answers with the canonical comma separator', () {
      expect(MultiAnswerCodec.encode(['A', 'B']), 'A,B');
      expect(MultiAnswerCodec.encode(['A']), 'A');
      expect(MultiAnswerCodec.encode([]), '');
      expect(MultiAnswerCodec.encode([' A ', '', 'B']), 'A,B');
    });

    test('decodes legacy pipe and comma encodings', () {
      expect(MultiAnswerCodec.decode('A||B'), ['A', 'B']);
      expect(MultiAnswerCodec.decode('A, B'), ['A', 'B']);
      expect(MultiAnswerCodec.decode('  '), isEmpty);
      expect(MultiAnswerCodec.decode(''), isEmpty);
    });

    test('round-trips answers that contain separators', () {
      final cases = <List<String>>[
        ['Option A', 'Option B'],
        ['A, B', 'C'],
        ['A||B', 'C'],
        ['[A]', 'B'],
        ['one'],
        ['comma, and || pipe', 'plain'],
        <String>[],
      ];
      for (final answers in cases) {
        expect(
          MultiAnswerCodec.decode(MultiAnswerCodec.encode(answers)),
          answers,
          reason: '$answers',
        );
      }
    });

    test('an answer containing a comma stays one answer', () {
      final encoded = MultiAnswerCodec.encode(['A, B', 'C']);
      expect(MultiAnswerCodec.decode(encoded), ['A, B', 'C']);
      // Two separate selections A + B must not decode to the same set as the
      // single option 'A, B'.
      expect(
        MultiAnswerCodec.decode(MultiAnswerCodec.encode(['A', 'B'])),
        isNot(equals(MultiAnswerCodec.decode(encoded))),
      );
    });

    test('display renders structured answers readably', () {
      expect(
        MultiAnswerCodec.display(MultiAnswerCodec.encode(['A, B', 'C'])),
        'A, B, C',
      );
      expect(MultiAnswerCodec.display('A||B'), 'A, B');
    });

    test('non JSON list text falls back to legacy splitting', () {
      expect(MultiAnswerCodec.decode('[not json'), ['[not json']);
    });

    test('JSON that is not a string array falls back to legacy splitting', () {
      expect(MultiAnswerCodec.decode('[1,2]'), ['[1', '2]']);
    });
  });

  group('MultiAnswerCodec.answerSet', () {
    test('splits the canonical comma separator and normalizes labels', () {
      expect(MultiAnswerCodec.answerSet('Alpha, Beta'), {'alpha', 'beta'});
    });

    test('accepts the legacy || separator', () {
      expect(MultiAnswerCodec.answerSet('Alpha||Beta'), {'alpha', 'beta'});
    });

    test('accepts mixed separators and drops empty labels', () {
      expect(MultiAnswerCodec.answerSet(' Alpha ||, Beta ,, '), {'alpha', 'beta'});
    });

    test('returns no labels for null, empty or separator-only keys', () {
      expect(MultiAnswerCodec.answerSet(null), isEmpty);
      expect(MultiAnswerCodec.answerSet(''), isEmpty);
      expect(MultiAnswerCodec.answerSet(' , || '), isEmpty);
    });
  });

  group('MultiAnswerCodec.equals', () {
    test('ignores order, case and outer whitespace', () {
      expect(MultiAnswerCodec.equals('Alpha,Beta', ' beta , alpha '), isTrue);
    });

    test('treats legacy || and canonical , keys as the same selection', () {
      expect(MultiAnswerCodec.equals('Alpha||Beta', 'Beta,Alpha'), isTrue);
    });

    test('is false for different selections or lengths', () {
      expect(MultiAnswerCodec.equals('Alpha', 'Alpha,Beta'), isFalse);
      expect(MultiAnswerCodec.equals('Alpha', 'Beta'), isFalse);
    });

    test('treats two empty keys as equal (grading guards emptiness itself)', () {
      expect(MultiAnswerCodec.equals(null, ''), isTrue);
      expect(MultiAnswerCodec.equals('', 'Alpha'), isFalse);
    });
  });

  group('MultiAnswerCodec.resolveSelection', () {
    const options = ['Alpha', 'Beta', 'Gamma'];

    test('returns the exact option text for stored labels', () {
      expect(
        MultiAnswerCodec.resolveSelection('alpha||Gamma', options).toList(),
        ['Alpha', 'Gamma'],
      );
    });

    test('heals case and whitespace drift against the option list', () {
      expect(
        MultiAnswerCodec.resolveSelection(' BETA ', options).toList(),
        ['Beta'],
      );
    });

    test('drops labels that match no current option', () {
      expect(
        MultiAnswerCodec.resolveSelection('Alpha,Removed', options).toList(),
        ['Alpha'],
      );
    });

    test('returns nothing for null or empty keys', () {
      expect(MultiAnswerCodec.resolveSelection(null, options), isEmpty);
      expect(MultiAnswerCodec.resolveSelection('', options), isEmpty);
    });
  });
}
