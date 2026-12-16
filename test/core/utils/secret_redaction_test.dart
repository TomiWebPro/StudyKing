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

  group('isSafeToCacheLlmResponse (#2749)', () {
    test(
      'refuses a switch_provider tool-call response carrying an API key',
      () {
        const input =
            'TOOL_CALL: switch_provider\n'
            'ARGUMENTS: {"provider":"openAI","apiKey":"sk-live-secret-381"}';
        expect(isSafeToCacheLlmResponse(input), isFalse);
        expect(containsUnredactedSecretMaterial(input), isTrue);
      },
    );

    test('refuses any tool-call turn even without a key', () {
      const input = 'TOOL_CALL: get_weather\nARGUMENTS: {"city":"Paris"}';
      expect(isSafeToCacheLlmResponse(input), isFalse);
      expect(containsUnredactedSecretMaterial(input), isFalse);
    });

    test('refuses a bare apiKey value without a tool-call marker', () {
      const input = '{"provider":"openAI","apiKey":"custom-secret-value"}';
      expect(isSafeToCacheLlmResponse(input), isFalse);
      expect(containsUnredactedSecretMaterial(input), isTrue);
    });

    test('refuses a bare sk-shaped token without an apiKey label', () {
      const input = 'Your key sk-live-secret-381 is ready.';
      expect(isSafeToCacheLlmResponse(input), isFalse);
      expect(containsUnredactedSecretMaterial(input), isTrue);
    });

    test('allows ordinary non-tool responses', () {
      expect(
        isSafeToCacheLlmResponse('The capital of France is Paris.'),
        isTrue,
      );
      expect(isSafeToCacheLlmResponse(''), isTrue);
    });

    test('allows the redacted marker and apiKeySet presence flags', () {
      expect(isSafeToCacheLlmResponse('{"apiKey":"[REDACTED]"}'), isTrue);
      expect(
        isSafeToCacheLlmResponse('{"success":true,"apiKeySet":true}'),
        isTrue,
      );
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
