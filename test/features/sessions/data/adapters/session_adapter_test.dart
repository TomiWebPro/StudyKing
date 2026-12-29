import 'package:flutter_test/flutter_test.dart';
import 'package:hive/src/adapters/date_time_adapter.dart';
import 'package:hive/src/binary/binary_reader_impl.dart';
import 'package:hive/src/binary/binary_writer_impl.dart';
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';

/// Builds a legacy record with fields 0..19 and no field 20 (`status`),
/// as written before the status field was persisted.
Session _readLegacySession({required bool completed, required int? endTimeMs}) {
  final registry = TypeRegistryImpl()
    ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
    ..registerAdapter(SessionAdapter());
  final adapter = SessionAdapter();
  final now = DateTime(2025, 6, 15);

  final writer = BinaryWriterImpl(registry);
  writer.writeByte(20);
  writer.writeByte(0); writer.write('legacy-status');
  writer.writeByte(1); writer.write('student-1');
  writer.writeByte(2); writer.write(null);
  writer.writeByte(3); writer.write(null);
  writer.writeByte(4); writer.write(SessionType.focus.index);
  writer.writeByte(5); writer.write(now.millisecondsSinceEpoch);
  writer.writeByte(6); writer.write(endTimeMs);
  writer.writeByte(7); writer.write(null);
  writer.writeByte(8); writer.write(0);
  writer.writeByte(9); writer.write(0);
  writer.writeByte(10); writer.write(0);
  writer.writeByte(11); writer.write(completed);
  writer.writeByte(12); writer.write(null);
  writer.writeByte(13); writer.write(null);
  writer.writeByte(14); writer.write(null);
  writer.writeByte(15); writer.write(null);
  writer.writeByte(16); writer.write(now.millisecondsSinceEpoch);
  writer.writeByte(17); writer.write(null);
  writer.writeByte(18); writer.write(true);
  writer.writeByte(19); writer.write(null);

  final reader = BinaryReaderImpl(writer.toBytes(), registry);
  return adapter.read(reader);
}

void main() {
  group('SessionAdapter', () {
    test('typeId is 36', () {
      expect(SessionAdapter().typeId, 36);
    });

    test('adapter is SessionAdapter', () {
      expect(SessionAdapter(), isA<SessionAdapter>());
    });

    test('write/read round-trip with all fields', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15, 10, 30, 0);
      final endTime = DateTime(2025, 6, 15, 11, 45, 0);
      final createdAt = DateTime(2025, 6, 15, 9, 0, 0);
      final source = Session(
        id: 'session-001',
        studentId: 'student-1',
        subjectId: 'subject-math',
        topicId: 'topic-algebra',
        type: SessionType.tutoring,
        startTime: now,
        endTime: endTime,
        plannedDurationMinutes: 90,
        actualDurationMs: 4500000,
        questionsAnswered: 15,
        correctAnswers: 12,
        completed: true,
        sourceId: 'source-abc',
        sourceIds: ['src-1', 'src-2'],
        lessonIds: ['lesson-1', 'lesson-2'],
        tags: ['algebra', 'equations'],
        createdAt: createdAt,
        lessonReady: false,
        tutorSessionId: 'tutor-42',
        status: SessionStatus.completed,
        tutorMetadata: TutorMetadata(
          topicTitle: 'Linear Equations',
          lessonPlanJson: '{"steps":[]}',
          confidenceRating: 4,
          tutorNotes: 'Student understood well',
          topicsCovered: ['solving', 'graphing'],
          totalMessages: 25,
          totalTokensUsed: 15000,
        ),
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.id, 'session-001');
      expect(restored.studentId, 'student-1');
      expect(restored.subjectId, 'subject-math');
      expect(restored.topicId, 'topic-algebra');
      expect(restored.type, SessionType.tutoring);
      expect(restored.startTime.millisecondsSinceEpoch, now.millisecondsSinceEpoch);
      expect(restored.endTime!.millisecondsSinceEpoch, endTime.millisecondsSinceEpoch);
      expect(restored.plannedDurationMinutes, 90);
      expect(restored.actualDurationMs, 4500000);
      expect(restored.questionsAnswered, 15);
      expect(restored.correctAnswers, 12);
      expect(restored.completed, isTrue);
      expect(restored.sourceId, 'source-abc');
      expect(restored.sourceIds, ['src-1', 'src-2']);
      expect(restored.lessonIds, ['lesson-1', 'lesson-2']);
      expect(restored.tags, ['algebra', 'equations']);
      expect(restored.createdAt.millisecondsSinceEpoch, createdAt.millisecondsSinceEpoch);
      expect(restored.tutorMetadata!.topicTitle, 'Linear Equations');
      expect(restored.tutorMetadata!.lessonPlanJson, '{"steps":[]}');
      expect(restored.tutorMetadata!.confidenceRating, 4);
      expect(restored.tutorMetadata!.tutorNotes, 'Student understood well');
      expect(restored.tutorMetadata!.topicsCovered, ['solving', 'graphing']);
      expect(restored.tutorMetadata!.totalMessages, 25);
      expect(restored.tutorMetadata!.totalTokensUsed, 15000);
      expect(restored.lessonReady, isFalse);
      expect(restored.tutorSessionId, 'tutor-42');
      expect(restored.status, SessionStatus.completed);
    });

    test('UTC DateTimes round-trip with isUtc and equality intact (#2416)', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final startTime = DateTime.utc(2025, 6, 15, 10, 30, 0, 250);
      final endTime = DateTime.utc(2025, 6, 15, 11, 45);
      final createdAt = DateTime.utc(2025, 6, 15, 9);
      final source = Session(
        id: 'session-utc',
        studentId: 'student-1',
        startTime: startTime,
        endTime: endTime,
        createdAt: createdAt,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.startTime, startTime);
      expect(restored.startTime.isUtc, isTrue);
      expect(restored.endTime, endTime);
      expect(restored.endTime!.isUtc, isTrue);
      expect(restored.createdAt, createdAt);
      expect(restored.createdAt.isUtc, isTrue);
      expect(restored.startTime.toIso8601String(),
          startTime.toIso8601String());
    });

    test('local DateTimes round-trip unchanged (#2416)', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final startTime = DateTime(2025, 6, 15, 10, 30);
      final endTime = DateTime(2025, 6, 15, 11, 45);
      final createdAt = DateTime(2025, 6, 15, 9);
      final source = Session(
        id: 'session-local',
        studentId: 'student-1',
        startTime: startTime,
        endTime: endTime,
        createdAt: createdAt,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.startTime, startTime);
      expect(restored.startTime.isUtc, isFalse);
      expect(restored.endTime, endTime);
      expect(restored.endTime!.isUtc, isFalse);
      expect(restored.createdAt, createdAt);
      expect(restored.createdAt.isUtc, isFalse);
    });

    test('legacy record without isUtc fields reads back as local time', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final startMs = DateTime.utc(2025, 6, 15, 10).millisecondsSinceEpoch;

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(6);
      writer.writeByte(0); writer.write('legacy-utc');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(2); writer.write(null);
      writer.writeByte(3); writer.write(null);
      writer.writeByte(4); writer.write(SessionType.focus.index);
      writer.writeByte(5); writer.write(startMs);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.startTime.isUtc, isFalse);
      expect(restored.startTime.millisecondsSinceEpoch, startMs);
    });

    test('write/read with minimal fields (null optionals, defaults)', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 3, 1);
      final source = Session(
        id: 'session-002',
        studentId: 'student-2',
        startTime: now,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.id, 'session-002');
      expect(restored.studentId, 'student-2');
      expect(restored.subjectId, isNull);
      expect(restored.topicId, isNull);
      expect(restored.type, SessionType.practice);
      expect(restored.endTime, isNull);
      expect(restored.plannedDurationMinutes, isNull);
      expect(restored.actualDurationMs, 0);
      expect(restored.questionsAnswered, 0);
      expect(restored.correctAnswers, 0);
      expect(restored.completed, isFalse);
      expect(restored.sourceId, isNull);
      expect(restored.sourceIds, isEmpty);
      expect(restored.lessonIds, isEmpty);
      expect(restored.tags, isEmpty);
      expect(restored.tutorMetadata, isNull);
    });

    test('write/read with null endTime', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's3', studentId: 's1', startTime: now,
        endTime: null,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.endTime, isNull);
    });

    test('read with missing createdAt field falls back to DateTime.now()', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(6);
      writer.writeByte(0); writer.write('test-id');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(2); writer.write(null);
      writer.writeByte(3); writer.write(null);
      writer.writeByte(4); writer.write(SessionType.focus.index);
      writer.writeByte(5); writer.write(now.millisecondsSinceEpoch);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.id, 'test-id');
      expect(restored.studentId, 'student-1');
      expect(restored.createdAt, isNotNull);
      final diff = DateTime.now().difference(restored.createdAt);
      expect(diff.inSeconds, lessThan(5));
    });

    test('write/read with null sourceId', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's4', studentId: 's1', startTime: now,
        sourceId: null,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.sourceId, isNull);
    });

    test('write/read with null tutorMetadata', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's5', studentId: 's1', startTime: now,
        tutorMetadata: null,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.tutorMetadata, isNull);
    });

    test('write/read with null subjectId and topicId', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's6', studentId: 's1', startTime: now,
        subjectId: null, topicId: null,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.subjectId, isNull);
      expect(restored.topicId, isNull);
    });

    test('write/read with null plannedDurationMinutes', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's7', studentId: 's1', startTime: now,
        plannedDurationMinutes: null,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.plannedDurationMinutes, isNull);
    });

    test('write/read with empty lists', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's8', studentId: 's1', startTime: now,
        sourceIds: [], lessonIds: [], tags: [],
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.sourceIds, isEmpty);
      expect(restored.lessonIds, isEmpty);
      expect(restored.tags, isEmpty);
    });

    test('write/read for all SessionType values', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);

      for (final type in SessionType.values) {
        final source = Session(
          id: 's-type', studentId: 's1', startTime: now,
          type: type,
        );

        final writer = BinaryWriterImpl(registry);
        adapter.write(writer, source);
        final reader = BinaryReaderImpl(writer.toBytes(), registry);
        final restored = adapter.read(reader);

        expect(restored.type, type, reason: 'Failed for SessionType.${type.name}');
      }
    });

    test('write/read TutorMetadata with all fields null', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's9', studentId: 's1', startTime: now,
        tutorMetadata: TutorMetadata(
          topicTitle: null,
          lessonPlanJson: null,
          confidenceRating: 0,
          tutorNotes: null,
          topicsCovered: [],
          totalMessages: 0,
          totalTokensUsed: 0,
        ),
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.tutorMetadata!.topicTitle, isNull);
      expect(restored.tutorMetadata!.lessonPlanJson, isNull);
      expect(restored.tutorMetadata!.confidenceRating, 0);
      expect(restored.tutorMetadata!.tutorNotes, isNull);
      expect(restored.tutorMetadata!.topicsCovered, isEmpty);
      expect(restored.tutorMetadata!.totalMessages, 0);
      expect(restored.tutorMetadata!.totalTokensUsed, 0);
    });

    test('write/read with TutorMetadata empty topicsCovered', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's10', studentId: 's1', startTime: now,
        tutorMetadata: TutorMetadata(
          topicTitle: 'Test',
          topicsCovered: [],
        ),
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.tutorMetadata!.topicsCovered, isEmpty);
    });

    test('field order matches write sequence (toJson equality)', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);
      final source = Session(
        id: 'order-test',
        studentId: 'student',
        subjectId: null,
        topicId: null,
        type: SessionType.focus,
        startTime: now,
        endTime: null,
        plannedDurationMinutes: null,
        actualDurationMs: 0,
        questionsAnswered: 0,
        correctAnswers: 0,
        completed: false,
        sourceId: null,
        sourceIds: [],
        lessonIds: [],
        tags: [],
        createdAt: now,
        tutorMetadata: null,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.id, source.id);
      expect(restored.studentId, source.studentId);
      expect(restored.type, source.type);
      expect(restored.startTime.millisecondsSinceEpoch, source.startTime.millisecondsSinceEpoch);
      expect(restored.createdAt.millisecondsSinceEpoch, source.createdAt.millisecondsSinceEpoch);
    });

    test('write/read with extreme numeric values', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 4, 1);
      final source = Session(
        id: 's-extreme',
        studentId: 's1',
        startTime: now,
        endTime: now.add(const Duration(days: 365)),
        plannedDurationMinutes: 9999,
        actualDurationMs: 999999999,
        questionsAnswered: 999,
        correctAnswers: 0,
        completed: true,
        sourceIds: ['a', 'b', 'c', 'd', 'e'],
        lessonIds: ['l1'],
        tags: ['tag'],
        tutorMetadata: TutorMetadata(
          topicTitle: 'x' * 1000,
          confidenceRating: 5,
          totalMessages: 99999,
          totalTokensUsed: 999999999,
          topicsCovered: ['t1', 't2'],
        ),
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.plannedDurationMinutes, 9999);
      expect(restored.actualDurationMs, 999999999);
      expect(restored.questionsAnswered, 999);
      expect(restored.correctAnswers, 0);
      expect(restored.completed, isTrue);
      expect(restored.sourceIds, ['a', 'b', 'c', 'd', 'e']);
      expect(restored.lessonIds, ['l1']);
      expect(restored.tags, ['tag']);
      expect(restored.tutorMetadata!.topicTitle, 'x' * 1000);
      expect(restored.tutorMetadata!.confidenceRating, 5);
      expect(restored.tutorMetadata!.totalMessages, 99999);
      expect(restored.tutorMetadata!.totalTokensUsed, 999999999);
    });

    test('status, lessonReady and tutorSessionId survive a round-trip', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15, 10, 30, 0);
      final source = Session(
        id: 'sr-1',
        studentId: 'student-1',
        startTime: now,
        status: SessionStatus.inProgress,
        lessonReady: false,
        tutorSessionId: 'tutor-session-77',
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.status, SessionStatus.inProgress);
      expect(restored.lessonReady, isFalse);
      expect(restored.tutorSessionId, 'tutor-session-77');
    });

    test('write/read for all SessionStatus values', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);

      for (final status in SessionStatus.values) {
        final source = Session(
          id: 's-status', studentId: 's1', startTime: now,
          status: status,
        );

        final writer = BinaryWriterImpl(registry);
        adapter.write(writer, source);
        final reader = BinaryReaderImpl(writer.toBytes(), registry);
        final restored = adapter.read(reader);

        expect(restored.status, status, reason: 'Failed for SessionStatus.${status.name}');
      }
    });

    test('reading a legacy 18-field record applies defaults for the new fields', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);

      // Simulate a record written before lessonReady /
      // tutorSessionId / status were persisted: exactly 18
      // fields, indices 0..17.
      final writer = BinaryWriterImpl(registry);
      writer.writeByte(18);
      writer.writeByte(0); writer.write('legacy-1');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(2); writer.write(null);
      writer.writeByte(3); writer.write(null);
      writer.writeByte(4); writer.write(SessionType.focus.index);
      writer.writeByte(5); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(6); writer.write(null);
      writer.writeByte(7); writer.write(null);
      writer.writeByte(8); writer.write(0);
      writer.writeByte(9); writer.write(0);
      writer.writeByte(10); writer.write(0);
      writer.writeByte(11); writer.write(false);
      writer.writeByte(12); writer.write(null);
      writer.writeByte(13); writer.write(null);
      writer.writeByte(14); writer.write(null);
      writer.writeByte(15); writer.write(null);
      writer.writeByte(16); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(17); writer.write(null);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.id, 'legacy-1');
      expect(restored.status, SessionStatus.planned);
      expect(restored.lessonReady, isTrue);
      expect(restored.tutorSessionId, isNull);
    });

    test('reading a record with an out-of-range status index falls back to planned', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(21);
      writer.writeByte(0); writer.write('bad-status');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(2); writer.write(null);
      writer.writeByte(3); writer.write(null);
      writer.writeByte(4); writer.write(SessionType.focus.index);
      writer.writeByte(5); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(6); writer.write(null);
      writer.writeByte(7); writer.write(null);
      writer.writeByte(8); writer.write(0);
      writer.writeByte(9); writer.write(0);
      writer.writeByte(10); writer.write(0);
      writer.writeByte(11); writer.write(false);
      writer.writeByte(12); writer.write(null);
      writer.writeByte(13); writer.write(null);
      writer.writeByte(14); writer.write(null);
      writer.writeByte(15); writer.write(null);
      writer.writeByte(16); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(17); writer.write(null);
      writer.writeByte(18); writer.write(true);
      writer.writeByte(19); writer.write(null);
      writer.writeByte(20); writer.write(99);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.status, SessionStatus.planned);
    });

    test('reading a record with an out-of-range type index falls back to practice', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(21);
      writer.writeByte(0); writer.write('bad-type');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(2); writer.write(null);
      writer.writeByte(3); writer.write(null);
      // Out-of-range index, e.g. a value written by a newer enum.
      writer.writeByte(4); writer.write(99);
      writer.writeByte(5); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(6); writer.write(null);
      writer.writeByte(7); writer.write(null);
      writer.writeByte(8); writer.write(0);
      writer.writeByte(9); writer.write(0);
      writer.writeByte(10); writer.write(0);
      writer.writeByte(11); writer.write(false);
      writer.writeByte(12); writer.write(null);
      writer.writeByte(13); writer.write(null);
      writer.writeByte(14); writer.write(null);
      writer.writeByte(15); writer.write(null);
      writer.writeByte(16); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(17); writer.write(null);
      writer.writeByte(18); writer.write(true);
      writer.writeByte(19); writer.write(null);
      writer.writeByte(20); writer.write(0);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.type, SessionType.practice);
      expect(restored.id, 'bad-type');
    });

    test('reading a record with a missing type index falls back to practice', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(20);
      writer.writeByte(0); writer.write('missing-type');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(2); writer.write(null);
      writer.writeByte(3); writer.write(null);
      writer.writeByte(5); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(6); writer.write(null);
      writer.writeByte(7); writer.write(null);
      writer.writeByte(8); writer.write(0);
      writer.writeByte(9); writer.write(0);
      writer.writeByte(10); writer.write(0);
      writer.writeByte(11); writer.write(false);
      writer.writeByte(12); writer.write(null);
      writer.writeByte(13); writer.write(null);
      writer.writeByte(14); writer.write(null);
      writer.writeByte(15); writer.write(null);
      writer.writeByte(16); writer.write(now.millisecondsSinceEpoch);
      writer.writeByte(17); writer.write(null);
      writer.writeByte(18); writer.write(true);
      writer.writeByte(19); writer.write(null);
      writer.writeByte(20); writer.write(0);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.type, SessionType.practice);
    });

    test('reading a minimal legacy record with an out-of-range type index falls back', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();
      final now = DateTime(2025, 6, 15);

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(4);
      writer.writeByte(0); writer.write('bad-type');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(4); writer.write(99); // out-of-range SessionType index
      writer.writeByte(5); writer.write(now.millisecondsSinceEpoch);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.id, 'bad-type');
      expect(restored.type, SessionType.practice);
    });

    test(
      'legacy record with completed=true and an end time reads as completed',
      () {
        final endMs = DateTime(2025, 6, 15, 11).millisecondsSinceEpoch;
        final restored = _readLegacySession(completed: true, endTimeMs: endMs);

        expect(restored.completed, isTrue);
        expect(restored.status, SessionStatus.completed);
        expect(restored.status, isNot(SessionStatus.planned));
      },
    );

    test('legacy record with completed=true and no end time reads as inProgress', () {
      final restored = _readLegacySession(completed: true, endTimeMs: null);

      expect(restored.completed, isTrue);
      expect(restored.status, SessionStatus.inProgress);
    });

    test('legacy record with completed=false reads as planned', () {
      final restored = _readLegacySession(completed: false, endTimeMs: null);

      expect(restored.completed, isFalse);
      expect(restored.status, SessionStatus.planned);
    });

    test('out-of-range SessionType index decodes to practice (#335)', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(SessionAdapter());
      final adapter = SessionAdapter();

      // Minimal frame: only the fields the adapter reads non-nullably.
      final writer = BinaryWriterImpl(registry);
      writer.writeByte(6);
      writer.writeByte(0); writer.write('bad-type');
      writer.writeByte(1); writer.write('student-1');
      writer.writeByte(2); writer.write(null);
      writer.writeByte(3); writer.write(null);
      writer.writeByte(4); writer.write(999);
      writer.writeByte(5); writer.write(DateTime(2025, 6, 15).millisecondsSinceEpoch);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.id, 'bad-type');
      expect(restored.type, SessionType.practice);
    });
  });
}
