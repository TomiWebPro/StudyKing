import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';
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
    final rawCriteriaField = fields[7];
    if (rawCriteriaField != null && rawCriteriaField is! Map) {
      // Match AdapterDecodeUtils.safeStringMap: a legacy or corrupt frame
      // with a non-Map criteria field degrades to null instead of throwing
      // a TypeError that discards the whole badge on restore (#2740/#2821).
      _logger.w(
        'Expected a Map for Badge.criteria but found '
        '${rawCriteriaField.runtimeType}; falling back to null.',
      );
    }
    final rawCriteria = rawCriteriaField is Map ? rawCriteriaField : null;
    // #1637: decode criteria entry-wise so one non-string key no longer
    // discards every valid criterion of the badge on restore; a map with no
    // valid entry left still degrades to null (#2740).
    final criteriaResult = rawCriteria == null
        ? null
        : decodeMapElementWise<String, dynamic>(
            rawCriteria,
            (key, value) => MapEntry(key as String, value),
            logger: _logger,
            context: 'badge criteria',
          );
    final criteria = criteriaResult == null
        ? null
        : criteriaResult.items.isEmpty && criteriaResult.hasErrors
            ? null
            : Map<String, dynamic>.fromEntries(criteriaResult.items);
    return BadgeModel(
      id: AdapterDecodeUtils.safeString(
        fields[0],
        fallback: '',
        context: 'Badge.id',
      ),
      studentId: AdapterDecodeUtils.safeString(
        fields[1],
        fallback: '',
        context: 'Badge.studentId',
      ),
      name: AdapterDecodeUtils.safeString(
        fields[2],
        fallback: '',
        context: 'Badge.name',
      ),
      description: AdapterDecodeUtils.safeString(
        fields[3],
        fallback: '',
        context: 'Badge.description',
      ),
      iconName: fields[4] as String? ?? 'emoji_events',
      category: fields[5] as String? ?? 'general',
      unlockedAt: DateTimeCodec.orUnknown(
        fields[6] as DateTime?,
        context: 'BadgeModel ${fields[0]} unlockedAt',
      ),
      criteria: criteria,
      definitionId: fields[8] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, BadgeModel obj) {
    writer
      ..writeByte(9)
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
      ..write(obj.criteria)
      ..writeByte(8)
      ..write(obj.definitionId);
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
