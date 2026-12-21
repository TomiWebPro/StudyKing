import 'dart:math' as math;

import 'package:studyking/core/data/models/student_attempt_model.dart';

/// How long one practice question takes the student - either observed from
/// real attempts or the documented assumption used for new learners.
class QuestionPace {
  /// Samples needed before an observed pace counts as trustworthy. Below
  /// this the estimate is still used, but the UI must label it as provisional.
  static const int minObservedSamples = 10;

  /// Assumed time per question when there is no usable attempt data.
  static const double fallbackMinutesPerQuestion = 1.5;

  static const double minMinutesPerQuestion = 0.1;
  static const double maxMinutesPerQuestion = 15.0;

  final double minutesPerQuestion;

  /// Standard error of [minutesPerQuestion]; 0 for the fallback.
  final double standardErrorMinutes;

  /// Number of attempts the pace was derived from (0 for the fallback).
  final int sampleSize;

  const QuestionPace({
    required this.minutesPerQuestion,
    this.standardErrorMinutes = 0.0,
    this.sampleSize = 0,
  });

  const QuestionPace.fallback()
      : minutesPerQuestion = fallbackMinutesPerQuestion,
        standardErrorMinutes = 0.0,
        sampleSize = 0;

  /// Whether there is enough data to call this the student's real pace.
  bool get isObserved => sampleSize >= minObservedSamples;

  /// Fastest plausible pace (fewest minutes per question).
  double get fastMinutesPerQuestion =>
      (minutesPerQuestion - standardErrorMinutes).clamp(
        minMinutesPerQuestion,
        maxMinutesPerQuestion,
      );

  /// Slowest plausible pace (most minutes per question).
  double get slowMinutesPerQuestion =>
      (minutesPerQuestion + standardErrorMinutes).clamp(
        minMinutesPerQuestion,
        maxMinutesPerQuestion,
      );
}

/// A lessons-remaining range derived from remaining questions, the lesson
/// duration the student asked for and the pace they actually work at.
class LessonsRange {
  final int minLessons;
  final int maxLessons;

  /// True when the inputs cannot support an estimate at all.
  final bool isUnknown;

  /// True when the pace was not observed yet (new learner / sparse data),
  /// so the UI must label the underlying assumption.
  final bool paceIsAssumed;

  final int paceSampleSize;
  final int lessonDurationMinutes;

  const LessonsRange({
    required this.minLessons,
    required this.maxLessons,
    this.isUnknown = false,
    this.paceIsAssumed = false,
    this.paceSampleSize = 0,
    this.lessonDurationMinutes = 0,
  });

  const LessonsRange.unknown({
    this.paceIsAssumed = false,
    this.paceSampleSize = 0,
    this.lessonDurationMinutes = 0,
  })  : minLessons = 0,
        maxLessons = 0,
        isUnknown = true;

  /// Whether the estimate is a range rather than a single number.
  bool get isRange => !isUnknown && maxLessons > minLessons;

  @override
  bool operator ==(Object other) =>
      other is LessonsRange &&
      other.minLessons == minLessons &&
      other.maxLessons == maxLessons &&
      other.isUnknown == isUnknown &&
      other.paceIsAssumed == paceIsAssumed &&
      other.paceSampleSize == paceSampleSize &&
      other.lessonDurationMinutes == lessonDurationMinutes;

  @override
  int get hashCode => Object.hash(
        minLessons,
        maxLessons,
        isUnknown,
        paceIsAssumed,
        paceSampleSize,
        lessonDurationMinutes,
      );
}

/// Turns the student's observed question pace plus the lesson duration they
/// asked for into questions-per-lesson and a lessons-remaining range.
///
/// This is the single place where "questions" become "lessons": the workload
/// estimator and the mastery remaining-lessons estimator both convert their
/// question counts through [lessonsForQuestions] so a 15-minute and a
/// 60-minute lesson can never yield the same lesson count for the same
/// remaining questions.
class LessonPaceEstimator {
  const LessonPaceEstimator();

  /// Map key of the pace aggregated across all subjects.
  static const String allSubjectsKey = '__all_subjects__';

  /// Observed pace per subject id, plus the aggregate under
  /// [allSubjectsKey]. Attempts with a non-positive duration are ignored and
  /// single samples are capped at [QuestionPace.maxMinutesPerQuestion] so one
  /// idle tab cannot dominate the mean. A subject seen only with invalid
  /// samples gets the fallback pace rather than a missing entry.
  Map<String, QuestionPace> estimatePaces(Iterable<StudentAttempt> attempts) {
    final bySubject = <String, List<int>>{};
    final all = <int>[];
    const maxSampleMs = QuestionPace.maxMinutesPerQuestion * 60000;
    for (final attempt in attempts) {
      final samples = bySubject[attempt.subjectId] ??= <int>[];
      final timeSpentMs = attempt.timeSpentMs;
      if (timeSpentMs <= 0) continue;
      final capped = math.min(timeSpentMs, maxSampleMs.round());
      all.add(capped);
      samples.add(capped);
    }
    final paces = <String, QuestionPace>{
      for (final entry in bySubject.entries) entry.key: _paceFrom(entry.value),
    };
    paces[allSubjectsKey] = _paceFrom(all);
    return paces;
  }

  static QuestionPace _paceFrom(List<int> durationsMs) {
    if (durationsMs.isEmpty) return const QuestionPace.fallback();
    final minutes = durationsMs.map((ms) => ms / 60000.0).toList();
    final mean = minutes.reduce((a, b) => a + b) / minutes.length;

    var standardError = 0.0;
    if (minutes.length > 1) {
      var variance = 0.0;
      for (final sample in minutes) {
        variance += (sample - mean) * (sample - mean);
      }
      variance /= (minutes.length - 1);
      standardError = math.sqrt(variance / minutes.length);
    }

    return QuestionPace(
      minutesPerQuestion: mean.clamp(
        QuestionPace.minMinutesPerQuestion,
        QuestionPace.maxMinutesPerQuestion,
      ),
      standardErrorMinutes: standardError,
      sampleSize: minutes.length,
    );
  }

  /// Whole questions that fit in one lesson of [lessonDurationMinutes] at
  /// [pace]. Returns 0 when the duration is not positive.
  int questionsPerLesson({
    required int lessonDurationMinutes,
    required QuestionPace pace,
  }) {
    if (lessonDurationMinutes <= 0) return 0;
    final minutesPerQuestion = pace.minutesPerQuestion.isFinite &&
            pace.minutesPerQuestion > 0
        ? pace.minutesPerQuestion.clamp(
            QuestionPace.minMinutesPerQuestion,
            QuestionPace.maxMinutesPerQuestion,
          )
        : QuestionPace.fallbackMinutesPerQuestion;
    // Floor: the count must actually fit inside the lesson.
    final count = (lessonDurationMinutes / minutesPerQuestion).floor();
    return count.clamp(1, 1000);
  }

  /// Lessons needed to work through [remainingQuestions] at [pace] for a
  /// lesson of [lessonDurationMinutes].
  ///
  /// The range spans the pace's standard error: a faster pace fits more
  /// questions per lesson (fewer lessons), a slower one fits fewer. With the
  /// fallback pace (no spread) the range collapses to a single value.
  LessonsRange lessonsForQuestions({
    required int remainingQuestions,
    required int lessonDurationMinutes,
    required QuestionPace pace,
  }) {
    if (remainingQuestions < 0 || lessonDurationMinutes <= 0) {
      return LessonsRange.unknown(
        paceIsAssumed: !pace.isObserved,
        paceSampleSize: pace.sampleSize,
        lessonDurationMinutes: lessonDurationMinutes,
      );
    }
    final fastestQuestionsPerLesson = questionsPerLesson(
      lessonDurationMinutes: lessonDurationMinutes,
      pace: QuestionPace(
        minutesPerQuestion: pace.fastMinutesPerQuestion,
        sampleSize: pace.sampleSize,
      ),
    );
    final slowestQuestionsPerLesson = questionsPerLesson(
      lessonDurationMinutes: lessonDurationMinutes,
      pace: QuestionPace(
        minutesPerQuestion: pace.slowMinutesPerQuestion,
        sampleSize: pace.sampleSize,
      ),
    );
    final minLessons = _ceilDiv(remainingQuestions, fastestQuestionsPerLesson);
    final maxLessons = _ceilDiv(remainingQuestions, slowestQuestionsPerLesson);
    return LessonsRange(
      minLessons: math.min(minLessons, maxLessons),
      maxLessons: math.max(minLessons, maxLessons),
      paceIsAssumed: remainingQuestions > 0 && !pace.isObserved,
      paceSampleSize: pace.sampleSize,
      lessonDurationMinutes: lessonDurationMinutes,
    );
  }

  static int _ceilDiv(int value, int divisor) {
    if (value <= 0) return 0;
    if (divisor <= 0) return 0;
    return (value + divisor - 1) ~/ divisor;
  }
}
