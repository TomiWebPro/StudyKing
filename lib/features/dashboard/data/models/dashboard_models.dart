class MasterySnapshot {
  final int totalTopics;
  final int masteredTopics;
  final int weakTopics;
  final double averageAccuracy;
  final int totalAttempts;
  final double avgReadiness;
  final double avgReviewUrgency;
  final DateTime? lastUpdated;

  const MasterySnapshot({
    this.totalTopics = 0,
    this.masteredTopics = 0,
    this.weakTopics = 0,
    this.averageAccuracy = 0.0,
    this.totalAttempts = 0,
    this.avgReadiness = 0.0,
    this.avgReviewUrgency = 0.0,
    this.lastUpdated,
  });

  factory MasterySnapshot.fromMap(Map<String, dynamic> map) {
    return MasterySnapshot(
      totalTopics: (map['totalTopics'] as num?)?.toInt() ?? 0,
      masteredTopics: (map['masteredTopics'] as num?)?.toInt() ?? 0,
      weakTopics: (map['weakTopics'] as num?)?.toInt() ?? 0,
      averageAccuracy: (map['averageAccuracy'] as num?)?.toDouble() ?? 0.0,
      totalAttempts: (map['totalAttempts'] as num?)?.toInt() ?? 0,
      avgReadiness: (map['avgReadiness'] as num?)?.toDouble() ?? 0.0,
      avgReviewUrgency: (map['avgReviewUrgency'] as num?)?.toDouble() ?? 0.0,
      lastUpdated: map['lastUpdated'] != null
          ? DateTime.tryParse(map['lastUpdated'] as String)
          : null,
    );
  }

  bool get isEmpty =>
      totalTopics == 0 &&
      masteredTopics == 0 &&
      weakTopics == 0 &&
      averageAccuracy == 0.0;
}

class OverallStats {
  final int totalAttempts;
  final int correctAttempts;
  final int accuracy;
  final int avgTimePerQuestion;
  final num totalStudyTimeHours;
  final int weeklyActivity;
  final int dailyActivity;
  final int topicsStudied;

  const OverallStats({
    this.totalAttempts = 0,
    this.correctAttempts = 0,
    this.accuracy = 0,
    this.avgTimePerQuestion = 0,
    this.totalStudyTimeHours = 0,
    this.weeklyActivity = 0,
    this.dailyActivity = 0,
    this.topicsStudied = 0,
  });

  factory OverallStats.fromMap(Map<String, dynamic> map) {
    return OverallStats(
      totalAttempts: (map['totalAttempts'] as num?)?.toInt() ?? 0,
      correctAttempts: (map['correctAttempts'] as num?)?.toInt() ?? 0,
      accuracy: (map['accuracy'] as num?)?.toInt() ?? 0,
      avgTimePerQuestion: (map['avgTimePerQuestion'] as num?)?.toInt() ?? 0,
      totalStudyTimeHours: (map['totalStudyTimeHours'] is String
          ? double.tryParse(map['totalStudyTimeHours'] as String) ?? 0
          : (map['totalStudyTimeHours'] as num?) ?? 0),
      weeklyActivity: (map['weeklyActivity'] as num?)?.toInt() ?? 0,
      dailyActivity: (map['dailyActivity'] as num?)?.toInt() ?? 0,
      topicsStudied: (map['topicsStudied'] as num?)?.toInt() ?? 0,
    );
  }

  bool get isEmpty =>
      totalAttempts == 0 &&
      accuracy == 0 &&
      weeklyActivity == 0 &&
      topicsStudied == 0;
}

class WeeklyTrendEntry {
  /// ISO week-year of [weekStart] (not necessarily its calendar year).
  final int week;

  /// ISO week number (1..53) of [weekStart].
  final int weekNumber;

  /// Monday midnight that starts this entry's calendar week.
  final DateTime? weekStart;

  final int month;
  final int attempts;
  final int accuracy;
  final double improvement;
  final bool isGap;

  const WeeklyTrendEntry({
    this.week = 0,
    this.weekNumber = 0,
    this.weekStart,
    this.month = 0,
    this.attempts = 0,
    this.accuracy = 0,
    this.improvement = 0.0,
    this.isGap = false,
  });

  factory WeeklyTrendEntry.fromMap(Map<String, dynamic> map) {
    return WeeklyTrendEntry(
      week: (map['week'] as num?)?.toInt() ?? 0,
      weekNumber: (map['weekNumber'] as num?)?.toInt() ?? 0,
      weekStart: _parseWeekStart(map['weekStart']),
      month: (map['month'] as num?)?.toInt() ?? 0,
      attempts: (map['attempts'] as num?)?.toInt() ?? 0,
      accuracy: (map['accuracy'] as num?)?.toInt() ?? 0,
      improvement: (map['improvement'] as num?)?.toDouble() ?? 0.0,
      isGap: map['isGap'] == true,
    );
  }

  /// The tracker emits [DateTime] week starts; ISO strings are accepted
  /// for maps that crossed a serialization boundary.
  static DateTime? _parseWeekStart(Object? value) {
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}

class FocusTodayStats {
  final int totalSeconds;
  final int completedSessions;
  final int totalSessions;
  final int plannedMinutes;

  const FocusTodayStats({
    this.totalSeconds = 0,
    this.completedSessions = 0,
    this.totalSessions = 0,
    this.plannedMinutes = 0,
  });

  factory FocusTodayStats.fromMap(Map<String, dynamic> map) {
    return FocusTodayStats(
      totalSeconds: (map['totalSeconds'] as num?)?.toInt() ?? 0,
      completedSessions: (map['completedSessions'] as num?)?.toInt() ?? 0,
      totalSessions: (map['totalSessions'] as num?)?.toInt() ?? 0,
      plannedMinutes: (map['plannedMinutes'] as num?)?.toInt() ?? 0,
    );
  }

  double get hours => totalSeconds / 3600;

  bool get isEmpty => totalSeconds == 0 && totalSessions == 0;
}

class AdherenceData {
  final double averageAdherence;
  final double weeklyAdherence;

  const AdherenceData({
    this.averageAdherence = 0.0,
    this.weeklyAdherence = 0.0,
  });

  bool get isEmpty => averageAdherence == 0.0 && weeklyAdherence == 0.0;
}

class BadgeDisplay {
  final String? id;
  final String name;
  final String description;
  final String category;

  const BadgeDisplay({
    this.id,
    required this.name,
    required this.description,
    this.category = 'general',
  });
}

class SubjectDueCount {
  final String subjectId;
  final String subjectName;
  final int dueCount;

  const SubjectDueCount({
    required this.subjectId,
    required this.subjectName,
    required this.dueCount,
  });
}

class DueReviewsData {
  final int totalDue;
  final List<SubjectDueCount> subjectBreakdown;

  const DueReviewsData({
    required this.totalDue,
    required this.subjectBreakdown,
  });
}

class DailyTrendEntry {
  final DateTime date;
  final int attempts;
  final double accuracy;
  final int focusSeconds;
  final int sessions;
  final double compositeScore;

  const DailyTrendEntry({
    required this.date,
    this.attempts = 0,
    this.accuracy = 0.0,
    this.focusSeconds = 0,
    this.sessions = 0,
    this.compositeScore = 0.0,
  });
}

class SyllabusBreakdown {
  final String subjectId;
  final String subjectTitle;
  final double completionPercent;
  final double accuracy;
  final int totalTopics;
  final int masteredTopics;
  final int weakTopics;
  final double studyHours;
  final List<String> topicIds;
  final List<String> weakTopicIds;

  const SyllabusBreakdown({
    required this.subjectId,
    required this.subjectTitle,
    this.completionPercent = 0.0,
    this.accuracy = 0.0,
    this.totalTopics = 0,
    this.masteredTopics = 0,
    this.weakTopics = 0,
    this.studyHours = 0.0,
    this.topicIds = const [],
    this.weakTopicIds = const [],
  });

  bool get isEmpty =>
      totalTopics == 0 &&
      masteredTopics == 0 &&
      weakTopics == 0 &&
      studyHours == 0.0;
}

class ChecklistProgress {
  final bool hasSubjects;
  final bool hasSources;

  /// Without one there is nothing to practise, whatever has been uploaded.
  final bool hasQuestions;
  final bool hasPracticeSessions;
  final bool hasScheduledLessons;

  const ChecklistProgress({
    this.hasSubjects = false,
    this.hasSources = false,
    this.hasQuestions = false,
    this.hasPracticeSessions = false,
    this.hasScheduledLessons = false,
  });

  int get completedCount => [
    hasSubjects,
    hasSources,
    hasPracticeSessions,
    hasScheduledLessons,
  ].where((b) => b).length;

  int get totalCount => 4;

  bool get isComplete => completedCount >= totalCount;

  bool get isEmpty => completedCount == 0;
}


