import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/services/llm/token_usage.dart';

void main() {
  group('TokenUsage.fromUsage', () {
    test('returns zero for null usage', () {
      final usage = TokenUsage.fromUsage(null);

      expect(usage.inputTokens, 0);
      expect(usage.outputTokens, 0);
      expect(usage.cachedTokens, 0);
      expect(usage.totalTokens, 0);
    });

    test('parses the OpenAI/OpenRouter wire shape', () {
      final usage = TokenUsage.fromUsage({
        'prompt_tokens': 1000,
        'completion_tokens': 250,
        'total_tokens': 1250,
        'prompt_tokens_details': {'cached_tokens': 400},
      });

      expect(usage.inputTokens, 1000);
      expect(usage.outputTokens, 250);
      expect(usage.cachedTokens, 400);
      expect(usage.uncachedInputTokens, 600);
    });

    test('prefers an explicitly passed details block over the usage map', () {
      final usage = TokenUsage.fromUsage(
        {
          'prompt_tokens': 1000,
          'prompt_tokens_details': {'cached_tokens': 100},
        },
        promptTokensDetails: {'cached_tokens': 800},
      );

      expect(usage.cachedTokens, 800);
    });

    test('falls back to a flat cached_tokens key for older payloads', () {
      final usage = TokenUsage.fromUsage({
        'prompt_tokens': 500,
        'cached_tokens': 120,
      });

      expect(usage.cachedTokens, 120);
    });

    test('parses Ollama eval-count keys and numeric strings', () {
      final usage = TokenUsage.fromUsage({
        'prompt_eval_count': '300',
        'eval_count': 40,
      });

      expect(usage.inputTokens, 300);
      expect(usage.outputTokens, 40);
    });

    test('accepts num values for token counts', () {
      final usage = TokenUsage.fromUsage({
        'prompt_tokens': 120.0,
        'completion_tokens': 30.0,
      });

      expect(usage.inputTokens, 120);
      expect(usage.outputTokens, 30);
    });

    test('uses fallbacks when the stream reported no usage', () {
      final usage = TokenUsage.fromUsage(
        null,
        fallbackInputTokens: 90,
        fallbackOutputTokens: 12,
      );

      expect(usage.inputTokens, 90);
      expect(usage.outputTokens, 12);
    });

    test('clamps cached tokens to the prompt total', () {
      final usage = TokenUsage.fromUsage({
        'prompt_tokens': 100,
        'prompt_tokens_details': {'cached_tokens': 250},
      });

      expect(usage.cachedTokens, 100);
      expect(usage.uncachedInputTokens, 0);
    });
  });

  group('TokenPricingConfig.calculateTotalCost', () {
    // Defaults: 0.000006 input, 0.000005 cached, 0.0000024 output.
    const pricing = TokenPricingConfig();

    test('zero cached tokens bills the full prompt at the input rate', () {
      expect(
        pricing.calculateTotalCost(1000, 500, 0),
        closeTo(0.0072, 1e-12),
      );
    });

    test('partial cached tokens are billed once at each rate', () {
      // 1000 prompt tokens of which 100 cached:
      // 900 * 0.000006 + 100 * 0.000005 + 500 * 0.0000024 = 0.0071
      // (not the 0.0077 of the double-billed formula).
      expect(
        pricing.calculateTotalCost(1000, 500, 100),
        closeTo(0.0071, 1e-12),
      );
    });

    test('all-cached prompt bills only at the cached rate', () {
      expect(
        pricing.calculateTotalCost(1000, 0, 1000),
        closeTo(0.005, 1e-12),
      );
    });

    test('cached tokens never exceed the prompt total', () {
      expect(
        pricing.calculateTotalCost(100, 0, 400),
        closeTo(100 * pricing.cachedInputCostPerToken, 1e-12),
      );
    });
  });
}
