import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/youtube_url.dart';

void main() {
  group('isYouTubeUrl', () {
    test('recognises youtube.com watch URLs', () {
      expect(isYouTubeUrl('https://youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://www.youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('http://m.youtube.com/watch?v=abc123'), isTrue);
    });

    test('recognises youtu.be short links', () {
      expect(isYouTubeUrl('https://youtu.be/abc123'), isTrue);
    });

    test('recognises youtube-nocookie.com embed URLs', () {
      expect(
        isYouTubeUrl('https://www.youtube-nocookie.com/embed/abc123'),
        isTrue,
      );
    });

    test('is case-insensitive on the host', () {
      expect(isYouTubeUrl('https://www.YouTube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://WWW.YOUTU.BE/abc123'), isTrue);
      expect(
        isYouTubeUrl('https://WWW.YouTube-NoCookie.com/embed/abc123'),
        isTrue,
      );
    });

    test('rejects lookalike hosts that only contain a YouTube domain', () {
      expect(isYouTubeUrl('https://notyoutube.com/watch?v=abc123'), isFalse);
      expect(isYouTubeUrl('https://youtube.com.evil.example/watch?v=abc'), isFalse);
      expect(isYouTubeUrl('https://evil.example/youtube.com/watch?v=abc'), isFalse);
    });

    test('rejects non-YouTube and non-URL input', () {
      expect(isYouTubeUrl('https://example.com/audio.mp3'), isFalse);
      expect(isYouTubeUrl('not a url'), isFalse);
      expect(isYouTubeUrl(''), isFalse);
    });
  });

  group('isYouTubeShortUrl', () {
    test('matches only the youtu.be domain', () {
      expect(isYouTubeShortUrl('https://youtu.be/abc123'), isTrue);
      expect(isYouTubeShortUrl('https://YOUTU.BE/abc123?t=30'), isTrue);
      expect(isYouTubeShortUrl('https://youtube.com/watch?v=abc123'), isFalse);
      expect(
        isYouTubeShortUrl('https://www.youtube-nocookie.com/embed/abc123'),
        isFalse,
      );
      expect(isYouTubeShortUrl('https://notyoutu.be/abc123'), isFalse);
    });
  });
}
