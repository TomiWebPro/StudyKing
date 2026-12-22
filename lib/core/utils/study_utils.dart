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

double calculateAdherenceScore({
  required int plannedQuestions,
  required int actualQuestions,
  required int plannedMinutes,
  required int actualMinutes,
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

  // Only weigh the dimensions the record actually reports (#1938). A
  // dimension with no plan target does not exist, and a zero actual on one
  // dimension while the other has activity means it was never reported
  // (focus mode records minutes only, a quiz records questions only):
  // scoring it as zero would make a perfect minutes-only day look like low
  // adherence. Renormalize over the remaining weights instead.
  var questionWeight = plannedQuestions > 0 ? adherenceQuestionWeight : 0.0;
  var timeWeight = plannedMinutes > 0 ? adherenceTimeWeight : 0.0;
  if (actualQuestions == 0 && actualMinutes > 0) questionWeight = 0.0;
  if (actualMinutes == 0 && actualQuestions > 0) timeWeight = 0.0;

  final totalWeight = questionWeight + timeWeight;
  if (totalWeight == 0) return 0.0;

  return ((questionScore * questionWeight + timeScore * timeWeight) /
          totalWeight)
      .clamp(0.0, 1.0);
}
