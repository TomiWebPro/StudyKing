import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';

class MasteryCalculationService {
  MasteryCalculationService({Clock? clock}) : _clock = clock ?? SystemClock();

  final Clock _clock;

  MasteryState recordAttempt({
    required MasteryState current,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
  }) {
    final totalAttempts = current.totalAttempts + 1;
    final correctAttempts = current.correctAttempts + (isCorrect ? 1 : 0);

    final averageTimeMs =
        (current.averageTimeMs * (totalAttempts - 1) + timeSpentMs) / totalAttempts;

    // Confidence is a self-reported observation on a 1-5 scale; 0 means it
    // was not observed (e.g. an in-class answer nobody rated). Missing
    // observations stay out of the history so they cannot drag the average
    // down as if the student had reported zero confidence (#3312). The
    // question-level state guards the same way.
    var recentConfidence = current.recentConfidence;
    if (confidence > 0) {
      recentConfidence = [...current.recentConfidence, confidence];
      if (recentConfidence.length > 20) recentConfidence.removeAt(0);
    }

    final recentAccuracyVal = isCorrect ? 1.0 : 0.0;
    final recentAccuracy = [...current.recentAccuracy, recentAccuracyVal];
    if (recentAccuracy.length > 20) recentAccuracy.removeAt(0);

    int currentStreak;
    int bestStreak;
    if (isCorrect) {
      currentStreak = current.currentStreak + 1;
      bestStreak = currentStreak > current.bestStreak ? currentStreak : current.bestStreak;
    } else {
      currentStreak = 0;
      bestStreak = current.bestStreak;
    }

    final now = _clock.now();
    // A first-ever attempt has no history: a never-attempted state carries
    // the epoch sentinel in lastAttempt (#2450), not a real timestamp.
    // Score it as attempted now so forgetting risk, readiness recency and
    // review urgency start from a fresh attempt instead of maximum
    // staleness. Any real lastAttempt (even an old one) is kept as-is.
    final lastAttempt = current.lastAttempt.isAfter(MasteryState.neverAttempted)
        ? current.lastAttempt
        : now;

    final weakSubtopics = [...current.weakSubtopics];
    if (subtopicId != null && !isCorrect && !weakSubtopics.contains(subtopicId)) {
      weakSubtopics.add(subtopicId);
    }

    final accuracy = _updateAccuracy(correctAttempts, totalAttempts);
    final confidenceTrend = _updateConfidenceTrend(recentConfidence);
    final speedTrend = _updateSpeedTrend(averageTimeMs);
    final forgettingRisk = _updateForgettingRisk(accuracy, lastAttempt, now);
    final masteryLevel = _updateMasteryLevel(accuracy, currentStreak, totalAttempts);
    final readinessScore = _updateReadinessScore(
      accuracy,
      currentStreak,
      confidenceTrend,
      lastAttempt,
      now,
    );
    final reviewUrgency = _updateReviewUrgency(forgettingRisk, lastAttempt, now);

    return MasteryState(
      studentId: current.studentId,
      topicId: current.topicId,
      subjectId: current.subjectId,
      accuracy: accuracy,
      confidenceTrend: confidenceTrend,
      speedTrend: speedTrend,
      forgettingRisk: forgettingRisk,
      totalAttempts: totalAttempts,
      correctAttempts: correctAttempts,
      averageTimeMs: averageTimeMs,
      lastAttempt: now,
      lastUpdated: now,
      currentStreak: currentStreak,
      bestStreak: bestStreak,
      recentConfidence: recentConfidence,
      recentAccuracy: recentAccuracy,
      masteryLevel: masteryLevel,
      readinessScore: readinessScore,
      reviewUrgency: reviewUrgency,
      weakSubtopics: weakSubtopics,
    );
  }

  double _updateAccuracy(int correctAttempts, int totalAttempts) {
    if (totalAttempts == 0) return 0.0;
    return correctAttempts / totalAttempts;
  }

  double _updateConfidenceTrend(List<int> recentConfidence) {
    if (recentConfidence.isEmpty) return 0.5;
    return recentConfidence.reduce((a, b) => a + b) / recentConfidence.length / 5.0;
  }

  static const Duration _expectedTimePerQuestion = Duration(minutes: 1);

  double _updateSpeedTrend(double averageTimeMs) {
    final expectedTimeMs = _expectedTimePerQuestion.inMilliseconds.toDouble();
    if (averageTimeMs > 0) {
      return (expectedTimeMs / averageTimeMs).clamp(0.0, 1.0);
    }
    return 0.5;
  }

  double _updateForgettingRisk(double accuracy, DateTime lastAttempt, DateTime now) {
    final daysSinceLastAttempt = calendarDaysBetween(now, lastAttempt);
    final retentionDecay = accuracy * (1 - (daysSinceLastAttempt / 30.0).clamp(0.0, 1.0));
    return 1 - retentionDecay;
  }

  MasteryLevel _updateMasteryLevel(double accuracy, int currentStreak, int totalAttempts) {
    if (accuracy >= 0.9 && currentStreak >= 5 && totalAttempts >= 10) {
      return MasteryLevel.expert;
    } else if (accuracy >= 0.8 && totalAttempts >= 5) {
      return MasteryLevel.proficient;
    } else if (accuracy >= 0.6 && totalAttempts >= 3) {
      return MasteryLevel.developing;
    } else if (totalAttempts >= 1) {
      return MasteryLevel.browsing;
    } else {
      return MasteryLevel.novice;
    }
  }

  double _recencyScore(DateTime lastAttempt, DateTime now) {
    final daysSince = calendarDaysBetween(now, lastAttempt);
    if (daysSince == 0) return 1.0;
    if (daysSince <= 1) return 0.9;
    if (daysSince <= 3) return 0.7;
    if (daysSince <= 7) return 0.5;
    if (daysSince <= 14) return 0.3;
    return 0.1;
  }

  double _updateReadinessScore(
    double accuracy,
    int currentStreak,
    double confidenceTrend,
    DateTime lastAttempt,
    DateTime now,
  ) {
    const accuracyWeight = 0.4;
    const streakWeight = 0.2;
    const confidenceWeight = 0.2;
    const recencyWeight = 0.2;

    final streakNorm = (currentStreak / 10.0).clamp(0.0, 1.0);
    final recencyScore = _recencyScore(lastAttempt, now);

    return (accuracy * accuracyWeight) +
        (streakNorm * streakWeight) +
        (confidenceTrend * confidenceWeight) +
        (recencyScore * recencyWeight);
  }

  double _updateReviewUrgency(double forgettingRisk, DateTime lastAttempt, DateTime now) {
    final daysSinceAttempt = calendarDaysBetween(now, lastAttempt);
    // Shared with the read-time path (MasteryState.reviewUrgencyAt) so the
    // urgency persisted here and the urgency scored later use one set of
    // bands (#1351).
    return MasteryState.reviewUrgencyFor(daysSinceAttempt, forgettingRisk);
  }
}
