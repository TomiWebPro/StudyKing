import 'package:meta/meta.dart' show visibleForTesting;

class TokenPricingConfig {
  static const jevModel = 'jev-1.16.0';

  // Standard endpoint rates from https://docs.typesafe.ai/models.
  static TokenPricingConfig jevPricing(DateTime timestamp) {
    final introductory = timestamp.isBefore(DateTime.utc(2027));
    return TokenPricingConfig(
      inputCostPerToken: (introductory ? 0.021 : 0.042) / 1000000,
      outputCostPerToken: 0,
      cachedInputCostPerToken: 0,
    );
  }

  /// Model→pricing lookup. The usage meter prices a record by its model id
  /// through this table instead of branching on any classifier's model id,
  /// so a new model is one entry here and no change in `LlmUsageMeter`.
  static final Map<String, TokenPricingConfig Function(DateTime)>
      _modelPricing = {jevModel: jevPricing};

  /// Pricing for [modelId] at [timestamp], or null when the model has no
  /// entry here (callers fall back to their own default pricing).
  static TokenPricingConfig? pricingFor(String modelId, DateTime timestamp) =>
      _modelPricing[modelId]?.call(timestamp);

  /// Cost of one call on [modelId] at [timestamp].
  ///
  /// [cachedInputTokens] is the subset of [inputTokens] the provider served
  /// from its prompt cache (OpenAI-style usage reporting): it is billed at the
  /// cached-input rate and the rest at the input rate, never twice. Falls back
  /// to [fallback] when [modelId] has no registered price. Every cost path
  /// goes through this one resolver so the pricing owner stays singular (#1674).
  static double costForModel(
    String modelId,
    DateTime timestamp, {
    required int inputTokens,
    required int outputTokens,
    int cachedInputTokens = 0,
    TokenPricingConfig fallback = const TokenPricingConfig(),
  }) {
    final pricing = pricingFor(modelId, timestamp) ?? fallback;
    final cached = cachedInputTokens.clamp(0, inputTokens);
    return pricing.calculateTotalCost(
      inputTokens - cached,
      outputTokens,
      cached,
    );
  }

  /// Registers (or overwrites) the pricing of [modelId] in the single table
  /// read by [pricingFor]. Called when a model catalog or settings entry
  /// teaches the app a model's price.
  static void registerModelPricing(
    String modelId,
    TokenPricingConfig Function(DateTime) pricing,
  ) {
    _modelPricing[modelId] = pricing;
  }

  /// Clears every registered model price, restoring the built-in entries
  /// (tests only).
  @visibleForTesting
  static void clearModelPricing() {
    _modelPricing
      ..clear()
      ..[jevModel] = jevPricing;
  }

  final double cachedInputCostPerToken;
  final double inputCostPerToken;
  final double outputCostPerToken;

  const TokenPricingConfig({
    this.cachedInputCostPerToken = 0.000005,
    this.inputCostPerToken = 0.000006,
    this.outputCostPerToken = 0.0000024,
  });

  /// Builds a per-token config from prices quoted per million tokens, the
  /// unit providers and `ModelPrice` use.
  factory TokenPricingConfig.fromPerMillionTokens({
    required double inputPrice,
    required double outputPrice,
    double cachedInputPrice = 0,
  }) {
    return TokenPricingConfig(
      cachedInputCostPerToken: cachedInputPrice / 1000000,
      inputCostPerToken: inputPrice / 1000000,
      outputCostPerToken: outputPrice / 1000000,
    );
  }

  /// Pricing for inference that costs the student nothing (local providers).
  static const TokenPricingConfig free = TokenPricingConfig(
    cachedInputCostPerToken: 0,
    inputCostPerToken: 0,
    outputCostPerToken: 0,
  );

  double calculateTotalCost(
    int inputTokens,
    int outputTokens,
    int cachedTokens,
  ) {
    final cachedInputCost = cachedTokens * cachedInputCostPerToken;
    final inputCost = inputTokens * inputCostPerToken;
    final outputCost = outputTokens * outputCostPerToken;
    return cachedInputCost + inputCost + outputCost;
  }
}
