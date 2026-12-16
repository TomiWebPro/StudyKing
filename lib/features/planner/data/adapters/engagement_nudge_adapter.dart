import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';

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
      sentAt: fields[6] as DateTime,
      wasActedUpon: fields[7] as bool? ?? false,
      actedUponAt: fields[8] as DateTime?,
      hoursStudied: fields[9] as double?,
      // Absent in records written before field 10 existed.
      dayCount: fields[10] as int?,
      // Absent in records written before the delivery-state fields existed.
      // Read them as already delivered: a legacy record was written by the
      // old persist-then-notify path, and treating it as pending would let
      // the retry path re-notify a nudge that may already have been shown.
      deliveryState: fields[11] as String? ?? NudgeDeliveryState.delivered.name,
      deliveryAttempts: fields[12] as int? ?? 0,
      deliveredAt: fields[13] as DateTime?,
      deliveryClaimedAt: fields[14] as DateTime?,
      dueCount: fields[15] as int?,
    );
  }

  @override
  void write(BinaryWriter writer, EngagementNudgeModel obj) {
    writer.writeByte(16);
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
    writer.write(obj.deliveryState);
    writer.writeByte(12);
    writer.write(obj.deliveryAttempts);
    writer.writeByte(13);
    writer.write(obj.deliveredAt);
    writer.writeByte(14);
    writer.write(obj.deliveryClaimedAt);
    writer.writeByte(15);
    writer.write(obj.dueCount);
  }
}
