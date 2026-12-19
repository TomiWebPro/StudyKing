import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/teaching/data/adapters/tutor_session_adapter.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import '../../../../helpers/hive_test_utils.dart';

void main() {
  group('TutorSessionAdapter', () {
    test('has correct typeId', () {
      final adapter = TutorSessionAdapter();
      expect(adapter.typeId, 28);
    });

    test('is a TypeAdapter<TutorSession>', () {
      final adapter = TutorSessionAdapter();
      expect(adapter, isA<TypeAdapter<TutorSession>>());
    });

    test('read and write round-trips a TutorSession with all fields', () {
      final adapter = TutorSessionAdapter();
      final now = DateTime.utc(2024, 6, 15, 10, 30);
      final endTime = DateTime.utc(2024, 6, 15, 11, 45);
      final session = TutorSession(
        id: 'ts1',
        studentId: 'student1',
        subjectId: 'subj1',
        topicId: 'topic1',
        topicTitle: 'Linear Algebra',
        status: SessionStatus.completed,
        startTime: now,
        endTime: endTime,
        plannedDurationMinutes: 75,
        lessonPlanJson: '{"steps":[{"title":"Intro","duration":10}]}',
        questionsAsked: 10,
        questionsCorrect: 8,
        confidenceRating: 4,
        tutorNotes: 'Student understood concepts well',
        topicsCovered: ['matrices', 'vectors'],
        totalMessages: 30,
        totalTokensUsed: 5000,
        lessonId: 'lesson-1',
        evaluatedExercisesJson:
            '[{"questionText":"q","studentAnswer":"a","result":{"score":0.9,"explanation":"ok"},"evaluatedAt":"2026-12-19T09:00:00.000Z"}]',
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, session);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.id, session.id);
      expect(restored.studentId, session.studentId);
      expect(restored.subjectId, session.subjectId);
      expect(restored.topicId, session.topicId);
      expect(restored.topicTitle, session.topicTitle);
      expect(restored.status, session.status);
      expect(restored.startTime, session.startTime);
      expect(restored.endTime, session.endTime);
      expect(restored.plannedDurationMinutes, session.plannedDurationMinutes);
      expect(restored.lessonPlanJson, session.lessonPlanJson);
      expect(restored.questionsAsked, session.questionsAsked);
      expect(restored.questionsCorrect, session.questionsCorrect);
      expect(restored.confidenceRating, session.confidenceRating);
      expect(restored.tutorNotes, session.tutorNotes);
      expect(restored.topicsCovered, session.topicsCovered);
      expect(restored.totalMessages, session.totalMessages);
      expect(restored.totalTokensUsed, session.totalTokensUsed);
      expect(restored.lessonId, session.lessonId);
      expect(restored.evaluatedExercisesJson, session.evaluatedExercisesJson);
    });

    test('defaults the checkpoint field for rows written before it existed',
        () {
      final adapter = TutorSessionAdapter();
      final session = TutorSession(
        id: 'ts-legacy',
        studentId: 'student1',
        subjectId: 'subj1',
        topicId: 'topic1',
        topicTitle: 'Legacy',
        startTime: DateTime.utc(2024, 6, 15, 10, 0),
      );
      // A pre-#3495 row has no field 20 at all.
      final writeCache = <int, dynamic>{};
      adapter.write(TestBinaryWriter(writeCache), session);
      writeCache.remove(20);

      final restored = adapter.read(TestBinaryReader(writeCache));

      expect(restored.evaluatedExercisesJson, '[]');
    });

    test('read and write round-trips with null endTime', () {
      final adapter = TutorSessionAdapter();
      final now = DateTime.utc(2024, 6, 15, 10, 0);
      final session = TutorSession(
        id: 'ts2',
        studentId: 'student1',
        subjectId: 'subj1',
        topicId: 'topic1',
        topicTitle: 'Calculus',
        startTime: now,
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, session);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.id, session.id);
      expect(restored.endTime, isNull);
      expect(restored.plannedDurationMinutes, 45);
      expect(restored.lessonPlanJson, '{}');
      expect(restored.questionsAsked, 0);
      expect(restored.questionsCorrect, 0);
      expect(restored.confidenceRating, 0);
      expect(restored.tutorNotes, isNull);
      expect(restored.topicsCovered, []);
      expect(restored.totalMessages, 0);
      expect(restored.totalTokensUsed, 0);
      expect(restored.lessonId, isNull);
    });

    test('read and write round-trips with null tutorNotes and no lessonId', () {
      final adapter = TutorSessionAdapter();
      final now = DateTime.utc(2024, 6, 15, 10, 0);
      final session = TutorSession(
        id: 'ts3',
        studentId: 'student1',
        subjectId: 'subj1',
        topicId: 'topic1',
        topicTitle: 'Geometry',
        status: SessionStatus.planned,
        startTime: now,
        tutorNotes: null,
        lessonId: null,
        topicsCovered: [],
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, session);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.id, session.id);
      expect(restored.status, SessionStatus.planned);
      expect(restored.tutorNotes, isNull);
      expect(restored.lessonId, isNull);
      expect(restored.topicsCovered, isEmpty);
    });

    test('read and write round-trips with empty topicsCovered', () {
      final adapter = TutorSessionAdapter();
      final now = DateTime.utc(2024, 6, 15, 10, 0);
      final session = TutorSession(
        id: 'ts4',
        studentId: 'student1',
        subjectId: 'subj1',
        topicId: 'topic1',
        topicTitle: 'Algebra',
        startTime: now,
        topicsCovered: [],
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, session);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.topicsCovered, isEmpty);
    });

    test('read and write round-trips with all SessionStatus values', () {
      final adapter = TutorSessionAdapter();
      final now = DateTime.utc(2024, 6, 15, 10, 0);

      for (final status in SessionStatus.values) {
        final session = TutorSession(
          id: 'ts-status',
          studentId: 'student1',
          subjectId: 'subj1',
          topicId: 'topic1',
          topicTitle: 'Test',
          status: status,
          startTime: now,
        );

        final writeCache = <int, dynamic>{};
        final writer = TestBinaryWriter(writeCache);
        adapter.write(writer, session);

        final reader = TestBinaryReader(writeCache);
        final restored = adapter.read(reader);

        expect(restored.status, status,
            reason: 'Failed for SessionStatus.${status.name}');
      }
    });

    test('out-of-range enum index decodes to a fallback (#2578)', () {
      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      writer.writeByte(7); // number of fields
      writer.writeByte(0);
      writer.write('ts1');
      writer.writeByte(1);
      writer.write('student1');
      writer.writeByte(2);
      writer.write('subject1');
      writer.writeByte(3);
      writer.write('topic1');
      writer.writeByte(4);
      writer.write('Topic');
      writer.writeByte(5);
      writer.write(999); // out-of-range SessionStatus index
      writer.writeByte(6);
      writer.write(DateTime(2026, 1, 1).millisecondsSinceEpoch);

      final restored = TutorSessionAdapter().read(TestBinaryReader(writeCache));

      expect(restored.id, 'ts1');
      expect(restored.status, SessionStatus.planned);
    });
  });
}
