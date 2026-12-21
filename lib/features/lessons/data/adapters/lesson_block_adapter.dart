import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/core/data/enums.dart';

class LessonBlockAdapter extends TypeAdapter<LessonBlock> {
  static final Logger _logger = const Logger('LessonBlockAdapter');

  @override
  final int typeId = 6;

  @override
  LessonBlock read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    final rawType = fields[3];
    final LessonBlockType type;
    if (rawType is int) {
      if (rawType >= 0 && rawType < LessonBlockType.values.length) {
        type = LessonBlockType.values[rawType];
      } else {
        _logger.w(
          'Out-of-range LessonBlockType index $rawType; '
          'falling back to LessonBlockType.text.',
        );
        type = LessonBlockType.text;
      }
    } else if (rawType is LessonBlockType) {
      type = rawType;
    } else {
      type = LessonBlockType.text;
    }
    final rawSlide = fields[11];
    SlideType? slideType;
    if (rawSlide is int) {
      // Match LessonBlock.fromJson: an out-of-range index is not a slide,
      // never the nearest enum value (which would render as a wrong type).
      if (rawSlide >= 0 && rawSlide < SlideType.values.length) {
        slideType = SlideType.values[rawSlide];
      } else {
        _logger.w('Dropping out-of-range slide type index $rawSlide');
      }
    } else if (rawSlide is SlideType) {
      slideType = rawSlide;
    }
    // Field 12 is absent on records written before structured options
    // existed: keep null so the UI can fall back to legacy dash-line
    // detection, while a persisted empty list stays authoritative.
    final rawOptions = fields[12];
    final List<String>? options = rawOptions is List
        ? rawOptions.map((option) => option?.toString() ?? '').toList()
        : null;
    return LessonBlock(
      id: fields[0] as String,
      subjectId: fields[1] as String,
      lessonId: fields[2] as String,
      type: type,
      content: fields[4] as String,
      order: fields[5] as int? ?? 0,
      answerKey: fields[6] as String? ?? '',
      chapterTitle: fields[7] as String?,
      sectionTitle: fields[8] as String?,
      chapterOrder: fields[9] as int?,
      sectionOrder: fields[10] as int?,
      slideType: slideType,
      options: options,
    );
  }

  @override
  void write(BinaryWriter writer, LessonBlock obj) {
    writer
      ..writeByte(13)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.subjectId)
      ..writeByte(2)
      ..write(obj.lessonId)
      ..writeByte(3)
      ..write(obj.type.index)
      ..writeByte(4)
      ..write(obj.content)
      ..writeByte(5)
      ..write(obj.order)
      ..writeByte(6)
      ..write(obj.answerKey)
      ..writeByte(7)
      ..write(obj.chapterTitle)
      ..writeByte(8)
      ..write(obj.sectionTitle)
      ..writeByte(9)
      ..write(obj.chapterOrder)
      ..writeByte(10)
      ..write(obj.sectionOrder)
      ..writeByte(11)
      ..write(obj.slideType?.index)
      ..writeByte(12)
      ..write(obj.options);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LessonBlockAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
