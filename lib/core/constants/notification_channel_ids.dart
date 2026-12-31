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

  /// Every channel id above; a new channel must be listed here (#2804).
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
