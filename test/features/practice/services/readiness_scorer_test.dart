import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';

Question _createQuestion({
  String id = 'q1',
  String topicId = 't1',
  int difficulty = 1,
  String subjectId = 'sub1',
}) {
  return Question(
    id: id,
    text: 'Test question?',
    type: QuestionType.singleChoice,
    difficulty: difficulty,
    subjectId: subjectId,
    topicId: topicId,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  group('ReadinessScorer', () {
    test('returns empty list for empty input', () async {
      final scorer = ReadinessScorer();
      final result = (await scorer.scoreQuestions([])).data!;
      expect(result, isEmpty);
    });

    test('scores single question', () async {
      final questions = [_createQuestion()];
      final scorer = ReadinessScorer();
      final result = (await scorer.scoreQuestions(questions)).data!;

      expect(result, hasLength(1));
      expect(result.first.score, greaterThan(0));
    });

    test('prioritizes topics not reviewed recently over stale persisted urgency',
        () async {
      final now = DateTime.now();
      final questions = [
        _createQuestion(id: 'q1', topicId: 't1'),
        _createQuestion(id: 'q2', topicId: 't2'),
      ];

      final topicMasteryMap = <String, MasteryState>{
        // Reviewed a month ago: the persisted urgency is stale-low because it
        // was written right after that review.
        't1': MasteryState(
          studentId: 's1',
          topicId: 't1',
          accuracy: 0.9,
          lastAttempt: now.subtract(const Duration(days: 30)),
          lastUpdated: now.subtract(const Duration(days: 30)),
          readinessScore: 0.8,
          reviewUrgency: 0.1,
        ),
        // Reviewed today, but carries a stale-high urgency from before the
        // review: the read-time urgency must not trust it.
        't2': MasteryState(
          studentId: 's1',
          topicId: 't2',
          accuracy: 0.3,
          lastAttempt: now,
          lastUpdated: now,
          readinessScore: 0.2,
          reviewUrgency: 0.9,
        ),
      };

      final scorer = ReadinessScorer(topicMasteryMap: topicMasteryMap);
      final result = (await scorer.scoreQuestions(questions)).data!;

      expect(result, hasLength(2));
      expect(result.first.question.id, 'q1',
          reason: 'the neglected topic must outrank the freshly reviewed one');
    });

    test('ages a mastery state between reads: same state, higher urgency later',
        () async {
      final now = DateTime.now();
      final mastery = MasteryState(
        studentId: 's1',
        topicId: 't1',
        accuracy: 0.8,
        lastAttempt: now,
        lastUpdated: now,
        readinessScore: 0.5,
      );
      final question = _createQuestion(id: 'q1', topicId: 't1');

      final freshScorer = ReadinessScorer(topicMasteryMap: {'t1': mastery});
      final freshScore =
          (await freshScorer.scoreQuestions([question])).data!.first.score;

      // The very same persisted state is read 20 days later.
      final agedScorer = ReadinessScorer(
        topicMasteryMap: {
          't1': mastery.copyWith(
            lastAttempt: now.subtract(const Duration(days: 20)),
          ),
        },
      );
      final agedScore =
          (await agedScorer.scoreQuestions([question])).data!.first.score;

      expect(agedScore, greaterThan(freshScore));
    });

    test('prioritizes questions with confidence gaps', () async {
      final now = DateTime.now();
      final questions = [
        _createQuestion(id: 'q1', topicId: 't1'),
        _createQuestion(id: 'q2', topicId: 't1'),
      ];

      final questionMasteryMap = <String, QuestionMasteryState>{
        'q1': QuestionMasteryState(
          studentId: 's1',
          questionId: 'q1',
          lastAttempt: now,
          masteryLevel: 0.9,
          confidenceHistory: [5, 5, 5],
        ),
        'q2': QuestionMasteryState(
          studentId: 's1',
          questionId: 'q2',
          lastAttempt: now,
          masteryLevel: 0.2,
          confidenceHistory: [1, 1, 1],
        ),
      };

      final scorer = ReadinessScorer(
        questionMasteryMap: questionMasteryMap,
      );
      final result = (await scorer.scoreQuestions(questions)).data!;

      expect(result, hasLength(2));
      expect(result.first.question.id, 'q2');
    });

    test('prioritizes questions not attempted recently', () async {
      final now = DateTime.now();
      final questions = [
        _createQuestion(id: 'q1'),
        _createQuestion(id: 'q2'),
      ];

      final questionMasteryMap = <String, QuestionMasteryState>{
        'q1': QuestionMasteryState(
          studentId: 's1',
          questionId: 'q1',
          lastAttempt: now.subtract(const Duration(days: 30)),
          masteryLevel: 0.5,
        ),
        'q2': QuestionMasteryState(
          studentId: 's1',
          questionId: 'q2',
          lastAttempt: now,
          masteryLevel: 0.5,
        ),
      };

      final scorer = ReadinessScorer(
        questionMasteryMap: questionMasteryMap,
      );
      final result = (await scorer.scoreQuestions(questions)).data!;

      expect(result, hasLength(2));
      expect(result.first.question.id, 'q1');
    });

    test('assigns default scores for unknown topics and questions', () async {
      final questions = [_createQuestion()];
      final scorer = ReadinessScorer();
      final result = (await scorer.scoreQuestions(questions)).data!;

      expect(result.first.score, greaterThan(0));
    });

    test('sorts by score descending', () async {
      final now = DateTime.now();
      final questions = List.generate(5, (i) => _createQuestion(
        id: 'q$i',
        topicId: 't${i % 2}',
      ));

      final topicMasteryMap = <String, MasteryState>{
        't0': MasteryState(
          studentId: 's1',
          topicId: 't0',
          accuracy: 0.9,
          lastAttempt: now,
          lastUpdated: now,
          readinessScore: 0.9,
          reviewUrgency: 0.1,
        ),
        't1': MasteryState(
          studentId: 's1',
          topicId: 't1',
          accuracy: 0.3,
          lastAttempt: now,
          lastUpdated: now,
          readinessScore: 0.2,
          reviewUrgency: 0.9,
        ),
      };

      final scorer = ReadinessScorer(topicMasteryMap: topicMasteryMap);
      final result = (await scorer.scoreQuestions(questions)).data!;

      expect(result, hasLength(5));
      for (var i = 0; i < result.length - 1; i++) {
        expect(result[i].score, greaterThanOrEqualTo(result[i + 1].score));
      }
    });

    test('handles empty mastery maps gracefully', () async {
      final questions = [
        _createQuestion(id: 'q1'),
        _createQuestion(id: 'q2'),
        _createQuestion(id: 'q3'),
      ];

      final scorer = ReadinessScorer();
      final result = (await scorer.scoreQuestions(questions)).data!;

      expect(result, hasLength(3));
    });

    test('ScoredQuestion carries mastery data', () async {
      final now = DateTime.now();
      final topicMastery = MasteryState(
        studentId: 's1',
        topicId: 't1',
        lastAttempt: now,
        lastUpdated: now,
      );
      final questionMastery = QuestionMasteryState(
        studentId: 's1',
        questionId: 'q1',
        lastAttempt: now,
      );

      final questions = [_createQuestion()];
      final scorer = ReadinessScorer(
        topicMasteryMap: {'t1': topicMastery},
        questionMasteryMap: {'q1': questionMastery},
      );

      final result = (await scorer.scoreQuestions(questions)).data!;
      expect(result.first.topicMastery, isNotNull);
      expect(result.first.questionMastery, isNotNull);
    });

    group('error-state: edge cases and null safety', () {
      test('questions with null topicId do not crash', () async {
        final questions = [
          _createQuestion(id: 'q1', topicId: 'nonexistent'),
        ];
        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result, hasLength(1));
        expect(result.first.score, greaterThanOrEqualTo(0));
      });

      test('null mastery maps use default scoring', () async {
        final questions = [_createQuestion()];
        final scorer = ReadinessScorer(
          topicMasteryMap: <String, MasteryState>{},
          questionMasteryMap: <String, QuestionMasteryState>{},
        );
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result, hasLength(1));
        expect(result.first.score, greaterThan(0));
      });

      test('handles questions with extreme difficulty values', () async {
        final questions = [
          _createQuestion(id: 'q1', difficulty: 0),
          _createQuestion(id: 'q2', difficulty: 999),
        ];
        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result, hasLength(2));
        for (final sq in result) {
          expect(sq.score, inInclusiveRange(0.0, 1.0));
        }
      });

      test('scorer handles large question sets without throwing', () async {
        final questions = List.generate(100, (i) => _createQuestion(id: 'q$i'));
        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result, hasLength(100));
      });
    });
  });

  group('ReadinessScorer - coverage gaps', () {
    group('_computeScore edge cases', () {
      test('empty confidenceHistory uses default confidence gap', () async {
        final now = DateTime.now();
        final questions = [_createQ(id: 'q1')];
        final qMastery = QuestionMasteryState(
          studentId: 's1',
          questionId: 'q1',
          lastAttempt: now,
          confidenceHistory: [],
        );
        final scorer = ReadinessScorer(
          questionMasteryMap: {'q1': qMastery},
        );
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result.first.score, greaterThan(0));
      });

      test('no topic mastery uses default urgency', () async {
        final questions = [_createQ(id: 'q1', topicId: 'unknown')];
        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result.first.score, greaterThan(0));
      });

      test('no question mastery uses default days score', () async {
        final questions = [_createQ(id: 'q1')];
        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result.first.score, greaterThan(0));
      });

      test('difficulty contributes to score', () async {
        final easyQ = _createQ(id: 'q1', difficulty: 1);
        final hardQ = _createQ(id: 'q2', difficulty: 5);
        final questions = [easyQ, hardQ];
        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result[0].question.id, 'q2');
        expect(result[0].score, greaterThan(result[1].score));
      });

      test('difficulty weight spans the full canonical 1–3 scale',
          () async {
        final easyQ = _createQ(id: 'q1', difficulty: 1);
        final hardQ = _createQ(id: 'q2', difficulty: 3);
        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions([easyQ, hardQ])).data!;

        final easyScore =
            result.firstWhere((s) => s.question.id == 'q1').score;
        final hardScore =
            result.firstWhere((s) => s.question.id == 'q2').score;
        // (3 - 1) / 2.0 * 0.05 == 0.05: the full difficulty weight.
        // On the old 1–5 normalization the delta was only 0.025.
        expect(hardScore - easyScore, closeTo(0.05, 1e-9));
      });

      test('extreme confidence gap gives high boost', () async {
        final now = DateTime.now();
        final questions = [_createQ(id: 'q1')];
        final qMastery = QuestionMasteryState(
          studentId: 's1',
          questionId: 'q1',
          lastAttempt: now.subtract(const Duration(days: 30)),
          confidenceHistory: [1],
        );
        final scorer = ReadinessScorer(
          questionMasteryMap: {'q1': qMastery},
        );
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result.first.score, greaterThan(0.5));
      });

      test('high readiness reduces priority', () async {
        final now = DateTime.now();
        final questions = [
          _createQ(id: 'q1', topicId: 't1'),
          _createQ(id: 'q2', topicId: 't2'),
        ];
        final topicMasteryMap = <String, MasteryState>{
          't1': MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.9,
            reviewUrgency: 0.5,
            accuracy: 0.8,
          ),
          't2': MasteryState(
            studentId: 's1',
            topicId: 't2',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.1,
            reviewUrgency: 0.5,
            accuracy: 0.2,
          ),
        };
        final scorer = ReadinessScorer(topicMasteryMap: topicMasteryMap);
        final result = (await scorer.scoreQuestions(questions)).data!;
        expect(result.first.question.id, 'q2');
      });

      test('counts calendar days since last attempt, not elapsed 24h periods',
          () async {
        final now = DateTime.now();
        // Last second of yesterday: the elapsed span is always
        // under 24h (even on a 23h DST-transition day), so
        // elapsed-time `difference().inDays` reports 0 days,
        // but the attempt is on the previous calendar day —
        // exactly 1 calendar day in every timezone.
        final yesterdayLastSecond =
            DateTime(now.year, now.month, now.day - 1, 23, 59, 59);
        final questions = [_createQ(id: 'q1')];
        final qMastery = QuestionMasteryState(
          studentId: 's1',
          questionId: 'q1',
          lastAttempt: yesterdayLastSecond,
          confidenceHistory: const [],
        );
        final scorer = ReadinessScorer(questionMasteryMap: {'q1': qMastery});
        final result = (await scorer.scoreQuestions(questions)).data!;

        // No topic mastery (0.8*0.4 + 0.5*0.3), one calendar day
        // since last attempt (1/30 * 0.2), default confidence gap
        // (0.5*0.1), difficulty 1 ((1-1)/2 * 0.05).
        final expected =
            0.8 * 0.4 + 0.5 * 0.3 + (1 / 30.0) * 0.2 + 0.5 * 0.1;
        expect(result.first.score, closeTo(expected, 1e-9));
      });
    });

    group('variant awareness', () {
      test('deduplicates a variant family to a single member', () async {
        final base = _createQ(id: 'base', topicId: 't1')
            .copyWith(variantGroupId: 'group-1');
        final variant = _createQ(id: 'variant', topicId: 't1')
            .copyWith(variantGroupId: 'group-1', variantIds: ['base']);

        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions([base, variant])).data!;

        // The two belong to the same family, so only one is surfaced.
        expect(result, hasLength(1));
      });

      test('keeps distinct families separate', () async {
        final a = _createQ(id: 'a', topicId: 't1')
            .copyWith(variantGroupId: 'g1');
        final b = _createQ(id: 'b', topicId: 't1')
            .copyWith(variantGroupId: 'g2');

        final scorer = ReadinessScorer();
        final result = (await scorer.scoreQuestions([a, b])).data!;

        expect(result, hasLength(2));
      });

      test('loads wrong-question ids from attempts so the boost applies',
          () async {
        final attemptRepo = _FakeAttemptRepository(
          attempts: [
            StudentAttempt(
              id: 'a1',
              studentId: 's1',
              questionId: 'wrong',
              subjectId: 'sub1',
              isCorrect: false,
              timestamp: DateTime(2026, 5, 12),
            ),
          ],
        );
        final scorer = ReadinessScorer(
          masteryService: _FakeMasteryGraphService(),
          studentIdService: _FakeStudentIdService('s1'),
          attemptRepo: attemptRepo,
        );
        final variantOfWrong = _createQ(id: 'variant', topicId: 't1')
            .copyWith(variantIds: ['wrong']);
        final unrelated = _createQ(id: 'unrelated', topicId: 't1');

        final result =
            (await scorer.scoreQuestions([variantOfWrong, unrelated])).data!;

        final variantScore =
            result.firstWhere((s) => s.question.id == 'variant').score;
        final unrelatedScore =
            result.firstWhere((s) => s.question.id == 'unrelated').score;
        expect(variantScore, greaterThan(unrelatedScore));

        // The set is refreshed per scoring pass: once the attempt history has
        // no incorrect attempts the boost no longer applies.
        attemptRepo.attempts = [];
        final rescored =
            (await scorer.scoreQuestions([variantOfWrong, unrelated])).data!;
        expect(
          rescored.firstWhere((s) => s.question.id == 'variant').score,
          closeTo(
            rescored.firstWhere((s) => s.question.id == 'unrelated').score,
            1e-9,
          ),
        );
      });

      group('variant concept mastery (#2768)', () {
        QuestionMasteryState masteryFor(
          String id, {
          required int correctCount,
          required double masteryLevel,
          required DateTime now,
        }) =>
            QuestionMasteryState(
              studentId: 's1',
              questionId: id,
              correctCount: correctCount,
              lastAttempt: now,
              masteryLevel: masteryLevel,
              confidenceHistory: const [5],
            );

        test('family attempted correctly across variants is concept-mastered',
            () async {
          final now = DateTime.now();
          final questions = [
            _createQ(id: 'base', topicId: 't1', variantGroupId: 'g1')
                .copyWith(variantIds: ['variant']),
            _createQ(id: 'variant', topicId: 't1', variantGroupId: 'g1')
                .copyWith(variantIds: ['base']),
          ];
          final scorer = ReadinessScorer(
            questionMasteryMap: {
              'base': masteryFor('base',
                  correctCount: 2, masteryLevel: 1.0, now: now),
              'variant': masteryFor('variant',
                  correctCount: 1, masteryLevel: 0.5, now: now),
            },
          );

          final result = (await scorer.scoreQuestions(questions)).data!;

          expect(result, hasLength(1)); // family deduplicated
          expect(result.first.conceptMastered, isTrue);
          expect(result.first.conceptMasteryLevel, closeTo(0.75, 1e-9));
        });

        test('concept-mastered family scores lower than unmastered family',
            () async {
          final now = DateTime.now();
          final questions = [
            _createQ(id: 'base', topicId: 't1', variantGroupId: 'g1')
                .copyWith(variantIds: ['variant']),
            _createQ(id: 'variant', topicId: 't1', variantGroupId: 'g1')
                .copyWith(variantIds: ['base']),
          ];

          final mastered = (await ReadinessScorer(
            questionMasteryMap: {
              'base': masteryFor('base',
                  correctCount: 2, masteryLevel: 1.0, now: now),
              'variant': masteryFor('variant',
                  correctCount: 1, masteryLevel: 1.0, now: now),
            },
          ).scoreQuestions(questions)).data!;

          final unmastered = (await ReadinessScorer(
            questionMasteryMap: {
              'base': masteryFor('base',
                  correctCount: 2, masteryLevel: 1.0, now: now),
              'variant': masteryFor('variant',
                  correctCount: 0, masteryLevel: 1.0, now: now),
            },
          ).scoreQuestions(questions)).data!;

          expect(mastered.first.conceptMastered, isTrue);
          expect(unmastered.first.conceptMastered, isFalse);
          expect(
            mastered.first.score,
            closeTo(
              unmastered.first.score - ReadinessScorer.conceptMasteredPenalty,
              1e-9,
            ),
          );
        });

        test('standalone question is never concept-mastered', () async {
          final now = DateTime.now();
          final questions = [_createQ(id: 'solo', topicId: 't1')];
          final scorer = ReadinessScorer(
            questionMasteryMap: {
              'solo': masteryFor('solo',
                  correctCount: 5, masteryLevel: 1.0, now: now),
            },
          );

          final result = (await scorer.scoreQuestions(questions)).data!;

          expect(result.first.conceptMastered, isFalse);
          expect(result.first.conceptMasteryLevel, closeTo(1.0, 1e-9));
        });
      });

      test('prefers a variant of a recently-wrong concept', () async {
        final wrongBase = _createQ(id: 'wrong', topicId: 't1')
            .copyWith(variantGroupId: 'g1');
        final variantOfWrong = _createQ(id: 'variant', topicId: 't1')
            .copyWith(variantGroupId: 'g1', variantIds: ['wrong']);
        final unrelated = _createQ(id: 'unrelated', topicId: 't2')
            .copyWith(variantGroupId: 'g2');

        final scorer = ReadinessScorer(
          wrongQuestionIds: {'wrong'},
        );
        final result =
            (await scorer.scoreQuestions([wrongBase, variantOfWrong, unrelated])).data!;

        // variantOfWrong is the highest-priority (boosted) member of its family;
        // the deduplicated family representative should be it or the base, and
        // its score must exceed the unrelated question's score.
        final unrelatedScore = result
            .firstWhere((s) => s.question.id == 'unrelated')
            .score;
        final familyScore = result
            .firstWhere((s) => s.question.variantGroupId == 'g1')
            .score;
        expect(familyScore, greaterThan(unrelatedScore));
      });
    });
  });

  group('ReadinessScorer - mastery refresh', () {
    test('refreshes topic mastery from the service on every call', () async {
      final now = DateTime.now();
      final questions = [_createQ(id: 'q1', topicId: 't1')];
      final mastery = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.9,
            reviewUrgency: 0.1,
            accuracy: 0.8,
          ),
        ],
      );
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      final first = (await scorer.scoreQuestions(questions)).data!;
      final firstScore = first.first.score;
      expect(first.first.topicMastery?.readinessScore, 0.9);

      // A completed session updates mastery inside the service (Hive).
      mastery.allMastery = [
        MasteryState(
          studentId: 's1',
          topicId: 't1',
          lastAttempt: now,
          lastUpdated: now,
          readinessScore: 0.1,
          reviewUrgency: 0.9,
          accuracy: 0.2,
        ),
      ];

      final second = (await scorer.scoreQuestions(questions)).data!;
      // The updated mastery must be picked up without an app restart.
      expect(second.first.topicMastery?.readinessScore, 0.1);
      expect(second.first.score, greaterThan(firstScore));
      // Each scoring pass re-reads the service (no permanent cache latch).
      expect(mastery.initCalls, greaterThan(1));
    });

    test('concurrent scoring calls share one in-flight mastery load',
        () async {
      final now = DateTime.now();
      final mastery = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.9,
            reviewUrgency: 0.1,
            accuracy: 0.8,
          ),
        ],
      );
      mastery.topicReadGate = Completer<void>();
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      // Two scoring calls arrive while the first mastery load is pending.
      final first = scorer.scoreQuestions([_createQ(id: 'q1', topicId: 't1')]);
      final second = scorer.scoreQuestions([_createQ(id: 'q2', topicId: 't1')]);

      await Future<void>.delayed(Duration.zero);
      expect(mastery.topicReadCalls, 1,
          reason: 'the second caller must join the in-flight load, '
              'not start a duplicate read');

      mastery.topicReadGate!.complete();
      final results = await Future.wait([first, second]);

      expect(mastery.topicReadCalls, 1);
      for (final result in results) {
        expect(result.isSuccess, isTrue);
        // Both callers see the refreshed snapshot, not an empty map.
        expect(result.data!.first.topicMastery?.readinessScore, 0.9);
      }
    });

    test('drops topic mastery entries the service no longer returns',
        () async {
      final now = DateTime.now();
      final questions = [_createQ(id: 'q1', topicId: 't1')];
      final mastery = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.9,
            reviewUrgency: 0.1,
            accuracy: 0.8,
          ),
        ],
      );
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      final first = (await scorer.scoreQuestions(questions)).data!;
      expect(first.first.topicMastery, isNotNull);

      // The topic's mastery record is gone on the next read.
      mastery.allMastery = [];
      final second = (await scorer.scoreQuestions(questions)).data!;
      expect(second.first.topicMastery, isNull);
    });

    test('refreshes question mastery between calls', () async {
      final now = DateTime.now();
      final questions = [_createQ(id: 'q1', topicId: 't1')];
      final mastery = _FakeMasteryGraphService(
        allQuestionMastery: [
          QuestionMasteryState(
            studentId: 's1',
            questionId: 'q1',
            lastAttempt: now,
            masteryLevel: 0.9,
            confidenceHistory: const [5, 5, 5],
          ),
        ],
      );
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      final first = (await scorer.scoreQuestions(questions)).data!;
      final firstScore = first.first.score;
      expect(first.first.questionMastery?.confidenceHistory, [5, 5, 5]);

      // The student struggled on a later attempt: low confidence, stale.
      mastery.allQuestionMastery = [
        QuestionMasteryState(
          studentId: 's1',
          questionId: 'q1',
          lastAttempt: now.subtract(const Duration(days: 30)),
          masteryLevel: 0.2,
          confidenceHistory: const [1, 1, 1],
        ),
      ];

      final second = (await scorer.scoreQuestions(questions)).data!;
      expect(second.first.questionMastery?.confidenceHistory, [1, 1, 1]);
      expect(second.first.score, greaterThan(firstScore));
    });

    test('keeps the last good snapshot when the student id read fails',
        () async {
      final now = DateTime.now();
      final questions = [_createQ(id: 'q1', topicId: 't1')];
      final mastery = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.9,
            reviewUrgency: 0.1,
            accuracy: 0.8,
          ),
        ],
      );
      final studentId = _FakeStudentIdService('s1');
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: studentId,
      );

      final first = await scorer.scoreQuestions(questions);
      expect(first.data!.first.topicMastery?.readinessScore, 0.9);

      // The student-id box is unavailable on the next reload. A ''-scoped
      // query would succeed with an empty list and wipe the snapshot, so the
      // failure must be surfaced instead of read as an empty student id.
      studentId.fail = true;
      mastery.allMastery = [
        MasteryState(
          studentId: 's1',
          topicId: 't1',
          lastAttempt: now,
          lastUpdated: now,
          readinessScore: 0.1,
          reviewUrgency: 0.9,
          accuracy: 0.2,
        ),
      ];
      final second = await scorer.scoreQuestions(questions);
      expect(second.isFailure, isTrue);
      // No mastery read happened with a blank student id (topicReadCalls
      // counts only the first, successful load).
      expect(mastery.topicReadCalls, 1);

      // No latch: the next successful reload replaces the snapshot.
      studentId.fail = false;
      final third = await scorer.scoreQuestions(questions);
      expect(third.data!.first.topicMastery?.readinessScore, 0.1);
    });

    test('concurrent calls await the in-flight load instead of skipping it',
        () async {
      final now = DateTime.now();
      final questions = [_createQ(id: 'q1', topicId: 't1')];
      final mastery = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.9,
            reviewUrgency: 0.1,
            accuracy: 0.8,
          ),
        ],
      );
      final gate = Completer<void>();
      mastery.gate = gate;
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      // The second call arrives while the first load is still running: it
      // must share that load, not score against the empty maps.
      final first = scorer.scoreQuestions(questions);
      final second = scorer.scoreQuestions(questions);
      gate.complete();
      final results = await Future.wait([first, second]);

      expect(mastery.initCalls, 1);
      expect(results[0].data!.first.topicMastery?.readinessScore, 0.9);
      expect(results[1].data!.first.topicMastery?.readinessScore, 0.9);
    });

    test('reports a failed reload instead of scoring stale data silently',
        () async {
      final now = DateTime.now();
      final questions = [_createQ(id: 'q1', topicId: 't1')];
      final mastery = _FakeMasteryGraphService(
        allMastery: [
          MasteryState(
            studentId: 's1',
            topicId: 't1',
            lastAttempt: now,
            lastUpdated: now,
            readinessScore: 0.9,
            reviewUrgency: 0.1,
            accuracy: 0.8,
          ),
        ],
      );
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      final first = await scorer.scoreQuestions(questions);
      expect(first.isSuccess, isTrue);
      final firstScore = first.data!.first.score;

      // The next reload fails (e.g. box not open): the caller must see the
      // failure instead of a plausible-looking list scored from stale data.
      mastery.failAllMastery = true;
      final second = await scorer.scoreQuestions(questions);
      expect(second.isFailure, isTrue);
      expect(second.error, contains('box not open'));

      // No latch: a later successful reload scores again.
      mastery.failAllMastery = false;
      final third = await scorer.scoreQuestions(questions);
      expect(third.isSuccess, isTrue);
      expect(third.data!.first.score, closeTo(firstScore, 1e-9));
    });

    test('propagates the student-id failure without reading mastery',
        () async {
      final mastery = _FakeMasteryGraphService();
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FailingStudentIdService(),
      );

      final result = await scorer.scoreQuestions([_createQ()]);

      expect(result.isFailure, isTrue);
      expect(result.error, 'student id unavailable');
      expect(mastery.topicReadCalls, 0);
    });

    test('returns a failure when mastery init throws', () async {
      final mastery = _FakeMasteryGraphService(throwOnInit: true);
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      final result = await scorer.scoreQuestions([_createQ()]);

      expect(result.isFailure, isTrue);
      expect(result.error, contains('init boom'));
    });

    test('topicReadiness propagates the load failure', () async {
      final mastery = _FakeMasteryGraphService()..failAllMastery = true;
      final scorer = ReadinessScorer(
        masteryService: mastery,
        studentIdService: _FakeStudentIdService('s1'),
      );

      final result = await scorer.topicReadiness();

      expect(result.isFailure, isTrue);
      expect(result.error, contains('box not open'));
    });

    test('injected maps skip the service and succeed', () async {
      final mastery = _FakeMasteryGraphService(throwOnInit: true);
      final scorer = ReadinessScorer(
        topicMasteryMap: const {},
        masteryService: mastery,
        studentIdService: _FailingStudentIdService(),
      );

      final result = await scorer.scoreQuestions([_createQ()]);

      expect(result.isSuccess, isTrue);
      expect(mastery.initCalls, 0);
    });
  });
}

class _FakeMasteryGraphService extends MasteryGraphService {
  List<MasteryState> allMastery;
  List<QuestionMasteryState> allQuestionMastery;
  bool failAllMastery = false;
  bool throwOnInit = false;
  int initCalls = 0;
  int topicReadCalls = 0;

  /// When set, [getAllTopicMastery] parks until it completes - a slow fake
  /// that keeps the first load pending while concurrent callers arrive.
  Completer<void>? topicReadGate;

  /// When set, [init] waits for it so a test can hold a load in flight.
  Completer<void>? gate;

  _FakeMasteryGraphService({
    this.allMastery = const [],
    this.allQuestionMastery = const [],
    this.throwOnInit = false,
  }) : super();

  @override
  Future<Result<void>> init() async {
    initCalls++;
    final pending = gate;
    if (pending != null) await pending.future;
    if (throwOnInit) throw StateError('init boom');
    return Result.success(null);
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async {
    topicReadCalls++;
    final gate = topicReadGate;
    if (gate != null) await gate.future;
    if (failAllMastery) return Result.failure('box not open');
    return Result.success(allMastery);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAllQuestionMastery(
    String studentId,
  ) async {
    if (failAllMastery) return Result.failure('box not open');
    return Result.success(allQuestionMastery);
  }
}

class _FakeStudentIdService extends StudentIdService {
  final String _id;
  bool fail = false;

  _FakeStudentIdService(this._id);

  @override
  Result<String> getStudentId() =>
      fail ? Result.failure('student id box not open') : Result.success(_id);
}

class _FakeAttemptRepository extends AttemptRepository {
  List<StudentAttempt> attempts;

  _FakeAttemptRepository({this.attempts = const []});

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success(
      attempts.where((a) => a.studentId == studentId).toList(),
    );
  }
}

class _FailingStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.failure('student id unavailable');
}

Question _createQ({
  String id = 'q1',
  String subjectId = 'sub1',
  String topicId = 't1',
  int difficulty = 1,
  String variantGroupId = '',
  String? srDataJson,
}) {
  return Question(
    id: id,
    text: 'Sample question?',
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: topicId,
    difficulty: difficulty,
    variantGroupId: variantGroupId,
    createdAt: DateTime(2026, 5, 12),
    updatedAt: DateTime(2026, 5, 12),
    srDataJson: srDataJson,
  );
}
