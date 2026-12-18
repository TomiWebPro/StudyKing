import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/topic_title_matcher.dart';

void main() {
  group('canonicalTopicTitle', () {
    const candidates = ['Biology', 'Physics'];

    test('resolves case and punctuation variants to one candidate', () {
      expect(canonicalTopicTitle('Biology', candidates), 'Biology');
      expect(canonicalTopicTitle('biology.', candidates), 'Biology');
      expect(canonicalTopicTitle('Topic: BIOLOGY', candidates), 'Biology');
      expect(canonicalTopicTitle('  physics  ', candidates), 'Physics');
    });

    test('returns null when no candidate matches or input is empty', () {
      expect(canonicalTopicTitle('Chemistry', candidates), isNull);
      expect(canonicalTopicTitle('', candidates), isNull);
      expect(canonicalTopicTitle('Biology', const []), isNull);
    });

    test('prefers the exact match, then the longest containment', () {
      const overlapping = ['Bio', 'Biology', 'Molecular Biology'];
      expect(canonicalTopicTitle('Biology', overlapping), 'Biology');
      expect(
        canonicalTopicTitle('molecular biology notes', overlapping),
        'Molecular Biology',
      );
    });
  });
}
