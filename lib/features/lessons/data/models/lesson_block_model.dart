import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/utils/enum_decode_utils.dart';

@HiveType(typeId: 6)
class LessonBlock extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String subjectId;

  @HiveField(2)
  final String lessonId;

  @HiveField(3)
  final LessonBlockType type;

  @HiveField(4)
  final String content;

  @HiveField(5)
  final int order;

  @HiveField(6, defaultValue: '')
  final String answerKey;

  @HiveField(7)
  final String? chapterTitle;

  @HiveField(8)
  final String? sectionTitle;

  @HiveField(9)
  final int? chapterOrder;

  @HiveField(10)
  final int? sectionOrder;

  @HiveField(11)
  final SlideType? slideType;

  /// Structured multiple-choice options for quiz blocks.
  ///
  /// `null` means the block was persisted before this field existed (legacy
  /// data), so the UI may still fall back to dash-line detection in
  /// [content]. An empty list means the producer explicitly declared "no
  /// options" (short-answer quiz) and the heuristic must not run.
  @HiveField(12)
  final List<String>? options;

  LessonBlock({
    required this.id,
    required this.subjectId,
    required this.lessonId,
    required this.type,
    required this.content,
    this.order = 0,
    this.answerKey = '',
    this.chapterTitle,
    this.sectionTitle,
    this.chapterOrder,
    this.sectionOrder,
    this.slideType,
    this.options,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'subjectId': subjectId,
    'lessonId': lessonId,
    'type': type.index,
    'content': content,
    'order': order,
    'answerKey': answerKey,
    'chapterTitle': chapterTitle,
    'sectionTitle': sectionTitle,
    'chapterOrder': chapterOrder,
    'sectionOrder': sectionOrder,
    'slideType': slideType?.index,
    'options': options,
  };

  factory LessonBlock.fromJson(Map<String, dynamic> json) {
    return LessonBlock(
      id: json['id'],
      subjectId: json['subjectId'],
      lessonId: json['lessonId'],
      type: EnumDecodeUtils.enumAt(
        LessonBlockType.values,
        json['type'],
        fallback: LessonBlockType.text,
        context: 'LessonBlock.fromJson.type',
      ),
      content: json['content'],
      order: json['order'] ?? 0,
      answerKey: json['answerKey'] ?? '',
      chapterTitle: json['chapterTitle'],
      sectionTitle: json['sectionTitle'],
      chapterOrder: json['chapterOrder'],
      sectionOrder: json['sectionOrder'],
      slideType: EnumDecodeUtils.enumAt<SlideType?>(
        SlideType.values,
        json['slideType'],
        fallback: null,
        context: 'LessonBlock.fromJson.slideType',
      ),
      options: _optionsFromJson(json['options']),
    );
  }

  /// Decodes the persisted [options] field.
  ///
  /// Only a JSON array counts as structured options; a missing/null field
  /// stays `null` so legacy blocks keep the dash-line fallback, while an
  /// explicitly persisted empty array stays `[]`.
  static List<String>? _optionsFromJson(dynamic value) {
    if (value is! List) return null;
    return value.map((option) => option?.toString() ?? '').toList();
  }

  LessonBlock copyWith({
    String? id,
    String? subjectId,
    String? lessonId,
    LessonBlockType? type,
    String? content,
    int? order,
    String? answerKey,
    String? chapterTitle,
    String? sectionTitle,
    int? chapterOrder,
    int? sectionOrder,
    SlideType? slideType,
    List<String>? options,
  }) {
    return LessonBlock(
      id: id ?? this.id,
      subjectId: subjectId ?? this.subjectId,
      lessonId: lessonId ?? this.lessonId,
      type: type ?? this.type,
      content: content ?? this.content,
      order: order ?? this.order,
      answerKey: answerKey ?? this.answerKey,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      sectionTitle: sectionTitle ?? this.sectionTitle,
      chapterOrder: chapterOrder ?? this.chapterOrder,
      sectionOrder: sectionOrder ?? this.sectionOrder,
      slideType: slideType ?? this.slideType,
      options: options ?? this.options,
    );
  }
}
