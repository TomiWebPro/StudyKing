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

  /// Pricing for inference that costs the student nothing (local providers).
  static const TokenPricingConfig free = TokenPricingConfig(
    cachedInputCostPerToken: 0,
    inputCostPerToken: 0,
    outputCostPerToken: 0,
  );

  double calculateTotalCost(int inputTokens, int outputTokens, int cachedTokens) {
    final cachedInputCost = cachedTokens * cachedInputCostPerToken;
    final inputCost = inputTokens * inputCostPerToken;
    final outputCost = outputTokens * outputCostPerToken;
    return cachedInputCost + inputCost + outputCost;
  }
}
