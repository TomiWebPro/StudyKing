import '../../l10n/generated/app_localizations.dart';
import '../services/mastery_thresholds.dart';

/// Locale-independent token for display strings persisted in plan models.
///
/// Plan and roadmap models are stored in Hive, and the strings written into
/// them used to be already localized (`AppLocalizations` values captured at
/// generation time). Switching language then left existing plans in the old
/// language until they were regenerated (#3930). New rows store
/// `@plan:<key>[:<number>]` tokens instead and render sites resolve them with
/// the current [AppLocalizations]. Pre-fix rows keep their plain string and
/// are returned unchanged, so the change is backward compatible: the legacy
/// string fields remain readable as a fallback.
enum PlanTextKey {
  weekNumber,
  milestoneForWeek,
  syllabusTopics,
  masteryRequirement,
  planRestAndReview,
  planFocusRestAndReview,
  planGeneralReview,
  planFocusWeakAreas,
  planPracticeAndReview,
  planHighMastery,
  planGoodProgress,
  planDeveloping,
  planAtRisk,
  planNeedsAttention,
  planAccuracyLow,
  planReviewOverdue,
  planStreakLow,
  planPrerequisite,
  planBlocksDownstream,
  planNewSyllabusTopic,
  planPartOfSyllabusGoal,
  planRequiredForDependent,
  planWeakPerformance,
  planHighForgettingRisk,
}

/// Encodes and resolves locale-independent display tokens stored in the
/// plan/roadmap Hive models (see [PlanTextKey] and issue #3930).
///
/// Encoding is `@plan:<enum name>` with an optional integer argument after a
/// second colon (`@plan:weekNumber:2`). A stored value may combine a token
/// with plain text (for example a course-name prefix), so [resolve] replaces
/// every token inside the string and leaves the rest untouched.
abstract final class PlanText {
  static const String marker = '@plan:';

  /// A token ends at a non word/colon character, so `@plan:weekNumber:` or
  /// `@plan:weekNumber:2x` are treated as malformed and left untouched.
  static final RegExp _token = RegExp(r'@plan:([a-zA-Z]+)(?::(\d+))?(?![a-zA-Z0-9:])');

  /// Keys whose message takes a number; a token without one is malformed.
  static const Set<PlanTextKey> _numericKeys = {
    PlanTextKey.weekNumber,
    PlanTextKey.milestoneForWeek,
    PlanTextKey.syllabusTopics,
    PlanTextKey.planBlocksDownstream,
  };

  static String _encode(PlanTextKey key, [int? number]) =>
      '$marker${key.name}${number == null ? '' : ':$number'}';

  static String weekNumber(int number) =>
      _encode(PlanTextKey.weekNumber, number);

  static String milestoneForWeek(int number) =>
      _encode(PlanTextKey.milestoneForWeek, number);

  static String syllabusTopics(int count) =>
      _encode(PlanTextKey.syllabusTopics, count);

  static String masteryRequirement() =>
      _encode(PlanTextKey.masteryRequirement);

  static String planRestAndReview() =>
      _encode(PlanTextKey.planRestAndReview);

  static String planFocusRestAndReview() =>
      _encode(PlanTextKey.planFocusRestAndReview);

  static String planGeneralReview() => _encode(PlanTextKey.planGeneralReview);

  static String planFocusWeakAreas() =>
      _encode(PlanTextKey.planFocusWeakAreas);

  static String planPracticeAndReview() =>
      _encode(PlanTextKey.planPracticeAndReview);

  static String planHighMastery() => _encode(PlanTextKey.planHighMastery);

  static String planGoodProgress() => _encode(PlanTextKey.planGoodProgress);

  static String planDeveloping() => _encode(PlanTextKey.planDeveloping);

  static String planAtRisk() => _encode(PlanTextKey.planAtRisk);

  static String planNeedsAttention() =>
      _encode(PlanTextKey.planNeedsAttention);

  static String planAccuracyLow() => _encode(PlanTextKey.planAccuracyLow);

  static String planReviewOverdue() =>
      _encode(PlanTextKey.planReviewOverdue);

  static String planStreakLow() => _encode(PlanTextKey.planStreakLow);

  static String planPrerequisite() => _encode(PlanTextKey.planPrerequisite);

  static String planBlocksDownstream(int count) =>
      _encode(PlanTextKey.planBlocksDownstream, count);

  static String planNewSyllabusTopic() =>
      _encode(PlanTextKey.planNewSyllabusTopic);

  static String planPartOfSyllabusGoal() =>
      _encode(PlanTextKey.planPartOfSyllabusGoal);

  static String planRequiredForDependent() =>
      _encode(PlanTextKey.planRequiredForDependent);

  static String planWeakPerformance() =>
      _encode(PlanTextKey.planWeakPerformance);

  static String planHighForgettingRisk() =>
      _encode(PlanTextKey.planHighForgettingRisk);

  /// Recommendation reason token for a mastery state, replacing the
  /// previously persisted [AppLocalizations] sentence.
  static String recommendationReason({
    required double accuracy,
    required double reviewUrgency,
  }) {
    if (reviewUrgency > MasteryThresholds.urgentReviewThreshold) {
      return planAtRisk();
    }
    if (accuracy >= 0.9) return planHighMastery();
    if (accuracy >= 0.8) return planGoodProgress();
    if (accuracy >= 0.6) return planDeveloping();
    if (reviewUrgency > 0.7) return planAtRisk();
    return planNeedsAttention();
  }

  /// Focus token for a study day, replacing the previously persisted
  /// [AppLocalizations] label.
  static String focusLabel({
    required bool isEmpty,
    required double weakRatio,
  }) {
    if (isEmpty) return planGeneralReview();
    if (weakRatio > 0.5) return planFocusWeakAreas();
    return planPracticeAndReview();
  }

  /// True when [stored] contains at least one `@plan:` token.
  static bool containsDescriptor(String? stored) =>
      stored != null && _token.hasMatch(stored);

  /// Resolves every `@plan:` token in [stored] with [l10n].
  ///
  /// Plain legacy strings (pre-fix rows) and unknown tokens pass through
  /// unchanged; a null/empty value resolves to the empty string.
  static String resolve(String? stored, AppLocalizations l10n) {
    if (stored == null || stored.isEmpty) return '';
    if (!stored.contains(marker)) return stored;
    return stored.replaceAllMapped(_token, (match) {
      final key = PlanTextKey.values.asNameMap()[match.group(1)];
      if (key == null) return match.group(0)!;
      final number = int.tryParse(match.group(2) ?? '');
      if (_numericKeys.contains(key) && number == null) {
        return match.group(0)!;
      }
      return _resolve(key, number, l10n);
    });
  }

  static String _resolve(PlanTextKey key, int? number, AppLocalizations l10n) {
    final count = number ?? 0;
    return switch (key) {
      PlanTextKey.weekNumber => l10n.weekNumber(count),
      PlanTextKey.milestoneForWeek => l10n.milestoneForWeek(count),
      PlanTextKey.syllabusTopics => l10n.syllabusTopics(count),
      PlanTextKey.masteryRequirement => l10n.masteryRequirement,
      PlanTextKey.planRestAndReview => l10n.planRestAndReview,
      PlanTextKey.planFocusRestAndReview => l10n.planFocusRestAndReview,
      PlanTextKey.planGeneralReview => l10n.planGeneralReview,
      PlanTextKey.planFocusWeakAreas => l10n.planFocusWeakAreas,
      PlanTextKey.planPracticeAndReview => l10n.planPracticeAndReview,
      PlanTextKey.planHighMastery => l10n.planHighMastery,
      PlanTextKey.planGoodProgress => l10n.planGoodProgress,
      PlanTextKey.planDeveloping => l10n.planDeveloping,
      PlanTextKey.planAtRisk => l10n.planAtRisk,
      PlanTextKey.planNeedsAttention => l10n.planNeedsAttention,
      PlanTextKey.planAccuracyLow => l10n.planAccuracyLow,
      PlanTextKey.planReviewOverdue => l10n.planReviewOverdue,
      PlanTextKey.planStreakLow => l10n.planStreakLow,
      PlanTextKey.planPrerequisite => l10n.planPrerequisite,
      PlanTextKey.planBlocksDownstream => l10n.planBlocksDownstream(count),
      PlanTextKey.planNewSyllabusTopic => l10n.planNewSyllabusTopic,
      PlanTextKey.planPartOfSyllabusGoal => l10n.planPartOfSyllabusGoal,
      PlanTextKey.planRequiredForDependent => l10n.planRequiredForDependent,
      PlanTextKey.planWeakPerformance => l10n.planWeakPerformance,
      PlanTextKey.planHighForgettingRisk => l10n.planHighForgettingRisk,
    };
  }
}
