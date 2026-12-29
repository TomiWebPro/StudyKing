import 'package:hive/hive.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';
import 'package:studyking/core/data/enum_codec.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';

class FlashcardAdapter extends TypeAdapter<Flashcard> {
  @override
  final int typeId = 38;

  @override
  Flashcard read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (int i = 0; i < numOfFields; i++) {
      fields[reader.readByte()] = reader.read();
    }
    return Flashcard(
      id: fields[0] as String,
      sourceId: fields[1] as String,
      topicId: fields[2] as String,
      subjectId: fields[3] as String,
      front: fields[4] as String,
      back: fields[5] as String,
      tags: AdapterDecodeUtils.filterTypedList<String>(fields[6], context: 'Flashcard.tags'),
      createdAt: fields[7] as DateTime,
      updatedAt: fields[8] as DateTime,
      nextReview: fields[9] as DateTime?,
      mastery: (fields[10] as num?)?.toDouble() ?? 0.0,
      srDataJson: fields[11] as String?,
      // Missing fields (records written before #2529) decode to the legacy
      // defaults: manual / pending.
      generatedBy: generatedByFromRaw(fields[12]),
      validationStatus: validationStatusFromRaw(fields[13]),
      reviewStatesByStudent:
          (fields[14] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? const {},
    );
  }

  @override
  void write(BinaryWriter writer, Flashcard obj) {
    writer.writeByte(15);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.sourceId);
    writer.writeByte(2);
    writer.write(obj.topicId);
    writer.writeByte(3);
    writer.write(obj.subjectId);
    writer.writeByte(4);
    writer.write(obj.front);
    writer.writeByte(5);
    writer.write(obj.back);
    writer.writeByte(6);
    writer.write(obj.tags);
    writer.writeByte(7);
    writer.write(obj.createdAt);
    writer.writeByte(8);
    writer.write(obj.updatedAt);
    writer.writeByte(9);
    writer.write(obj.nextReview);
    writer.writeByte(10);
    writer.write(obj.mastery);
    writer.writeByte(11);
    writer.write(obj.srDataJson);
    writer.writeByte(12);
    writer.write(obj.generatedBy.index);
    writer.writeByte(13);
    writer.write(obj.validationStatus.index);
    writer.writeByte(14);
    writer.write(obj.reviewStatesByStudent);
  }
}

/// Codec for the dedicated per-student review-state box.
///
/// The box key ([FlashcardReviewState.storageKey]) is authoritative; the
/// adapter still persists both ids inside the record so a backup carries
/// them and a restore can re-key by student id.
class FlashcardReviewStateAdapter extends TypeAdapter<FlashcardReviewState> {
  @override
  final int typeId = 46;

  @override
  FlashcardReviewState read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (int i = 0; i < numOfFields; i++) {
      fields[reader.readByte()] = reader.read();
    }
    return FlashcardReviewState(
      studentId: fields[0] as String,
      cardId: fields[1] as String,
      nextReview: fields[2] as DateTime?,
      mastery: (fields[3] as num?)?.toDouble() ?? 0.0,
      srDataJson: fields[4] as String?,
      updatedAt: fields[5] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, FlashcardReviewState obj) {
    writer.writeByte(6);
    writer.writeByte(0);
    writer.write(obj.studentId);
    writer.writeByte(1);
    writer.write(obj.cardId);
    writer.writeByte(2);
    writer.write(obj.nextReview);
    writer.writeByte(3);
    writer.write(obj.mastery);
    writer.writeByte(4);
    writer.write(obj.srDataJson);
    writer.writeByte(5);
    writer.write(obj.updatedAt);
  }
}

class StudyGuideAdapter extends TypeAdapter<StudyGuide> {
  @override
  final int typeId = 39;

  @override
  StudyGuide read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (int i = 0; i < numOfFields; i++) {
      fields[reader.readByte()] = reader.read();
    }
    return StudyGuide(
      id: fields[0] as String,
      sourceId: fields[1] as String,
      topicId: fields[2] as String,
      subjectId: fields[3] as String,
      title: fields[4] as String,
      content: fields[5] as String,
      createdAt: fields[6] as DateTime,
      generatedBy: generatedByFromRaw(fields[7]),
      validationStatus: validationStatusFromRaw(fields[8]),
    );
  }

  @override
  void write(BinaryWriter writer, StudyGuide obj) {
    writer.writeByte(9);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.sourceId);
    writer.writeByte(2);
    writer.write(obj.topicId);
    writer.writeByte(3);
    writer.write(obj.subjectId);
    writer.writeByte(4);
    writer.write(obj.title);
    writer.writeByte(5);
    writer.write(obj.content);
    writer.writeByte(6);
    writer.write(obj.createdAt);
    writer.writeByte(7);
    writer.write(obj.generatedBy.index);
    writer.writeByte(8);
    writer.write(obj.validationStatus.index);
  }
}

class ConceptMapAdapter extends TypeAdapter<ConceptMap> {  @override
  final int typeId = 40;

  @override
  ConceptMap read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (int i = 0; i < numOfFields; i++) {
      fields[reader.readByte()] = reader.read();
    }
    return ConceptMap(
      id: fields[0] as String,
      sourceId: fields[1] as String,
      topicId: fields[2] as String,
      subjectId: fields[3] as String,
      title: fields[4] as String,
      nodes: AdapterDecodeUtils.filterTypedList<ConceptNode>(fields[5], context: 'ConceptMap.nodes'),
      edges: AdapterDecodeUtils.filterTypedList<ConceptEdge>(fields[6], context: 'ConceptMap.edges'),
      createdAt: fields[7] as DateTime,
      generatedBy: generatedByFromRaw(fields[8]),
      validationStatus: validationStatusFromRaw(fields[9]),
    );
  }

  @override
  void write(BinaryWriter writer, ConceptMap obj) {
    writer.writeByte(10);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.sourceId);
    writer.writeByte(2);
    writer.write(obj.topicId);
    writer.writeByte(3);
    writer.write(obj.subjectId);
    writer.writeByte(4);
    writer.write(obj.title);
    writer.writeByte(5);
    writer.write(obj.nodes);
    writer.writeByte(6);
    writer.write(obj.edges);
    writer.writeByte(7);
    writer.write(obj.createdAt);
    writer.writeByte(8);
    writer.write(obj.generatedBy.index);
    writer.writeByte(9);
    writer.write(obj.validationStatus.index);
  }
}

class ConceptNodeAdapter extends TypeAdapter<ConceptNode> {
  @override
  final int typeId = 41;

  @override
  ConceptNode read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (int i = 0; i < numOfFields; i++) {
      fields[reader.readByte()] = reader.read();
    }
    return ConceptNode(
      id: fields[0] as String,
      label: fields[1] as String,
      description: fields[2] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, ConceptNode obj) {
    writer.writeByte(3);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.label);
    writer.writeByte(2);
    writer.write(obj.description);
  }
}

class ConceptEdgeAdapter extends TypeAdapter<ConceptEdge> {
  @override
  final int typeId = 42;

  @override
  ConceptEdge read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{};
    for (int i = 0; i < numOfFields; i++) {
      fields[reader.readByte()] = reader.read();
    }
    return ConceptEdge(
      fromId: fields[0] as String,
      toId: fields[1] as String,
      relationship: fields[2] as String,
    );
  }

  @override
  void write(BinaryWriter writer, ConceptEdge obj) {
    writer.writeByte(3);
    writer.writeByte(0);
    writer.write(obj.fromId);
    writer.writeByte(1);
    writer.write(obj.toId);
    writer.writeByte(2);
    writer.write(obj.relationship);
  }
}
