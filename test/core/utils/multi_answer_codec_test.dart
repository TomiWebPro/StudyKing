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
}
