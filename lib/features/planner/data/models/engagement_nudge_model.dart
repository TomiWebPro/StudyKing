import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';

@HiveType(typeId: 32)
class EngagementNudgeModel extends HiveObject {
  static final Logger _logger = const Logger('EngagementNudgeModel');


  @HiveField(0)
  final String id;

  @HiveField(1)
  final String studentId;

  @HiveField(2)
  final String nudgeType;

  @HiveField(3)
  final String message;

  @HiveField(4)
  final String severity;

  @HiveField(5)
  final String? topicId;

  @HiveField(6)
  final DateTime sentAt;

  @HiveField(7)
  final bool wasActedUpon;

  @HiveField(8)
  final DateTime? actedUponAt;

  @HiveField(9)
  final double? hoursStudied;

  /// Day count computed when the nudge was created (days since last
  /// practice for revision nudges, consecutive low-adherence days for
  /// plan-adjustment nudges). Carried on the model so notification
  /// senders never re-parse it out of the localized [message].
  @HiveField(10)
  final int? dayCount;

  /// The OS notification for this nudge is still owed: posting it failed or
  /// quiet hours held it back (#2880, #2881).
  @HiveField(11)
  final bool deliveryPending;

  EngagementNudgeModel({
    required this.id,
    required this.studentId,
    required this.nudgeType,
    required this.message,
    this.severity = 'medium',
    this.topicId,
    DateTime? sentAt,
    this.wasActedUpon = false,
    this.actedUponAt,
    this.hoursStudied,
    this.dayCount,
    this.deliveryPending = false,
  }) : sentAt = sentAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'studentId': studentId,
    'nudgeType': nudgeType,
    'message': message,
    'severity': severity,
    'topicId': topicId,
    'sentAt': sentAt.toIso8601String(),
    'wasActedUpon': wasActedUpon,
    'actedUponAt': actedUponAt?.toIso8601String(),
    'hoursStudied': hoursStudied,
    'dayCount': dayCount,
    'deliveryPending': deliveryPending,
  };

  factory EngagementNudgeModel.fromJson(Map<String, dynamic> json) {
    final sentAt = json['sentAt'] != null
        ? DateTime.tryParse(json['sentAt'] as String)
        : null;
    if (sentAt == null) {
      _logger.w(
        'EngagementNudgeModel ${json['id']} is missing a valid sentAt; '
        'using epoch sentinel instead of current time',
      );
    }
    return EngagementNudgeModel(
      id: json['id'] as String,
      studentId: json['studentId'] as String,
      nudgeType: json['nudgeType'] as String,
      message: json['message'] as String,
      severity: json['severity'] as String? ?? 'medium',
      topicId: json['topicId'] as String?,
      sentAt: sentAt ?? DateTimeCodec.unknown,
      wasActedUpon: json['wasActedUpon'] as bool? ?? false,
      actedUponAt: json['actedUponAt'] != null ? DateTime.tryParse(json['actedUponAt'] as String) : null,
      hoursStudied: (json['hoursStudied'] as num?)?.toDouble(),
      dayCount: (json['dayCount'] as num?)?.toInt(),
      deliveryPending: json['deliveryPending'] as bool? ?? false,
    );
  }

  EngagementNudgeModel copyWith({
    String? id,
    String? studentId,
    String? nudgeType,
    String? message,
    String? severity,
    String? topicId,
    DateTime? sentAt,
    bool? wasActedUpon,
    DateTime? actedUponAt,
    double? hoursStudied,
    int? dayCount,
    bool? deliveryPending,
  }) {
    return EngagementNudgeModel(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      nudgeType: nudgeType ?? this.nudgeType,
      message: message ?? this.message,
      severity: severity ?? this.severity,
      topicId: topicId ?? this.topicId,
      sentAt: sentAt ?? this.sentAt,
      wasActedUpon: wasActedUpon ?? this.wasActedUpon,
      actedUponAt: actedUponAt ?? this.actedUponAt,
      hoursStudied: hoursStudied ?? this.hoursStudied,
      dayCount: dayCount ?? this.dayCount,
      deliveryPending: deliveryPending ?? this.deliveryPending,
    );
  }
}

enum NudgeType {
  overwork,
  revision,
  planAdjustment,
  lessonReminder,

  /// Weak-topic warning. Persisted (not notification-only) so it shares the
  /// per-day dedupe and daily cap of the nudge repository (#475).
  weakTopics,
}

enum NudgeSeverity { low, medium, high }
