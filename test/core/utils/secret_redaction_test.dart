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

    test('fully redacts a value containing an escaped quote', () {
      const input = r'{"apiKey":"ab\"cd"}';
      final redacted = redactApiKeyValues(input);
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, isNot(contains('ab')));
      expect(redacted, isNot(contains('cd')));
    });

    test('fully redacts an escaped quote in non-JSON text', () {
      const input = r"""arguments: "apiKey": "ab\"cd" trailing""";
      final redacted = redactApiKeyValues(input);
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, isNot(contains('ab')));
      expect(redacted, isNot(contains('cd')));
      expect(redacted, contains('trailing'));
    });

    test('redacts case and separator variants', () {
      for (final input in const [
        '{"APIKey":"sk-upper"}',
        '{"api_key":"sk-underscore"}',
        '{"Api-Key":"sk-dash"}',
        '{"backupApiKey":"sk-backup"}',
      ]) {
        final redacted = redactApiKeyValues(input);
        expect(redacted, contains(redactedApiKeyValue), reason: input);
        expect(redacted, isNot(contains('sk-')), reason: input);
      }
    });

    test('redacts nested JSON maps and lists', () {
      const input =
          '{"request":{"headers":{"api_key":"sk-nested"},"keys":'
          '[{"APIKEY":"sk-in-list"}]}}';
      final redacted = redactApiKeyValues(input);
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, isNot(contains('sk-nested')));
      expect(redacted, isNot(contains('sk-in-list')));
      expect(redacted, contains('"request"'));
    });

    test('redacts a single-quoted apiKey pair', () {
      const input = "{'provider':'openAI','apiKey':'sk-single'}";
      final redacted = redactApiKeyValues(input);
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, isNot(contains('sk-single')));
      expect(redacted, contains('openAI'));
    });

    test('redacts a single-quoted value containing an escaped quote', () {
      const input = r"{'apiKey':'ab\'cd'}";
      final redacted = redactApiKeyValues(input);
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, isNot(contains('ab')));
      expect(redacted, isNot(contains('cd')));
    });

    test('redacts apiKey in a query string', () {
      const input = 'GET https://api.example.com/v1?model=x&apiKey=sk-query&stream=1';
      final redacted = redactApiKeyValues(input);
      expect(redacted, contains(redactedApiKeyValue));
      expect(redacted, isNot(contains('sk-query')));
      expect(redacted, contains('model=x'));
      expect(redacted, contains('stream=1'));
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

    test('matches key names case-insensitively', () {
      final args = <String, dynamic>{
        'API_KEY': 'sk-upper',
        'Api-Key': 'sk-dash',
        'backupApiKey': 'sk-backup',
      };
      redactApiKeyInArgs(args);
      expect(args.values, everyElement(redactedApiKeyValue));
    });

    test('does not treat apiKeySet as key material', () {
      final args = <String, dynamic>{'apiKeySet': true};
      redactApiKeyInArgs(args);
      expect(args['apiKeySet'], isTrue);
    });

    test('redacts nested maps and lists', () {
      final args = <String, dynamic>{
        'headers': {'apiKey': 'sk-nested'},
        'candidates': [
          {'api_key': 'sk-in-list'},
        ],
      };
      redactApiKeyInArgs(args);
      expect(args['headers']['apiKey'], redactedApiKeyValue);
      expect(args['candidates'][0]['api_key'], redactedApiKeyValue);
    });
  });
}
