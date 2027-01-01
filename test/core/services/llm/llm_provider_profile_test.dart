import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/services/llm/llm_provider_profile.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  group('LlmProviderProfile', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    test('every LlmProvider has a registered profile', () {
      for (final provider in LlmProvider.values) {
        final profile = LlmProviderProfile.forProvider(provider);
        expect(profile.provider, provider);
        expect(profile.displayName(l10n), isNotEmpty);
        expect(profile.defaultModel, isNotEmpty);
        expect(profile.cheapDefaultModel, isNotEmpty);
        expect(profile.multimodalDefaultModel, isNotEmpty);
        expect(profile.apiKeyHint(l10n), isNotEmpty);
        expect(profile.chatPath, isNotEmpty);
        expect(profile.embeddingsPath, isNotEmpty);
        expect(profile.modelsPath, isNotEmpty);
        expect(profile.modelsListKey, isNotEmpty);
      }
    });

    test('provider extension matches forProvider lookup', () {
      for (final provider in LlmProvider.values) {
        expect(provider.profile, same(LlmProviderProfile.forProvider(provider)));
      }
    });

    test('knownDefaultUrls includes all non-empty provider defaults', () {
      final urls = LlmProviderProfile.knownDefaultUrls;
      expect(urls, contains(ApiConfig.openRouterBaseUrlString));
      expect(urls, contains(ApiConfig.openCodeGoBaseUrlString));
      expect(urls, contains(ApiConfig.ollamaDefaultUrl));
      expect(urls, contains(ApiConfig.openAIDefaultUrl));
      expect(urls, isNot(contains('')));
    });

    test('openCodeGo profile normalizes base URLs and adds session/UA headers', () {
      final profile = LlmProvider.openCodeGo.profile;
      expect(profile.wireProtocol, LlmWireProtocol.openAICompatible);
      expect(profile.requiresApiKey, isTrue);
      expect(profile.allowsLocalHttp, isFalse);
      expect(profile.prefersSelectedModelForAllTasks, isTrue);
      expect(profile.autoLoadModelsOnSelect, isTrue);
      expect(profile.curatedModels, contains('kimi-k3'));

      expect(
        profile.normalizeBaseUrl(''),
        'https://opencode.ai/inference/go/openai/v1',
      );
      expect(
        profile.normalizeBaseUrl('https://opencode.ai/inference/go'),
        'https://opencode.ai/inference/go/openai/v1',
      );
      expect(
        profile.normalizeBaseUrl(
          'https://opencode.ai/inference/go/openai/v1/chat/completions/',
        ),
        'https://opencode.ai/inference/go/openai/v1',
      );

      final chatHeaders = profile.buildHeaders(
        apiKey: 'oc_sk_123',
        sessionId: 'ses_abc',
        feature: 'tutor',
      );
      expect(chatHeaders['Authorization'], 'Bearer oc_sk_123');
      expect(chatHeaders['User-Agent'], 'StudyKing/1.0');
      expect(chatHeaders['x-opencode-session'], 'ses_abc');

      final modelHeaders = profile.buildModelsHeaders(apiKey: '');
      expect(modelHeaders, isNotNull);
      expect(modelHeaders!.containsKey('Authorization'), isFalse);
      expect(modelHeaders.containsKey('x-opencode-session'), isFalse);
      expect(modelHeaders['User-Agent'], 'StudyKing/1.0');
    });

    test('ollama profile requires no API key and omits Authorization headers', () {
      final profile = LlmProvider.ollama.profile;
      expect(profile.wireProtocol, LlmWireProtocol.ollama);
      expect(profile.requiresApiKey, isFalse);
      expect(profile.allowsLocalHttp, isTrue);
      expect(profile.chatPath, '/api/chat');
      expect(profile.embeddingsPath, '/api/embeddings');
      expect(profile.modelsPath, '/api/tags');

      final headers = profile.buildHeaders(apiKey: 'ignored');
      expect(headers, {'Content-Type': 'application/json'});
      expect(profile.buildModelsHeaders(apiKey: 'ignored'), isNull);
    });

    test('localized keyDescription and setupGuide are non-empty for all providers', () {
      final l10n = lookupAppLocalizations(const Locale('en'));
      for (final provider in LlmProvider.values) {
        final profile = provider.profile;
        expect(profile.keyDescription(l10n), isNotEmpty);
        expect(profile.setupGuide(l10n), isNotEmpty);
      }
    });

    test('user-facing profile copy comes from AppLocalizations, not literals', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final es = lookupAppLocalizations(const Locale('es'));

      expect(LlmProvider.openAI.profile.keyDescription(en), en.openAiKeyDescription);
      expect(LlmProvider.openAI.profile.keyDescription(es), es.openAiKeyDescription);
      expect(LlmProvider.custom.profile.keyDescription(en), en.customEndpointKeyDescription);
      expect(LlmProvider.custom.profile.keyDescription(es), es.customEndpointKeyDescription);
      expect(LlmProvider.custom.profile.displayName(en), en.providerLabelCustom);
      expect(LlmProvider.custom.profile.displayName(es), es.providerLabelCustom);
      expect(LlmProvider.custom.profile.apiKeyHint(en), en.apiKeyHintCustom);
      expect(LlmProvider.ollama.profile.apiKeyHint(en), en.localProviderNoKeyHint);
      expect(LlmProvider.openAI.profile.apiKeyHint(en), en.openAiApiKeyHint);
      expect(LlmProvider.openCodeGo.profile.apiKeyHint(en), en.openCodeGoApiKeyHint);
      expect(LlmProvider.openRouter.profile.apiKeyHint(en), en.apiKeyHint);
      // Spanish actually differs where a translation exists: proves the
      // table routes through l10n instead of a hardcoded English literal.
      expect(LlmProvider.custom.profile.displayName(es), 'Personalizado');
      expect(LlmProvider.custom.profile.displayName(es), isNot('Custom'));
    });
  });
}
