import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/main.dart'
    show providerRequiresApiKey, shouldShowApiKeyBanner;

void main() {
  group('providerRequiresApiKey (#2668)', () {
    test('Ollama is keyless (local provider)', () {
      expect(providerRequiresApiKey(LlmProvider.ollama), isFalse);
    });

    test('cloud providers require a key', () {
      expect(providerRequiresApiKey(LlmProvider.openRouter), isTrue);
      expect(providerRequiresApiKey(LlmProvider.openAI), isTrue);
      expect(providerRequiresApiKey(LlmProvider.custom), isTrue);
    });
  });

  group('shouldShowApiKeyBanner (#2668)', () {
    const nowMs = 1000000000000;

    test('no banner for a keyless Ollama user without a key', () {
      expect(
        shouldShowApiKeyBanner(
          provider: LlmProvider.ollama,
          hasApiKey: false,
          permanentlyDismissed: false,
          dismissedTimeMs: null,
          nowMs: nowMs,
        ),
        isFalse,
      );
    });

    test('banner appears for a cloud provider without a key', () {
      expect(
        shouldShowApiKeyBanner(
          provider: LlmProvider.openRouter,
          hasApiKey: false,
          permanentlyDismissed: false,
          dismissedTimeMs: null,
          nowMs: nowMs,
        ),
        isTrue,
      );
    });

    test('no banner for a cloud provider with a key', () {
      expect(
        shouldShowApiKeyBanner(
          provider: LlmProvider.openAI,
          hasApiKey: true,
          permanentlyDismissed: false,
          dismissedTimeMs: null,
          nowMs: nowMs,
        ),
        isFalse,
      );
    });

    test('permanently dismissed stays hidden for cloud providers', () {
      expect(
        shouldShowApiKeyBanner(
          provider: LlmProvider.openRouter,
          hasApiKey: false,
          permanentlyDismissed: true,
          dismissedTimeMs: null,
          nowMs: nowMs,
        ),
        isFalse,
      );
    });

    test('snoozed within a week stays hidden, after a week shows again', () {
      const weekMs = 7 * 24 * 60 * 60 * 1000;
      expect(Timeouts.week.inMilliseconds, weekMs);
      expect(
        shouldShowApiKeyBanner(
          provider: LlmProvider.custom,
          hasApiKey: false,
          permanentlyDismissed: false,
          dismissedTimeMs: nowMs - (weekMs - 1),
          nowMs: nowMs,
        ),
        isFalse,
      );
      expect(
        shouldShowApiKeyBanner(
          provider: LlmProvider.custom,
          hasApiKey: false,
          permanentlyDismissed: false,
          dismissedTimeMs: nowMs - (weekMs + 1),
          nowMs: nowMs,
        ),
        isTrue,
      );
    });
  });
}
