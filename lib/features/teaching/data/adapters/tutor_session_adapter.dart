import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';

class TutorSessionAdapter extends TypeAdapter<TutorSession> {
  @override
  final int typeId = 28;

  @override
  TutorSession read(BinaryReader reader) {
    final numFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (var i = 0; i < numFields; i++) {
      final key = reader.readByte();
      final value = reader.read();
      fields[key] = value;
    }
    return TutorSession(
      id: fields[0] as String,
      studentId: fields[1] as String,
      subjectId: fields[2] as String,
      topicId: fields[3] as String,
      topicTitle: fields[4] as String,
      status: AdapterDecodeUtils.enumByIndex(
        SessionStatus.values,
        fields[5],
        fallback: SessionStatus.planned,
        context: 'TutorSession.status',
      ),
      startTime: DateTimeCodec.decode(
        fields[6] as int,
        isUtc: fields[18] as bool? ?? false,
      ),
      endTime: fields[7] != null
          ? DateTimeCodec.decode(
              fields[7] as int,
              isUtc: fields[19] as bool? ?? false,
            )
          : null,
      plannedDurationMinutes: fields[8] as int? ?? 45,
      lessonPlanJson: fields[9] as String? ?? '{}',
      questionsAsked: fields[10] as int? ?? 0,
      questionsCorrect: fields[11] as int? ?? 0,
      confidenceRating: fields[12] as int? ?? 0,
      tutorNotes: fields[13] as String?,
      topicsCovered: (fields[14] as List?)?.cast<String>() ?? [],
      totalMessages: fields[15] as int? ?? 0,
      totalTokensUsed: fields[16] as int? ?? 0,
      lessonId: fields[17] as String?,
      startTimeIsUtc: fields[18] as bool?,
      endTimeIsUtc: fields[19] as bool?,
      // Field 20 was added with the mid-lesson checkpoint (#3495); rows
      // written before it simply have no entry.
      evaluatedExercisesJson: fields[20] as String? ?? '[]',
    );
  }

  @override
  void write(BinaryWriter writer, TutorSession obj) {
    writer.writeByte(21);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.studentId);
    writer.writeByte(2);
    writer.write(obj.subjectId);
    writer.writeByte(3);
    writer.write(obj.topicId);
    writer.writeByte(4);
    writer.write(obj.topicTitle);
    writer.writeByte(5);
    writer.write(obj.status.index);
    writer.writeByte(6);
    writer.write(DateTimeCodec.encode(obj.startTime));
    writer.writeByte(7);
    writer.write(
      obj.endTime == null ? null : DateTimeCodec.encode(obj.endTime!),
    );
    writer.writeByte(8);
    writer.write(obj.plannedDurationMinutes);
    writer.writeByte(9);
    writer.write(obj.lessonPlanJson);
    writer.writeByte(10);
    writer.write(obj.questionsAsked);
    writer.writeByte(11);
    writer.write(obj.questionsCorrect);
    writer.writeByte(12);
    writer.write(obj.confidenceRating);
    writer.writeByte(13);
    writer.write(obj.tutorNotes);
    writer.writeByte(14);
    writer.write(obj.topicsCovered);
    writer.writeByte(15);
    writer.write(obj.totalMessages);
    writer.writeByte(16);
    writer.write(obj.totalTokensUsed);
    writer.writeByte(17);
    writer.write(obj.lessonId);
    writer.writeByte(18);
    writer.write(obj.startTimeIsUtc);
    writer.writeByte(19);
    writer.write(obj.endTimeIsUtc);
    writer.writeByte(20);
    writer.write(obj.evaluatedExercisesJson);
  }
}
