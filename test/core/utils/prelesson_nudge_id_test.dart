import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/prelesson_nudge_id.dart';

void main() {
  group('PreLessonNudgeId', () {
    test('build/lessonIdOf round-trip a lesson id', () {
      final at = DateTime.utc(2026, 12, 20, 9, 30);
      final id = PreLessonNudgeId.build('lesson-1', at);

      expect(id, 'proactive_prelesson_lesson-1_${at.millisecondsSinceEpoch}');
      expect(PreLessonNudgeId.lessonIdOf(id), 'lesson-1');
    });

    test('keeps underscores inside the lesson id', () {
      final at = DateTime.utc(2026, 12, 20, 9, 30);
      final id = PreLessonNudgeId.build('session_42_2026-12-20', at);

      expect(PreLessonNudgeId.lessonIdOf(id), 'session_42_2026-12-20');
    });

    test('the same lesson at different times keeps one lesson id', () {
      final first = PreLessonNudgeId.build(
        'lesson-1',
        DateTime.utc(2026, 12, 20, 9),
      );
      final second = PreLessonNudgeId.build(
        'lesson-1',
        DateTime.utc(2026, 12, 20, 10),
      );

      expect(first, isNot(second));
      expect(
        PreLessonNudgeId.lessonIdOf(first),
        PreLessonNudgeId.lessonIdOf(second),
      );
    });

    test('returns null for ids that are not pre-lesson nudge ids', () {
      expect(PreLessonNudgeId.lessonIdOf('proactive_streak_1000_s1'), isNull);
      expect(PreLessonNudgeId.lessonIdOf('overwork_1000'), isNull);
      expect(PreLessonNudgeId.lessonIdOf(PreLessonNudgeId.prefix), isNull);
      expect(
        PreLessonNudgeId.lessonIdOf('${PreLessonNudgeId.prefix}lesson-1'),
        isNull,
      );
    });
  });
}
