import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';
import 'package:studyking/core/data/legacy_type_5.dart';

@HiveType(typeId: 5)
class PendingActionModel extends HiveObject implements LegacyType5 {
  static final Logger _logger = const Logger('PendingActionModel');


  @HiveField(0)
  final String id;

  @HiveField(1)
  final String studentId;

  @HiveField(2)
  final String actionType;

  @HiveField(3)
  final String topicTitle;

  @HiveField(4)
  final String? sessionId;

  @HiveField(5)
  final Map<String, dynamic> payload;

  @HiveField(6)
  final DateTime createdAt;

  @HiveField(7)
  final String status;

  PendingActionModel({
    required this.id,
    required this.studentId,
    required this.actionType,
    this.topicTitle = '',
    this.sessionId,
    this.payload = const {},
    DateTime? createdAt,
    this.status = 'pending',
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'studentId': studentId,
    'actionType': actionType,
    'topicTitle': topicTitle,
    'sessionId': sessionId,
    'payload': payload,
    'createdAt': createdAt.toIso8601String(),
    'status': status,
  };

  factory PendingActionModel.fromJson(Map<String, dynamic> json) {
    final createdAt = json['createdAt'] != null
        ? DateTime.tryParse(json['createdAt'] as String)
        : null;
    if (createdAt == null) {
      _logger.w(
        'PendingActionModel ${json['id']} is missing a valid createdAt; '
        'using epoch sentinel instead of current time',
      );
    }
    return PendingActionModel(
      id: json['id'] as String,
      studentId: json['studentId'] as String,
      actionType: json['actionType'] as String,
      topicTitle: json['topicTitle'] as String? ?? '',
      sessionId: json['sessionId'] as String?,
      payload: json['payload'] is Map ? Map<String, dynamic>.from(json['payload'] as Map) : {},
      createdAt: createdAt ?? DateTimeCodec.unknown,
      status: json['status'] as String? ?? 'pending',
    );
  }

  PendingActionModel copyWith({
    String? id,
    String? studentId,
    String? actionType,
    String? topicTitle,
    String? sessionId,
    Map<String, dynamic>? payload,
    DateTime? createdAt,
    String? status,
  }) {
    return PendingActionModel(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      actionType: actionType ?? this.actionType,
      topicTitle: topicTitle ?? this.topicTitle,
      sessionId: sessionId ?? this.sessionId,
      payload: payload ?? this.payload,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
    );
  }
}

enum PendingActionType {
  schedule,
  reschedule,
  planAdjustment,
  createPlan,

  /// A change proposed by an agent tool (#166). The payload names the `tool`
  /// and the `args` it applies once the student accepted.
  toolChange,
}
