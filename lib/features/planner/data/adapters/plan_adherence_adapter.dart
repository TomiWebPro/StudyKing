import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_metric_model.dart';

class PlanAdherenceMetricAdapter extends TypeAdapter<PlanAdherenceMetric> {
  @override
  final int typeId = 30;

  @override
  PlanAdherenceMetric read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return fromFields(fields);
  }

  static PlanAdherenceMetric fromFields(Map<int, dynamic> fields) {
    return PlanAdherenceMetric(
      date: fields[0] as DateTime,
      studentId: fields[1] as String,
      plannedQuestions: fields[2] as int,
      actualQuestions: fields[3] as int,
      plannedMinutes: fields[4] as int,
      actualMinutes: fields[5] as int,
      adherenceScore: fields[6] as double,
      metadata: fields[7] != null
          ? Map<String, dynamic>.from(fields[7] as Map)
          : null,
    );
  }

  @override
  void write(BinaryWriter writer, PlanAdherenceMetric obj) {
    writer.writeByte(8);
    writer.writeByte(0);
    writer.write(obj.date);
    writer.writeByte(1);
    writer.write(obj.studentId);
    writer.writeByte(2);
    writer.write(obj.plannedQuestions);
    writer.writeByte(3);
    writer.write(obj.actualQuestions);
    writer.writeByte(4);
    writer.write(obj.plannedMinutes);
    writer.writeByte(5);
    writer.write(obj.actualMinutes);
    writer.writeByte(6);
    writer.write(obj.adherenceScore);
    writer.writeByte(7);
    writer.write(obj.metadata);
  }
}
