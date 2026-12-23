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

    test('fromPerMillionTokens converts per-million prices to per-token', () {
      final config = TokenPricingConfig.fromPerMillionTokens(
        inputPrice: 6,
        outputPrice: 2.4,
        cachedInputPrice: 5,
      );
      expect(config.inputCostPerToken, closeTo(0.000006, 1e-15));
      expect(config.outputCostPerToken, closeTo(0.0000024, 1e-15));
      expect(config.cachedInputCostPerToken, closeTo(0.000005, 1e-15));
    });

    test('free bills nothing', () {
      expect(TokenPricingConfig.free.calculateTotalCost(1000000, 500000, 100), 0);
    });
  });

  group('TokenPricingResolver', () {
    late TokenPricingResolver resolver;

    setUp(() {
      resolver = TokenPricingResolver.instance;
      resolver.reset();
    });

    tearDown(() => resolver.reset());

    test('a local provider is free for any model', () {
      expect(
        resolver.calculateCost('llama3', 1000000, 500000, provider: 'Ollama'),
        0,
      );
      expect(resolver.resolve('llama3', provider: 'OLLAMA').inputCostPerToken, 0);
    });

    test('a model registered as local is free without a provider id', () {
      resolver.registerLocalModel('llama3.2');
      expect(resolver.calculateCost('llama3.2', 1000000, 1000000), 0);
    });

    test('a registered model price wins over the fallback', () {
      resolver.registerModel(
        'm',
        const TokenPricingConfig(
          inputCostPerToken: 0.000001,
          outputCostPerToken: 0.000002,
          cachedInputCostPerToken: 0,
        ),
      );
      expect(
        resolver.calculateCost('m', 1000, 500),
        closeTo(0.001 + 0.001, 1e-12),
      );
    });

    test('an unknown model uses the fallback config', () {
      expect(
        resolver.calculateCost('never-heard-of-it', 1000, 500),
        closeTo((1000 * 0.000006) + (500 * 0.0000024), 1e-12),
      );
    });

    test('cached prompt tokens are charged once at the cache rate', () {
      resolver.registerModel(
        'm',
        const TokenPricingConfig(
          inputCostPerToken: 0.00001,
          cachedInputCostPerToken: 0.000001,
          outputCostPerToken: 0.00002,
        ),
      );
      // 400 of the 1000 prompt tokens were cached: they are billed at the
      // cache rate, the other 600 at the full input rate, never both (#2695).
      final cost = resolver.calculateCost('m', 1000, 100, cachedInputTokens: 400);
      expect(
        cost,
        closeTo(600 * 0.00001 + 400 * 0.000001 + 100 * 0.00002, 1e-12),
      );
    });

    test('cached tokens above the prompt count are clamped', () {
      resolver.registerModel(
        'm',
        const TokenPricingConfig(
          inputCostPerToken: 0.00001,
          cachedInputCostPerToken: 0.000001,
          outputCostPerToken: 0,
        ),
      );
      expect(
        resolver.calculateCost('m', 100, 0, cachedInputTokens: 500),
        closeTo(100 * 0.000001, 1e-12),
      );
    });

    test('a registered model overrides an earlier local registration', () {
      resolver.registerLocalModel('m');
      resolver.registerModel(
        'm',
        const TokenPricingConfig(
          inputCostPerToken: 0.001,
          outputCostPerToken: 0,
          cachedInputCostPerToken: 0,
        ),
      );
      expect(resolver.calculateCost('m', 1000, 0), closeTo(1, 1e-12));
    });

    test('an explicit provider decides over a locally listed model', () {
      resolver.registerModel(
        'llama3.3',
        const TokenPricingConfig(
          inputCostPerToken: 0.000001,
          outputCostPerToken: 0.000002,
          cachedInputCostPerToken: 0,
        ),
      );
      resolver.registerLocalModel('llama3.3');

      // A hosted provider that shares the id still bills its rate...
      expect(
        resolver.calculateCost('llama3.3', 1000000, 0, provider: 'openrouter'),
        closeTo(1, 1e-12),
      );
      // ...while Ollama and an unspecified provider are local and free.
      expect(
        resolver.calculateCost('llama3.3', 1000000, 0, provider: 'ollama'),
        0,
      );
      expect(resolver.calculateCost('llama3.3', 1000000, 0), 0);
    });

    test('a non-finite or negative price is not registered', () {
      resolver.registerModel(
        'bad',
        const TokenPricingConfig(inputCostPerToken: -1),
      );
      expect(
        resolver.resolve('bad').inputCostPerToken,
        const TokenPricingConfig().inputCostPerToken,
      );

      resolver.registerModel(
        'nan',
        const TokenPricingConfig(outputCostPerToken: double.nan),
      );
      expect(
        resolver.resolve('nan').outputCostPerToken,
        const TokenPricingConfig().outputCostPerToken,
      );
    });

    test('reset restores the default fallback', () {
      resolver.registerModel('m', TokenPricingConfig.free);
      resolver.fallback = const TokenPricingConfig(inputCostPerToken: 1);
      resolver.reset();
      expect(resolver.calculateCost('m', 1, 0), closeTo(0.000006, 1e-15));
    });
  });
}
