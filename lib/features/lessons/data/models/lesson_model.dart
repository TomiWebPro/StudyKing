import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/utils/enum_decode_utils.dart';
import 'lesson_block_model.dart';

@HiveType(typeId: 7)
class Lesson extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String subjectId;

  @HiveField(2)
  final String title;

  @HiveField(3)
  final String topicId;

  @HiveField(4, defaultValue: [])
  final List<LessonBlock> blocks;

  @HiveField(5, defaultValue: 1)
  final int difficulty;

  @HiveField(6)
  final GeneratedBy generatedBy;

  @HiveField(7)
  final DateTime createdAt;

  @HiveField(8, defaultValue: '')
  final String? markscheme;

  @HiveField(9, defaultValue: '')
  final String? sessionId;

  /// Whether this lesson has been reviewed and approved. Auto-created (AI)
  /// lessons default to [ValidationStatus.pending] until a human/validator
  /// approves them (vision_next_term.md §4.3).
  @HiveField(10, defaultValue: ValidationStatus.pending)
  final ValidationStatus validationStatus;

  /// Traceability edge lesson→source: the id of the [Source] this lesson was
  /// generated from (via `ContentPipeline` → `LessonAgentService`).
  /// Empty for manually created lessons or legacy lessons written before the
  /// field existed (migration-safe default `''`).
  @HiveField(11, defaultValue: '')
  final String sourceId;

  Lesson({
    required this.id,
    required this.subjectId,
    required this.title,
    required this.topicId,
    List<LessonBlock>? blocks,
    this.difficulty = 1,
    this.generatedBy = GeneratedBy.manual,
    required this.createdAt,
    this.markscheme,
    this.sessionId,
    this.validationStatus = ValidationStatus.pending,
    this.sourceId = '',
  }) : blocks = blocks ?? [];

  Map<String, dynamic> toJson() => {
    'id': id,
    'subjectId': subjectId,
    'title': title,
    'topicId': topicId,
    'blocks': blocks.map((b) => b.toJson()).toList(),
    'difficulty': difficulty,
    'generatedBy': generatedBy.index,
    'createdAt': createdAt.toIso8601String(),
    'markscheme': markscheme,
    'sessionId': sessionId,
    'validationStatus': validationStatus.index,
    'sourceId': sourceId,
  };

  factory Lesson.fromJson(Map<String, dynamic> json) => Lesson(
    id: json['id'],
    subjectId: json['subjectId'],
    title: json['title'],
    topicId: json['topicId'],
    blocks: (json['blocks'] as List? ?? []).map((b) => LessonBlock.fromJson(b)).toList(),
    difficulty: json['difficulty'] ?? 1,
    generatedBy: EnumDecodeUtils.enumAt(
      GeneratedBy.values,
      json['generatedBy'],
      // Preserves the historical `?? 0` default for missing data.
      fallback: GeneratedBy.ai,
      context: 'Lesson.fromJson.generatedBy',
    ),
    createdAt: DateTime.parse(json['createdAt']),
    markscheme: json['markscheme'],
    sessionId: json['sessionId'],
    validationStatus: _parseValidationStatus(json['validationStatus']),
    sourceId: json['sourceId'] as String? ?? '',
  );

  static ValidationStatus _parseValidationStatus(dynamic raw) {
    return EnumDecodeUtils.enumAt(
      ValidationStatus.values,
      raw,
      fallback: ValidationStatus.pending,
      context: 'Lesson.fromJson.validationStatus',
    );
  }

  Lesson copyWith({
    String? id,
    String? subjectId,
    String? title,
    String? topicId,
    List<LessonBlock>? blocks,
    int? difficulty,
    GeneratedBy? generatedBy,
    DateTime? createdAt,
    String? markscheme,
    String? sessionId,
    ValidationStatus? validationStatus,
    String? sourceId,
  }) {
    return Lesson(
      id: id ?? this.id,
      subjectId: subjectId ?? this.subjectId,
      title: title ?? this.title,
      topicId: topicId ?? this.topicId,
      blocks: blocks ?? this.blocks,
      difficulty: difficulty ?? this.difficulty,
      generatedBy: generatedBy ?? this.generatedBy,
      createdAt: createdAt ?? this.createdAt,
      markscheme: markscheme ?? this.markscheme,
      sessionId: sessionId ?? this.sessionId,
      validationStatus: validationStatus ?? this.validationStatus,
      sourceId: sourceId ?? this.sourceId,
    );
  }
}
