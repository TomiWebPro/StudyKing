import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/secret_redaction.dart';

void main() {
  test('the word bearer in prose is left alone (#4042)', () {
    const prose = 'the bearer of bad news holds bearer certificates';
    expect(redactKeyShapedText(prose), prose);
    expect(redactKeyShapedText('Bearer sk-abc123'), isNot(contains('abc123')));
  });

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
      for (final marker in ['tool_call:', 'Tool_Call:', 'TOOL_CALL:']) {
        final input =
            'Example: $marker get_weather\nARGUMENTS: {"city":"Paris"}';
        expect(isSafeToCacheLlmResponse(input), isFalse, reason: marker);
        expect(containsUnredactedSecretMaterial(input), isFalse);
      }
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

  group('redactIdentifier', () {
    test('is a stable short fingerprint that hides the raw id', () {
      const raw = 'student-123e4567-e89b-12d3';
      final fingerprint = redactIdentifier(raw);

      expect(redactIdentifier(raw), fingerprint);
      expect(fingerprint, matches(RegExp(r'^id#[0-9a-f]{8}$')));
      expect(fingerprint, isNot(equals(raw)));
      expect(fingerprint.length, lessThan(raw.length));
    });

    test('differs for different identifiers', () {
      expect(redactIdentifier('student-a'), isNot(redactIdentifier('student-b')));
    });

    test('leaves an empty identifier untouched', () {
      expect(redactIdentifier(''), '');
    });
  });

  group('redactPath', () {
    test('keeps only the basename', () {
      expect(
        redactPath('/home/tomi/StudyKing/build/backup.skbak'),
        'backup.skbak',
      );
      expect(
        redactPath(r'C:\Users\tomi\AppData\backup.skbak'),
        'backup.skbak',
      );
    });

    test('returns a bare file name unchanged', () {
      expect(redactPath('backup.skbak'), 'backup.skbak');
    });

    test('ignores a trailing separator', () {
      expect(redactPath('/data/user/0/com.app/files/'), 'files');
      expect(redactPath('/'), '/');
    });

    test('leaves an empty path untouched', () {
      expect(redactPath(''), '');
    });
  });

  group('isSecretMaterial / redactSecretMaterial (one shared pattern list)', () {
    // Same corpus for both predicates: detection must imply scrubbing, so
    // the "is it a secret?" and "scrub it" lists can never drift apart.
    const corpus = <String>[
      'sk-live-secret-381',
      'AIzaSyA1234567890abcdefg',
      'ghp_abcdefgh12345678',
      'AKIAABCDEFGHIJKLMNOP',
      'xoxb-1234567890-abcdef',
      '-----BEGIN PRIVATE KEY-----\nMIIEvwIBADANBg==\n-----END PRIVATE KEY-----',
      '{"provider":"openAI","apiKey":"sk-json-secret"}',
      'Authorization: Bearer abcdefgh1234',
    ];

    for (final sample in corpus) {
      test('detect implies scrub: ${sample.split('\n').first}', () {
        expect(isSecretMaterial(sample), isTrue);
        final scrubbed = redactSecretMaterial(sample);
        expect(scrubbed, isNot(equals(sample)));
        expect(scrubbed, contains(redactedApiKeyValue));
      });
    }

    test('ordinary chat text is neither detected nor changed', () {
      const plain = 'my api key is wrong, how do I reset it?';
      expect(isSecretMaterial(plain), isFalse);
      expect(redactSecretMaterial(plain), plain);
    });
  });
}
