import '../data/models/mastery_state_model.dart';

/// Canonical mastery-threshold semantics shared by planning, tutoring,
/// dependency and workload code.
///
/// A score counts as "mastered" when it reaches [defaultThreshold]. Code
/// that only has a [MasteryLevel] can use [scoreForLevel] or
/// [isLevelMastered], which document the score each level represents,
/// instead of comparing enum indexes: an index comparison silently encodes
/// one particular threshold and ignores any configured one.
class MasteryThresholds {
  const MasteryThresholds._();

  /// The single default "mastered" threshold used across the app.
  static const double defaultThreshold = 0.8;

  /// Representative mastery score for each level, mirroring the accuracy
  /// gates in `MasteryCalculationService`: developing starts at 0.6,
  /// proficient at 0.8 and expert at 0.9.
  static const Map<MasteryLevel, double> levelScores = {
    MasteryLevel.novice: 0.0,
    MasteryLevel.browsing: 0.3,
    MasteryLevel.developing: 0.6,
    MasteryLevel.proficient: 0.8,
    MasteryLevel.expert: 0.9,
  };

  /// The mastery score represented by [level].
  static double scoreForLevel(MasteryLevel level) => levelScores[level] ?? 0.0;

  /// Whether [score] reaches [threshold] (default [defaultThreshold]).
  static bool isMastered(double score, {double threshold = defaultThreshold}) =>
      score >= threshold;

  /// Whether [level]'s representative score reaches [threshold].
  static bool isLevelMastered(
    MasteryLevel level, {
    double threshold = defaultThreshold,
  }) =>
      scoreForLevel(level) >= threshold;

  /// Above this review urgency a review goes before everything else, whatever
  /// the accuracy. Shared by the class and the reason of a recommendation, so
  /// an overdue topic is not praised as "good progress" (#1703).
  static const double urgentReviewThreshold = 0.8;

  /// Minimum attempts before a state's accuracy counts as evidence.
  ///
  /// Mirrors the evidence bar of `MasteryCalculationService`'s level gate:
  /// one correct answer (accuracy 1.0, one attempt) is not mastery, and a
  /// restored state can carry accuracy with zero attempts.
  static const int defaultMinAttempts = 5;

  /// Whether [state] is mastered: accuracy at [threshold] backed by at
  /// least [minAttempts] attempts.
  ///
  /// Prefer this over [isMastered] whenever a [MasteryState] is available.
  /// Raw accuracy alone lets a single lucky answer complete a topic and
  /// satisfy its dependents, while the level gate already requires
  /// `totalAttempts >= 5`.
  static bool isStateMastered(
    MasteryState state, {
    double threshold = defaultThreshold,
    int minAttempts = defaultMinAttempts,
  }) =>
      state.accuracy >= threshold && state.totalAttempts >= minAttempts;
}
