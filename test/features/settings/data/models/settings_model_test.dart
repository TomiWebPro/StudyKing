import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/features/settings/data/models/llm_models.dart';
import 'package:studyking/features/settings/data/models/settings_model.dart';

void main() {
  group('UsageRecord', () {
    test('constructor sets all fields', () {
      final record = UsageRecord(
        id: 'full-test',
        timestamp: DateTime(2026, 5, 11),
        provider: 'test-provider',
        modelId: 'test-model',
        inputTokens: 200,
        outputTokens: 100,
        totalCost: 0.025,
        promptTokensDetails: {'key': 'value'},
        completionTokensDetails: {'key2': 'value2'},
        cachedTokensCost: 0.005,
        promptTokens: 200,
        completionTokens: 100,
      );
      expect(record.id, 'full-test');
      expect(record.timestamp, DateTime(2026, 5, 11));
      expect(record.provider, 'test-provider');
      expect(record.modelId, 'test-model');
      expect(record.inputTokens, 200);
      expect(record.outputTokens, 100);
      expect(record.totalCost, 0.025);
      expect(record.cachedTokensCost, 0.005);
      expect(record.promptTokens, 200);
      expect(record.completionTokens, 100);
      expect(record.promptTokensDetails, {'key': 'value'});
      expect(record.completionTokensDetails, {'key2': 'value2'});
    });

    test('constructor uses default zero for promptTokens and completionTokens', () {
      final record = UsageRecord(
        id: 'test', timestamp: DateTime.now(),
        provider: 'p', modelId: 'm',
        inputTokens: 100, outputTokens: 50, totalCost: 0.01,
      );
      expect(record.promptTokens, 0);
      expect(record.completionTokens, 0);
    });

    test('totalTokens sums input and output', () {
      final record = UsageRecord(
        id: 'test', timestamp: DateTime.now(),
        provider: 'p', modelId: 'm',
        inputTokens: 1000, outputTokens: 500, totalCost: 0.01,
      );
      expect(record.totalTokens, 1500);
    });

    test('totalTokens is zero when both input and output are zero', () {
      final record = UsageRecord(
        id: 'test', timestamp: DateTime.now(),
        provider: 'p', modelId: 'm',
        inputTokens: 0, outputTokens: 0, totalCost: 0,
      );
      expect(record.totalTokens, 0);
    });

    group('fromResponse', () {
      test('parses full usage map with cached tokens', () {
        final record = UsageRecord.fromResponse(
          id: 'u1',
          timestamp: DateTime(2026, 5, 11),
          provider: 'openrouter',
          modelId: 'm1',
          usage: {
            'prompt_tokens': 1200,
            'completion_tokens': 300,
            'cached_tokens': 100,
          },
        );
        expect(record.totalTokens, 1500);
        expect(record.promptTokens, 1200);
        expect(record.completionTokens, 300);
        expect(record.totalCost, greaterThan(0));
        expect(record.priceDisplayWithLocale('en'), startsWith('USD0.'));
        expect(record.tokenDisplay, '(1200 in / 300 out)');
      });

      test('handles null usage', () {
        final record = UsageRecord.fromResponse(
          id: 'u2', timestamp: DateTime.now(),
          provider: 'openrouter', modelId: 'm1',
          usage: null,
        );
        expect(record.inputTokens, 0);
        expect(record.outputTokens, 0);
        expect(record.totalTokens, 0);
        expect(record.totalCost, 0);
      });

      test('handles usage with no token fields', () {
        final record = UsageRecord.fromResponse(
          id: 'u3', timestamp: DateTime.now(),
          provider: 'openrouter', modelId: 'm1',
          usage: {'other': 'data'},
        );
        expect(record.inputTokens, 0);
        expect(record.outputTokens, 0);
      });

      test('stores prompt and completion token details', () {
        final record = UsageRecord.fromResponse(
          id: 'test', timestamp: DateTime.now(),
          provider: 'openrouter', modelId: 'm1',
          usage: {'prompt_tokens': 100, 'completion_tokens': 50},
          promptTokensDetails: {'cached_tokens': 20},
          completionTokensDetails: {'reasoning_tokens': 10},
        );
        expect(record.promptTokensDetails, {'cached_tokens': 20});
        expect(record.completionTokensDetails, {'reasoning_tokens': 10});
      });

      test('handles missing promptTokensDetails and completionTokensDetails', () {
        final record = UsageRecord.fromResponse(
          id: 'test', timestamp: DateTime.now(),
          provider: 'openrouter', modelId: 'm1',
          usage: {'prompt_tokens': 100, 'completion_tokens': 50},
        );
        expect(record.promptTokensDetails, isNull);
        expect(record.completionTokensDetails, isNull);
      });
    });

    group('calculateTotalCost', () {
      tearDown(TokenPricingConfig.clearModelPricing);

      test('returns zero for zero tokens', () {
        expect(UsageRecord.calculateTotalCost(0, 0, 0), 0);
      });

      test('calculates positive cost for non-zero tokens', () {
        final cost = UsageRecord.calculateTotalCost(1000, 500, 100);
        expect(cost, greaterThan(0));
      });

      test('uses the registered price of the model', () {
        TokenPricingConfig.registerModelPricing(
          'vendor/m',
          (_) => const TokenPricingConfig(
            inputCostPerToken: 1,
            outputCostPerToken: 2,
            cachedInputCostPerToken: 3,
          ),
        );
        final cost = UsageRecord.calculateTotalCost(10, 5, 2, modelId: 'vendor/m');
        // Cached tokens are a subset of the input tokens: the 2 cached
        // tokens bill at the cached rate instead of the input rate (#1674).
        expect(cost, closeTo(8 * 1 + 5 * 2 + 2 * 3, 1e-12));
      });

      test('local provider costs nothing (#2424)', () {
        final cost = UsageRecord.calculateTotalCost(
          10,
          5,
          0,
          modelId: 'llama3.2',
          provider: 'ollama',
        );
        expect(cost, 0.0);
      });

      test('unknown models fall back to the documented default', () {
        final cost = UsageRecord.calculateTotalCost(10, 5, 0, modelId: 'no/such-model');
        expect(cost, const TokenPricingConfig().calculateTotalCost(10, 5, 0));
      });

      test('fromResponse bills nested cached tokens at the cached rate (#2695)', () {
        TokenPricingConfig.registerModelPricing(
          'vendor/m',
          (_) => const TokenPricingConfig(
            inputCostPerToken: 10,
            outputCostPerToken: 0,
            cachedInputCostPerToken: 1,
          ),
        );
        double cost(int cached, {bool separate = false}) =>
            UsageRecord.fromResponse(
              id: 'r', timestamp: DateTime.utc(2026, 12, 21),
              provider: 'openrouter', modelId: 'vendor/m',
              usage: {
                'prompt_tokens': 10,
                'completion_tokens': 5,
                if (!separate) 'prompt_tokens_details': {'cached_tokens': cached},
              },
              promptTokensDetails: separate ? {'cached_tokens': cached} : null,
            ).totalCost;
        expect(cost(0), closeTo(100, 1e-9));
        expect(cost(4), closeTo(64, 1e-9));
        expect(cost(10), closeTo(10, 1e-9));
        // More cached than sent is a provider error, not a discount.
        expect(cost(99), closeTo(10, 1e-9));
        expect(cost(4, separate: true), closeTo(64, 1e-9));
      });

      test('fromResponse prices the record by its model id', () {
        TokenPricingConfig.registerModelPricing(
          'vendor/m',
          (_) => const TokenPricingConfig(inputCostPerToken: 1, outputCostPerToken: 1),
        );
        final record = UsageRecord.fromResponse(
          id: 'r', timestamp: DateTime.utc(2026, 12, 21),
          provider: 'openrouter', modelId: 'vendor/m',
          usage: {'prompt_tokens': 10, 'completion_tokens': 5},
        );
        expect(record.totalCost, closeTo(15, 1e-12));
      });
    });

    group('display helpers', () {
      test('priceDisplayWithLocale formats to 4 decimal places', () {
        final record = UsageRecord(
          id: 'test', timestamp: DateTime.now(),
          provider: 'p', modelId: 'm',
          inputTokens: 100, outputTokens: 50, totalCost: 0.01234,
        );
        expect(record.priceDisplayWithLocale('en'), 'USD0.0123');
      });

      test('priceDisplayWithLocale handles zero cost', () {
        final record = UsageRecord(
          id: 'test', timestamp: DateTime.now(),
          provider: 'p', modelId: 'm',
          inputTokens: 0, outputTokens: 0, totalCost: 0,
        );
        expect(record.priceDisplayWithLocale('en'), 'USD0.0000');
      });

      test('tokenDisplay formats input and output', () {
        final record = UsageRecord(
          id: 'test', timestamp: DateTime.now(),
          provider: 'p', modelId: 'm',
          inputTokens: 500, outputTokens: 250, totalCost: 0.01,
        );
        expect(record.tokenDisplay, '(500 in / 250 out)');
      });

      test('formattedTextWithLocale includes date, price, and cost per token', () {
        final record = UsageRecord(
          id: 'test', timestamp: DateTime(2026, 5, 11, 10, 30, 0),
          provider: 'openrouter', modelId: 'm1',
          inputTokens: 1000, outputTokens: 500, totalCost: 0.015,
        );
        final formatted = record.formattedTextWithLocale('en');
        expect(formatted, contains('2026-05-11'));
        expect(formatted, contains('USD0.0150'));
        expect(formatted, contains('cost/tk'));
      });
    });

    test('toString includes formattedText', () {
      final record = UsageRecord(
        id: 'test', timestamp: DateTime(2026, 5, 11),
        provider: 'p', modelId: 'm',
        inputTokens: 100, outputTokens: 50, totalCost: 0.005,
      );
      expect(record.toString(), contains('UsageRecord'));
      expect(record.toString(), contains(record.formattedTextWithLocale('en')));
    });
  });

  group('LLMSettingsModel', () {
    tearDown(TokenPricingConfig.clearModelPricing);

    const testPricing = ModelPrice(
      modelId: 'test-model',
      inputPrice: 1.0,
      outputPrice: 2.0,
      cacheReadPrice: 0.1,
      contextWindow: 4096,
    );

    test('initial state has no pricing and no last cost', () {
      final model = LLMSettingsModel();
      expect(model.lastCost, isNull);
      expect(TokenPricingConfig.pricingFor('test-model', DateTime.utc(2026)),
          isNull);
    });

    test('setModelPricing registers pricing in the single table and updates lastCost',
        () {
      final model = LLMSettingsModel();
      expect(model.lastCost, isNull);
      model.setModelPricing('test-model', testPricing);

      final pricing =
          TokenPricingConfig.pricingFor('test-model', DateTime.utc(2026));
      expect(pricing, isNotNull);
      expect(pricing!.inputCostPerToken, closeTo(1.0 / 1000000, 1e-12));
      expect(pricing.outputCostPerToken, closeTo(2.0 / 1000000, 1e-12));
      expect(pricing.cachedInputCostPerToken, closeTo(0.1 / 1000000, 1e-12));
      expect(model.lastCost, '1.0/2.0');
      expect(model.lastCost, isNot(contains('Instance of')));
    });

    test('setModelPricing notifies listeners', () {
      final model = LLMSettingsModel();
      var notifyCount = 0;
      model.addListener(() => notifyCount++);

      model.setModelPricing('test-model', testPricing);
      expect(notifyCount, 1);
    });

    test('setModelPricing overwrites existing pricing', () {
      final model = LLMSettingsModel();
      const updatedPricing = ModelPrice(
        modelId: 'test-model',
        inputPrice: 2.0,
        outputPrice: 3.0,
        cacheReadPrice: 0.2,
        contextWindow: 8192,
      );
      model.setModelPricing('test-model', testPricing);
      model.setModelPricing('test-model', updatedPricing);

      final pricing =
          TokenPricingConfig.pricingFor('test-model', DateTime.utc(2026));
      expect(pricing!.inputCostPerToken, closeTo(2.0 / 1000000, 1e-12));
      expect(model.lastCost, '2.0/3.0');
    });
  });
}
