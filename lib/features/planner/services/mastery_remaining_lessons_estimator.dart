import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/lesson_pace_estimator.dart';
import 'package:studyking/core/utils/logger.dart';

/// Input signals used to estimate how many lessons remain before a single
/// topic is considered mastered.
class RemainingLessonsTopicInput {
  final MasteryLevel masteryLevel;
  final double accuracy;
  final double reviewUrgency;
  final double forgettingRisk;
  final int weakSubtopics;
  final int dueQuestionCount;

  const RemainingLessonsTopicInput({
    required this.masteryLevel,
    this.accuracy = 0.0,
    this.reviewUrgency = 0.0,
    this.forgettingRisk = 0.0,
    this.weakSubtopics = 0,
    this.dueQuestionCount = 0,
  });

  factory RemainingLessonsTopicInput.fromMasteryState(
    MasteryState state, {
    int dueQuestionCount = 0,
  }) {
    return RemainingLessonsTopicInput(
      masteryLevel: state.masteryLevel,
      accuracy: state.accuracy,
      reviewUrgency: state.reviewUrgency,
      forgettingRisk: state.forgettingRisk,
      weakSubtopics: state.weakSubtopics.length,
      dueQuestionCount: dueQuestionCount,
    );
  }
}

/// Result of a remaining-lessons estimation for a topic or a whole subject.
class RemainingLessonsEstimate {
  /// Whole number of lessons still required to reach mastery.
  final int lessonsRemaining;

  /// How close the student already is to mastery, in the range 0.0..1.0.
  final double masteryProgress;

  /// Range around [lessonsRemaining] from the observed-pace uncertainty.
  /// Both equal [lessonsRemaining] when no duration/pace was supplied.
  final int lessonsRemainingMin;
  final int lessonsRemainingMax;

  /// True when the question pace was assumed (new learner / sparse data).
  final bool paceIsAssumed;
  final int paceSampleSize;

  const RemainingLessonsEstimate(
    this.lessonsRemaining,
    this.masteryProgress, {
    int? lessonsRemainingMin,
    int? lessonsRemainingMax,
    this.paceIsAssumed = false,
    this.paceSampleSize = 0,
  })  : lessonsRemainingMin = lessonsRemainingMin ?? lessonsRemaining,
        lessonsRemainingMax = lessonsRemainingMax ?? lessonsRemaining;

  @override
  bool operator ==(Object other) =>
      other is RemainingLessonsEstimate &&
      other.lessonsRemaining == lessonsRemaining &&
      other.masteryProgress == masteryProgress &&
      other.lessonsRemainingMin == lessonsRemainingMin &&
      other.lessonsRemainingMax == lessonsRemainingMax &&
      other.paceIsAssumed == paceIsAssumed &&
      other.paceSampleSize == paceSampleSize;

  @override
  int get hashCode => Object.hash(lessonsRemaining, masteryProgress,
      lessonsRemainingMin, lessonsRemainingMax, paceIsAssumed, paceSampleSize);
}

/// Deterministic estimator for the relative number of lessons remaining until
/// a topic or subject reaches mastery.
///
/// The estimate is derived from three independent signal families:
///  1. current [MasteryLevel] (how many level transitions are still ahead),
///  2. spaced-repetition / weak signals (due questions, weak subtopics,
///     low accuracy, high review urgency, high forgetting risk),
///  3. syllabus coverage (topics that have no mastery record yet).
///
/// Because the formula is purely arithmetic over its inputs it is fully
/// deterministic: identical inputs always produce an identical estimate.
class MasteryRemainingLessonsEstimator {
  static final Logger _logger =
      const Logger('MasteryRemainingLessonsEstimator');

  /// Baseline lessons assumed for each mastery-level transition.
  static const int lessonsPerMasteryLevel = 4;

  /// Lessons added per weak subtopic that still needs consolidation.
  static const int lessonsPerWeakSubtopic = 1;

  /// Spaced-repetition questions that map onto one review lesson.
  static const int questionsPerLesson = 5;

  static const int correctiveLessonsForLowAccuracy = 2;
  static const int correctiveLessonsForHighReviewUrgency = 1;
  static const int correctiveLessonsForHighForgettingRisk = 1;

  /// Index of the fully-mastered level ([MasteryLevel.expert]).
  static const int maxMasteryIndex = 4;

  MasteryRemainingLessonsEstimator();

  /// Estimate the lessons remaining for a single topic.
  ///
  /// [lessonDurationMinutes] and [pace] route the due-question term through
  /// the shared [LessonPaceEstimator] so the same remaining questions never
  /// map to the same lesson count for a 15-minute and a 60-minute lesson.
  /// With the defaults the historical 5-questions-per-lesson assumption is
  /// kept.
  static Result<RemainingLessonsEstimate> estimateForTopic(
      RemainingLessonsTopicInput input, {
    int lessonDurationMinutes = 0,
    QuestionPace pace = const QuestionPace.fallback(),
  }) {
    try {
      final levelIndex = input.masteryLevel.index;
      if (levelIndex < 0 || levelIndex > maxMasteryIndex) {
        return Result.failure(
          'MasteryRemainingLessonsEstimator.estimateForTopic: '
          'invalid mastery level index $levelIndex',
        );
      }

      final remainingLevels =
          (maxMasteryIndex - levelIndex).clamp(0, maxMasteryIndex);
      final baseLessons = remainingLevels * lessonsPerMasteryLevel;

      final weakLessons =
          (input.weakSubtopics < 0 ? 0 : input.weakSubtopics) *
              lessonsPerWeakSubtopic;
      final dueRange = _dueLessonsRange(
        input.dueQuestionCount,
        lessonDurationMinutes: lessonDurationMinutes,
        pace: pace,
      );
      final lowAccuracyLessons = (input.accuracy > 0.0 && input.accuracy < 0.6)
          ? correctiveLessonsForLowAccuracy
          : 0;
      final reviewLessons = input.reviewUrgency > 0.7
          ? correctiveLessonsForHighReviewUrgency
          : 0;
      final forgettingLessons = input.forgettingRisk > 0.7
          ? correctiveLessonsForHighForgettingRisk
          : 0;

      final corrective = weakLessons +
          dueRange.maxLessons +
          lowAccuracyLessons +
          reviewLessons +
          forgettingLessons;
      final correctiveMin = weakLessons +
          dueRange.minLessons +
          lowAccuracyLessons +
          reviewLessons +
          forgettingLessons;

      // An already-mastered topic only needs corrective (review) lessons;
      // everything below expert needs the full level progression plus any
      // corrective lessons identified above.
      final lessonsRemaining = levelIndex >= maxMasteryIndex
          ? corrective
          : baseLessons + corrective;
      final lessonsRemainingMin = levelIndex >= maxMasteryIndex
          ? correctiveMin
          : baseLessons + correctiveMin;

      final progress = _computeProgress(levelIndex, input.accuracy);

      return Result.success(
        RemainingLessonsEstimate(
          lessonsRemaining,
          progress,
          lessonsRemainingMin: lessonsRemainingMin,
          lessonsRemainingMax: lessonsRemaining,
          paceIsAssumed:
              input.dueQuestionCount > 0 && dueRange.paceIsAssumed,
          paceSampleSize:
              input.dueQuestionCount > 0 ? dueRange.paceSampleSize : 0,
        ),
      );
    } catch (e) {
      _logger.w('Failed to estimate topic remaining lessons', e);
      return Result.failure(
        'MasteryRemainingLessonsEstimator.estimateForTopic: $e',
      );
    }
  }

  /// Due questions converted to a lesson range: through the shared pace when a
  /// duration is supplied, otherwise through the historical assumption.
  static LessonsRange _dueLessonsRange(
    int dueQuestionCount, {
    required int lessonDurationMinutes,
    required QuestionPace pace,
  }) {
    if (lessonDurationMinutes <= 0) {
      final lessons = _safeLessonsFromQuestions(dueQuestionCount);
      return LessonsRange(minLessons: lessons, maxLessons: lessons);
    }
    return const LessonPaceEstimator().lessonsForQuestions(
      remainingQuestions: dueQuestionCount,
      lessonDurationMinutes: lessonDurationMinutes,
      pace: pace,
    );
  }

  /// Estimate the lessons remaining across a whole subject.
  ///
  /// [syllabusTopicCount] lets the estimator account for syllabus coverage:
  /// topics that have no mastery record yet are counted as uncovered and
  /// assumed to start from [MasteryLevel.novice].
  static Result<RemainingLessonsEstimate> estimateForSubject(
    List<RemainingLessonsTopicInput> topics, {
    int syllabusTopicCount = 0,
    int lessonDurationMinutes = 0,
    QuestionPace pace = const QuestionPace.fallback(),
  }) {
    try {
      var total = 0;
      var totalMin = 0;
      var paceAssumed = false;
      var paceSample = 0;
      var progressSum = 0.0;

      for (final topic in topics) {
        final result = estimateForTopic(
          topic,
          lessonDurationMinutes: lessonDurationMinutes,
          pace: pace,
        );
        if (result.isFailure) return Result.failure(result.error);
        total += result.data!.lessonsRemaining;
        totalMin += result.data!.lessonsRemainingMin;
        paceAssumed = paceAssumed || result.data!.paceIsAssumed;
        if (result.data!.paceSampleSize > paceSample) {
          paceSample = result.data!.paceSampleSize;
        }
        progressSum += result.data!.masteryProgress;
      }

      final covered = topics.length;
      final uncovered =
          (syllabusTopicCount - covered).clamp(0, 1 << 30);
      // Each uncovered topic starts at novice, so it needs the full climb.
      final uncoveredLessons = uncovered * (maxMasteryIndex * lessonsPerMasteryLevel);
      total += uncoveredLessons;
      totalMin += uncoveredLessons;

      // Mastery records can outlive their topics, so the syllabus count may
      // be below the number of records that were summed (#1740).
      final progressDenominator =
          syllabusTopicCount > covered ? syllabusTopicCount : covered;
      final avgProgress = progressDenominator > 0
          ? (progressSum / progressDenominator).clamp(0.0, 1.0)
          : 0.0;

      return Result.success(RemainingLessonsEstimate(
        total,
        avgProgress,
        lessonsRemainingMin: totalMin,
        lessonsRemainingMax: total,
        paceIsAssumed: paceAssumed,
        paceSampleSize: paceSample,
      ));
    } catch (e) {
      _logger.w('Failed to estimate subject remaining lessons', e);
      return Result.failure(
        'MasteryRemainingLessonsEstimator.estimateForSubject: $e',
      );
    }
  }

  static int _safeLessonsFromQuestions(int count) {
    if (count <= 0) return 0;
    return (count / questionsPerLesson).ceil();
  }

  static double _computeProgress(int levelIndex, double accuracy) {
    final safeAccuracy = accuracy.clamp(0.0, 1.0);
    // Blend the discrete level with within-level accuracy so progress is
    // smooth rather than jumping only at level thresholds.
    final raw = (levelIndex + safeAccuracy) / (maxMasteryIndex + 1);
    return raw.clamp(0.0, 1.0);
  }
}
