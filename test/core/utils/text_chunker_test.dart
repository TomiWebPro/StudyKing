import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/text_chunker.dart';

void main() {
  group('chunkText', () {
    test('returns no chunks for empty text', () {
      expect(chunkText('', maxChars: 10), isEmpty);
    });

    test('returns short text as one chunk', () {
      expect(chunkText('short text', maxChars: 100), ['short text']);
    });

    test('returns text whole when maxChars is not positive', () {
      const text = 'a long enough text';
      expect(chunkText(text, maxChars: 0), [text]);
      expect(chunkText(text, maxChars: -5), [text]);
    });

    test('splits long text into windows that cover every character', () {
      final text = List.generate(50, (i) => 'line $i of the document').join('\n');
      final chunks = chunkText(text, maxChars: 100);

      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(100));
      }
      expect(chunks.join(), text, reason: 'no character may be dropped');
    });

    test('prefers to break at a newline inside the window', () {
      final text = '${'a' * 40}\n${'b' * 40}\n${'c' * 40}';
      final chunks = chunkText(text, maxChars: 50);

      expect(chunks.first.endsWith('\n'), isTrue);
      expect(chunks.join(), text);
    });

    test('hard-splits an unbroken token longer than the window', () {
      final text = 'x' * 250;
      final chunks = chunkText(text, maxChars: 100);

      expect(chunks.length, 3);
      expect(chunks.every((c) => c.length <= 100), isTrue);
      expect(chunks.join(), text);
    });

    test('every window reaches the model when content exceeds the cap', () {
      final text = '${'A' * 9000}\nTAIL_MARKER';
      final chunks = chunkText(text, maxChars: 8000);

      expect(chunks.length, 2);
      expect(chunks.last, contains('TAIL_MARKER'));
    });
  });
}
