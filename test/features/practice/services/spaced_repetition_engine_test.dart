import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

void main() {
  group('SpacedRepetitionEngine.scheduleReview', () {
    const engine = SpacedRepetitionEngine();
    final now = DateTime(2026, 1, 1, 12, 0);

    test('a correct first review sets a 1-day interval and increments repetitions',
        () {
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
      );

      expect(result.updatedData.repetitions, 1);
      expect(result.updatedData.easeFactor, greaterThan(2.5));
      expect(result.updatedData.previousInterval,
          SpacedRepetitionEngine.initialInterval);
      expect(result.nextReview,
          now.add(SpacedRepetitionEngine.initialInterval));
      expect(result.nextReview.isAfter(now), isTrue);
    });

    test('an incorrect review resets repetitions to 0 and lowers ease factor',
        () {
      final correct = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
      );
      final easeAfterCorrect = correct.updatedData.easeFactor;

      final incorrect = engine.scheduleReview(
        questionId: 'q1',
        grade: 0,
        currentData: correct.updatedData,
        now: now,
      );

      expect(incorrect.updatedData.repetitions, 0);
      expect(incorrect.updatedData.easeFactor, lessThan(easeAfterCorrect));
      expect(incorrect.updatedData.easeFactor,
          greaterThanOrEqualTo(SpacedRepetitionEngine.minEaseFactor));
    });

    test('ease factor never drops below the configured minimum', () {
      QuestionSRData data = const QuestionSRData(easeFactor: 1.3);
      for (var i = 0; i < 5; i++) {
        data = engine
            .scheduleReview(
              questionId: 'q1',
              grade: 0,
              currentData: data,
              now: now,
            )
            .updatedData;
      }
      expect(data.easeFactor, SpacedRepetitionEngine.minEaseFactor);
    });

    test('ease factor floors at a caller-supplied minEaseFactor (#2773)', () {
      const data = QuestionSRData(easeFactor: 1.4);
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 3,
        currentData: data,
        now: now,
        minEaseFactor: 2.0,
      );
      expect(result.updatedData.easeFactor, 2.0);
    });

    test('correct reviews grow the interval via SM-2 after the second repetition',
        () {
      final first = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
      );
      expect(first.updatedData.previousInterval,
          SpacedRepetitionEngine.initialInterval);

      final second = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        currentData: first.updatedData,
        now: now,
      );
      expect(second.updatedData.previousInterval,
          SpacedRepetitionEngine.secondInterval);
      expect(second.updatedData.repetitions, 2);

      final third = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        currentData: second.updatedData,
        now: now,
      );
      // interval = prevInterval * easeFactor (> prevInterval since ease > 1)
      final expectedMs = (SpacedRepetitionEngine.secondInterval.inMilliseconds *
              second.updatedData.easeFactor)
          .round();
      expect(third.updatedData.previousInterval!.inMilliseconds, expectedMs);
      expect(third.updatedData.previousInterval!.inMilliseconds,
          greaterThan(SpacedRepetitionEngine.secondInterval.inMilliseconds));
    });

    test('grades are clamped to the 0-5 range', () {
      final low = engine.scheduleReview(
        questionId: 'q1',
        grade: -10,
        now: now,
      );
      final high = engine.scheduleReview(
        questionId: 'q1',
        grade: 99,
        now: now,
      );
      expect(low.updatedData.repetitions, 0);
      expect(high.updatedData.repetitions, 1);
      expect(low.updatedData.reviewLog.single.grade, 0);
      expect(high.updatedData.reviewLog.single.grade, 5);
    });

    test('a just-reviewed item is not due today', () {
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 5,
        now: now,
      );
      expect(engine.isConceptDue([result.updatedData], now: now), isFalse);
    });

    test('interval growth is capped at maxInterval after many correct reviews',
        () {
      QuestionSRData data = const QuestionSRData();
      for (var i = 0; i < 30; i++) {
        final result = engine.scheduleReview(
          questionId: 'q1',
          grade: 5,
          currentData: data,
          now: now,
        );
        expect(result.updatedData.previousInterval,
            lessThanOrEqualTo(SpacedRepetitionEngine.maxInterval));
        data = result.updatedData;
      }
      // After enough correct reviews the interval saturates at the cap
      // rather than growing indefinitely toward multi-year gaps.
      expect(data.previousInterval,
          SpacedRepetitionEngine.maxInterval);
      expect(data.reviewLog, hasLength(30));
    });

    test('review log is capped at maxReviewLogEntries keeping the latest',
        () {
      const cap = SpacedRepetitionEngine.maxReviewLogEntries;
      QuestionSRData data = const QuestionSRData();
      SM2Result? last;
      for (var i = 0; i < cap + 25; i++) {
        last = engine.scheduleReview(
          questionId: 'q1',
          grade: 5,
          currentData: data,
          now: now.add(Duration(days: i)),
        );
        data = last.updatedData;
      }
      expect(data.reviewLog, hasLength(cap));
      expect(data.reviewLog.last.nextReview, last!.nextReview);
      expect(data.reviewLog.last.grade, 5);
    });
  });

  group('SpacedRepetitionEngine.computeRecallProbability', () {
    const engine = SpacedRepetitionEngine();
    final now = DateTime(2026, 1, 1, 12, 0);

    test('returns 1.0 when there is no scheduling data yet', () {
      expect(
          engine.computeRecallProbability(
              data: const QuestionSRData(), now: now),
          1.0);
    });

    test('recall is ~1.0 immediately after review and ~0.5 at the interval', () {
      final data = QuestionSRData(
        repetitions: 1,
        easeFactor: 2.5,
        previousInterval: const Duration(days: 1),
        lastReview: now,
      );
      expect(engine.computeRecallProbability(data: data, now: now), closeTo(1.0, 0.001));

      final elapsed = now.add(const Duration(days: 1));
      expect(engine.computeRecallProbability(data: data, now: elapsed),
          closeTo(0.5, 0.01));
    });
  });

  group('SpacedRepetitionEngine.mapConfidenceToGrade', () {
    const engine = SpacedRepetitionEngine();

    test('maps a correct, high-confidence answer to the top grade', () {
      expect(engine.mapConfidenceToGrade(isCorrect: true, confidence: 4), 5);
      expect(engine.mapConfidenceToGrade(isCorrect: true, confidence: 5), 5);
    });

    test('maps an incorrect, low-confidence answer to the bottom grade', () {
      expect(engine.mapConfidenceToGrade(isCorrect: false, confidence: 1), 0);
      expect(engine.mapConfidenceToGrade(isCorrect: false, confidence: 2), 0);
    });

    test('maps an incorrect, mid-confidence answer to grade 1 or 2', () {
      expect(engine.mapConfidenceToGrade(isCorrect: false, confidence: 3), 1);
      expect(engine.mapConfidenceToGrade(isCorrect: false, confidence: 4), 2);
    });
  });

  group('SpacedRepetitionEngine.migrateFromLegacy', () {
    const engine = SpacedRepetitionEngine();
    final now = DateTime(2026, 1, 1, 12, 0);

    test('a far-future legacy next review seeds a strong schedule', () {
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: now.add(const Duration(days: 10)),
        legacyLastReview: now.subtract(const Duration(days: 2)),
        totalAttempts: 3,
        accuracy: 0.9,
        now: now,
      );
      expect(result.updatedData.repetitions, greaterThanOrEqualTo(3));
      expect(result.updatedData.easeFactor, 2.5);
      expect(result.nextReview.isAfter(now), isTrue);
    });

    test('low legacy accuracy resets the schedule', () {
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: now.add(const Duration(days: 10)),
        legacyLastReview: now.subtract(const Duration(days: 2)),
        totalAttempts: 5,
        accuracy: 0.2,
        now: now,
      );
      expect(result.updatedData.repetitions, 0);
      expect(result.updatedData.previousInterval, isNull);
    });

    test('a 7-calendar-day window spanning a spring-forward seeds the strong branch',
        () {
      final reviewTime = DateTime(2026, 3, 27, 12, 0);
      // 7 calendar days later at 11:00 — 167 elapsed
      // hours (one 23h DST day inside the window).
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: DateTime(2026, 4, 3, 11, 0),
        legacyLastReview: reviewTime.subtract(const Duration(days: 2)),
        totalAttempts: 3,
        accuracy: 0.9,
        now: reviewTime,
      );
      // >= 7 calendar-day branch: repetitions max(3, 3),
      // ease 2.5, 7-day interval, next review 7 days out.
      expect(result.updatedData.repetitions, 3);
      expect(result.updatedData.easeFactor, 2.5);
      expect(result.updatedData.previousInterval,
          const Duration(days: 7));
      expect(result.nextReview,
          reviewTime.add(const Duration(days: 7)));
    });

    test('a legacy review due later today is preserved, not made due immediately',
        () {
      // Later the same calendar day: _calendarDayDiff == 0, which
      // previously fell through to the reset branch (due immediately).
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: now.add(const Duration(hours: 4)),
        legacyLastReview: now.subtract(const Duration(days: 2)),
        totalAttempts: 9,
        accuracy: 0.9,
        now: now,
      );
      expect(result.updatedData.repetitions, 3);
      expect(result.updatedData.easeFactor, 2.0);
      expect(result.updatedData.previousInterval,
          const Duration(days: 1));
      expect(result.nextReview.isAfter(now), isTrue);
      expect(result.nextReview, now.add(const Duration(days: 1)));
      expect(engine.isConceptDue([result.updatedData], now: now), isFalse);
    });

    test('a 1-calendar-day window spanning a spring-forward seeds the 1-day branch',
        () {
      final reviewTime = DateTime(2026, 3, 27, 12, 0);
      // 1 calendar day later at 11:00 — 23 elapsed hours.
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: DateTime(2026, 3, 28, 11, 0),
        legacyLastReview: reviewTime.subtract(const Duration(days: 2)),
        totalAttempts: 3,
        accuracy: 0.9,
        now: reviewTime,
      );
      // >= 1 calendar-day branch: repetitions max(1, 3 ~/ 3),
      // ease 2.0, 1-day interval, next review 1 day out.
      expect(result.updatedData.repetitions, 1);
      expect(result.updatedData.easeFactor, 2.0);
      expect(result.updatedData.previousInterval,
          const Duration(days: 1));
      expect(result.nextReview,
          reviewTime.add(const Duration(days: 1)));
    });
  });

  group('ReviewLogEntry serialization', () {
    test('round-trips through JSON', () {
      final entry = ReviewLogEntry(
        questionId: 'q1',
        timestamp: DateTime(2026, 1, 1),
        grade: 4,
        easeFactor: 2.6,
        interval: const Duration(days: 6),
        nextReview: DateTime(2026, 1, 7),
      );
      final json = entry.toJson();
      final restored = ReviewLogEntry.fromJson(json).data!;
      expect(restored.questionId, entry.questionId);
      expect(restored.grade, entry.grade);
      expect(restored.easeFactor, entry.easeFactor);
      expect(restored.interval, entry.interval);
      expect(restored.nextReview, entry.nextReview);
    });

    test('returns a failure Result for each essential field instead of throwing',
        () {
      final valid = ReviewLogEntry(
        questionId: 'q1',
        timestamp: DateTime(2026, 1, 1),
        grade: 4,
        easeFactor: 2.6,
        interval: const Duration(days: 6),
        nextReview: DateTime(2026, 1, 7),
      ).toJson();

      final missingQuestionId = Map<String, dynamic>.from(valid)
        ..remove('questionId');
      final cases = <String, Map<String, dynamic>>{
        'questionId': missingQuestionId,
        'grade': Map<String, dynamic>.from(valid)..['grade'] = 'five',
        'timestamp': Map<String, dynamic>.from(valid)
          ..['timestamp'] = 'not-a-date',
        'nextReview': Map<String, dynamic>.from(valid)
          ..['nextReview'] = 'not-a-date',
      };

      for (final entry in cases.entries) {
        final result = ReviewLogEntry.fromJson(entry.value);
        expect(result.isFailure, isTrue,
            reason: '${entry.key} should fail to parse');
        expect(result.error, contains(entry.key));
      }
    });
  });

  group('QuestionSRData serialization', () {
    const engine = SpacedRepetitionEngine();
    final now = DateTime(2026, 1, 1, 12, 0);

    test('round-trips all fields including reviewLog', () {
      final scheduled = engine.scheduleReview(
        questionId: 'q1',
        grade: 4,
        now: now,
      );
      final data = scheduled.updatedData;

      // Persist as a JSON string (mirrors srDataJson storage on disk), reload.
      final reloaded = QuestionSRData.fromJson(
        jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
      );

      expect(reloaded.repetitions, data.repetitions);
      expect(reloaded.easeFactor, data.easeFactor);
      expect(reloaded.previousInterval, data.previousInterval);
      expect(reloaded.lastReview, data.lastReview);
      expect(reloaded.reviewLog, isNotEmpty);
      expect(reloaded.reviewLog.length, data.reviewLog.length);
      expect(reloaded.reviewLog.single.questionId, 'q1');
      expect(reloaded.reviewLog.single.nextReview, data.reviewLog.single.nextReview);
    });

    test(
        'persisted reviewLog drives identical scheduling decisions after reload',
        () {
      final scheduled = engine.scheduleReview(
        questionId: 'q1',
        grade: 4,
        now: now,
      );
      final reloaded = QuestionSRData.fromJson(
        jsonDecode(jsonEncode(scheduled.updatedData.toJson()))
            as Map<String, dynamic>,
      );

      // variantGroupNextReview reads reviewLog.last.nextReview when present,
      // so it must yield the persisted next-review date, not a +1d fallback.
      expect(engine.variantGroupNextReview([reloaded]), scheduled.nextReview);

      // isConceptDue: just reviewed -> not due now; past next-review -> due.
      expect(engine.isConceptDue([reloaded], now: now), isFalse);
      expect(
        engine.isConceptDue(
          [reloaded],
          now: scheduled.nextReview.add(const Duration(days: 1)),
        ),
        isTrue,
      );
    });

    test(
        'one malformed log entry is skipped while SM-2 state and the rest '
        'of the log survive', () {
      final payload = <String, dynamic>{
        'r': 3,
        'ef': 2.2,
        'pi': 6 * 24 * 60 * 60 * 1000,
        'lr': 1700000000000,
        'log': [
          {
            'questionId': 'q1',
            'timestamp': '2026-01-01T12:00:00.000',
            'grade': 4,
            'easeFactor': 2.6,
            'intervalMs': 86400000,
            'nextReview': '2026-01-02T12:00:00.000',
          },
          'not-a-map',
          {
            'questionId': 'q1',
            'timestamp': 'not-a-date',
            'grade': 4,
            'easeFactor': 2.6,
            'intervalMs': 86400000,
            'nextReview': '2026-01-02T12:00:00.000',
          },
          {
            'timestamp': '2026-01-01T12:00:00.000',
            'grade': 'five',
            'easeFactor': 2.6,
            'intervalMs': 86400000,
            'nextReview': '2026-01-02T12:00:00.000',
          },
          {
            'questionId': 'q1',
            'timestamp': '2026-01-03T12:00:00.000',
            'grade': 5,
            'easeFactor': 2.8,
            'intervalMs': 518400000,
            'nextReview': '2026-01-09T12:00:00.000',
          },
        ],
      };

      var data = const QuestionSRData();
      expect(() => data = QuestionSRData.fromJson(payload), returnsNormally);
      expect(data.repetitions, 3);
      expect(data.easeFactor, 2.2);
      expect(data.previousInterval,
          const Duration(days: 6));
      expect(data.lastReview,
          DateTime.fromMillisecondsSinceEpoch(1700000000000));
      expect(data.reviewLog, hasLength(2));
      expect(data.reviewLog.first.grade, 4);
      expect(data.reviewLog.last.grade, 5);
      expect(data.reviewLog.last.nextReview,
          DateTime(2026, 1, 9, 12, 0));
    });

    test('fromJson tolerates a non-list log and keeps the scalar fields', () {
      final data = QuestionSRData.fromJson({
        'r': 2,
        'ef': 2.0,
        'pi': 86400000,
        'lr': 1700000000000,
        'log': 'corrupt',
      });
      expect(data.repetitions, 2);
      expect(data.easeFactor, 2.0);
      expect(data.reviewLog, isEmpty);
    });

    test('fromJson tolerates double-encoded numeric fields without throwing',
        () {
      final payload = jsonDecode(
        '{"r":3.0,"ef":2,"pi":86400000.0,"lr":1700000000000.0,'
        '"log":[{"questionId":"q1","timestamp":"2026-01-01T12:00:00.000",'
        '"grade":4.0,"easeFactor":2,"intervalMs":86400000.0,'
        '"nextReview":"2026-01-02T12:00:00.000"}]}',
      ) as Map<String, dynamic>;

      var data = const QuestionSRData();
      expect(() => data = QuestionSRData.fromJson(payload), returnsNormally);
      expect(data.repetitions, 3);
      expect(data.easeFactor, 2.0);
      expect(data.previousInterval, const Duration(days: 1));
      expect(data.lastReview,
          DateTime.fromMillisecondsSinceEpoch(1700000000000));
      expect(data.reviewLog.single.grade, 4);
      expect(data.reviewLog.single.easeFactor, 2.0);
      expect(data.reviewLog.single.interval, const Duration(days: 1));
    });

    test('persisted reviewLog is capped keeping the latest entries', () {
      const cap = SpacedRepetitionEngine.maxReviewLogEntries;
      final entries = [
        for (var i = 0; i < cap + 25; i++)
          ReviewLogEntry(
            questionId: 'q1',
            timestamp: DateTime(2026, 1, 1).add(Duration(days: i)),
            grade: 4,
            easeFactor: 2.5,
            interval: const Duration(days: 1),
            nextReview: DateTime(2026, 1, 2).add(Duration(days: i)),
          ),
      ];
      final data = QuestionSRData(reviewLog: entries);

      final persisted = data.toJson()['log'] as List<dynamic>;
      expect(persisted, hasLength(cap));
      final reloaded = QuestionSRData.fromJson(data.toJson());
      expect(reloaded.reviewLog, hasLength(cap));
      // Scheduling still uses the latest entry correctly.
      expect(reloaded.reviewLog.last.nextReview, entries.last.nextReview);
      expect(engine.variantGroupNextReview([reloaded]),
          entries.last.nextReview);
    });

    test('fromJson tolerates legacy payloads without a reviewLog', () {
      final legacy = jsonDecode('{"r":1,"ef":2.5,"pi":86400000,"lr":1700000000000}')
          as Map<String, dynamic>;
      final data = QuestionSRData.fromJson(legacy);
      expect(data.repetitions, 1);
      expect(data.easeFactor, 2.5);
      expect(data.reviewLog, isEmpty);
    });
  });

  group('SpacedRepetitionEngine log-less scheduling', () {
    const engine = SpacedRepetitionEngine();
    final now = DateTime(2026, 1, 1, 12, 0);

    test('log-less data with lastReview+interval is not due before the interval',
        () {
      final data = QuestionSRData(
        repetitions: 2,
        previousInterval: const Duration(days: 60),
        lastReview: now.subtract(const Duration(days: 1)),
      );

      expect(engine.isConceptDue([data], now: now), isFalse);
      expect(
        engine.variantGroupNextReview([data], now: now),
        now.subtract(const Duration(days: 1)).add(const Duration(days: 60)),
      );
    });

    test('log-less data past its stored interval is due', () {
      final data = QuestionSRData(
        repetitions: 2,
        previousInterval: const Duration(days: 6),
        lastReview: now.subtract(const Duration(days: 7)),
      );

      expect(engine.isConceptDue([data], now: now), isTrue);
    });

    test('never-practiced data is still due immediately', () {
      const data = QuestionSRData();

      expect(engine.isConceptDue([data], now: now), isTrue);
      expect(engine.isConceptDue([], now: now), isTrue);
    });
  });

  group('QuestionSRData.copyWith', () {
    test('copies every field and can clear previousInterval', () {
      final logEntry = ReviewLogEntry(
        questionId: 'q1',
        timestamp: DateTime(2026, 1, 1),
        grade: 4,
        easeFactor: 2.6,
        interval: const Duration(days: 6),
        nextReview: DateTime(2026, 1, 7),
      );
      final data = QuestionSRData(
        repetitions: 2,
        easeFactor: 2.1,
        previousInterval: const Duration(days: 3),
        lastReview: DateTime(2026, 1, 2),
        reviewLog: [logEntry],
      );

      final copy = data.copyWith();
      expect(copy.repetitions, data.repetitions);
      expect(copy.easeFactor, data.easeFactor);
      expect(copy.previousInterval, data.previousInterval);
      expect(copy.lastReview, data.lastReview);
      expect(copy.reviewLog, data.reviewLog);

      final cleared = data.copyWith(clearPreviousInterval: true);
      expect(cleared.previousInterval, isNull);
      expect(cleared.repetitions, data.repetitions);
    });
  });

  group('SpacedRepetitionEngine default clock', () {
    const engine = SpacedRepetitionEngine();

    test('scheduleReview defaults now to the current time', () {
      final before = DateTime.now().subtract(const Duration(seconds: 1));
      final result = engine.scheduleReview(questionId: 'q1', grade: 4);
      expect(result.nextReview.isAfter(before), isTrue);
    });

    test('scheduleReview falls back to the initial interval when none stored',
        () {
      final data = QuestionSRData(repetitions: 2);
      final result = engine.scheduleReview(
        questionId: 'q1',
        grade: 4,
        currentData: data,
        now: DateTime(2026, 1, 1),
      );
      // 1 day (initial-interval fallback) × ease 2.5 → 2.5 days.
      expect(result.updatedData.previousInterval,
          const Duration(days: 2, hours: 12));
    });

    test('migrateFromLegacy defaults now to the current time', () {
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: null,
        legacyLastReview: null,
        totalAttempts: 0,
        accuracy: 0,
      );
      expect(result.updatedData.repetitions, 0);
      expect(result.updatedData.previousInterval, isNull);
    });

    test('computeRecallProbability defaults now to the current time', () {
      final data = QuestionSRData(
        previousInterval: const Duration(days: 10),
        lastReview: DateTime.now().subtract(const Duration(days: 5)),
      );
      final probability = engine.computeRecallProbability(data: data);
      expect(probability, greaterThan(0.0));
      expect(probability, lessThan(1.0));
    });

    test('isConceptDue defaults now to the current time', () {
      final data = QuestionSRData(
        previousInterval: const Duration(days: 1),
        lastReview: DateTime.now().subtract(const Duration(days: 2)),
      );
      expect(engine.isConceptDue([data]), isTrue);
    });
  });

  group('SpacedRepetitionEngine.migrateFromLegacy mid-range window', () {
    const engine = SpacedRepetitionEngine();

    test('a 3-6 calendar-day window seeds the 2-repetition branch', () {
      final now = DateTime(2026, 1, 1, 12, 0);
      final result = engine.migrateFromLegacy(
        questionId: 'q1',
        legacyNextReview: now.add(const Duration(days: 4)),
        legacyLastReview: now,
        totalAttempts: 5,
        accuracy: 0.9,
        now: now,
      );
      expect(result.updatedData.repetitions, 2); // max(2, 5 ~/ 2)
      expect(result.updatedData.easeFactor, 2.2);
      expect(result.updatedData.previousInterval, const Duration(days: 4));
    });
  });

  group('SpacedRepetitionEngine.variantGroupRecallProbability', () {
    const engine = SpacedRepetitionEngine();
    final now = DateTime(2026, 1, 10, 12);

    test('is 1.0 for an empty family', () {
      expect(engine.variantGroupRecallProbability([], now: now), 1.0);
    });

    test('returns the lowest recall probability across variants', () {
      final strong = QuestionSRData(
        previousInterval: const Duration(days: 30),
        lastReview: now.subtract(const Duration(days: 1)),
      );
      final weak = QuestionSRData(
        previousInterval: const Duration(days: 2),
        lastReview: now.subtract(const Duration(days: 2)),
      );
      final probability =
          engine.variantGroupRecallProbability([strong, weak], now: now);
      expect(probability,
          engine.computeRecallProbability(data: weak, now: now));
      expect(probability,
          lessThan(engine.computeRecallProbability(data: strong, now: now)));
    });

    test('variantGroupNextReview returns the earliest review of the family',
        () {
      final later = QuestionSRData(
        previousInterval: const Duration(days: 10),
        lastReview: now,
      );
      final earlier = QuestionSRData(
        previousInterval: const Duration(days: 2),
        lastReview: now,
      );
      expect(engine.variantGroupNextReview([later, earlier], now: now),
          now.add(const Duration(days: 2)));
    });
  });

  group('ReviewLogEntry.fromJson legacy encodings', () {
    test('coerces string numerics and defaults missing optional fields', () {
      final result = ReviewLogEntry.fromJson({
        'questionId': 'q1',
        'timestamp': '2026-01-01T12:00:00.000',
        'grade': '4',
        'easeFactor': '2.6',
        'nextReview': '2026-01-02T12:00:00.000',
      });
      expect(result.isSuccess, isTrue);
      expect(result.data!.grade, 4);
      expect(result.data!.easeFactor, 2.6);
      expect(result.data!.interval, Duration.zero);
    });
  });

  group('QuestionSRData.fromJson legacy scalars', () {
    test('parses an ISO string lastReview and defaults missing scalars', () {
      final data = QuestionSRData.fromJson({
        'lr': '2026-01-01T12:00:00.000',
      });
      expect(data.repetitions, 0);
      expect(data.easeFactor, 2.5);
      expect(data.previousInterval, isNull);
      expect(data.lastReview, DateTime(2026, 1, 1, 12));
    });
  });
}
