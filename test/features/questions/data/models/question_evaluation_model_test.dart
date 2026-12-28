import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';

void main() {
  group('QuestionEvaluation', () {
    const questionId = 'q1';
    const correctAnswer = 'Paris';

    group('constructor', () {
      test('creates with required fields', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
        );
        expect(eval.questionId, questionId);
        expect(eval.correctAnswer, correctAnswer);
        expect(eval.acceptableAnswers, []);
        expect(eval.evaluationType, EvaluationType.exactMatch);
        expect(eval.explanation, isNull);
        expect(eval.steps, isNull);
        expect(eval.maxPoints, isNull);
        expect(eval.metadata, isNull);
        expect(eval.version, 1);
      });

      test('accepts all fields', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'Step1', points: 1.0,
        );
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
          acceptableAnswers: ['paris'], evaluationType: EvaluationType.fuzzyMatch,
          explanation: 'Capital', steps: [step], maxPoints: 5.0,
          metadata: {'key': 'value'}, version: 2,
        );
        expect(eval.acceptableAnswers, ['paris']);
        expect(eval.evaluationType, EvaluationType.fuzzyMatch);
        expect(eval.explanation, 'Capital');
        expect(eval.steps!.length, 1);
        expect(eval.maxPoints, 5.0);
        expect(eval.metadata, {'key': 'value'});
        expect(eval.version, 2);
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'A', points: 1.0,
        );
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
          acceptableAnswers: ['alt'], evaluationType: EvaluationType.stepBased,
          explanation: 'Exp', steps: [step], maxPoints: 3.0,
        );
        final json = eval.toJson();
        expect(json['questionId'], questionId);
        expect(json['correctAnswer'], correctAnswer);
        expect(json['evaluationType'], EvaluationType.stepBased.index);
        expect(json['steps'], isA<List>());
        expect(json['maxPoints'], 3.0);
        expect(json['version'], 1);
      });

      test('toJson with null steps and null metadata', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
        );
        final json = eval.toJson();
        expect(json['steps'], isNull);
        expect(json['metadata'], isNull);
        expect(json['maxPoints'], isNull);
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'questionId': questionId, 'correctAnswer': correctAnswer,
          'acceptableAnswers': ['alt'],
          'evaluationType': EvaluationType.fuzzyMatch.index,
          'explanation': 'Exp', 'maxPoints': 2.0,
          'version': 3,
        };
        final eval = QuestionEvaluation.fromJson(json);
        expect(eval.questionId, questionId);
        expect(eval.evaluationType, EvaluationType.fuzzyMatch);
        expect(eval.explanation, 'Exp');
        expect(eval.maxPoints, 2.0);
        expect(eval.version, 3);
      });

      test('handles missing optional fields', () {
        final json = {
          'questionId': questionId, 'correctAnswer': correctAnswer,
          'evaluationType': EvaluationType.exactMatch.index,
        };
        final eval = QuestionEvaluation.fromJson(json);
        expect(eval.acceptableAnswers, []);
        expect(eval.evaluationType, EvaluationType.exactMatch);
        expect(eval.explanation, isNull);
        expect(eval.steps, isNull);
        expect(eval.maxPoints, isNull);
        expect(eval.version, 1);
      });

      test('handles null steps', () {
        final json = {
          'questionId': questionId, 'correctAnswer': correctAnswer,
          'evaluationType': EvaluationType.exactMatch.index,
          'steps': null,
        };
        final eval = QuestionEvaluation.fromJson(json);
        expect(eval.steps, isNull);
      });

      test('deserializes steps from json', () {
        final json = {
          'questionId': questionId,
          'correctAnswer': correctAnswer,
          'evaluationType': EvaluationType.stepBased.index,
          'steps': [
            {'stepNumber': '1', 'requiredAnswer': 'Step1', 'points': 1.0},
          ],
          'metadata': {'key': 'value'},
        };
        final eval = QuestionEvaluation.fromJson(json);
        expect(eval.steps, isNotNull);
        expect(eval.steps!.length, 1);
        expect(eval.steps!.first.stepNumber, '1');
        expect(eval.metadata, {'key': 'value'});
      });

      test('deserializes metadata as null when absent', () {
        final json = {
          'questionId': questionId, 'correctAnswer': correctAnswer,
          'evaluationType': EvaluationType.exactMatch.index,
        };
        final eval = QuestionEvaluation.fromJson(json);
        expect(eval.metadata, isNull);
      });

      test('out-of-range evaluationType fails decoding (#2769)', () {
        // Architect direction: an unknown type must never be guessed as
        // exactMatch (dangerous-default-guess) - it is a corrupt record.
        expect(
          () => QuestionEvaluation.fromJson({
            'questionId': 'q',
            'correctAnswer': 'a',
            'evaluationType': 999,
          }),
          throwsFormatException,
        );
      });

      test('negative evaluationType fails decoding (#2769)', () {
        expect(
          () => QuestionEvaluation.fromJson({
            'questionId': questionId,
            'correctAnswer': correctAnswer,
            'evaluationType': -1,
          }),
          throwsFormatException,
        );
      });

      test('missing evaluationType fails decoding (#2769)', () {
        expect(
          () => QuestionEvaluation.fromJson({
            'questionId': questionId,
            'correctAnswer': correctAnswer,
          }),
          throwsFormatException,
        );
      });

      test('string evaluationType fails decoding (#2769)', () {
        expect(
          () => QuestionEvaluation.fromJson({
            'questionId': questionId,
            'correctAnswer': correctAnswer,
            'evaluationType': 'fuzzy',
          }),
          throwsFormatException,
        );
      });

      test('malformed required fields fail decoding (#2769)', () {
        final base = {
          'questionId': questionId,
          'correctAnswer': correctAnswer,
          'evaluationType': EvaluationType.exactMatch.index,
        };
        expect(
          () => QuestionEvaluation.fromJson({...base, 'questionId': null}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'questionId': ''}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'correctAnswer': 42}),
          throwsFormatException,
        );
      });

      test('malformed optional fields fail decoding (#2769)', () {
        final base = {
          'questionId': questionId,
          'correctAnswer': correctAnswer,
          'evaluationType': EvaluationType.exactMatch.index,
        };
        expect(
          () => QuestionEvaluation.fromJson({...base, 'acceptableAnswers': 'not-a-list'}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'acceptableAnswers': ['alt', 3]}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'explanation': 7}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'steps': 'not-a-list'}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'maxPoints': 'five'}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'metadata': 'not-a-map'}),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({...base, 'version': 'two'}),
          throwsFormatException,
        );
      });

      test('malformed step entries fail decoding (#2769)', () {
        final base = {
          'questionId': questionId,
          'correctAnswer': correctAnswer,
          'evaluationType': EvaluationType.stepBased.index,
        };
        expect(
          () => QuestionEvaluation.fromJson({
            ...base,
            'steps': ['not-a-map'],
          }),
          throwsFormatException,
        );
        expect(
          () => QuestionEvaluation.fromJson({
            ...base,
            'steps': [
              {'stepNumber': '1', 'requiredAnswer': 'Step1', 'points': 1.0},
              {'stepNumber': '2', 'requiredAnswer': null, 'points': 1.0},
            ],
          }),
          throwsFormatException,
        );
      });

      test('a corrupt record does not decode as a plausible evaluation (#2769)',
          () {
        // The restore boundary skips a record that fails decoding; it must
        // never receive an exactMatch object synthesised from a bad type.
        final records = [
          {'questionId': 'bad', 'correctAnswer': 'a', 'evaluationType': 999},
          {
            'questionId': 'good',
            'correctAnswer': 'b',
            'evaluationType': EvaluationType.fuzzyMatch.index,
          },
        ];
        final decoded = <QuestionEvaluation>[];
        var skipped = 0;
        for (final record in records) {
          try {
            decoded.add(QuestionEvaluation.fromJson(record));
          } on FormatException {
            skipped++;
          }
        }
        expect(skipped, 1);
        expect(decoded, hasLength(1));
        expect(decoded.single.questionId, 'good');
        expect(decoded.single.evaluationType, EvaluationType.fuzzyMatch);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'A', points: 1.0,
        );
        final original = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
          steps: [step], maxPoints: 5.0,
        );
        final restored = QuestionEvaluation.fromJson(original.toJson());
        expect(restored.questionId, original.questionId);
        expect(restored.maxPoints, original.maxPoints);
        expect(restored.steps!.length, original.steps!.length);
      });
    });

    group('copyWith', () {
      test('returns identical copy with no args', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
        );
        final copy = eval.copyWith();
        expect(copy.questionId, eval.questionId);
        expect(copy.version, eval.version);
      });

      test('updates specified fields', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
        );
        final copy = eval.copyWith(version: 5, maxPoints: 10.0);
        expect(copy.version, 5);
        expect(copy.maxPoints, 10.0);
        expect(copy.questionId, questionId);
      });

      test('copyWith replaces steps', () {
        final steps = [
          EvaluationStep(stepNumber: '1', requiredAnswer: 'A', points: 1.0),
        ];
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
        );
        final copy = eval.copyWith(steps: steps);
        expect(copy.steps, isNotNull);
        expect(copy.steps!.length, 1);
      });

      test('copyWith replaces metadata and acceptableAnswers', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
          acceptableAnswers: ['old'],
        );
        final copy = eval.copyWith(
          acceptableAnswers: ['new1', 'new2'],
          metadata: {'key': 42},
        );
        expect(copy.acceptableAnswers, ['new1', 'new2']);
        expect(copy.metadata, {'key': 42});
      });

      test('copyWith preserves fields when not provided', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: correctAnswer,
          version: 3,
        );
        final copy = eval.copyWith(correctAnswer: 'Updated');
        expect(copy.version, 3);
        expect(copy.questionId, questionId);
        expect(copy.correctAnswer, 'Updated');
      });
    });

    group('fromLegacy', () {
      test('creates from legacy markscheme', () {
        final eval = QuestionEvaluation.fromLegacy(
          questionId: questionId, markscheme: 'Ans',
          correctAnswer: 'Ignored', explanation: 'Exp',
        );
        expect(eval.correctAnswer, 'Ans');
        expect(eval.evaluationType, EvaluationType.exactMatch);
        expect(eval.explanation, 'Exp');
      });

      test('uses correctAnswer when markscheme is null', () {
        final eval = QuestionEvaluation.fromLegacy(
          questionId: questionId, correctAnswer: 'Ans',
        );
        expect(eval.correctAnswer, 'Ans');
      });

      test('never treats legacy MCQ options as acceptable answers', () {
        final eval = QuestionEvaluation.fromLegacy(
          questionId: questionId,
          markscheme: 'Correct',
        );
        expect(eval.acceptableAnswers, isEmpty);
      });

      test('fromLegacy with all null optionals', () {
        final eval = QuestionEvaluation.fromLegacy(
          questionId: questionId, correctAnswer: 'Ans',
        );
        expect(eval.explanation, isNull);
        expect(eval.acceptableAnswers, []);
      });
    });

    group('fromLegacyMarkscheme', () {
      test('creates with steps when steps are provided', () {
        final eval = QuestionEvaluation.fromLegacyMarkscheme(
          questionId: questionId,
          correctAnswer: 'Ans',
          acceptableAnswers: ['Alt'],
          explanation: 'Exp',
          steps: ['Step1', 'Step2'],
        );
        expect(eval.evaluationType, EvaluationType.stepBased);
        expect(eval.steps!.length, 2);
        expect(eval.steps![0].stepNumber, '1');
      });

      test('creates with exactMatch when no steps', () {
        final eval = QuestionEvaluation.fromLegacyMarkscheme(
          questionId: questionId,
          correctAnswer: 'Ans',
        );
        expect(eval.evaluationType, EvaluationType.exactMatch);
        expect(eval.steps, isNull);
      });

      test('creates with exactMatch when steps is empty list', () {
        final eval = QuestionEvaluation.fromLegacyMarkscheme(
          questionId: questionId,
          correctAnswer: 'Ans',
          steps: [],
        );
        expect(eval.evaluationType, EvaluationType.exactMatch);
        expect(eval.steps, isEmpty);
      });

      test('fromLegacyMarkscheme with acceptableAnswers', () {
        final eval = QuestionEvaluation.fromLegacyMarkscheme(
          questionId: questionId,
          correctAnswer: 'Ans',
          acceptableAnswers: ['Alt1', 'Alt2'],
        );
        expect(eval.acceptableAnswers, ['Alt1', 'Alt2']);
      });
    });

    group('isMatch', () {
      test('matches exact answer', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
        );
        expect(eval.isMatch('Paris'), isTrue);
      });

      test('empty correct answer matches only an empty answer', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: '',
        );
        expect(eval.isMatch(''), isTrue);
        expect(eval.isMatch('anything'), isFalse);
      });

      test('does not match on substrings', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'cat',
        );
        expect(eval.isMatch('concatenate'), isFalse);
      });

      test('matches acceptable answer', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
          acceptableAnswers: ['The capital'],
        );
        expect(eval.isMatch('the capital'), isTrue);
      });

      test('does not match wrong answer', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
        );
        expect(eval.isMatch('London'), isFalse);
      });

      test('fuzzyMatch with extra words does not match', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Newton second law motion',
          evaluationType: EvaluationType.fuzzyMatch,
        );
        expect(eval.isMatch('Newton second law of motion'), isFalse);
      });

      test('fuzzyMatch with low word overlap', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Newton second law motion',
          evaluationType: EvaluationType.fuzzyMatch,
        );
        expect(eval.isMatch('Einstein relativity'), isFalse);
      });

      test('stepBased does not grade by substring containment', () {
        final step1 = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'F=ma', points: 1.0,
        );
        final step2 = EvaluationStep(
          stepNumber: '2', requiredAnswer: 'a=F/m', points: 1.0,
        );
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'F=ma',
          evaluationType: EvaluationType.stepBased,
          steps: [step1, step2],
        );
        expect(eval.isMatch('Using F=ma we get a=F/m'), isFalse);
        expect(eval.isMatch('F=ma'), isTrue);
      });

      test('stepBased fails when missing a step', () {
        final step1 = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'F=ma', points: 1.0,
        );
        final step2 = EvaluationStep(
          stepNumber: '2', requiredAnswer: 'a=F/m', points: 1.0,
        );
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'F=ma',
          evaluationType: EvaluationType.stepBased,
          steps: [step1, step2],
        );
        expect(eval.isMatch('F=ma only'), isFalse);
      });

      test('empty fuzzyMatch returns false', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Answer',
          evaluationType: EvaluationType.fuzzyMatch,
        );
        expect(eval.isMatch(''), isFalse);
      });

      test('partialMatch matches only the exact answer', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
          evaluationType: EvaluationType.partialMatch,
        );
        expect(eval.isMatch('Paris'), isTrue);
        expect(eval.isMatch('London'), isFalse);

        final multiWord = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'the quick brown fox',
          evaluationType: EvaluationType.partialMatch,
        );
        expect(multiWord.isMatch('the quick brown fox jumps'), isFalse);
        expect(multiWord.isMatch('quick fox'), isFalse);
      });

      test('acceptableMatch returns false when not in acceptable list', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
          acceptableAnswers: ['Lyon'],
          evaluationType: EvaluationType.acceptableMatch,
        );
        expect(eval.isMatch('Paris'), isTrue);
        expect(eval.isMatch('Lyon'), isTrue);
        expect(eval.isMatch('Marseille'), isFalse);
      });

      test('fuzzyMatch with one wrong word does not match', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'one two three four',
          evaluationType: EvaluationType.fuzzyMatch,
        );
        expect(eval.isMatch('one two three different'), isFalse);
      });

      test('fuzzyMatch with low matching ratio returns false', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'one two three four',
          evaluationType: EvaluationType.fuzzyMatch,
        );
        expect(eval.isMatch('one two five six'), isFalse);
      });

      test('fuzzyMatch with partial word overlap but low ratio', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'a b c d',
          evaluationType: EvaluationType.fuzzyMatch,
        );
        expect(eval.isMatch('a b x y'), isFalse);
      });

      test('stepBased with empty steps list returns false', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Ans',
          evaluationType: EvaluationType.stepBased,
          steps: [],
        );
        expect(eval.isMatch('anything'), isFalse);
      });

      test('isMatch with non-matching evaluationType returns false', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
          evaluationType: EvaluationType.acceptableMatch,
        );
        expect(eval.isMatch('Chicago'), isFalse);
      });

      test('isMatch with extra whitespace in answer', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
        );
        expect(eval.isMatch('  Paris  '), isTrue);
      });

      test('isMatch case insensitive', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
        );
        expect(eval.isMatch('paris'), isTrue);
        expect(eval.isMatch('PARIS'), isTrue);
      });

      test('stepBased with null steps returns false for non-exact match', () {
        final eval = QuestionEvaluation(
          questionId: questionId, correctAnswer: 'Paris',
          evaluationType: EvaluationType.stepBased,
        );
        expect(eval.isMatch('London'), isFalse);
      });
    });
  });

  group('EvaluationType enum', () {
    test('has correct values in order', () {
      expect(EvaluationType.values, [
        EvaluationType.exactMatch,
        EvaluationType.acceptableMatch,
        EvaluationType.fuzzyMatch,
        EvaluationType.partialMatch,
        EvaluationType.stepBased,
      ]);
    });
  });

  group('EvaluationStep', () {
    group('constructor', () {
      test('creates with required fields', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'Ans', points: 2.0,
        );
        expect(step.stepNumber, '1');
        expect(step.requiredAnswer, 'Ans');
        expect(step.points, 2.0);
        expect(step.description, isNull);
        expect(step.partialCredit, isNull);
      });

      test('accepts all fields', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'Ans', points: 2.0,
          description: 'Desc', partialCredit: 1.0,
        );
        expect(step.description, 'Desc');
        expect(step.partialCredit, 1.0);
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'Ans', points: 2.0,
        );
        final json = step.toJson();
        expect(json['stepNumber'], '1');
        expect(json['requiredAnswer'], 'Ans');
        expect(json['points'], 2.0);
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'stepNumber': '1', 'requiredAnswer': 'Ans', 'points': 3.0,
          'description': 'Desc', 'partialCredit': 1.5,
        };
        final step = EvaluationStep.fromJson(json);
        expect(step.stepNumber, '1');
        expect(step.points, 3.0);
        expect(step.description, 'Desc');
        expect(step.partialCredit, 1.5);
      });

      test('defaults optional fields', () {
        final json = {
          'stepNumber': '1', 'requiredAnswer': 'Ans', 'points': 1.0,
        };
        final step = EvaluationStep.fromJson(json);
        expect(step.points, 1.0);
        expect(step.description, isNull);
        expect(step.partialCredit, isNull);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'Ans', points: 4.0,
        );
        final restored = EvaluationStep.fromJson(original.toJson());
        expect(restored.stepNumber, original.stepNumber);
        expect(restored.points, original.points);
      });
    });

    group('toJson', () {
      test('serializes description and partialCredit', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'Ans', points: 2.0,
          description: 'First step', partialCredit: 0.5,
        );
        final json = step.toJson();
        expect(json['description'], 'First step');
        expect(json['partialCredit'], 0.5);
      });

      test('serializes null description and partialCredit', () {
        final step = EvaluationStep(
          stepNumber: '1', requiredAnswer: 'Ans', points: 2.0,
        );
        final json = step.toJson();
        expect(json['description'], isNull);
        expect(json['partialCredit'], isNull);
      });
    });

    group('fromJson', () {
      test('handles int points', () {
        final json = {
          'stepNumber': '1', 'requiredAnswer': 'Ans', 'points': 3,
        };
        final step = EvaluationStep.fromJson(json);
        expect(step.points, 3.0);
      });

      test('handles int partialCredit', () {
        final json = {
          'stepNumber': '1', 'requiredAnswer': 'Ans', 'points': 1.0,
          'partialCredit': 1,
        };
        final step = EvaluationStep.fromJson(json);
        expect(step.partialCredit, 1.0);
      });

      test('malformed fields fail decoding (#2769)', () {
        final base = {
          'stepNumber': '1',
          'requiredAnswer': 'Ans',
          'points': 1.0,
        };
        expect(
          () => EvaluationStep.fromJson({...base, 'stepNumber': 1}),
          throwsFormatException,
        );
        expect(
          () => EvaluationStep.fromJson({...base, 'requiredAnswer': null}),
          throwsFormatException,
        );
        expect(
          () => EvaluationStep.fromJson({...base, 'points': 'many'}),
          throwsFormatException,
        );
        expect(
          () => EvaluationStep.fromJson({...base, 'points': null}),
          throwsFormatException,
        );
        expect(
          () => EvaluationStep.fromJson({...base, 'description': 9}),
          throwsFormatException,
        );
        expect(
          () => EvaluationStep.fromJson({...base, 'partialCredit': 'half'}),
          throwsFormatException,
        );
      });
    });
  });

  group('QuestionEvaluation isMatch additional edge cases', () {
    test('fuzzyMatch with too few words returns false', () {
      final eval = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'one two three four five',
        evaluationType: EvaluationType.fuzzyMatch,
      );
      expect(eval.isMatch('one two'), isFalse);
    });

    test('fuzzyMatch with empty correctAnswer does not crash', () {
      final eval = QuestionEvaluation(
        questionId: 'q1', correctAnswer: '',
        evaluationType: EvaluationType.fuzzyMatch,
      );
      expect(eval.isMatch('test'), isFalse);
    });

    test('stepBased with null steps falls through to default', () {
      final eval = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'Paris',
        evaluationType: EvaluationType.stepBased,
        steps: null,
      );
      expect(eval.isMatch('London'), isFalse);
    });

    test('partialMatch with non-matching answer', () {
      final eval = QuestionEvaluation(
        questionId: 'q1', correctAnswer: 'Paris',
        evaluationType: EvaluationType.partialMatch,
      );
      expect(eval.isMatch('London'), isFalse);
    });

    // Master deliberately keeps strict restore parsing here: a corrupt
    // evaluationType must fail loudly rather than silently become
    // exactMatch grading (see QuestionEvaluation.fromJson docs). The
    // restore boundary logs and skips the record in merge mode.
    test('fromJson throws for a corrupt evaluationType (#565)', () {
      for (final corrupt in [999, -1, 'x', null]) {
        expect(
          () => QuestionEvaluation.fromJson({
            'questionId': 'q1',
            'correctAnswer': 'Paris',
            'evaluationType': corrupt,
          }),
          throwsFormatException,
          reason: 'evaluationType=$corrupt',
        );
      }
    });
  });
}
