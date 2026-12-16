class TokenPricingConfig {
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

  double calculateTotalCost(int inputTokens, int outputTokens, int cachedTokens) {
    final cachedInputCost = cachedTokens * cachedInputCostPerToken;
    final inputCost = inputTokens * inputCostPerToken;
    final outputCost = outputTokens * outputCostPerToken;
    return cachedInputCost + inputCost + outputCost;
  }
}
