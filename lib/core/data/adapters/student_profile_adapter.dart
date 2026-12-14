import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';

class StudentProfileAdapter extends TypeAdapter<StudentProfileModel> {
  @override
  final int typeId = 46;

  @override
  StudentProfileModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return StudentProfileModel(
      studentId: fields[0] as String,
      goals: (fields[1] as List?)?.whereType<String>().toList() ?? const [],
      preferredMethods:
          (fields[2] as List?)?.whereType<String>().toList() ?? const [],
      workloadLimitMinutesPerDay: (fields[3] as num?)?.toInt(),
      maxSessionMinutes: (fields[4] as num?)?.toInt(),
      commitments:
          (fields[5] as List?)?.whereType<String>().toList() ?? const [],
      fatigueLevel: fields[6] as String?,
      updatedAt: fields[7] as DateTime? ?? DateTime.now(),
      summaryCount: (fields[8] as num?)?.toInt() ?? 0,
    );
  }

  @override
  void write(BinaryWriter writer, StudentProfileModel obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.studentId)
      ..writeByte(1)
      ..write(obj.goals)
      ..writeByte(2)
      ..write(obj.preferredMethods)
      ..writeByte(3)
      ..write(obj.workloadLimitMinutesPerDay)
      ..writeByte(4)
      ..write(obj.maxSessionMinutes)
      ..writeByte(5)
      ..write(obj.commitments)
      ..writeByte(6)
      ..write(obj.fatigueLevel)
      ..writeByte(7)
      ..write(obj.updatedAt)
      ..writeByte(8)
      ..write(obj.summaryCount);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudentProfileAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
