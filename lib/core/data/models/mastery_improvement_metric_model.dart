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
    'date': date.toIso8601String(),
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
    int levelIndex(Object? value) {
      final index = (value as num?)?.toInt() ?? 0;
      return index.clamp(0, MasteryLevel.values.length - 1);
    }

    return MasteryImprovementMetric(
      date: DateTime.tryParse(json['date'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      studentId: json['studentId'] is String ? json['studentId'] as String : '',
      topicId: json['topicId'] is String ? json['topicId'] as String : '',
      previousAccuracy: (json['previousAccuracy'] as num?)?.toDouble() ?? 0.0,
      currentAccuracy: (json['currentAccuracy'] as num?)?.toDouble() ?? 0.0,
      accuracyDelta: (json['accuracyDelta'] as num?)?.toDouble() ?? 0.0,
      previousMasteryLevel:
          (json['previousMasteryLevel'] as num?)?.toDouble() ?? 0.0,
      currentMasteryLevel:
          (json['currentMasteryLevel'] as num?)?.toDouble() ?? 0.0,
      previousLevel: MasteryLevel.values[levelIndex(json['previousLevel'])],
      currentLevel: MasteryLevel.values[levelIndex(json['currentLevel'])],
      metadata: json['metadata'] is Map
          ? Map<String, dynamic>.from(json['metadata'] as Map)
          : null,
    );
  }
}
