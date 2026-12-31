import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';

class EngagementNudgeModelAdapter extends TypeAdapter<EngagementNudgeModel> {
  @override
  final int typeId = 32;

  @override
  EngagementNudgeModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return EngagementNudgeModel(
      id: fields[0] as String,
      studentId: fields[1] as String,
      nudgeType: fields[2] as String,
      message: fields[3] as String,
      severity: fields[4] as String? ?? 'medium',
      topicId: fields[5] as String?,
      sentAt: DateTimeCodec.orUnknown(fields[6] as DateTime?, context: 'EngagementNudgeModel ${fields[0]} sentAt'),
      wasActedUpon: fields[7] as bool? ?? false,
      actedUponAt: fields[8] as DateTime?,
      hoursStudied: fields[9] as double?,
      // Absent in records written before field 10 existed.
      dayCount: fields[10] as int?,
      deliveryPending: fields[11] as bool? ?? false,
    );
  }


  @override
  void write(BinaryWriter writer, EngagementNudgeModel obj) {
    writer.writeByte(12);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.studentId);
    writer.writeByte(2);
    writer.write(obj.nudgeType);
    writer.writeByte(3);
    writer.write(obj.message);
    writer.writeByte(4);
    writer.write(obj.severity);
    writer.writeByte(5);
    writer.write(obj.topicId);
    writer.writeByte(6);
    writer.write(obj.sentAt);
    writer.writeByte(7);
    writer.write(obj.wasActedUpon);
    writer.writeByte(8);
    writer.write(obj.actedUponAt);
    writer.writeByte(9);
    writer.write(obj.hoursStudied);
    writer.writeByte(10);
    writer.write(obj.dayCount);
    writer.writeByte(11);
    writer.write(obj.deliveryPending);
  }
}
