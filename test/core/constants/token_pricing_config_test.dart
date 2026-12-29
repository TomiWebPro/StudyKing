import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';

void main() {
  group('TokenPricingConfig', () {
    late TokenPricingConfig config;

    setUp(() {
      config = const TokenPricingConfig();
    });

    test('has default per-token values', () {
      expect(config.cachedInputCostPerToken, equals(0.000005));
      expect(config.inputCostPerToken, equals(0.000006));
      expect(config.outputCostPerToken, equals(0.0000024));
    });

    test('calculateTotalCost with zero tokens returns zero', () {
      final cost = config.calculateTotalCost(0, 0, 0);
      expect(cost, equals(0.0));
    });

    test('calculateTotalCost with only input tokens', () {
      final cost = config.calculateTotalCost(1000, 0, 0);
      expect(cost, closeTo(1000 * 0.000006, 1e-12));
    });

    test('calculateTotalCost with only output tokens', () {
      final cost = config.calculateTotalCost(0, 500, 0);
      expect(cost, closeTo(500 * 0.0000024, 1e-12));
    });

    test('calculateTotalCost with only cached tokens', () {
      final cost = config.calculateTotalCost(0, 0, 2000);
      expect(cost, closeTo(2000 * 0.000005, 1e-12));
    });

    test('calculateTotalCost with all token types', () {
      final cost = config.calculateTotalCost(1000, 500, 200);
      final expected =
          (1000 * 0.000006) + (500 * 0.0000024) + (200 * 0.000005);
      expect(cost, closeTo(expected, 1e-12));
    });

    test('calculateTotalCost yields dollar-scale cost for millions of tokens',
        () {
      // 1M input ($6.00) + 0.5M output ($1.20) + 0.2M cached ($1.00).
      final cost = config.calculateTotalCost(1000000, 500000, 200000);
      expect(cost, closeTo(8.20, 1e-9));
    });

    test('calculateTotalCost yields cents-scale cost for realistic token counts',
        () {
      // 2,000 input + 500 output tokens ≈ $0.0132, never ~$0.0000.
      final cost = config.calculateTotalCost(2000, 500, 0);
      expect(cost, closeTo(0.0132, 1e-12));
    });

    test('custom config overrides defaults', () {
      const custom = TokenPricingConfig(
        inputCostPerToken: 0.00001,
        outputCostPerToken: 0.00003,
      );
      final cost = custom.calculateTotalCost(100, 100, 0);
      final expected = (100 * 0.00001) + (100 * 0.00003);
      expect(cost, closeTo(expected, 1e-12));
    });
  });

  group('model price registration', () {
    tearDown(TokenPricingConfig.clearModelPricing);

    test('built-in model pricing resolves through the single table', () {
      expect(
        TokenPricingConfig.pricingFor(
          TokenPricingConfig.jevModel,
          DateTime.utc(2026),
        ),
        isNotNull,
      );
    });

    test('unknown models have no entry', () {
      expect(TokenPricingConfig.pricingFor('ghost-model', DateTime.utc(2026)),
          isNull);
    });

    test('registered model pricing is returned by pricingFor', () {
      TokenPricingConfig.registerModelPricing(
        'pricey-model',
        (_) => const TokenPricingConfig(
          inputCostPerToken: 0.00003,
          outputCostPerToken: 0.00006,
        ),
      );

      final pricing =
          TokenPricingConfig.pricingFor('pricey-model', DateTime.utc(2026));
      expect(pricing, isNotNull);
      expect(pricing!.calculateTotalCost(1000000, 500000, 0),
          closeTo(60.0, 1e-9));
    });

    test('re-registering a model overwrites the previous pricing', () {
      TokenPricingConfig.registerModelPricing(
        'flip-model',
        (_) => const TokenPricingConfig(inputCostPerToken: 0.001),
      );
      TokenPricingConfig.registerModelPricing(
        'flip-model',
        (_) => const TokenPricingConfig(inputCostPerToken: 0.002),
      );

      expect(
        TokenPricingConfig.pricingFor('flip-model', DateTime.utc(2026))!
            .inputCostPerToken,
        0.002,
      );
    });

    test('sentinel (-1) and NaN registrations are ignored (#2424)', () {
      TokenPricingConfig.registerModelPricing(
        'sentinel-model',
        (_) => const TokenPricingConfig(inputCostPerToken: -1),
      );
      TokenPricingConfig.registerModelPricing(
        'nan-model',
        (_) => const TokenPricingConfig(inputCostPerToken: double.nan),
      );
      expect(
        TokenPricingConfig.pricingFor('sentinel-model', DateTime.utc(2026)),
        isNull,
      );
      expect(TokenPricingConfig.pricingFor('nan-model', DateTime.utc(2026)),
          isNull);
    });

    test('local provider is free; explicit hosted provider bills (#2424)', () {
      TokenPricingConfig.registerLocalModel('llama3.2');
      expect(TokenPricingConfig.isLocal('llama3.2'), isTrue);
      expect(
        TokenPricingConfig.isLocal('llama3.2', provider: ' Ollama '),
        isTrue,
      );
      expect(
        TokenPricingConfig.isLocal('llama3.2', provider: 'openRouter'),
        isFalse,
      );
      expect(
        TokenPricingConfig.resolvePricing('llama3.2', provider: 'ollama'),
        TokenPricingConfig.free,
      );
      expect(
        TokenPricingConfig.resolvePricing('llama3.2', provider: 'openRouter')
            .inputCostPerToken,
        greaterThan(0),
      );
    });

    test('clearModelPricing drops registered models but keeps built-ins', () {
      TokenPricingConfig.registerModelPricing(
        'temp-model',
        (_) => const TokenPricingConfig(),
      );
      TokenPricingConfig.clearModelPricing();

      expect(TokenPricingConfig.pricingFor('temp-model', DateTime.utc(2026)),
          isNull);
      expect(
        TokenPricingConfig.pricingFor(
          TokenPricingConfig.jevModel,
          DateTime.utc(2026),
        ),
        isNotNull,
      );
    });
  });
}
