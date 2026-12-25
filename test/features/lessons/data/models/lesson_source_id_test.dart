import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';

void main() {
  group('Lesson sourceId traceability', () {
    test('defaults sourceId to empty (manual/legacy lessons)', () {
      final lesson = Lesson(
        id: 'l1',
        subjectId: 's1',
        title: 'T',
        topicId: 't1',
        createdAt: DateTime(2026, 5, 12),
      );
      expect(lesson.sourceId, isEmpty);
    });

    test('toJson/fromJson round-trips sourceId', () {
      final original = Lesson(
        id: 'l1',
        subjectId: 's1',
        title: 'T',
        topicId: 't1',
        createdAt: DateTime(2026, 5, 12),
        sourceId: 'src-123',
      );
      final json = original.toJson();
      expect(json['sourceId'], 'src-123');
      final restored = Lesson.fromJson(json);
      // Behavioral: lesson->source edge survives JSON persistence.
      expect(restored.sourceId, 'src-123');
      expect(restored.id, 'l1');
    });

    test('fromJson defaults missing sourceId to empty (migration-safe)', () {
      final restored = Lesson.fromJson({
        'id': 'legacy',
        'subjectId': 's1',
        'title': 'T',
        'topicId': 't1',
        'createdAt': DateTime(2026, 5, 12).toIso8601String(),
      });
      expect(restored.sourceId, isEmpty);
    });

    test('copyWith with null preserves sourceId', () {
      final original = Lesson(
        id: 'l1',
        subjectId: 's1',
        title: 'T',
        topicId: 't1',
        createdAt: DateTime(2026, 5, 12),
        sourceId: 'src-keep',
      );
      final copy = original.copyWith();
      // Behavioral: omitting sourceId keeps the existing traceability edge.
      expect(copy.sourceId, 'src-keep');
    });

    test('copyWith preserves and updates sourceId', () {
      final original = Lesson(
        id: 'l1',
        subjectId: 's1',
        title: 'T',
        topicId: 't1',
        createdAt: DateTime(2026, 5, 12),
      );
      final updated = original.copyWith(sourceId: 'src-9');
      expect(updated.sourceId, 'src-9');
      // Behavioral: original untouched (immutability).
      expect(original.sourceId, isEmpty);
    });
  });
}
