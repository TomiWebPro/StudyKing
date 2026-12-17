import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/lesson_block_decoder.dart';

void main() {
  group('LessonBlockDecoder.decodeItem', () {
    test('coerces a string order and keeps the block', () {
      final result = LessonBlockDecoder.decodeItem(
        {'type': 'slide', 'content': 'X', 'order': '1'},
        subjectId: 'sub-1',
        index: 0,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.type, LessonBlockType.slide);
      expect(result.data!.content, 'X');
      expect(result.data!.order, 1);
    });

    test('stringifies list content instead of dropping the block', () {
      final result = LessonBlockDecoder.decodeItem(
        {'type': 'slide', 'content': ['a'], 'order': 0},
        subjectId: 'sub-1',
        index: 0,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('a'));
    });

    test('numeric type falls back to text', () {
      final result = LessonBlockDecoder.decodeItem(
        {'type': 7, 'content': 'Body', 'order': 0},
        subjectId: 'sub-1',
        index: 0,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.type, LessonBlockType.text);
      expect(result.data!.content, 'Body');
    });

    test('maps correctAnswer into the typed answerKey field', () {
      final result = LessonBlockDecoder.decodeItem(
        {'type': 'quiz', 'content': 'Q?', 'correctAnswer': '42'},
        subjectId: 'sub-1',
        index: 0,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.answerKey, '42');
    });

    test('prefers answerKey over correctAnswer when both are present', () {
      final result = LessonBlockDecoder.decodeItem(
        {
          'type': 'quiz',
          'content': 'Q?',
          'answerKey': 'keyed',
          'correctAnswer': 'fallback',
        },
        subjectId: 'sub-1',
        index: 0,
      );

      expect(result.data!.answerKey, 'keyed');
    });

    test('non-map item is a failure, not an exception', () {
      final result = LessonBlockDecoder.decodeItem(
        123,
        subjectId: 'sub-1',
        index: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('lesson block 2'));
    });
  });

  group('LessonBlockDecoder.decodeItems', () {
    test('salvages valid blocks around a malformed one', () {
      final result = LessonBlockDecoder.decodeItems(
        [
          {'type': 'slide', 'content': 'first', 'order': '0'},
          123,
          {'type': 'summary', 'content': 'last', 'order': 2},
        ],
        subjectId: 'sub-1',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(2));
      expect(result.data![0].content, 'first');
      expect(result.data![1].content, 'last');
    });

    test('all malformed items is a failure, not an empty success', () {
      final result = LessonBlockDecoder.decodeItems(
        [123, 'not a map'],
        subjectId: 'sub-1',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('all 2 lesson block(s) were malformed'));
    });

    test('empty input is a success with no blocks', () {
      final result = LessonBlockDecoder.decodeItems(
        const [],
        subjectId: 'sub-1',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });
  });
}
