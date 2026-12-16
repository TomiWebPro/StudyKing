class TokenPricingConfig {
  final double cachedInputCostPerToken;
  final double inputCostPerToken;
  final double outputCostPerToken;

  const TokenPricingConfig({
    this.cachedInputCostPerToken = 0.000005,
    this.inputCostPerToken = 0.000006,
    this.outputCostPerToken = 0.0000024,
  });

  /// Cost of one request.
  ///
  /// [inputTokens] is the provider's `prompt_tokens` total, which already
  /// includes [cachedTokens]: only the uncached remainder is billed at
  /// [inputCostPerToken], cached tokens at [cachedInputCostPerToken]. Charging
  /// the full prompt total plus the cached tokens double-bills them.
  double calculateTotalCost(int inputTokens, int outputTokens, int cachedTokens) {
    final cached = cachedTokens.clamp(0, inputTokens);
    final uncachedInputCost = (inputTokens - cached) * inputCostPerToken;
    final cachedInputCost = cached * cachedInputCostPerToken;
    final outputCost = outputTokens * outputCostPerToken;
    return uncachedInputCost + cachedInputCost + outputCost;
  }
}
