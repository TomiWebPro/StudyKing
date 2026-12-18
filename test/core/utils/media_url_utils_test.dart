import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/media_url_utils.dart';

void main() {
  group('isVideoUrl', () {
    test('matches known video hosts by parsed host', () {
      expect(isVideoUrl('https://vimeo.com/123456789'), isTrue);
      expect(isVideoUrl('https://www.vimeo.com/123456789'), isTrue);
      expect(isVideoUrl('https://player.vimeo.com/video/123456789'), isTrue);
      expect(isVideoUrl('https://dailymotion.com/video/x123'), isTrue);
      expect(isVideoUrl('https://www.twitch.tv/videos/123'), isTrue);
      expect(isVideoUrl('vimeo.com/123456789'), isTrue);
    });

    test('matches direct video stream and container URLs by extension', () {
      expect(isVideoUrl('https://cdn.example.com/lecture.m3u8'), isTrue);
      expect(isVideoUrl('https://cdn.example.com/lecture.mp4'), isTrue);
      expect(isVideoUrl('https://cdn.example.com/lecture.webm'), isTrue);
      expect(
        isVideoUrl('https://cdn.example.com/lecture.m3u8?token=abc'),
        isTrue,
      );
      expect(isVideoUrl('lecture.m3u8'), isTrue);
    });

    test('matches Coursera lecture pages but not course pages', () {
      expect(
        isVideoUrl('https://www.coursera.org/lecture/ml/introduction-abc'),
        isTrue,
      );
      expect(isVideoUrl('https://www.coursera.org/learn/machine-learning'),
          isFalse);
    });

    test('rejects lookalike hosts and non-video URLs', () {
      expect(isVideoUrl('https://vimeo.com.evil.example/123'), isFalse);
      expect(isVideoUrl('https://notvimeo.com/123'), isFalse);
      expect(isVideoUrl('https://example.com/vimeo.com/watch'), isFalse);
      expect(isVideoUrl('https://example.com/article'), isFalse);
      expect(isVideoUrl('https://example.com/notes.pdf'), isFalse);
      expect(isVideoUrl('https://example.com/audio.mp3'), isFalse);
    });

    test('rejects local file names and empty input', () {
      expect(isVideoUrl('file:///home/user/vimeo.com.mp3'), isFalse);
      expect(isVideoUrl('vimeo.com.mp3'), isFalse);
      expect(isVideoUrl(''), isFalse);
      expect(isVideoUrl('   '), isFalse);
    });
  });
}
