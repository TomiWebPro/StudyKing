import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';

void main() {
  group('Markscheme', () {
    group('constructor', () {
      test('creates with required fields', () {
        final ms = Markscheme(correctAnswer: 'Paris');
        expect(ms.questionId, '');
        expect(ms.correctAnswer, 'Paris');
        expect(ms.acceptableAnswers, []);
        expect(ms.explanation, isNull);
        expect(ms.markschemePoints, isNull);
        expect(ms.steps, []);
      });

      test('accepts all fields', () {
        final step = MarkSchemeStep(
          stepNumber: '1', requiredAnswer: 'F=ma', points: 2.0,
          description: 'State Newton\'s second law',
        );
        final ms = Markscheme(
          questionId: 'q1', correctAnswer: 'F=ma',
          acceptableAnswers: ['F = m * a', 'Force equals mass times acceleration'],
          explanation: 'Newton\'s second law', markschemePoints: 5.0,
          steps: [step],
        );
        expect(ms.questionId, 'q1');
        expect(ms.acceptableAnswers.length, 2);
        expect(ms.explanation, 'Newton\'s second law');
        expect(ms.markschemePoints, 5.0);
        expect(ms.steps.length, 1);
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final ms = Markscheme(
          questionId: 'q1', correctAnswer: 'Paris',
          acceptableAnswers: ['paris'], explanation: 'Capital',
          markschemePoints: 2.0,
          steps: [
            MarkSchemeStep(stepNumber: '1', requiredAnswer: 'Step1', points: 1.0),
          ],
        );
        final json = ms.toJson();
        expect(json['questionId'], 'q1');
        expect(json['correctAnswer'], 'Paris');
        expect(json['acceptableAnswers'], ['paris']);
        expect(json['explanation'], 'Capital');
        expect(json['markschemePoints'], 2.0);
        expect(json['steps'].length, 1);
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'questionId': 'q1', 'correctAnswer': 'Paris',
          'acceptableAnswers': ['paris'], 'explanation': 'Capital',
          'markschemePoints': 2.0,
          'steps': [
            {'stepNumber': '1', 'requiredAnswer': 'Step1', 'points': 1.0},
          ],
        };
        final ms = Markscheme.fromJson(json);
        expect(ms.questionId, 'q1');
        expect(ms.correctAnswer, 'Paris');
        expect(ms.acceptableAnswers, ['paris']);
        expect(ms.explanation, 'Capital');
        expect(ms.markschemePoints, 2.0);
        expect(ms.steps.length, 1);
      });

      test('handles missing optional fields', () {
        final json = {'correctAnswer': 'Ans'};
        final ms = Markscheme.fromJson(json);
        expect(ms.questionId, '');
        expect(ms.acceptableAnswers, []);
        expect(ms.explanation, isNull);
        expect(ms.markschemePoints, isNull);
        expect(ms.steps, []);
      });

      test('handles null steps', () {
        final json = {'correctAnswer': 'Ans', 'steps': null};
        final ms = Markscheme.fromJson(json);
        expect(ms.steps, []);
      });

      test('integer markschemePoints restores as double', () {
        final ms = Markscheme.fromJson({
          'correctAnswer': 'Ans',
          'markschemePoints': 2,
        });
        expect(ms.markschemePoints, 2.0);
        expect(ms.markschemePoints, isA<double>());
      });

      test('decimal markschemePoints preserves exact value', () {
        final ms = Markscheme.fromJson({
          'correctAnswer': 'Ans',
          'markschemePoints': 2.5,
        });
        expect(ms.markschemePoints, 2.5);
      });

      test('missing or non-string correctAnswer restores as empty', () {
        expect(Markscheme.fromJson({}).correctAnswer, '');
        expect(
          Markscheme.fromJson({'correctAnswer': null}).correctAnswer,
          '',
        );
        expect(Markscheme.fromJson({'correctAnswer': 42}).correctAnswer, '');
      });

      test('integer step points restores as double', () {
        final ms = Markscheme.fromJson({
          'correctAnswer': 'Ans',
          'steps': [
            {'stepNumber': '1', 'requiredAnswer': 'A', 'points': 1},
          ],
        });
        expect(ms.steps.single.points, 1.0);
      });

      test('non-map steps are skipped instead of throwing', () {
        final ms = Markscheme.fromJson({
          'correctAnswer': 'Ans',
          'steps': [
            'bogus',
            {'stepNumber': '1', 'requiredAnswer': 'A', 'points': 1.5},
          ],
        });
        expect(ms.steps, hasLength(1));
        expect(ms.steps.single.points, 1.5);
      });

      test('non-numeric markschemePoints restores as null', () {
        final ms = Markscheme.fromJson({
          'correctAnswer': 'Ans',
          'markschemePoints': 'five',
        });
        expect(ms.markschemePoints, isNull);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final step = MarkSchemeStep(stepNumber: '1', requiredAnswer: 'A', points: 1.0);
        final original = Markscheme(
          questionId: 'q1', correctAnswer: 'Ans',
          acceptableAnswers: ['Alt'], steps: [step],
        );
        final restored = Markscheme.fromJson(original.toJson());
        expect(restored.questionId, original.questionId);
        expect(restored.correctAnswer, original.correctAnswer);
        expect(restored.steps.length, original.steps.length);
      });
    });

    group('copyWith', () {
      test('returns identical copy with no args', () {
        final ms = Markscheme(correctAnswer: 'Ans');
        final copy = ms.copyWith();
        expect(copy.correctAnswer, ms.correctAnswer);
      });

      test('updates specified fields', () {
        final ms = Markscheme(correctAnswer: 'Old');
        final copy = ms.copyWith(correctAnswer: 'New', explanation: 'Exp');
        expect(copy.correctAnswer, 'New');
        expect(copy.explanation, 'Exp');
      });
    });

    group('isMatch', () {
      test('matches exact answer', () {
        final ms = Markscheme(correctAnswer: 'Paris');
        expect(ms.isMatch('Paris'), isTrue);
      });

      test('matches case-insensitive', () {
        final ms = Markscheme(correctAnswer: 'Paris');
        expect(ms.isMatch('paris'), isTrue);
      });

      test('matches acceptable answer', () {
        final ms = Markscheme(
          correctAnswer: 'Paris',
          acceptableAnswers: ['The capital of France'],
        );
        expect(ms.isMatch('the capital of france'), isTrue);
      });

      test('does not match wrong answer', () {
        final ms = Markscheme(correctAnswer: 'Paris');
        expect(ms.isMatch('London'), isFalse);
      });

      test('empty correct answer matches only an empty answer', () {
        final ms = Markscheme(correctAnswer: '');
        expect(ms.isMatch(''), isTrue);
        expect(ms.isMatch('anything'), isFalse);
      });

      test('does not match on substrings', () {
        final ms = Markscheme(correctAnswer: 'cat');
        expect(ms.isMatch('concatenate'), isFalse);
      });

      test('ignores empty acceptable answers', () {
        final ms = Markscheme(correctAnswer: 'Paris', acceptableAnswers: ['']);
        expect(ms.isMatch(''), isFalse);
      });
    });
  });

  group('MarkSchemeStep', () {
    group('constructor', () {
      test('creates with required fields', () {
        final step = MarkSchemeStep(stepNumber: '1', requiredAnswer: 'F=ma', points: 2.0);
        expect(step.stepNumber, '1');
        expect(step.requiredAnswer, 'F=ma');
        expect(step.points, 2.0);
        expect(step.description, isNull);
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final step = MarkSchemeStep(
          stepNumber: '1', requiredAnswer: 'A', points: 1.0,
          description: 'Desc',
        );
        final json = step.toJson();
        expect(json['stepNumber'], '1');
        expect(json['requiredAnswer'], 'A');
        expect(json['points'], 1.0);
        expect(json['description'], 'Desc');
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {'stepNumber': '1', 'requiredAnswer': 'A', 'points': 2.0};
        final step = MarkSchemeStep.fromJson(json);
        expect(step.stepNumber, '1');
        expect(step.requiredAnswer, 'A');
        expect(step.points, 2.0);
      });

      test('handles missing points', () {
        final json = {'stepNumber': '1', 'requiredAnswer': 'A'};
        final step = MarkSchemeStep.fromJson(json);
        expect(step.points, 1.0);
      });

      test('integer points restores as double', () {
        final step = MarkSchemeStep.fromJson({
          'stepNumber': '1',
          'requiredAnswer': 'A',
          'points': 3,
        });
        expect(step.points, 3.0);
      });

      test('decimal points preserves exact value', () {
        final step = MarkSchemeStep.fromJson({
          'stepNumber': '1',
          'requiredAnswer': 'A',
          'points': 2.5,
        });
        expect(step.points, 2.5);
      });

      test('missing step strings restore as empty', () {
        final step = MarkSchemeStep.fromJson({});
        expect(step.stepNumber, '');
        expect(step.requiredAnswer, '');
        expect(step.points, 1.0);
        expect(step.description, isNull);
      });

      test('non-string step fields restore safely', () {
        final step = MarkSchemeStep.fromJson({
          'stepNumber': 1,
          'requiredAnswer': true,
          'points': 'two',
          'description': 7,
        });
        expect(step.stepNumber, '');
        expect(step.requiredAnswer, '');
        expect(step.points, 1.0);
        expect(step.description, isNull);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = MarkSchemeStep(stepNumber: '1', requiredAnswer: 'A', points: 3.0);
        final restored = MarkSchemeStep.fromJson(original.toJson());
        expect(restored.stepNumber, original.stepNumber);
        expect(restored.points, original.points);
      });
    });
  });
}
