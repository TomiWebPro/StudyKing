import 'package:flutter/foundation.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';

enum SessionType { practice, focus, tutoring, manual }
enum SessionStatus { planned, inProgress, completed, cancelled }

class TutorMetadata {
  final String? topicTitle;
  final String? lessonPlanJson;
  final int confidenceRating;
  final String? tutorNotes;
  final List<String> topicsCovered;
  final int totalMessages;
  final int totalTokensUsed;

  const TutorMetadata({
    this.topicTitle,
    this.lessonPlanJson,
    this.confidenceRating = 0,
    this.tutorNotes,
    this.topicsCovered = const [],
    this.totalMessages = 0,
    this.totalTokensUsed = 0,
  });

  Map<String, dynamic> toJson() => {
    'topicTitle': topicTitle,
    'lessonPlanJson': lessonPlanJson,
    'confidenceRating': confidenceRating,
    'tutorNotes': tutorNotes,
    'topicsCovered': topicsCovered,
    'totalMessages': totalMessages,
    'totalTokensUsed': totalTokensUsed,
  };

  factory TutorMetadata.fromJson(Map<String, dynamic> json) => TutorMetadata(
    topicTitle: json['topicTitle'] as String?,
    lessonPlanJson: json['lessonPlanJson'] as String?,
    confidenceRating: json['confidenceRating'] as int? ?? 0,
    tutorNotes: json['tutorNotes'] as String?,
    topicsCovered: json['topicsCovered'] != null
        ? List<String>.from(json['topicsCovered'])
        : const [],
    totalMessages: json['totalMessages'] as int? ?? 0,
    totalTokensUsed: json['totalTokensUsed'] as int? ?? 0,
  );

  TutorMetadata copyWith({
    String? topicTitle,
    String? lessonPlanJson,
    int? confidenceRating,
    String? tutorNotes,
    List<String>? topicsCovered,
    int? totalMessages,
    int? totalTokensUsed,
    bool clearTopicTitle = false,
    bool clearLessonPlan = false,
    bool clearTutorNotes = false,
  }) {
    return TutorMetadata(
      topicTitle: clearTopicTitle ? null : (topicTitle ?? this.topicTitle),
      lessonPlanJson: clearLessonPlan ? null : (lessonPlanJson ?? this.lessonPlanJson),
      confidenceRating: confidenceRating ?? this.confidenceRating,
      tutorNotes: clearTutorNotes ? null : (tutorNotes ?? this.tutorNotes),
      topicsCovered: topicsCovered ?? this.topicsCovered,
      totalMessages: totalMessages ?? this.totalMessages,
      totalTokensUsed: totalTokensUsed ?? this.totalTokensUsed,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TutorMetadata &&
          runtimeType == other.runtimeType &&
          topicTitle == other.topicTitle &&
          lessonPlanJson == other.lessonPlanJson &&
          confidenceRating == other.confidenceRating &&
          tutorNotes == other.tutorNotes &&
          listEquals(topicsCovered, other.topicsCovered) &&
          totalMessages == other.totalMessages &&
          totalTokensUsed == other.totalTokensUsed;

  @override
  int get hashCode => Object.hash(
    topicTitle,
    lessonPlanJson,
    confidenceRating,
    tutorNotes,
    Object.hashAll(topicsCovered),
    totalMessages,
    totalTokensUsed,
  );
}

class Session {
  final String id;
  final String studentId;
  /// Primary subject of the session (legacy single-value field).
  ///
  /// A session can cover several subjects; the full list lives in
  /// [subjectIds]. This stays the first/primary id for readers that have not
  /// moved to the list yet, and for records written before it existed.
  final String? subjectId;
  /// Every subject the session covered, in order. Empty for legacy records.
  final List<String> subjectIds;
  final String? topicId;
  final SessionType type;
  final DateTime startTime;
  final DateTime? endTime;
  final int? plannedDurationMinutes;
  final int actualDurationMs;
  final int questionsAnswered;
  final int correctAnswers;
  final bool completed;
  final String? sourceId;
  final List<String> sourceIds;
  final List<String> lessonIds;
  final bool lessonReady;
  final List<String> tags;
  final DateTime createdAt;
  final String? tutorSessionId;
  final SessionStatus status;
  final TutorMetadata? tutorMetadata;
  /// Whether an OS-level upcoming-lesson reminder (a one-shot
  /// `zonedSchedule` alarm) has been armed for this lesson at booking
  /// time. Persisted so the foreground `EngagementScheduler` can avoid
  /// double-firing a notification the alarm will already deliver while the
  /// app is backgrounded/terminated (see `NotificationService.scheduleLessonReminder`
  /// and `PlannerService._armLessonReminder`).
  final bool reminderScheduled;

  Session({
    required this.id,
    required this.studentId,
    this.subjectId,
    this.subjectIds = const [],
    this.topicId,
    this.type = SessionType.practice,
    required this.startTime,
    this.endTime,
    this.plannedDurationMinutes,
    this.actualDurationMs = 0,
    this.questionsAnswered = 0,
    this.correctAnswers = 0,
    this.completed = false,
    this.sourceId,
    this.sourceIds = const [],
    this.lessonIds = const [],
    this.lessonReady = true,
    this.tags = const [],
    DateTime? createdAt,
    this.tutorSessionId,
    this.status = SessionStatus.planned,
    this.tutorMetadata,
    this.reminderScheduled = false,
  }) : createdAt = createdAt ?? DateTime.now();

  bool get isActive => !completed && endTime == null;
  Duration get actualDuration => Duration(milliseconds: actualDurationMs);
  Duration? get plannedDuration =>
      plannedDurationMinutes != null
          ? Duration(minutes: plannedDurationMinutes!)
          : null;

  /// All subjects covered by this session.
  ///
  /// Falls back to the legacy single [subjectId] so aggregation can switch to
  /// this getter without losing attribution for old records.
  List<String> get allSubjectIds => subjectIds.isNotEmpty
      ? subjectIds
      : (subjectId != null ? [subjectId!] : const []);

  Map<String, dynamic> toJson() => {
    'id': id,
    'studentId': studentId,
    'subjectId': subjectId,
    'subjectIds': subjectIds,
    'topicId': topicId,
    'type': type.name,
    'startTime': startTime.toUtc().toIso8601String(),
    'endTime': endTime?.toUtc().toIso8601String(),
    'plannedDurationMinutes': plannedDurationMinutes,
    'actualDurationMs': actualDurationMs,
    'questionsAnswered': questionsAnswered,
    'correctAnswers': correctAnswers,
    'completed': completed,
    'sourceId': sourceId,
    'tutorSessionId': tutorSessionId,
    'status': status.name,
    'sourceIds': sourceIds,
    'lessonIds': lessonIds,
    'lessonReady': lessonReady,
    'tags': tags,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'tutorMetadata': tutorMetadata?.toJson(),
    'reminderScheduled': reminderScheduled,
  };

  /// Status for records written before the status field existed (Hive field
  /// 20 / JSON `status`): infer it from the legacy completion markers instead
  /// of reporting finished history as `planned`.
  static SessionStatus legacyStatus({
    required bool completed,
    DateTime? endTime,
  }) {
    if (completed) return SessionStatus.completed;
    if (endTime != null) return SessionStatus.inProgress;
    return SessionStatus.planned;
  }

  static SessionStatus _readStatus(Map<String, dynamic> json) {
    final name = json['status'];
    if (name is String) {
      for (final status in SessionStatus.values) {
        if (status.name == name) return status;
      }
    }
    return legacyStatus(
      completed: json['completed'] as bool? ?? false,
      // Same tolerant parse as the endTime field above: a malformed date must
      // not abort a restore (#1845).
      endTime: json['endTime'] != null
          ? _parseJsonDate(
              json['endTime'],
              DateTime.fromMillisecondsSinceEpoch(0),
            )
          : null,
    );
  }

  factory Session.fromJson(Map<String, dynamic> json) => Session(
    // A persisted record may be missing or have mistyped required fields;
    // restore must not abort because one session row is malformed (#1845).
    id: json['id'] is String ? json['id'] as String : '',
    studentId: json['studentId'] ?? '',
    subjectId: json['subjectId'],
    subjectIds: AdapterDecodeUtils.filterTypedList<String>(
      json['subjectIds'],
      context: 'Session.subjectIds',
    ),
    topicId: json['topicId'],
    type: json['type'] != null
        ? SessionType.values.firstWhere(
            (e) => e.name == json['type'],
            orElse: () => SessionType.practice)
        : SessionType.practice,
    startTime: _parseJsonDate(
      json['startTime'],
      DateTime.fromMillisecondsSinceEpoch(0),
    ),
    endTime: json['endTime'] != null
        ? _parseJsonDate(json['endTime'], DateTime.fromMillisecondsSinceEpoch(0))
        : null,
    plannedDurationMinutes: json['plannedDurationMinutes'],
    actualDurationMs: json['actualDurationMs'] ?? 0,
    questionsAnswered: json['questionsAnswered'] ?? 0,
    correctAnswers: json['correctAnswers'] ?? 0,
    completed: json['completed'] ?? false,
    sourceId: json['sourceId'],
    tutorSessionId: json['tutorSessionId'],
    status: _readStatus(json),
    sourceIds: json['sourceIds'] != null ? List<String>.from(json['sourceIds']) : [],
    lessonIds: json['lessonIds'] != null ? List<String>.from(json['lessonIds']) : [],
    lessonReady: json['lessonReady'] as bool? ?? true,
    tags: json['tags'] != null ? List<String>.from(json['tags']) : [],
    createdAt: json['createdAt'] != null
        ? _parseJsonDate(json['createdAt'], DateTime.now())
        : DateTime.now(),
    tutorMetadata: json['tutorMetadata'] != null
        ? TutorMetadata.fromJson(json['tutorMetadata'])
        : null,
    reminderScheduled: json['reminderScheduled'] as bool? ?? false,
  );

  /// Parses a persisted date without throwing: unparseable input falls back
  /// to [fallback] so one corrupt record cannot abort a whole restore.
  static DateTime _parseJsonDate(Object? value, DateTime fallback) {
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? fallback;
    return fallback;
  }

  Session copyWith({
    String? id,
    String? studentId,
    String? subjectId,
    List<String>? subjectIds,
    String? topicId,
    SessionType? type,
    DateTime? startTime,
    DateTime? endTime,
    int? plannedDurationMinutes,
    int? actualDurationMs,
    int? questionsAnswered,
    int? correctAnswers,
    bool? completed,
    String? sourceId,
    String? tutorSessionId,
    SessionStatus? status,
    List<String>? sourceIds,
    List<String>? lessonIds,
    bool? lessonReady,
    List<String>? tags,
    DateTime? createdAt,
    TutorMetadata? tutorMetadata,
    bool clearEndTime = false,
    bool clearSubjectId = false,
    bool clearTopicId = false,
    bool clearSourceId = false,
    bool clearTutorSessionId = false,
    bool clearPlannedDuration = false,
    bool clearTutorMetadata = false,
    bool? reminderScheduled,
  }) {
    return Session(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      subjectId: clearSubjectId ? null : (subjectId ?? this.subjectId),
      subjectIds: subjectIds ?? this.subjectIds,
      topicId: clearTopicId ? null : (topicId ?? this.topicId),
      type: type ?? this.type,
      startTime: startTime ?? this.startTime,
      endTime: clearEndTime ? null : (endTime ?? this.endTime),
      plannedDurationMinutes: clearPlannedDuration
          ? null
          : (plannedDurationMinutes ?? this.plannedDurationMinutes),
      actualDurationMs: actualDurationMs ?? this.actualDurationMs,
      questionsAnswered: questionsAnswered ?? this.questionsAnswered,
      correctAnswers: correctAnswers ?? this.correctAnswers,
      completed: completed ?? this.completed,
      sourceId: clearSourceId ? null : (sourceId ?? this.sourceId),
      tutorSessionId: clearTutorSessionId ? null : (tutorSessionId ?? this.tutorSessionId),
      status: status ?? this.status,
      sourceIds: sourceIds ?? this.sourceIds,
      lessonIds: lessonIds ?? this.lessonIds,
      lessonReady: lessonReady ?? this.lessonReady,
      tags: tags ?? this.tags,
      createdAt: createdAt ?? this.createdAt,
      tutorMetadata: clearTutorMetadata ? null : (tutorMetadata ?? this.tutorMetadata),
      reminderScheduled: reminderScheduled ?? this.reminderScheduled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Session &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
