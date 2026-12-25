import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/services/mastery_thresholds.dart';

@HiveType(typeId: 17)
class TopicDependency extends HiveObject {
  @HiveField(0)
  final String topicId;

  @HiveField(1)
  final List<String> prerequisites;

  @HiveField(2)
  final List<String> downstreamTopics;

  @HiveField(3)
  final double syllabusWeight;

  @HiveField(4)
  final Map<String, double> dependencyWeights;

  @HiveField(5)
  final int estimatedQuestions;

  @HiveField(6)
  final int estimatedMinutes;

  @HiveField(7)
  final double masteryThreshold;

  @HiveField(8)
  final bool isRequired;

  @HiveField(9)
  final String? parentTopicId;

  @HiveField(10)
  final int sortOrder;

  TopicDependency({
    required this.topicId,
    this.prerequisites = const [],
    this.downstreamTopics = const [],
    this.syllabusWeight = 1.0,
    this.dependencyWeights = const {},
    this.estimatedQuestions = 10,
    this.estimatedMinutes = 30,
    this.masteryThreshold = MasteryThresholds.defaultThreshold,
    this.isRequired = true,
    this.parentTopicId,
    this.sortOrder = 0,
  });

  bool isReady(List<String> completedTopicIds, double? readinessScore) {
    // Optional topics ("can be skipped") are always ready: honour the
    // persisted [isRequired] flag so turning the Required switch off
    // actually bypasses the prerequisite/readiness gate.
    if (!isRequired) return true;
    if (prerequisites.isEmpty) return true;
    final allPrereqsMet = prerequisites.every((p) => completedTopicIds.contains(p));
    if (!allPrereqsMet) return false;
    if (readinessScore != null && readinessScore < masteryThreshold) return false;
    return true;
  }

  double calculatePriority({
    required double masteryState,
    required bool isPrerequisite,
    required int downstreamCount,
  }) {
    double priority = syllabusWeight;

    if (masteryState < masteryThreshold) {
      priority *= 1 + (masteryThreshold - masteryState);
    }

    if (isPrerequisite) {
      priority *= 1.5;
    }

    priority *= (1 + downstreamCount * 0.1);

    return priority.clamp(0.0, 10.0);
  }

  Map<String, dynamic> toJson() => {
    'topicId': topicId,
    'prerequisites': prerequisites,
    'downstreamTopics': downstreamTopics,
    'syllabusWeight': syllabusWeight,
    'dependencyWeights': dependencyWeights,
    'estimatedQuestions': estimatedQuestions,
    'estimatedMinutes': estimatedMinutes,
    'masteryThreshold': masteryThreshold,
    'isRequired': isRequired,
    'parentTopicId': parentTopicId,
    'sortOrder': sortOrder,
  };

  static String _requireTopicId(Map<String, dynamic> json) {
    final topicId = json['topicId'];
    if (topicId is String) return topicId;
    throw FormatException('TopicDependency missing topicId', json);
  }

  static Map<String, double> _weightsFromJson(Map<dynamic, dynamic> raw) =>
      raw.map((k, v) => MapEntry(k.toString(), (v as num).toDouble()));

  factory TopicDependency.fromJson(Map<String, dynamic> json) => TopicDependency(
    topicId: _requireTopicId(json),
    prerequisites: List<String>.from(json['prerequisites'] ?? []),
    downstreamTopics: List<String>.from(json['downstreamTopics'] ?? []),
    syllabusWeight: (json['syllabusWeight'] ?? 1.0).toDouble(),
    dependencyWeights: json['dependencyWeights'] == null
        ? {}
        : _weightsFromJson(json['dependencyWeights'] as Map<dynamic, dynamic>),
    estimatedQuestions: json['estimatedQuestions'] ?? 10,
    estimatedMinutes: json['estimatedMinutes'] ?? 30,
    masteryThreshold: (json['masteryThreshold'] ??
            MasteryThresholds.defaultThreshold)
        .toDouble(),
    isRequired: json['isRequired'] ?? true,
    parentTopicId: json['parentTopicId'],
    sortOrder: json['sortOrder'] ?? 0,
  );

  factory TopicDependency.fromTopic({
    required String topicId,
    required List<String> childTopicIds,
    String? parentId,
    int? sortOrder,
  }) => TopicDependency(
    topicId: topicId,
    downstreamTopics: childTopicIds,
    parentTopicId: parentId,
    sortOrder: sortOrder ?? 0,
  );

  TopicDependency copyWith({
    String? topicId,
    List<String>? prerequisites,
    List<String>? downstreamTopics,
    double? syllabusWeight,
    Map<String, double>? dependencyWeights,
    int? estimatedQuestions,
    int? estimatedMinutes,
    double? masteryThreshold,
    bool? isRequired,
    String? parentTopicId,
    bool clearParentTopicId = false,
    int? sortOrder,
  }) {
    return TopicDependency(
      topicId: topicId ?? this.topicId,
      prerequisites: prerequisites ?? this.prerequisites,
      downstreamTopics: downstreamTopics ?? this.downstreamTopics,
      syllabusWeight: syllabusWeight ?? this.syllabusWeight,
      dependencyWeights: dependencyWeights ?? this.dependencyWeights,
      estimatedQuestions: estimatedQuestions ?? this.estimatedQuestions,
      estimatedMinutes: estimatedMinutes ?? this.estimatedMinutes,
      masteryThreshold: masteryThreshold ?? this.masteryThreshold,
      isRequired: isRequired ?? this.isRequired,
      parentTopicId:
          clearParentTopicId ? null : parentTopicId ?? this.parentTopicId,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}