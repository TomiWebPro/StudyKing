class NotificationChannelIds {
  const NotificationChannelIds._();

  static const String general = 'studyking_general';
  static const String dailyReminder = 'studyking_daily_reminder';
  static const String revision = 'studyking_revision';
  static const String wellbeing = 'studyking_wellbeing';
  static const String planning = 'studyking_planning';
  static const String lessons = 'studyking_lessons';
  static const String mastery = 'studyking_mastery';
  static const String badges = 'studyking_badges';
  static const String mentor = 'studyking_mentor';

  /// Every declared channel id, as the single source of truth for coverage.
  ///
  /// Tests derive their expectations (uniqueness, prefix format) from this
  /// list instead of re-enumerating the constants by hand, so a hand list can
  /// never silently lose a member and shrink coverage. A channel can only
  /// evade coverage by being declared above and forgotten here, so every new
  /// channel constant MUST be added to this list.
  static const List<String> allIds = [
    general,
    dailyReminder,
    revision,
    wellbeing,
    planning,
    lessons,
    mastery,
    badges,
    mentor,
  ];
}
