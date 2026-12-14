import 'focus_session_type.dart';

class FocusSession {
  final String id;
  final String studentId;
  final DateTime startTime;
  final DateTime? endTime;
  final int durationMinutes;
  final int questionsAnswered;
  final int correctAnswers;
  final double accuracy;
  final List<String> subjectIds;
  final Map<String, double> masteryChanges;
  final FocusSessionType sessionType;
  final Map<String, TopicPerformance> topicBreakdown;

  FocusSession({
    required this.id,
    required this.studentId,
    required this.startTime,
    this.endTime,
    this.durationMinutes = 25,
    this.questionsAnswered = 0,
    this.correctAnswers = 0,
    this.accuracy = 0.0,
    this.subjectIds = const [],
    this.masteryChanges = const {},
    this.sessionType = FocusSessionType.spacedRepetition,
    this.topicBreakdown = const {},
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'studentId': studentId,
    'startTime': startTime.toIso8601String(),
    'endTime': endTime?.toIso8601String(),
    'durationMinutes': durationMinutes,
    'questionsAnswered': questionsAnswered,
    'correctAnswers': correctAnswers,
    'accuracy': accuracy,
    'subjectIds': subjectIds,
    'masteryChanges': masteryChanges,
    'sessionType': sessionType.name,
    'topicBreakdown': topicBreakdown.map((k, v) => MapEntry(k, v.toJson())),
  };

  factory FocusSession.fromJson(Map<String, dynamic> json) => FocusSession(
    id: json['id'],
    studentId: json['studentId'],
    startTime: DateTime.parse(json['startTime']),
    endTime: json['endTime'] != null ? DateTime.parse(json['endTime']) : null,
    durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 25,
    questionsAnswered: (json['questionsAnswered'] as num?)?.toInt() ?? 0,
    correctAnswers: (json['correctAnswers'] as num?)?.toInt() ?? 0,
    accuracy: (json['accuracy'] as num?)?.toDouble() ?? 0.0,
    subjectIds: List<String>.from(json['subjectIds'] ?? []),
    // JSON decodes whole numbers as int, not double: coerce via num so a
    // legacy record like {"t1": 1} decodes instead of throwing and being
    // silently dropped by FocusSessionRepository.getAll.
    masteryChanges: (json['masteryChanges'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), (v as num).toDouble()),
        ) ??
        {},
    sessionType: FocusSessionType.values.firstWhere(
      (t) => t.name == json['sessionType'],
      orElse: () => FocusSessionType.spacedRepetition,
    ),
    topicBreakdown: (json['topicBreakdown'] as Map?)?.map(
          (k, v) => MapEntry(
            k.toString(),
            TopicPerformance.fromJson((v as Map).cast<String, dynamic>()),
          ),
        ) ??
        {},
  );

  FocusSession copyWith({
    String? id,
    String? studentId,
    DateTime? startTime,
    DateTime? endTime,
    int? durationMinutes,
    int? questionsAnswered,
    int? correctAnswers,
    double? accuracy,
    List<String>? subjectIds,
    Map<String, double>? masteryChanges,
    FocusSessionType? sessionType,
    Map<String, TopicPerformance>? topicBreakdown,
  }) {
    return FocusSession(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      questionsAnswered: questionsAnswered ?? this.questionsAnswered,
      correctAnswers: correctAnswers ?? this.correctAnswers,
      accuracy: accuracy ?? this.accuracy,
      subjectIds: subjectIds ?? this.subjectIds,
      masteryChanges: masteryChanges ?? this.masteryChanges,
      sessionType: sessionType ?? this.sessionType,
      topicBreakdown: topicBreakdown ?? this.topicBreakdown,
    );
  }
}

class TopicPerformance {
  final String topicId;
  final int correct;
  final int total;
  final double accuracyPercent;
  final double masteryDelta;

  TopicPerformance({
    required this.topicId,
    required this.correct,
    required this.total,
    required this.accuracyPercent,
    this.masteryDelta = 0.0,
  });

  Map<String, dynamic> toJson() => {
    'topicId': topicId,
    'correct': correct,
    'total': total,
    'accuracyPercent': accuracyPercent,
    'masteryDelta': masteryDelta,
  };

  factory TopicPerformance.fromJson(Map<String, dynamic> json) => TopicPerformance(
    topicId: json['topicId'] as String? ?? '',
    correct: (json['correct'] as num?)?.toInt() ?? 0,
    total: (json['total'] as num?)?.toInt() ?? 0,
    // Legacy/partial records may omit accuracyPercent; default to 0.0
    // instead of throwing and losing the whole session.
    accuracyPercent: (json['accuracyPercent'] as num?)?.toDouble() ?? 0.0,
    masteryDelta: (json['masteryDelta'] as num?)?.toDouble() ?? 0.0,
  );
}
