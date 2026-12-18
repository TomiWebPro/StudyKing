import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/youtube_url_utils.dart';

void main() {
  group('isYouTubeUrl', () {
    test('matches real YouTube hosts by parsed host', () {
      expect(isYouTubeUrl('https://youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://www.youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://m.youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://youtu.be/abc123'), isTrue);
      expect(isYouTubeUrl('www.youtube.com/watch?v=abc123'), isTrue);
    });

    test('rejects lookalike hosts and query/path mentions', () {
      // Host is an audio CDN; "youtube.com" only appears in the query.
      expect(
        isYouTubeUrl('https://cdn.example.com/lecture.mp3?ref=youtube.com'),
        isFalse,
      );
      expect(isYouTubeUrl('https://notyoutube.com/watch?v=abc123'), isFalse);
      expect(isYouTubeUrl('https://fakeyoutube.com/watch?v=abc123'), isFalse);
      expect(
        isYouTubeUrl('https://youtube.com.evil.com/watch?v=abc123'),
        isFalse,
      );
      expect(isYouTubeUrl('https://example.com/youtube.com/watch'), isFalse);
      expect(isYouTubeUrl('https://notyoutu.be/abc123'), isFalse);
    });

    test('rejects local file names containing youtube.com', () {
      expect(isYouTubeUrl('file:///home/user/youtube.com.mp3'), isFalse);
      expect(isYouTubeUrl('youtube.com.mp3'), isFalse);
      expect(isYouTubeUrl('https://example.com/audio.mp3'), isFalse);
    });
  });

  group('extractYouTubeVideoId', () {
    test('extracts ids from real YouTube hosts', () {
      expect(
        extractYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        extractYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        extractYouTubeVideoId('https://www.youtube.com/shorts/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
    });

    test('returns null for lookalike hosts', () {
      expect(
        extractYouTubeVideoId('https://notyoutube.com/watch?v=dQw4w9WgXcQ'),
        isNull,
      );
      expect(
        extractYouTubeVideoId(
          'https://cdn.example.com/lecture.mp3?ref=youtube.com',
        ),
        isNull,
      );
      expect(extractYouTubeVideoId('https://www.youtube.com/'), isNull);
    });
  });
}
