import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/youtube_url.dart';

void main() {
  group('isYoutubeUrl', () {
    test('accepts every supported YouTube URL form', () {
      const urls = [
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://youtube.com/watch?v=dQw4w9WgXcQ',
        'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://www.youtube.com/shorts/dQw4w9WgXcQ',
        'https://www.youtube.com/embed/dQw4w9WgXcQ',
        'https://www.youtube.com/live/dQw4w9WgXcQ',
        'https://youtu.be/dQw4w9WgXcQ',
        'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ',
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ',
      ];
      for (final url in urls) {
        expect(isYoutubeUrl(url), isTrue, reason: url);
      }
    });

    test('accepts a URL without a scheme', () {
      expect(isYoutubeUrl('youtube.com/watch?v=dQw4w9WgXcQ'), isTrue);
      expect(isYoutubeUrl('www.youtube.com/shorts/dQw4w9WgXcQ'), isTrue);
      expect(isYoutubeUrl('youtu.be/dQw4w9WgXcQ'), isTrue);
    });

    test('rejects non-YouTube URLs', () {
      expect(isYoutubeUrl('https://example.com/video.mp4'), isFalse);
      expect(isYoutubeUrl('https://vimeo.com/12345'), isFalse);
      expect(isYoutubeUrl('file:///tmp/lecture.mp4'), isFalse);
      expect(isYoutubeUrl(''), isFalse);
    });

    test('rejects hosts that only contain a YouTube host as a substring', () {
      expect(isYoutubeUrl('https://notyoutube.com/watch?v=x'), isFalse);
      expect(
        isYoutubeUrl('https://youtube.com.evil.example/watch?v=x'),
        isFalse,
      );
      expect(isYoutubeUrl('https://fakeyoutu.be/x'), isFalse);
    });
  });

  group('extractYoutubeVideoId', () {
    test('extracts the id from watch URLs', () {
      expect(
        extractYoutubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        extractYoutubeVideoId('https://youtube.com/watch?v=dQw4w9WgXcQ&t=30'),
        'dQw4w9WgXcQ',
      );
    });

    test('extracts the id from path-based forms', () {
      const expected = 'dQw4w9WgXcQ';
      expect(
        extractYoutubeVideoId('https://www.youtube.com/shorts/$expected'),
        expected,
      );
      expect(
        extractYoutubeVideoId('https://www.youtube.com/embed/$expected'),
        expected,
      );
      expect(
        extractYoutubeVideoId('https://www.youtube.com/live/$expected'),
        expected,
      );
      expect(
        extractYoutubeVideoId('https://www.youtube.com/v/$expected'),
        expected,
      );
      expect(
        extractYoutubeVideoId(
          'https://www.youtube-nocookie.com/embed/$expected',
        ),
        expected,
      );
      expect(
        extractYoutubeVideoId('https://music.youtube.com/watch?v=$expected'),
        expected,
      );
    });

    test('extracts the id from youtu.be short links', () {
      expect(extractYoutubeVideoId('https://youtu.be/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(
        extractYoutubeVideoId('https://youtu.be/dQw4w9WgXcQ?t=30'),
        'dQw4w9WgXcQ',
      );
    });

    test('returns null for non-YouTube or id-less URLs', () {
      expect(extractYoutubeVideoId('https://example.com/watch?v=x'), isNull);
      expect(extractYoutubeVideoId('https://youtube.com/'), isNull);
      expect(extractYoutubeVideoId('https://youtube.com/watch'), isNull);
      expect(extractYoutubeVideoId('https://youtu.be/'), isNull);
      expect(extractYoutubeVideoId(''), isNull);
    });
  });
}
