import '../../l10n/generated/app_localizations.dart';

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
