import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/time_utils.dart' show calendarDaysBetween;
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';

enum MasteryLevel {
  novice,
  browsing,
  developing,
  proficient,
  expert,
}

@HiveType(typeId: 16)
class MasteryState extends HiveObject {
  /// [lastAttempt] of a state that has never been attempted (#2450).
  /// The epoch, not `now`: a read-miss state must never look like fresh
  /// practice to streak, recency or urgency walks.
  static final DateTime neverAttempted =
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  @HiveField(0)
  final String studentId;

  @HiveField(1)
  final String topicId;

  @HiveField(2)
  final double accuracy;

  @HiveField(3)
  final double confidenceTrend;

  @HiveField(4)
  final double speedTrend;

  @HiveField(5)
  final double forgettingRisk;

  @HiveField(6)
  final int totalAttempts;

  @HiveField(7)
  final int correctAttempts;

  @HiveField(8)
  final double averageTimeMs;

  @HiveField(9)
  final DateTime lastAttempt;

  @HiveField(10)
  final DateTime lastUpdated;

  @HiveField(11)
  final int currentStreak;

  @HiveField(12)
  final int bestStreak;

  @HiveField(13)
  final List<int> recentConfidence;

  @HiveField(14)
  final List<double> recentAccuracy;

  @HiveField(15)
  final MasteryLevel masteryLevel;

  @HiveField(16)
  final double readinessScore;

  @HiveField(17)
  final double reviewUrgency;

  @HiveField(18)
  final List<String> weakSubtopics;

  /// Subject ID that this topic belongs to, enabling subject-scoped
  /// weak-topic queries for multi-syllabus students.
  @HiveField(19, defaultValue: '')
  final String subjectId;

  MasteryState({
    required this.studentId,
    required this.topicId,
    this.accuracy = 0.0,
    this.confidenceTrend = 0.5,
    this.speedTrend = 0.5,
    this.forgettingRisk = 0.0,
    this.totalAttempts = 0,
    this.correctAttempts = 0,
    this.averageTimeMs = 0.0,
    required this.lastAttempt,
    required this.lastUpdated,
    this.currentStreak = 0,
    this.bestStreak = 0,
    this.recentConfidence = const [],
    this.recentAccuracy = const [],
    this.masteryLevel = MasteryLevel.novice,
    this.readinessScore = 0.0,
    this.reviewUrgency = 0.0,
    this.weakSubtopics = const [],
    this.subjectId = '',
  });

  /// Accuracy over all attempts of [states]: a topic weighs as much as it was
  /// practised, so one answer does not count like a hundred (#1739). Zero
  /// when nothing was attempted.
  static double pooledAccuracy(Iterable<MasteryState> states) {
    var correct = 0;
    var total = 0;
    for (final state in states) {
      correct += state.correctAttempts;
      total += state.totalAttempts;
    }
    return total > 0 ? correct / total : 0.0;
  }

  factory MasteryState.initial({
    required String studentId,
    required String topicId,
    String subjectId = '',
  }) {
    final now = DateTime.now();
    return MasteryState(
      studentId: studentId,
      topicId: topicId,
      subjectId: subjectId,
      // Epoch sentinel, never `now`: a never-attempted state must not look
      // like fresh activity to streak, recency or urgency walks (#2450).
      // A real attempt stamps `lastAttempt` in
      // MasteryCalculationService.recordAttempt.
      lastAttempt: neverAttempted,
      lastUpdated: now,
    );
  }

  Map<String, dynamic> toJson() => {
    'studentId': studentId,
    'topicId': topicId,
    'accuracy': accuracy,
    'confidenceTrend': confidenceTrend,
    'speedTrend': speedTrend,
    'forgettingRisk': forgettingRisk,
    'totalAttempts': totalAttempts,
    'correctAttempts': correctAttempts,
    'averageTimeMs': averageTimeMs,
    'lastAttempt': lastAttempt.toUtc().toIso8601String(),
    'lastUpdated': lastUpdated.toUtc().toIso8601String(),
    'currentStreak': currentStreak,
    'bestStreak': bestStreak,
    'recentConfidence': recentConfidence,
    'recentAccuracy': recentAccuracy,
    'masteryLevel': masteryLevel.index,
    'readinessScore': readinessScore,
    'reviewUrgency': reviewUrgency,
    'weakSubtopics': weakSubtopics,
    'subjectId': subjectId,
  };

  factory MasteryState.fromJson(Map<String, dynamic> json) {
    // The same decoder as MasteryStateAdapter: index or name (#2619).
    final masteryLevel = AdapterDecodeUtils.enumByIndex(
      MasteryLevel.values,
      json['masteryLevel'],
      fallback: MasteryLevel.novice,
      context: 'MasteryState.fromJson.masteryLevel',
    );
    return MasteryState(
      studentId: json['studentId'],
      topicId: json['topicId'],
      accuracy: (json['accuracy'] ?? 0.0).toDouble(),
      confidenceTrend: (json['confidenceTrend'] ?? 0.5).toDouble(),
      speedTrend: (json['speedTrend'] ?? 0.5).toDouble(),
      forgettingRisk: (json['forgettingRisk'] ?? 0.0).toDouble(),
      totalAttempts: json['totalAttempts'] ?? 0,
      correctAttempts: json['correctAttempts'] ?? 0,
      averageTimeMs: (json['averageTimeMs'] ?? 0.0).toDouble(),
      // toJson writes UTC ISO strings; restore to local so a restored row
      // buckets on the student's local day like a live one (#3350).
      lastAttempt: DateTime.parse(json['lastAttempt']).toLocal(),
      lastUpdated: DateTime.parse(json['lastUpdated']).toLocal(),
      currentStreak: json['currentStreak'] ?? 0,
      bestStreak: json['bestStreak'] ?? 0,
      recentConfidence: List<int>.from(json['recentConfidence'] ?? []),
      recentAccuracy: (json['recentAccuracy'] as List?)?.map((e) => (e as num).toDouble()).toList() ?? [],
      masteryLevel: masteryLevel,
      readinessScore: (json['readinessScore'] ?? 0.0).toDouble(),
      reviewUrgency: (json['reviewUrgency'] ?? 0.0).toDouble(),
      weakSubtopics: List<String>.from(json['weakSubtopics'] ?? []),
      subjectId: json['subjectId'] ?? '',
    );
  }

  /// Review urgency as of [now], derived from the time elapsed since
  /// [lastAttempt] instead of the value persisted when the attempt was
  /// recorded.
  ///
  /// The persisted [reviewUrgency] reflects the gap *before* the last
  /// attempt, so reading it later ranks a freshly reviewed topic as the most
  /// urgent while a neglected topic keeps the low urgency it was given right
  /// after its last review. Scoring must recompute it at read time (#1351).
  double reviewUrgencyAt(DateTime now) =>
      reviewUrgencyFor(calendarDaysBetween(now, lastAttempt), forgettingRisk);

  /// Review-urgency bands shared by write-time recording
  /// ([MasteryCalculationService]) and read-time scoring
  /// ([ReadinessScorer]) so both always agree.
  static double reviewUrgencyFor(int daysSinceAttempt, double forgettingRisk) {
    double urgency;
    if (daysSinceAttempt <= 0) {
      urgency = 0.1;
    } else if (daysSinceAttempt <= 1) {
      urgency = 0.3;
    } else if (daysSinceAttempt <= 3) {
      urgency = 0.5 + (forgettingRisk * 0.2);
    } else if (daysSinceAttempt <= 7) {
      urgency = 0.7 + (forgettingRisk * 0.15);
    } else {
      urgency = 0.9 + (forgettingRisk * 0.1);
    }
    return urgency.clamp(0.0, 1.0);
  }

  MasteryState copyWith({
    String? studentId,
    String? topicId,
    double? accuracy,
    double? confidenceTrend,
    double? speedTrend,
    double? forgettingRisk,
    int? totalAttempts,
    int? correctAttempts,
    double? averageTimeMs,
    DateTime? lastAttempt,
    DateTime? lastUpdated,
    int? currentStreak,
    int? bestStreak,
    List<int>? recentConfidence,
    List<double>? recentAccuracy,
    MasteryLevel? masteryLevel,
    double? readinessScore,
    double? reviewUrgency,
    List<String>? weakSubtopics,
    String? subjectId,
  }) {
    return MasteryState(
      studentId: studentId ?? this.studentId,
      topicId: topicId ?? this.topicId,
      accuracy: accuracy ?? this.accuracy,
      confidenceTrend: confidenceTrend ?? this.confidenceTrend,
      speedTrend: speedTrend ?? this.speedTrend,
      forgettingRisk: forgettingRisk ?? this.forgettingRisk,
      totalAttempts: totalAttempts ?? this.totalAttempts,
      correctAttempts: correctAttempts ?? this.correctAttempts,
      averageTimeMs: averageTimeMs ?? this.averageTimeMs,
      lastAttempt: lastAttempt ?? this.lastAttempt,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      currentStreak: currentStreak ?? this.currentStreak,
      bestStreak: bestStreak ?? this.bestStreak,
      recentConfidence: recentConfidence ?? this.recentConfidence,
      recentAccuracy: recentAccuracy ?? this.recentAccuracy,
      masteryLevel: masteryLevel ?? this.masteryLevel,
      readinessScore: readinessScore ?? this.readinessScore,
      reviewUrgency: reviewUrgency ?? this.reviewUrgency,
      weakSubtopics: weakSubtopics ?? this.weakSubtopics,
      subjectId: subjectId ?? this.subjectId,
    );
  }
}
