import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/element_wise_decode.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';

class BadgeModelAdapter extends TypeAdapter<BadgeModel> {
  static final Logger _logger = const Logger('BadgeModelAdapter');

  @override
  final int typeId = 8;

  @override
  BadgeModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    final rawCriteria = fields[7] as Map?;
    // #1637: decode criteria entry-wise so one non-string key no longer
    // discards every valid criterion of the badge on restore.
    final criteria = rawCriteria == null
        ? null
        : Map<String, dynamic>.fromEntries(
            decodeMapElementWise<String, dynamic>(
              rawCriteria,
              (key, value) => MapEntry(key as String, value),
              logger: _logger,
              context: 'badge criteria',
            ).items,
          );
    return BadgeModel(
      id: fields[0] as String,
      studentId: fields[1] as String,
      name: fields[2] as String,
      description: fields[3] as String,
      iconName: fields[4] as String? ?? 'emoji_events',
      category: fields[5] as String? ?? 'general',
      unlockedAt: DateTimeCodec.orUnknown(fields[6] as DateTime?,
          context: 'BadgeModel ${fields[0]} unlockedAt'),
      criteria: criteria,
    );
  }


  @override
  void write(BinaryWriter writer, BadgeModel obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.studentId)
      ..writeByte(2)
      ..write(obj.name)
      ..writeByte(3)
      ..write(obj.description)
      ..writeByte(4)
      ..write(obj.iconName)
      ..writeByte(5)
      ..write(obj.category)
      ..writeByte(6)
      ..write(obj.unlockedAt)
      ..writeByte(7)
      ..write(obj.criteria);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BadgeModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
