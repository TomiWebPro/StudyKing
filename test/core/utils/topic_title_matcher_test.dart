import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/topic_title_matcher.dart';

void main() {
  group('matchesTopicTitle', () {
    test('matches whole tokens regardless of case and punctuation', () {
      expect(matchesTopicTitle('Biology', 'biology.'), isTrue);
      expect(matchesTopicTitle('Topic: BIOLOGY', 'biology'), isTrue);
      expect(matchesTopicTitle('Cell Biology', 'biology'), isTrue);
      expect(matchesTopicTitle('  Physics  ', 'physics'), isTrue);
    });

    test('never matches inside a larger word (#3304)', () {
      // Raw containment would match both: 'ai' is inside 'said' and 'math'
      // is inside 'aftermath'. Token boundaries must reject them.
      expect(matchesTopicTitle('said', 'AI'), isFalse);
      expect(matchesTopicTitle('aftermath', 'Math'), isFalse);
      expect(matchesTopicTitle('Biology', 'Bio'), isFalse);
    });

    test('requires every needle token as a contiguous run', () {
      expect(matchesTopicTitle('Marine Cell Biology', 'cell biology'), isTrue);
      expect(matchesTopicTitle('Cell Marine Biology', 'cell biology'), isFalse);
      expect(matchesTopicTitle('Biology', ''), isFalse);
      expect(matchesTopicTitle('', 'Biology'), isFalse);
    });

    test('tokenizes uncased scripts instead of comparing characters', () {
      expect(matchesTopicTitle('第一章 绪论', '绪论'), isTrue);
      expect(matchesTopicTitle('第一章 绪论', '第二章'), isFalse);
    });
  });
}
