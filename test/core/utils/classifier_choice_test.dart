import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/classifier_choice.dart';

void main() {
  group('parseClassifierChoice', () {
    const criteria = {'t0': 'Biology', 't1': 'Physics', 'unsure': 'unsure'};

    Map<String, Object?> answer({
      String type = 'choice',
      String choice = 't0',
      num confidence = 0.9,
      Map<String, num>? probabilities,
    }) =>
        {
          'type': type,
          'choice': choice,
          'confidence': confidence,
          'probabilities':
              probabilities ?? {'t0': 0.9, 't1': 0.05, 'unsure': 0.05},
        };

    test('accepts a well-formed choice and returns its key', () {
      final parsed = parseClassifierChoice(answer(), criteria);
      expect(parsed?.key, 't0');
      expect(parsed?.confidence, 0.9);
    });

    test('rejects prose and malformed answers', () {
      expect(parseClassifierChoice('I am not sure, maybe Biology?', criteria),
          isNull);
      expect(parseClassifierChoice(null, criteria), isNull);
      expect(parseClassifierChoice(answer(type: 'text'), criteria), isNull);
      expect(parseClassifierChoice(answer(confidence: 1.5), criteria), isNull);
    });

    test('rejects unsure and unknown keys', () {
      expect(parseClassifierChoice(answer(choice: 'unsure'), criteria), isNull);
      expect(parseClassifierChoice(answer(choice: 't9'), criteria), isNull);
    });

    test('rejects an incomplete or inconsistent distribution', () {
      expect(
        parseClassifierChoice(answer(probabilities: {'t0': 0.9}), criteria),
        isNull,
      );
      expect(
        parseClassifierChoice(
          answer(probabilities: {'t0': 0.5, 't1': 0.5, 'unsure': 0.5}),
          criteria,
        ),
        isNull,
      );
      expect(
        parseClassifierChoice(
          answer(probabilities: {'t0': 0.3, 't1': 0.4, 'unsure': 0.3}),
          criteria,
        ),
        isNull,
      );
    });

    test('applies the confidence threshold when given', () {
      expect(
        parseClassifierChoice(answer(confidence: 0.5), criteria,
            threshold: 0.9),
        isNull,
      );
      expect(
        parseClassifierChoice(answer(confidence: 0.9), criteria,
            threshold: 0.9),
        isNotNull,
      );
    });
  });
}
