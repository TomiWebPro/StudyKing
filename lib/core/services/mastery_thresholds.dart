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
}
