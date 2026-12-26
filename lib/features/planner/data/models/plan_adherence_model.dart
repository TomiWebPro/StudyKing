import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/study_utils.dart';

@HiveType(typeId: 33)
class PlanAdherenceModel extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String studentId;

  @HiveField(2)
  final DateTime date;

  @HiveField(3)
  final int plannedQuestions;

  @HiveField(4)
  final int actualQuestions;

  @HiveField(5)
  final int plannedMinutes;

  @HiveField(6)
  final int actualMinutes;

  @HiveField(7)
  final double adherenceScore;

  @HiveField(8)
  final String? planId;

  @HiveField(9)
  final Map<String, dynamic>? metadata;

  /// Which adherence dimensions this row actually observed.
  ///
  /// `null` on rows written before this field existed: both dimensions are
  /// treated as reported so historical scores stay unchanged. New rows
  /// carry the union of the sessions they aggregate - focus mode reports
  /// minutes only, a quiz reports questions only, and a reported zero is a
  /// real zero. Missingness must never be inferred from the actual values
  /// (#1938).
  @HiveField(10)
  final Set<AdherenceDimension>? reportedDimensions;

  bool get reportsQuestions =>
      reportedDimensions == null ||
      reportedDimensions!.contains(AdherenceDimension.questions);

  bool get reportsMinutes =>
      reportedDimensions == null ||
      reportedDimensions!.contains(AdherenceDimension.minutes);

  /// The dimensions this row reports, with legacy rows (no stored set)
  /// falling back to both.
  Set<AdherenceDimension> get effectiveReportedDimensions =>
      reportedDimensions ?? AdherenceDimension.values.toSet();

  PlanAdherenceModel({
    required this.id,
    required this.studentId,
    required this.date,
    this.plannedQuestions = 0,
    this.actualQuestions = 0,
    this.plannedMinutes = 0,
    this.actualMinutes = 0,
    this.adherenceScore = 0.0,
    this.planId,
    this.metadata,
    this.reportedDimensions,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'studentId': studentId,
    'date': date.toUtc().toIso8601String(),
    'plannedQuestions': plannedQuestions,
    'actualQuestions': actualQuestions,
    'plannedMinutes': plannedMinutes,
    'actualMinutes': actualMinutes,
    'adherenceScore': adherenceScore,
    'planId': planId,
    'metadata': metadata,
    'reportedDimensions': reportedDimensions?.map((d) => d.name).toList(),
  };

  factory PlanAdherenceModel.fromJson(Map<String, dynamic> json) => PlanAdherenceModel(
    id: json['id'],
    studentId: json['studentId'],
    date: DateTime.parse(json['date']),
    plannedQuestions: json['plannedQuestions'] ?? 0,
    actualQuestions: json['actualQuestions'] ?? 0,
    plannedMinutes: json['plannedMinutes'] ?? 0,
    actualMinutes: json['actualMinutes'] ?? 0,
    adherenceScore: (json['adherenceScore'] ?? 0.0).toDouble(),
    planId: json['planId'],
    metadata: json['metadata'] != null ? Map<String, dynamic>.from(json['metadata']) : null,
    reportedDimensions: json['reportedDimensions'] is List
        ? {
            for (final name in json['reportedDimensions'] as List)
              for (final dimension in AdherenceDimension.values)
                if (dimension.name == name.toString()) dimension,
          }
        : null,
  );

  PlanAdherenceModel copyWith({
    String? id,
    String? studentId,
    DateTime? date,
    int? plannedQuestions,
    int? actualQuestions,
    int? plannedMinutes,
    int? actualMinutes,
    double? adherenceScore,
    String? planId,
    Map<String, dynamic>? metadata,
    Set<AdherenceDimension>? reportedDimensions,
  }) {
    return PlanAdherenceModel(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      date: date ?? this.date,
      plannedQuestions: plannedQuestions ?? this.plannedQuestions,
      actualQuestions: actualQuestions ?? this.actualQuestions,
      plannedMinutes: plannedMinutes ?? this.plannedMinutes,
      actualMinutes: actualMinutes ?? this.actualMinutes,
      adherenceScore: adherenceScore ?? this.adherenceScore,
      planId: planId ?? this.planId,
      metadata: metadata ?? this.metadata,
      reportedDimensions: reportedDimensions ?? this.reportedDimensions,
    );
  }
}
