import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/constants/app_build_config.dart';

void main() {
  group('ApiSecrets', () {
    test('creates with all keys', () {
      final secrets = const ApiSecrets(
        openRouterApiKey: 'test-key',
        googleApiKey: 'google-key',
        whisperApiKey: 'whisper-key',
      );
      expect(secrets.openRouterApiKey, 'test-key');
      expect(secrets.googleApiKey, 'google-key');
      expect(secrets.whisperApiKey, 'whisper-key');
    });

    test('creates with nullable keys', () {
      final secrets = const ApiSecrets(
        openRouterApiKey: 'test-key',
        googleApiKey: null,
        whisperApiKey: null,
      );
      expect(secrets.googleApiKey, isNull);
      expect(secrets.whisperApiKey, isNull);
    });

    test('creates with some nullable keys missing', () {
      final secrets = const ApiSecrets(
        openRouterApiKey: 'test-key',
        googleApiKey: null,
        whisperApiKey: 'whisper-key',
      );
      expect(secrets.googleApiKey, isNull);
      expect(secrets.whisperApiKey, 'whisper-key');
    });

    group('fromRuntime', () {
      test('creates secrets from runtime values', () {
        final secrets = ApiSecrets.fromRuntime(
          openRouterApiKey: 'runtime-key',
          googleApiKey: 'google-key',
        );
        expect(secrets.openRouterApiKey, 'runtime-key');
        expect(secrets.googleApiKey, 'google-key');
      });

      test('sets optional keys to null when not provided', () {
        final secrets = ApiSecrets.fromRuntime(
          openRouterApiKey: 'runtime-key',
        );
        expect(secrets.googleApiKey, isNull);
        expect(secrets.whisperApiKey, isNull);
      });

      test('creates secrets with all three keys provided', () {
        final secrets = ApiSecrets.fromRuntime(
          openRouterApiKey: 'router-key',
          googleApiKey: 'google-key',
          whisperApiKey: 'whisper-key',
        );
        expect(secrets.openRouterApiKey, 'router-key');
        expect(secrets.googleApiKey, 'google-key');
        expect(secrets.whisperApiKey, 'whisper-key');
      });

      test('creates secrets with explicit null google but whisper provided', () {
        final secrets = ApiSecrets.fromRuntime(
          openRouterApiKey: 'router-key',
          googleApiKey: null,
          whisperApiKey: 'whisper-key',
        );
        expect(secrets.googleApiKey, isNull);
        expect(secrets.whisperApiKey, 'whisper-key');
      });

      test('does not throw with empty key in non-production environment', () {
        expect(
          () => ApiSecrets.fromRuntime(openRouterApiKey: ''),
          isNot(throwsA(anything)),
        );
      });
    });

    group('fromEnvironment', () {
      test('creates secrets from environment with defaults in test mode', () {
        final secrets = ApiSecrets.fromEnvironment();
        expect(secrets.openRouterApiKey, isEmpty);
        expect(secrets.googleApiKey, isNull);
        expect(secrets.whisperApiKey, isNull);
      });
    });
  });

  group('isAllowedEndpoint localService', () {
    test('allows plain HTTP to localhost for local services', () {
      expect(
        isAllowedEndpoint(
          'http://localhost:8080/v1/audio/transcriptions',
          localService: true,
        ),
        isTrue,
      );
    });

    test('allows plain HTTP to LAN addresses for local services', () {
      expect(
        isAllowedEndpoint('http://192.168.1.20:8080/v1', localService: true),
        isTrue,
      );
      expect(
        isAllowedEndpoint('http://myhost.local:8080/v1', localService: true),
        isTrue,
      );
    });

    test('still rejects public plain HTTP for local services', () {
      expect(
        isAllowedEndpoint(
          'http://api.example.com/v1',
          localService: true,
        ),
        isFalse,
      );
    });

    test('rejects plain HTTP localhost without the local flag', () {
      expect(isAllowedEndpoint('http://localhost:8080/v1'), isFalse);
    });

    test('allows HTTPS regardless of the local flag', () {
      expect(isAllowedEndpoint('https://api.example.com/v1'), isTrue);
      expect(
        isAllowedEndpoint(
          'https://api.example.com/v1',
          localService: true,
        ),
        isTrue,
      );
    });
  });

  group('ApiConfig', () {
    group('normalizeOpenCodeGoBaseUrl', () {
      test('empty or whitespace input resolves to the canonical URL', () {
        expect(ApiConfig.normalizeOpenCodeGoBaseUrl(''),
            ApiConfig.openCodeGoBaseUrlString);
        expect(ApiConfig.normalizeOpenCodeGoBaseUrl('   '),
            ApiConfig.openCodeGoBaseUrlString);
      });

      test('go root and v1 aliases resolve to the canonical URL', () {
        expect(
          ApiConfig.normalizeOpenCodeGoBaseUrl(
              'https://opencode.ai/inference/go'),
          ApiConfig.openCodeGoBaseUrlString,
        );
        expect(
          ApiConfig.normalizeOpenCodeGoBaseUrl(
              'https://opencode.ai/inference/go/v1'),
          ApiConfig.openCodeGoBaseUrlString,
        );
      });

      test('strips a /chat/completions suffix and trailing slashes', () {
        expect(
          ApiConfig.normalizeOpenCodeGoBaseUrl(
              ' https://opencode.ai/inference/go/openai/v1/chat/completions/ '),
          'https://opencode.ai/inference/go/openai/v1',
        );
      });
    });

    test('OpenCode Go user agent advertises the app', () {
      expect(ApiConfig.openCodeGoUserAgent, 'StudyKing/1.0');
    });
    test('constructor works', () {
      final config = ApiConfig(
        openRouterBaseUrl: Uri.parse('https://example.com'),
        openRouterRequestTimeout: const Duration(seconds: 10),
        youtubeBaseUrl: Uri.parse('https://youtube.com'),
        youtubeRequestTimeout: const Duration(seconds: 5),
      );
      expect(config.openRouterRequestTimeout, const Duration(seconds: 10));
      expect(config.youtubeRequestTimeout, const Duration(seconds: 5));
      expect(config.openRouterBaseUrl.toString(), 'https://example.com');
      expect(config.youtubeBaseUrl.toString(), 'https://youtube.com');
    });

    group('forEnvironment', () {
      test('creates config for production', () {
        final config = ApiConfig.forEnvironment(AppEnvironment.production);
        expect(config.openRouterRequestTimeout, const Duration(seconds: 45));
        expect(config.youtubeRequestTimeout, const Duration(seconds: 30));
        expect(
          config.openRouterBaseUrl.toString(),
          'https://openrouter.ai/api/v1',
        );
        expect(
          config.youtubeBaseUrl.toString(),
          'https://www.googleapis.com/youtube/v3',
        );
      });

      test('creates config for staging', () {
        final config = ApiConfig.forEnvironment(AppEnvironment.staging);
        expect(config.openRouterRequestTimeout, const Duration(seconds: 90));
        expect(config.youtubeRequestTimeout, const Duration(seconds: 30));
        expect(
          config.openRouterBaseUrl.toString(),
          'https://openrouter.ai/api/v1',
        );
        expect(
          config.youtubeBaseUrl.toString(),
          'https://www.googleapis.com/youtube/v3',
        );
      });

      test('creates config for development', () {
        final config = ApiConfig.forEnvironment(AppEnvironment.development);
        expect(config.openRouterRequestTimeout, const Duration(seconds: 60));
        expect(config.youtubeRequestTimeout, const Duration(seconds: 20));
        expect(
          config.openRouterBaseUrl.toString(),
          'https://openrouter.ai/api/v1',
        );
        expect(
          config.youtubeBaseUrl.toString(),
          'https://www.googleapis.com/youtube/v3',
        );
      });
    });
  });
}
