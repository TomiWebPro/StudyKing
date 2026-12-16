import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/teaching/data/adapters/lesson_recap_adapter.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import '../../../../helpers/hive_test_utils.dart';

void main() {
  group('LessonRecapAdapter', () {
    test('has correct typeId', () {
      expect(LessonRecapAdapter().typeId, 45);
    });

    test('is a TypeAdapter<LessonRecapModel>', () {
      expect(LessonRecapAdapter(), isA<TypeAdapter<LessonRecapModel>>());
    });

    test('read and write round-trips a fully populated model', () {
      final adapter = LessonRecapAdapter();
      final generatedAt = DateTime(2026, 1, 2, 3, 4, 5);
      final model = LessonRecapModel(
        id: 'r1',
        sessionId: 's1',
        lessonId: 'L1',
        studentId: 'student-1',
        subjectId: 'subj-1',
        topicId: 'topic-1',
        topicTitle: 'Photosynthesis',
        topicsCovered: ['light reactions', 'calvin cycle'],
        struggles: ['stomata function'],
        homework: ['read chapter 4'],
        summary: 'We covered photosynthesis step by step.',
        accuracy: 0.75,
        questionCount: 4,
        correctCount: 3,
        confidenceRating: 4,
        participationMessages: 12,
        generatedAt: generatedAt,
        providerName: 'openRouter',
      );

      final cache = <int, dynamic>{};
      adapter.write(TestBinaryWriter(cache), model);

      final restored = adapter.read(TestBinaryReader(cache));
      expect(restored.id, model.id);
      expect(restored.sessionId, model.sessionId);
      expect(restored.lessonId, model.lessonId);
      expect(restored.studentId, model.studentId);
      expect(restored.subjectId, model.subjectId);
      expect(restored.topicId, model.topicId);
      expect(restored.topicTitle, model.topicTitle);
      expect(restored.topicsCovered, model.topicsCovered);
      expect(restored.struggles, model.struggles);
      expect(restored.homework, model.homework);
      expect(restored.summary, model.summary);
      expect(restored.accuracy, model.accuracy);
      expect(restored.questionCount, model.questionCount);
      expect(restored.correctCount, model.correctCount);
      expect(restored.confidenceRating, model.confidenceRating);
      expect(restored.participationMessages, model.participationMessages);
      expect(restored.generatedAt, model.generatedAt);
      expect(restored.providerName, model.providerName);
    });

    test('read and write round-trips with null and empty fields', () {
      final adapter = LessonRecapAdapter();
      final model = LessonRecapModel(
        id: 'r2',
        sessionId: 's2',
        studentId: 'student-2',
        subjectId: 'subj-2',
        topicId: 'topic-2',
        topicTitle: 'Cell Division',
        generatedAt: DateTime(2026, 5, 6, 7, 8, 9),
      );

      final cache = <int, dynamic>{};
      adapter.write(TestBinaryWriter(cache), model);

      final restored = adapter.read(TestBinaryReader(cache));
      expect(restored.id, model.id);
      expect(restored.lessonId, isNull);
      expect(restored.topicsCovered, isEmpty);
      expect(restored.struggles, isEmpty);
      expect(restored.homework, isEmpty);
      expect(restored.summary, '');
      expect(restored.accuracy, 0.0);
      expect(restored.questionCount, 0);
      expect(restored.correctCount, 0);
      expect(restored.confidenceRating, 0);
      expect(restored.participationMessages, 0);
      expect(restored.providerName, isNull);
      expect(restored.generatedAt, model.generatedAt);
    });

    test('missing generatedAt keeps an identifiable sentinel, never now',
        () {
      // #2616: a frame written before field 16 existed must not claim the
      // recap happened at migration time.
      final recap = LessonRecapAdapter.fromFields({
        0: 'r3',
        1: 's3',
        3: 'student-3',
        4: 'subj-3',
        5: 'topic-3',
        6: 'Topic',
      });

      expect(recap.generatedAt, LessonRecapModel.unknownGeneratedAt);
      expect(recap.generatedAt.isUtc, isTrue);
      expect(recap.hasKnownGeneratedAt, isFalse);
    });

    test('persists the UTC flag so a UTC instant stays UTC', () {
      final adapter = LessonRecapAdapter();
      final model = LessonRecapModel(
        id: 'r4',
        sessionId: 's4',
        studentId: 'student-4',
        subjectId: 'subj-4',
        topicId: 'topic-4',
        topicTitle: 'Topic',
        generatedAt: DateTime.utc(2026, 7, 8, 9, 10, 11),
      );

      final cache = <int, dynamic>{};
      adapter.write(TestBinaryWriter(cache), model);

      final restored = adapter.read(TestBinaryReader(cache));
      expect(restored.generatedAt.isUtc, isTrue);
      expect(restored.generatedAt, model.generatedAt);
    });

    test('legacy frame without the UTC flag decodes as local time', () {
      final local = DateTime(2026, 3, 4, 5, 6, 7);
      final recap = LessonRecapAdapter.fromFields({
        0: 'r5',
        1: 's5',
        3: 'student-5',
        4: 'subj-5',
        5: 'topic-5',
        6: 'Topic',
        16: local.millisecondsSinceEpoch,
      });

      expect(recap.generatedAt.isUtc, isFalse);
      expect(recap.generatedAt, local);
    });
  });
}
