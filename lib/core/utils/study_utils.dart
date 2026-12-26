const double adherenceQuestionWeight = 0.6;
const double adherenceTimeWeight = 0.4;
const double adherenceMaxTimeScore = 1.5;
const double adherenceDefaultScore = 0.5;

/// Day-mean adherence below this marks a low-adherence day (streak
/// counts, regeneration prompts, plan-adjustment nudges).
const double lowAdherenceThreshold = 0.5;

/// Day-mean adherence below this marks a critically low day (same-day
/// workload redistribution, low-today feedback, low-day tallies).
const double criticalAdherenceThreshold = 0.3;

const double masteryLowAccuracy = 0.6;
const double masteryHighAccuracy = 0.9;
const int masteryStreakConsistency = 3;
const int masteryStreakHigh = 5;
const double masteryReviewUrgencyThreshold = 0.7;
const double masteryChallengeReadiness = 0.8;

const int defaultPlanDurationDays = 7;
const int defaultQuestionsPerDay = 15;
const double defaultMinutesPerDay = 30.0;
const int defaultMaxQuestionsPerTopic = 10;
const int defaultSessionDurationMinutes = 30;
const int lateNightHour = 22;
const int msPerSecond = 1000;
const int msPerMinute = 60000;

/// A dimension of daily plan adherence a record may or may not observe.
///
/// Focus mode observes minutes only, a quiz observes questions only, and
/// most activities observe both. Whether a dimension was observed is a
/// property of the record, never something to infer from a zero actual
/// (#1938).
enum AdherenceDimension { questions, minutes }

double calculateAdherenceScore({
  required int plannedQuestions,
  required int actualQuestions,
  required int plannedMinutes,
  required int actualMinutes,
  bool questionsReported = true,
  bool minutesReported = true,
}) {
  // Nothing planned means nothing to adhere to. A rest day (or a day
  // outside the plan) must never score as perfect adherence, or it
  // inflates averages and streaks just for existing (#520).
  if (plannedQuestions == 0 && plannedMinutes == 0) return 0.0;

  final questionScore = plannedQuestions > 0
      ? (actualQuestions / plannedQuestions).clamp(0.0, 1.0)
      : adherenceDefaultScore;
  final timeScore = plannedMinutes > 0
      ? (actualMinutes / plannedMinutes).clamp(0.0, adherenceMaxTimeScore)
      : adherenceDefaultScore;

  // Only weigh dimensions the record explicitly reports (#1938): a
  // dimension nobody observed is unknown, not zero, so it must not be
  // scored as if the student had done nothing. A reported zero stays a
  // real zero (a practice session with no answered question scores 0),
  // and a dimension with no plan target does not exist. Renormalize over
  // the weights that remain instead of guessing from the actual values.
  final questionWeight =
      questionsReported && plannedQuestions > 0 ? adherenceQuestionWeight : 0.0;
  final timeWeight =
      minutesReported && plannedMinutes > 0 ? adherenceTimeWeight : 0.0;

  final totalWeight = questionWeight + timeWeight;
  if (totalWeight == 0) return 0.0;

  return ((questionScore * questionWeight + timeScore * timeWeight) /
          totalWeight)
      .clamp(0.0, 1.0);
}
