import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/llm_json.dart';

void main() {
  group('LlmJson', () {
    test('decodes a plain JSON object', () {
      expect(LlmJson.decodeObject('{"a": 1}'), {'a': 1});
    });

    test('decodes a fenced JSON object (transitional shim, #947)', () {
      const fenced =
          '```json\n{"goals": ["g"], "sections": [{"title": "s", "duration": 5}]}\n```';
      final decoded = LlmJson.decodeObject(fenced);
      expect(decoded, isNotNull);
      expect(decoded!['goals'], ['g']);
    });

    test('decodes a fence without a language tag', () {
      expect(LlmJson.decodeObject('```\n{"a": true}\n```'), {'a': true});
    });

    test('returns null for malformed JSON', () {
      expect(LlmJson.decodeObject('not json'), isNull);
    });

    test('returns null for JSON that is not an object', () {
      expect(LlmJson.decodeObject('[1, 2]'), isNull);
      expect(LlmJson.decodeObject('42'), isNull);
    });

    test('stripOuterMarkdownFence leaves plain JSON untouched', () {
      expect(LlmJson.stripOuterMarkdownFence('  {"a": 1}  '), '{"a": 1}');
    });
  });
}
