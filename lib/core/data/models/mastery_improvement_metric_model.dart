import 'mastery_state_model.dart';
import '../../utils/enum_decode_utils.dart';

class MasteryImprovementMetric {
  final DateTime date;
  final String studentId;
  final String topicId;
  final double previousAccuracy;
  final double currentAccuracy;
  final double accuracyDelta;
  final double previousMasteryLevel;
  final double currentMasteryLevel;
  final MasteryLevel previousLevel;
  final MasteryLevel currentLevel;
  final Map<String, dynamic>? metadata;

  MasteryImprovementMetric({
    required this.date,
    required this.studentId,
    required this.topicId,
    required this.previousAccuracy,
    required this.currentAccuracy,
    required this.accuracyDelta,
    required this.previousMasteryLevel,
    required this.currentMasteryLevel,
    required this.previousLevel,
    required this.currentLevel,
    this.metadata,
  });

  bool get leveledUp => currentLevel.index > previousLevel.index;

  Map<String, dynamic> toJson() => {
    'date': date.toUtc().toIso8601String(),
    'studentId': studentId,
    'topicId': topicId,
    'previousAccuracy': previousAccuracy,
    'currentAccuracy': currentAccuracy,
    'accuracyDelta': accuracyDelta,
    'previousMasteryLevel': previousMasteryLevel,
    'currentMasteryLevel': currentMasteryLevel,
    'previousLevel': previousLevel.index,
    'currentLevel': currentLevel.index,
    'leveledUp': leveledUp,
    'metadata': metadata,
  };

  /// Rebuilds a metric from its [toJson] map (used by backup restore).
  /// Unknown keys (e.g. the computed `leveledUp` flag and backup envelope
  /// markers) are ignored; missing or malformed values fall back to
  /// neutral defaults instead of throwing.
  factory MasteryImprovementMetric.fromJson(Map<String, dynamic> json) {
    double asDouble(Object? value) => value is num ? value.toDouble() : 0.0;

    MasteryLevel asLevel(Object? value) {
      return EnumDecodeUtils.enumAt(
        MasteryLevel.values,
        value,
        fallback: MasteryLevel.novice,
        context: 'MasteryImprovementMetric.fromJson.level',
      );
    }

    String asString(Object? value) => value is String ? value : '';

    final rawDate = json['date'];
    final date = rawDate is DateTime
        ? rawDate
        : (rawDate is String ? DateTime.tryParse(rawDate) : null) ??
              DateTime.fromMillisecondsSinceEpoch(0);
    return MasteryImprovementMetric(
      date: date,
      studentId: asString(json['studentId']),
      topicId: asString(json['topicId']),
      previousAccuracy: asDouble(json['previousAccuracy']),
      currentAccuracy: asDouble(json['currentAccuracy']),
      accuracyDelta: asDouble(json['accuracyDelta']),
      previousMasteryLevel: asDouble(json['previousMasteryLevel']),
      currentMasteryLevel: asDouble(json['currentMasteryLevel']),
      previousLevel: asLevel(json['previousLevel']),
      currentLevel: asLevel(json['currentLevel']),
      metadata: json['metadata'] is Map
          ? Map<String, dynamic>.from(json['metadata'] as Map)
          : null,
    );
  }
}
