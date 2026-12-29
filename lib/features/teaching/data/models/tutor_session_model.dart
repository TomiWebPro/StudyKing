import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/study_time.dart';

@HiveType(typeId: 28)
class TutorSession extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String studentId;

  @HiveField(2)
  final String subjectId;

  @HiveField(3)
  final String topicId;

  @HiveField(4)
  final String topicTitle;

  @HiveField(5)
  final SessionStatus status;

  @HiveField(6)
  final DateTime startTime;

  @HiveField(7)
  final DateTime? endTime;

  @HiveField(8)
  final int plannedDurationMinutes;

  @HiveField(9)
  final String lessonPlanJson;

  @HiveField(10)
  final int questionsAsked;

  @HiveField(11)
  final int questionsCorrect;

  @HiveField(12)
  final int confidenceRating;

  @HiveField(13)
  final String? tutorNotes;

  @HiveField(14)
  final List<String> topicsCovered;

  @HiveField(15)
  final int totalMessages;

  @HiveField(16)
  final int totalTokensUsed;

  @HiveField(17)
  final String? lessonId;

  /// Whether [startTime] was persisted as a UTC instant (adapter field 18).
  ///
  /// [startTime] itself keeps `DateTime.isUtc`; this mirror exists so the
  /// annotated schema matches the adapter frame. Without it a regenerated
  /// adapter drops the flag and reinterprets UTC epochs as local time (#569).
  @HiveField(18, defaultValue: false)
  final bool startTimeIsUtc;

  /// Whether [endTime] was persisted as a UTC instant (adapter field 19).
  @HiveField(19, defaultValue: false)
  final bool endTimeIsUtc;
  /// JSON-encoded list of the exercises answered so far in this lesson,
  /// checkpointed while it is `inProgress` so a process death does not lose
  /// the mastery/SM-2 write-through for answers the student already gave
  /// (#3495). `endLesson` is still the only mastery writer; the list is
  /// cleared once its attempts are recorded. Empty (`[]`) for rows written
  /// before the field existed.
  @HiveField(20)
  final String evaluatedExercisesJson;

  TutorSession({
    required this.id,
    required this.studentId,
    required this.subjectId,
    required this.topicId,
    required this.topicTitle,
    this.status = SessionStatus.planned,
    required this.startTime,
    this.endTime,
    this.plannedDurationMinutes = 45,
    this.lessonPlanJson = '{}',
    this.questionsAsked = 0,
    this.questionsCorrect = 0,
    this.confidenceRating = 0,
    this.tutorNotes,
    this.topicsCovered = const [],
    this.totalMessages = 0,
    this.totalTokensUsed = 0,
    this.lessonId,
    bool? startTimeIsUtc,
    bool? endTimeIsUtc,
    this.evaluatedExercisesJson = '[]',
  })  : startTimeIsUtc = startTimeIsUtc ?? startTime.isUtc,
        endTimeIsUtc = endTimeIsUtc ?? endTime?.isUtc ?? false;

  double get accuracy =>
      questionsAsked > 0 ? questionsCorrect / questionsAsked : 0.0;

  /// Duration of this session as of [now], from the canonical study-time
  /// rule (#448, architect-marker: canonical-study-time).
  ///
  /// A running lesson is uncapped: it may run over its planned duration. A
  /// completed session credits its end-time span and stops growing; a
  /// cancelled, planned or undated terminal row credits nothing.
  Duration durationAt(DateTime now) => Duration(
        milliseconds: sessionSpanMs(
          startTime: startTime,
          endTime: endTime,
          status: status,
          now: now,
        ),
      );

  int elapsedMinutesAt(DateTime now) => durationAt(now).inMinutes;

  int get elapsedMinutes => elapsedMinutesAt(DateTime.now());

  int get remainingMinutes =>
      (plannedDurationMinutes - elapsedMinutes).clamp(0, plannedDurationMinutes);

  bool get isOverTime => elapsedMinutes > plannedDurationMinutes;

  TutorSession copyWith({
    String? id,
    String? studentId,
    String? subjectId,
    String? topicId,
    String? topicTitle,
    SessionStatus? status,
    DateTime? startTime,
    DateTime? endTime,
    int? plannedDurationMinutes,
    String? lessonPlanJson,
    int? questionsAsked,
    int? questionsCorrect,
    int? confidenceRating,
    String? tutorNotes,
    List<String>? topicsCovered,
    int? totalMessages,
    int? totalTokensUsed,
    String? lessonId,
    String? evaluatedExercisesJson,
    bool clearLessonId = false,
  }) {
    return TutorSession(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      subjectId: subjectId ?? this.subjectId,
      topicId: topicId ?? this.topicId,
      topicTitle: topicTitle ?? this.topicTitle,
      status: status ?? this.status,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      plannedDurationMinutes: plannedDurationMinutes ?? this.plannedDurationMinutes,
      lessonPlanJson: lessonPlanJson ?? this.lessonPlanJson,
      questionsAsked: questionsAsked ?? this.questionsAsked,
      questionsCorrect: questionsCorrect ?? this.questionsCorrect,
      confidenceRating: confidenceRating ?? this.confidenceRating,
      tutorNotes: tutorNotes ?? this.tutorNotes,
      topicsCovered: topicsCovered ?? this.topicsCovered,
      totalMessages: totalMessages ?? this.totalMessages,
      totalTokensUsed: totalTokensUsed ?? this.totalTokensUsed,
      lessonId: clearLessonId ? null : (lessonId ?? this.lessonId),
      startTimeIsUtc:
          startTime == null ? startTimeIsUtc : startTime.isUtc,
      endTimeIsUtc: endTime == null ? endTimeIsUtc : endTime.isUtc,
      evaluatedExercisesJson:
          evaluatedExercisesJson ?? this.evaluatedExercisesJson,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'studentId': studentId,
    'subjectId': subjectId,
    'topicId': topicId,
    'topicTitle': topicTitle,
    'status': status.name,
    'startTime': startTime.toIso8601String(),
    'endTime': endTime?.toIso8601String(),
    'plannedDurationMinutes': plannedDurationMinutes,
    'lessonPlanJson': lessonPlanJson,
    'questionsAsked': questionsAsked,
    'questionsCorrect': questionsCorrect,
    'confidenceRating': confidenceRating,
    'tutorNotes': tutorNotes,
    'topicsCovered': topicsCovered,
    'totalMessages': totalMessages,
    'totalTokensUsed': totalTokensUsed,
    'lessonId': lessonId,
    'evaluatedExercisesJson': evaluatedExercisesJson,
  };

  factory TutorSession.fromJson(Map<String, dynamic> json) => TutorSession(
    id: json['id'],
    studentId: json['studentId'],
    subjectId: json['subjectId'],
    topicId: json['topicId'],
    topicTitle: json['topicTitle'],
    status: SessionStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => SessionStatus.planned,
    ),
    startTime: DateTime.parse(json['startTime']),
    endTime: json['endTime'] != null ? DateTime.parse(json['endTime']) : null,
    plannedDurationMinutes: json['plannedDurationMinutes'] ?? 45,
    lessonPlanJson: json['lessonPlanJson'] ?? '{}',
    questionsAsked: json['questionsAsked'] ?? 0,
    questionsCorrect: json['questionsCorrect'] ?? 0,
    confidenceRating: json['confidenceRating'] ?? 0,
    tutorNotes: json['tutorNotes'],
    topicsCovered: List<String>.from(json['topicsCovered'] ?? []),
    totalMessages: json['totalMessages'] ?? 0,
    totalTokensUsed: json['totalTokensUsed'] ?? 0,
    lessonId: json['lessonId'],
    evaluatedExercisesJson: json['evaluatedExercisesJson'] as String? ?? '[]',
  );
}
