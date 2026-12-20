import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/local_file_uri.dart';

void main() {
  group('isTrustedLocalFileUri (#3496)', () {
    test('accepts exactly the picker-provided path', () {
      expect(
        isTrustedLocalFileUri('file:///home/u/notes.txt', '/home/u/notes.txt'),
        isTrue,
      );
    });

    test('rejects a file:// reference with no picker path', () {
      expect(isTrustedLocalFileUri('file:///etc/passwd', null), isFalse);
    });

    test('rejects an empty picker path', () {
      expect(isTrustedLocalFileUri('file:///etc/passwd', ''), isFalse);
    });

    test('rejects a path that differs from the picker path', () {
      expect(
        isTrustedLocalFileUri(
          'file:///home/u/.ssh/id_rsa',
          '/home/u/notes.txt',
        ),
        isFalse,
      );
    });

    test('rejects a non-file value even when the picker path matches', () {
      expect(isTrustedLocalFileUri('plain text', '/home/u/notes.txt'), isFalse);
      expect(
        isTrustedLocalFileUri('https://example.com', '/home/u/notes.txt'),
        isFalse,
      );
    });

    test('does not treat a prefix of the picker path as trusted', () {
      expect(
        isTrustedLocalFileUri(
          'file:///home/u/notes.txt.evil',
          '/home/u/notes.txt',
        ),
        isFalse,
      );
    });
  });

  group('firstUntrustedLocalFileUri (#3496)', () {
    test('returns null when no value is a file:// reference', () {
      expect(
        firstUntrustedLocalFileUri(['text', null, 'https://x'], null),
        isNull,
      );
    });

    test('returns null when every file:// reference is the picker path', () {
      expect(
        firstUntrustedLocalFileUri([
          null,
          'file:///picked.txt',
          'https://x',
        ], '/picked.txt'),
        isNull,
      );
    });

    test('returns the first untrusted file:// reference', () {
      expect(
        firstUntrustedLocalFileUri([
          'file:///picked.txt',
          'file:///etc/passwd',
        ], '/picked.txt'),
        'file:///etc/passwd',
      );
    });

    test('checks source URLs as well as content', () {
      expect(
        firstUntrustedLocalFileUri(['plain text', 'file:///secret'], null),
        'file:///secret',
      );
    });
  });
}
