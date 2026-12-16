import 'package:hive_flutter/hive_flutter.dart';

@HiveType(typeId: 32)
class EngagementNudgeModel extends HiveObject {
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

  /// Delivery lifecycle (#2880): [NudgeDeliveryState.pending] until the OS
  /// notification was shown, then [NudgeDeliveryState.delivered], or
  /// [NudgeDeliveryState.failed] when the show call failed. A failed nudge is
  /// retryable exactly once, so a delivery failure is never silently final.
  @HiveField(11)
  final String deliveryState;

  /// Delivery attempts already spent on this nudge. The repository permits
  /// exactly one redelivery after a failed show
  /// ([EngagementNudgeRepository.maxDeliveryAttempts]).
  @HiveField(12)
  final int deliveryAttempts;

  /// When the OS notification for this nudge was successfully shown.
  @HiveField(13)
  final DateTime? deliveredAt;

  /// Marker written when a run claims this nudge for delivery, so an
  /// overlapping scheduler run cannot double-deliver it (#2880).
  @HiveField(14)
  final DateTime? deliveryClaimedAt;

  /// Canonical spaced-repetition due count this revision nudge was emitted
  /// for (#2882), so the notification never re-derives it.
  @HiveField(15)
  final int? dueCount;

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
    this.deliveryState = NudgeDeliveryState.pendingName,
    this.deliveryAttempts = 0,
    this.deliveredAt,
    this.deliveryClaimedAt,
    this.dueCount,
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
    'deliveryState': deliveryState,
    'deliveryAttempts': deliveryAttempts,
    'deliveredAt': deliveredAt?.toIso8601String(),
    'deliveryClaimedAt': deliveryClaimedAt?.toIso8601String(),
    'dueCount': dueCount,
  };

  factory EngagementNudgeModel.fromJson(Map<String, dynamic> json) => EngagementNudgeModel(
    id: json['id'] as String,
    studentId: json['studentId'] as String,
    nudgeType: json['nudgeType'] as String,
    message: json['message'] as String,
    severity: json['severity'] as String? ?? 'medium',
    topicId: json['topicId'] as String?,
    sentAt: json['sentAt'] != null ? DateTime.parse(json['sentAt'] as String) : null,
    wasActedUpon: json['wasActedUpon'] as bool? ?? false,
    actedUponAt: json['actedUponAt'] != null ? DateTime.parse(json['actedUponAt'] as String) : null,
    hoursStudied: (json['hoursStudied'] as num?)?.toDouble(),
    dayCount: (json['dayCount'] as num?)?.toInt(),
    deliveryState:
        json['deliveryState'] as String? ?? NudgeDeliveryState.pendingName,
    deliveryAttempts: (json['deliveryAttempts'] as num?)?.toInt() ?? 0,
    deliveredAt: json['deliveredAt'] != null
        ? DateTime.parse(json['deliveredAt'] as String)
        : null,
    deliveryClaimedAt: json['deliveryClaimedAt'] != null
        ? DateTime.parse(json['deliveryClaimedAt'] as String)
        : null,
    dueCount: (json['dueCount'] as num?)?.toInt(),
  );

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
    String? deliveryState,
    int? deliveryAttempts,
    DateTime? deliveredAt,
    DateTime? deliveryClaimedAt,
    bool clearDeliveryClaim = false,
    int? dueCount,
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
      deliveryState: deliveryState ?? this.deliveryState,
      deliveryAttempts: deliveryAttempts ?? this.deliveryAttempts,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      deliveryClaimedAt: clearDeliveryClaim
          ? null
          : (deliveryClaimedAt ?? this.deliveryClaimedAt),
      dueCount: dueCount ?? this.dueCount,
    );
  }
}

/// Delivery lifecycle of one persisted nudge (#2880/#2881).
///
/// A nudge is persisted [pending] and only becomes [delivered] after its OS
/// notification was shown; a failed show leaves it [failed] so the next check
/// can retry it exactly once instead of the per-day dedupe suppressing every
/// retry. Quiet-hours holds keep a nudge [pending] without spending an attempt.
enum NudgeDeliveryState {
  pending,
  delivered,
  failed;

  /// Const default usable in a const constructor (`.name` is not const).
  static const String pendingName = 'pending';

  /// Reverse lookup by persisted [Enum.name]; unknown values read as pending.
  static NudgeDeliveryState fromName(String? name) {
    for (final state in values) {
      if (state.name == name) return state;
    }
    return pending;
  }
}

enum NudgeType { overwork, revision, planAdjustment, lessonReminder }

enum NudgeSeverity { low, medium, high }
