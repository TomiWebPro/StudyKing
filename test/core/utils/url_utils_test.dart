import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/url_utils.dart';

void main() {
  group('stripTrailingSlashes', () {
    test('leaves a URL without trailing slash unchanged', () {
      expect(
        stripTrailingSlashes('https://host.example/api/v1'),
        'https://host.example/api/v1',
      );
    });

    test('strips a single trailing slash', () {
      expect(
        stripTrailingSlashes('https://host.example/api/v1/'),
        'https://host.example/api/v1',
      );
    });

    test('strips multiple trailing slashes', () {
      expect(
        stripTrailingSlashes('https://host.example/api/v1///'),
        'https://host.example/api/v1',
      );
    });

    test('keeps inner slashes intact', () {
      expect(
        stripTrailingSlashes('https://host.example/a/b/'),
        'https://host.example/a/b',
      );
    });

    test('collapses a slash-only string to empty', () {
      expect(stripTrailingSlashes('///'), isEmpty);
    });

    test('leaves an empty string empty', () {
      expect(stripTrailingSlashes(''), isEmpty);
    });
  });
}
