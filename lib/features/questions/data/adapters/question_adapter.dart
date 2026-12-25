import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/enums.dart';

class QuestionAdapter extends TypeAdapter<Question> {
  @override
  final int typeId = 2;

  @override
  Question read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Question(
      id: fields[0] as String,
      text: fields[1] as String,
      type: AdapterDecodeUtils.enumByIndex(
        QuestionType.values,
        fields[2],
        fallback: QuestionType.singleChoice,
        context: 'Question.type',
      ),
      difficulty: fields[3] as int? ?? 1,
      subjectId: fields[4] as String,
      topicId: fields[5] as String,
      variantIds: AdapterDecodeUtils.filterTypedList<String>(
        fields[6],
        context: 'Question.variantIds',
      ),
      sourceIds: AdapterDecodeUtils.filterTypedList<String>(
        fields[7],
        context: 'Question.sourceIds',
      ),
      options: AdapterDecodeUtils.filterTypedList<String>(
        fields[8],
        context: 'Question.options',
      ),
      allowedAnswerTypes: fields[9] as String? ?? '',
      markscheme: fields[10],
      model: fields[11] as String?,
      topic: fields[12] as String?,
      tags: AdapterDecodeUtils.filterTypedList<String>(
        fields[13],
        context: 'Question.tags',
      ),
      explanation: fields[14] as String?,
      difficultyText: fields[15] as String?,
      createdAt: fields[16] as DateTime,
      updatedAt: fields[17] as DateTime,
      nextReview: fields[18] as DateTime?,
      variantGroupId: fields[19] as String? ?? '',
      srDataJson: fields[20] as String?,
      validationStatus: AdapterDecodeUtils.enumByIndex(
        ValidationStatus.values,
        fields[21],
        fallback: ValidationStatus.pending,
        context: 'Question.validationStatus',
      ),
      answerVerification: AdapterDecodeUtils.enumByIndex(
        AnswerVerification.values,
        fields[22],
        fallback: AnswerVerification.unverified,
        context: 'Question.answerVerification',
      ),
      verificationSource: AdapterDecodeUtils.enumByIndex(
        VerificationSource.values,
        fields[23],
        fallback: VerificationSource.none,
        context: 'Question.verificationSource',
      ),
    );
  }

  @override
  void write(BinaryWriter writer, Question obj) {
    writer
      ..writeByte(24)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.text)
      ..writeByte(2)
      ..write(obj.type.index)
      ..writeByte(3)
      ..write(obj.difficulty)
      ..writeByte(4)
      ..write(obj.subjectId)
      ..writeByte(5)
      ..write(obj.topicId)
      ..writeByte(6)
      ..write(obj.variantIds)
      ..writeByte(7)
      ..write(obj.sourceIds)
      ..writeByte(8)
      ..write(obj.options)
      ..writeByte(9)
      ..write(obj.allowedAnswerTypes)
      ..writeByte(10)
      ..write(obj.markscheme)
      ..writeByte(11)
      ..write(obj.model)
      ..writeByte(12)
      ..write(obj.topic)
      ..writeByte(13)
      ..write(obj.tags)
      ..writeByte(14)
      ..write(obj.explanation)
      ..writeByte(15)
      ..write(obj.difficultyText)
      ..writeByte(16)
      ..write(obj.createdAt)
      ..writeByte(17)
      ..write(obj.updatedAt)
      ..writeByte(18)
      ..write(obj.nextReview)
      ..writeByte(19)
      ..write(obj.variantGroupId)
      ..writeByte(20)
      ..write(obj.srDataJson)
      ..writeByte(21)
      ..write(obj.validationStatus.index)
      ..writeByte(22)
      ..write(obj.answerVerification.index)
      ..writeByte(23)
      ..write(obj.verificationSource.index);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QuestionAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
