import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/services/lesson_pace_estimator.dart';

StudentAttempt _attempt({
  required int timeSpentMs,
  String subjectId = 'subj-1',
  String studentId = 's1',
  int index = 0,
}) {
  return StudentAttempt(
    id: 'a-$subjectId-$index',
    studentId: studentId,
    questionId: 'q-$index',
    subjectId: subjectId,
    timeSpentMs: timeSpentMs,
    timestamp: DateTime(2026, 12, 1),
  );
}

void main() {
  const estimator = LessonPaceEstimator();

  group('LessonPaceEstimator.questionsPerLesson', () {
    test('scales with the requested duration at a fixed pace', () {
      const pace = QuestionPace(minutesPerQuestion: 2.0);

      final short = estimator.questionsPerLesson(
        lessonDurationMinutes: 15,
        pace: pace,
      );
      final long = estimator.questionsPerLesson(
        lessonDurationMinutes: 60,
        pace: pace,
      );

      expect(short, 7); // floor(15 / 2) = 7
      expect(long, 30); // 60 / 2
      expect(long, greaterThan(short));
    });

    test('returns 0 for a non-positive duration', () {
      expect(
        estimator.questionsPerLesson(
          lessonDurationMinutes: 0,
          pace: const QuestionPace.fallback(),
        ),
        0,
      );
    });
  });

  group('LessonPaceEstimator.lessonsForQuestions', () {
    test('both durations differ at a fixed pace', () {
      const pace = QuestionPace(minutesPerQuestion: 2.0);

      final short = estimator.lessonsForQuestions(
        remainingQuestions: 40,
        lessonDurationMinutes: 15,
        pace: pace,
      );
      final long = estimator.lessonsForQuestions(
        remainingQuestions: 40,
        lessonDurationMinutes: 60,
        pace: pace,
      );

      // 40 questions: 6 lessons of 7 questions vs 2 lessons of 30.
      expect(short.minLessons, 6);
      expect(short.maxLessons, 6);
      expect(long.minLessons, 2);
      expect(long.maxLessons, 2);
      expect(long.minLessons, lessThan(short.minLessons));
    });

    test('fallback pace is a point estimate flagged as assumed', () {
      final range = estimator.lessonsForQuestions(
        remainingQuestions: 40,
        lessonDurationMinutes: 30,
        pace: const QuestionPace.fallback(),
      );

      expect(range.isUnknown, isFalse);
      expect(range.isRange, isFalse);
      expect(range.paceIsAssumed, isTrue);
      expect(range.paceSampleSize, 0);
      expect(range.lessonDurationMinutes, 30);
      // 30 / 1.5 = 20 questions per lesson -> 2 lessons.
      expect(range.minLessons, 2);
      expect(range.maxLessons, 2);
    });

    test('returns unknown for a non-positive duration', () {
      final range = estimator.lessonsForQuestions(
        remainingQuestions: 40,
        lessonDurationMinutes: 0,
        pace: const QuestionPace.fallback(),
      );

      expect(range.isUnknown, isTrue);
      expect(range.minLessons, 0);
      expect(range.maxLessons, 0);
    });

    test('returns unknown for a negative question count', () {
      final range = estimator.lessonsForQuestions(
        remainingQuestions: -1,
        lessonDurationMinutes: 30,
        pace: const QuestionPace.fallback(),
      );

      expect(range.isUnknown, isTrue);
    });

    test('zero remaining questions is a known empty range', () {
      final range = estimator.lessonsForQuestions(
        remainingQuestions: 0,
        lessonDurationMinutes: 30,
        pace: const QuestionPace.fallback(),
      );

      expect(range.isUnknown, isFalse);
      expect(range.minLessons, 0);
      expect(range.maxLessons, 0);
    });

    test('widens the range when the observed pace varies', () {
      // Two very different samples -> large standard error.
      final paces = estimator.estimatePaces([
        _attempt(timeSpentMs: 30 * 1000, index: 0),
        _attempt(timeSpentMs: 150 * 1000, index: 1),
        _attempt(timeSpentMs: 30 * 1000, index: 2),
        _attempt(timeSpentMs: 150 * 1000, index: 3),
      ]);
      final pace = paces[LessonPaceEstimator.allSubjectsKey]!;

      final range = estimator.lessonsForQuestions(
        remainingQuestions: 40,
        lessonDurationMinutes: 30,
        pace: pace,
      );

      expect(pace.standardErrorMinutes, greaterThan(0));
      expect(range.isRange, isTrue);
      expect(range.maxLessons, greaterThan(range.minLessons));
    });
  });

  group('LessonPaceEstimator.estimatePaces', () {
    test('derives the observed pace from attempt durations', () {
      final paces = estimator.estimatePaces([
        for (var i = 0; i < 12; i++) _attempt(timeSpentMs: 90 * 1000, index: i),
      ]);
      final pace = paces[LessonPaceEstimator.allSubjectsKey]!;

      expect(pace.minutesPerQuestion, closeTo(1.5, 1e-9));
      expect(pace.sampleSize, 12);
      expect(pace.isObserved, isTrue);
    });

    test('computes the standard error of the mean', () {
      // Minutes 0.5, 2.5, 0.5, 2.5 -> mean 1.5, sample variance 4/3,
      // standard error sqrt((4/3) / 4) = sqrt(1/3).
      final paces = estimator.estimatePaces([
        _attempt(timeSpentMs: 30 * 1000, index: 0),
        _attempt(timeSpentMs: 150 * 1000, index: 1),
        _attempt(timeSpentMs: 30 * 1000, index: 2),
        _attempt(timeSpentMs: 150 * 1000, index: 3),
      ]);
      final pace = paces[LessonPaceEstimator.allSubjectsKey]!;

      expect(pace.minutesPerQuestion, closeTo(1.5, 1e-9));
      expect(pace.standardErrorMinutes, closeTo(0.5773502691896258, 1e-9));
    });

    test('observed threshold is a sample-count boundary', () {
      QuestionPace paceWith(int samples) => estimator
          .estimatePaces([
            for (var i = 0; i < samples; i++)
              _attempt(timeSpentMs: 60 * 1000, index: i),
          ])[LessonPaceEstimator.allSubjectsKey]!;

      expect(paceWith(9).isObserved, isFalse);
      expect(paceWith(10).isObserved, isTrue);
    });

    test('a subject with only invalid samples gets the fallback pace', () {
      final paces = estimator.estimatePaces([
        _attempt(timeSpentMs: 0, subjectId: 'empty', index: 0),
      ]);

      expect(paces['empty'], isNotNull);
      expect(paces['empty']!.sampleSize, 0);
    });

    test('sparse data keeps the pace but marks it provisional', () {
      final paces = estimator.estimatePaces([
        for (var i = 0; i < 3; i++) _attempt(timeSpentMs: 60 * 1000, index: i),
      ]);
      final pace = paces[LessonPaceEstimator.allSubjectsKey]!;

      expect(pace.minutesPerQuestion, closeTo(1.0, 1e-9));
      expect(pace.sampleSize, 3);
      expect(pace.isObserved, isFalse);

      final range = estimator.lessonsForQuestions(
        remainingQuestions: 10,
        lessonDurationMinutes: 30,
        pace: pace,
      );
      expect(range.paceIsAssumed, isTrue);
    });

    test('empty attempts fall back to the documented assumption', () {
      final paces = estimator.estimatePaces(const []);
      final pace = paces[LessonPaceEstimator.allSubjectsKey]!;

      expect(pace.minutesPerQuestion, QuestionPace.fallbackMinutesPerQuestion);
      expect(pace.sampleSize, 0);
      expect(pace.isObserved, isFalse);
    });

    test('isolates pace between subjects', () {
      final paces = estimator.estimatePaces([
        for (var i = 0; i < 10; i++)
          _attempt(timeSpentMs: 60 * 1000, subjectId: 'fast', index: i),
        for (var i = 0; i < 10; i++)
          _attempt(timeSpentMs: 240 * 1000, subjectId: 'slow', index: i),
      ]);

      expect(paces['fast']!.minutesPerQuestion, closeTo(1.0, 1e-9));
      expect(paces['slow']!.minutesPerQuestion, closeTo(4.0, 1e-9));
      // The aggregate sits between the two, not equal to either.
      final all = paces[LessonPaceEstimator.allSubjectsKey]!;
      expect(all.minutesPerQuestion, greaterThan(1.0));
      expect(all.minutesPerQuestion, lessThan(4.0));
    });

    test('ignores non-positive samples and caps idle outliers', () {
      final paces = estimator.estimatePaces([
        _attempt(timeSpentMs: 0, index: 0),
        _attempt(timeSpentMs: -5, index: 1),
        _attempt(timeSpentMs: 60 * 60 * 1000, index: 2), // one idle hour
      ]);
      final pace = paces[LessonPaceEstimator.allSubjectsKey]!;

      expect(pace.sampleSize, 1);
      expect(pace.minutesPerQuestion, QuestionPace.maxMinutesPerQuestion);
    });

    test('never divides by a zero-minute pace', () {
      expect(
        estimator.questionsPerLesson(
          lessonDurationMinutes: 30,
          pace: const QuestionPace(minutesPerQuestion: 0),
        ),
        20,
      );
      expect(
        estimator.questionsPerLesson(
          lessonDurationMinutes: 30,
          pace: const QuestionPace(minutesPerQuestion: double.nan),
        ),
        20,
      );
    });
  });
}
