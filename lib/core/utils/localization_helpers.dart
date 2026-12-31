import '../../l10n/generated/app_localizations.dart';
import '../errors/data_failure.dart';
import '../services/mastery_thresholds.dart';

String badgeName(String badgeId, AppLocalizations l10n) {
  return switch (badgeId) {
    'first_attempt' => l10n.badgeFirstStepName,
    'century' => l10n.badgeCenturyClubName,
    'accuracy_gold' => l10n.badgeAccuracyGoldName,
    'daily_streak' => l10n.badgeDailyScholarName,
    'ten_hours' => l10n.badgeDedicatedLearnerName,
    'week_streak' => l10n.badgeWeeklyWarriorName,
    _ => badgeId,
  };
}

String badgeDescription(String badgeId, AppLocalizations l10n) {
  return switch (badgeId) {
    'first_attempt' => l10n.badgeFirstStepDesc,
    'century' => l10n.badgeCenturyClubDesc,
    'accuracy_gold' => l10n.badgeAccuracyGoldDesc,
    'daily_streak' => l10n.badgeDailyScholarDesc,
    'ten_hours' => l10n.badgeDedicatedLearnerDesc,
    'week_streak' => l10n.badgeWeeklyWarriorDesc,
    _ => '',
  };
}

/// Accepts a nullable [AppLocalizations] and falls back to the English
/// strings (mirroring the `l10n?.key ?? 'fallback'` pattern) so callers
/// that run before localization is available never crash.
String planRecommendationReason(
  double accuracy,
  double reviewUrgency,
  AppLocalizations? l10n,
) {
  if (reviewUrgency > MasteryThresholds.urgentReviewThreshold) {
    return l10n?.planAtRisk ?? 'At risk — review overdue';
  }
  if (accuracy >= 0.9) {
    return l10n?.planHighMastery ?? 'High mastery — ready to advance';
  }
  if (accuracy >= 0.8) {
    return l10n?.planGoodProgress ?? 'Good progress — maintain consistency';
  }
  if (accuracy >= 0.6) {
    return l10n?.planDeveloping ?? 'Developing — needs more practice';
  }
  if (reviewUrgency > 0.7) {
    return l10n?.planAtRisk ?? 'At risk — review overdue';
  }
  return l10n?.planNeedsAttention ?? 'Needs attention — focus on fundamentals';
}

String planFocusLabel({
  required bool isEmpty,
  required double weakRatio,
  required AppLocalizations? l10n,
}) {
  if (isEmpty) return l10n?.planGeneralReview ?? 'General review';
  if (weakRatio > 0.5) {
    return l10n?.planFocusWeakAreas ?? 'Focus on weak areas';
  }
  return l10n?.planPracticeAndReview ?? 'Practice and review';
}

/// Renders a structured data-layer [failure] in the user's language.
///
/// The data layer only returns codes and parameters; this is the UI
/// boundary where they become text. Sizes are formatted with the active
/// locale so comma-decimal languages read `25,0MB`.
String dataFailureMessage(DataFailure failure, AppLocalizations l10n) {
  return switch (failure.code) {
    DataFailureCode.storageNotOpen ||
    DataFailureCode.storageInit ||
    DataFailureCode.storagePut ||
    DataFailureCode.storageGet ||
    DataFailureCode.storageGetAll ||
    DataFailureCode.storageDelete ||
    DataFailureCode.storageMigrationFailed =>
      l10n.dataFailureStorage,
    DataFailureCode.duplicateNudge ||
    DataFailureCode.adherenceReadFailed ||
    DataFailureCode.parentTopicNotFound =>
      l10n.dataFailureInvalidData,
    DataFailureCode.nudgeDailyCapReached =>
      l10n.dataFailureNudgeCap(failure.params['cap'] as int? ?? 0),
    DataFailureCode.fileReadFailed => l10n.dataFailureFileUnreadable,
    DataFailureCode.invalidDocument => l10n.dataFailureInvalidFile,
    DataFailureCode.noTextFound => l10n.dataFailureNoText,
    DataFailureCode.ocrEngineUnavailable ||
    DataFailureCode.llmUnavailable =>
      l10n.dataFailureServiceUnavailable,
    DataFailureCode.ocrEngineFailed ||
    DataFailureCode.llmFailed ||
    DataFailureCode.audioChunkFailed =>
      l10n.dataFailureServiceFailed,
    DataFailureCode.unsupportedBackupBox ||
    DataFailureCode.missingBackupKey ||
    DataFailureCode.invalidBackupKey ||
    DataFailureCode.duplicateBackupKey ||
    DataFailureCode.invalidBackupRecord ||
    DataFailureCode.invalidBackupFormat ||
    DataFailureCode.backupFileNotFound ||
    DataFailureCode.backupPasswordRequired ||
    DataFailureCode.backupDecryptionFailed ||
    DataFailureCode.invalidBackupFilename =>
      l10n.dataFailureBackupInvalid,
    DataFailureCode.backupRestoreFailed ||
    DataFailureCode.exportFailed ||
    DataFailureCode.backupNotSupportedOnWeb =>
      l10n.dataFailureBackupFailed,
    DataFailureCode.unknown => l10n.dataFailureUnknown,
  };
}
