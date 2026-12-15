import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/secret_redaction.dart';

void main() {
  group('redactApiKeyValues', () {
    test('replaces a double-quoted apiKey value with the redacted marker', () {
      const input = '{"provider":"openAI","apiKey":"sk-live-secret-381"}';
      final redacted = redactApiKeyValues(input);
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, isNot(contains('sk-live-secret-381')));
      expect(redacted, contains('"provider":"openAI"'));
    });

    test('tolerates whitespace around the colon', () {
      const input = '{ "apiKey" : "sk-spaced" }';
      final redacted = redactApiKeyValues(input);
      expect(redacted, isNot(contains('sk-spaced')));
      expect(redacted, contains(redactedApiKeyValue));
    });

    test('redacts an unterminated apiKey value (truncated window)', () {
      // FormatException windows can cut a payload mid-value with no
      // closing quote; the fragment must still be redacted (#1333).
      const input = '{"apiKey":"sk-live-truncated';
      final redacted = redactApiKeyValues(input);
      expect(redacted, isNot(contains('sk-live-truncated')));
      expect(redacted, contains(redactedApiKeyValue));
    });

    test('leaves text without an apiKey field untouched', () {
      const input = '{"success":true,"apiKeySet":true}';
      expect(redactApiKeyValues(input), input);
    });

    test('leaves empty input untouched', () {
      expect(redactApiKeyValues(''), '');
    });
  });

  group('redactApiKeyInArgs', () {
    test('replaces the apiKey entry in place and keeps other entries', () {
      final args = <String, dynamic>{
        'provider': 'openAI',
        'apiKey': 'sk-live-secret-381',
      };
      redactApiKeyInArgs(args);
      expect(args['apiKey'], redactedApiKeyValue);
      expect(args['provider'], 'openAI');
    });

    test('is a no-op when no apiKey entry exists', () {
      final args = <String, dynamic>{'provider': 'ollama'};
      redactApiKeyInArgs(args);
      expect(args, {'provider': 'ollama'});
    });
  });
}
