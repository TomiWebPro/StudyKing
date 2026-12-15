import 'mastery_state_model.dart';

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

  factory MasteryImprovementMetric.fromJson(Map<String, dynamic> json) {
    double asDouble(Object? value) => value is num ? value.toDouble() : 0.0;

    MasteryLevel asLevel(Object? value) {
      final index = value is num ? value.toInt() : 0;
      return MasteryLevel.values[index.clamp(
        0,
        MasteryLevel.values.length - 1,
      )];
    }

    final rawDate = json['date'];
    return MasteryImprovementMetric(
      date: rawDate is DateTime ? rawDate : DateTime.parse(rawDate as String),
      studentId: json['studentId'] as String? ?? '',
      topicId: json['topicId'] as String? ?? '',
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
