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

    test('leaves text without an apiKey field untouched', () {
      const input = '{"success":true,"apiKeySet":true}';
      expect(redactApiKeyValues(input), input);
    });

    test('leaves empty input untouched', () {
      expect(redactApiKeyValues(''), '');
    });
  });

  group('redactKeyShapedText', () {
    test('scrubs a bare sk- key pasted into free text (#2500)', () {
      final redacted =
          redactKeyShapedText('switch to openAI, my key is sk-live-secret-381');
      expect(redacted, isNot(contains('sk-live-secret-381')));
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, contains('switch to openAI'));
    });

    test('scrubs Bearer and apiKey-labelled values', () {
      final bearer = redactKeyShapedText('Authorization: Bearer abcdefgh1234');
      expect(bearer, isNot(contains('abcdefgh1234')));
      expect(bearer, contains(redactedApiKeyValue));

      final labelled = redactKeyShapedText('apiKey: sk-whatever-9999 use this');
      expect(labelled, isNot(contains('sk-whatever-9999')));
      expect(labelled, contains('use this'));
    });

    test('scrubs a PEM private key block', () {
      const input = 'here is my key:\n'
          '-----BEGIN PRIVATE KEY-----\nMIIEvwIBADANBg==\n-----END PRIVATE KEY-----\nthanks';
      final redacted = redactKeyShapedText(input);
      expect(redacted, isNot(contains('MIIEvwIBADANBg==')));
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, contains('thanks'));
    });

    test('leaves ordinary chat text untouched', () {
      const input = 'my api key is wrong, how do I reset it?';
      expect(redactKeyShapedText(input), input);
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
