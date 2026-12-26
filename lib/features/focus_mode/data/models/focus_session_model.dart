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
        const {},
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

  /// Reads a persisted counter.
  ///
  /// Returns null when [key] is absent: that is a legacy frame written
  /// before the field existed. A present-but-non-numeric value is corrupt
  /// data, not a legacy frame: throw so the repository's per-record `.w`
  /// skip surfaces it instead of persisting a fabricated zero.
  static int? _readCount(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is num) return value.toInt();
    throw FormatException('TopicPerformance.$key is not a number: $value');
  }

  factory TopicPerformance.fromJson(Map<String, dynamic> json) {
    final correct = _readCount(json, 'correct');
    final total = _readCount(json, 'total');
    final rawAccuracy = json['accuracyPercent'];
    final double accuracyPercent;
    if (rawAccuracy != null) {
      if (rawAccuracy is! num) {
        throw FormatException(
          'TopicPerformance.accuracyPercent is not a number: $rawAccuracy',
        );
      }
      accuracyPercent = rawAccuracy.toDouble();
    } else if (correct != null && total != null) {
      // Legacy-missing but derivable: derive from the recorded counters
      // instead of fabricating 0% for a session that actually has answers.
      accuracyPercent = total > 0 ? correct / total * 100 : 0.0;
    } else {
      // Genuinely absent counters with no derivable source: keep the
      // legacy frame (identity preserved) with this documented legacy
      // default rather than dropping the whole session.
      accuracyPercent = 0.0;
    }
    return TopicPerformance(
      topicId: json['topicId'] as String? ?? '',
      correct: correct ?? 0,
      total: total ?? 0,
      accuracyPercent: accuracyPercent,
      masteryDelta: (json['masteryDelta'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
