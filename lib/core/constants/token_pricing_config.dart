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

  final double cachedInputCostPerToken;
  final double inputCostPerToken;
  final double outputCostPerToken;

  const TokenPricingConfig({
    this.cachedInputCostPerToken = 0.000005,
    this.inputCostPerToken = 0.000006,
    this.outputCostPerToken = 0.0000024,
  });

  double calculateTotalCost(int inputTokens, int outputTokens, int cachedTokens) {
    final cachedInputCost = cachedTokens * cachedInputCostPerToken;
    final inputCost = inputTokens * inputCostPerToken;
    final outputCost = outputTokens * outputCostPerToken;
    return cachedInputCost + inputCost + outputCost;
  }
}

/// Per-model cost resolution for LLM usage metering.
///
/// Models do not cost the same: a cheap model and a flagship model must
/// produce different costs for equal token counts, otherwise cost tiers and
/// prep budgets are meaningless. Rates are registered per model id
/// ([registerRate], wired from `LLMSettingsModel.setModelPricing`); models
/// without a registered rate fall back to [defaultPricing], which matches
/// [TokenPricingConfig] defaults ($6.00 per 1M input tokens, $2.40 per 1M
/// output tokens, cached tokens unbilled).
class ModelCostResolver {
  ModelCostResolver._();

  /// Fallback rates for models without a registered per-model price.
  static TokenPricingConfig defaultPricing = const TokenPricingConfig();

  static final Map<String, _ModelRate> _rates = {};

  /// Registers the per-million-token prices for [modelId]. Overwrites any
  /// previous registration for the same model.
  static void registerRate(
    String modelId, {
    required double inputPerMillion,
    required double outputPerMillion,
  }) {
    _rates[modelId] = _ModelRate(inputPerMillion, outputPerMillion);
  }

  /// Whether a per-model rate is registered for [modelId].
  @visibleForTesting
  static bool hasRate(String modelId) => _rates.containsKey(modelId);

  /// Clears all registered per-model rates (tests only).
  @visibleForTesting
  static void clearRates() => _rates.clear();

  /// Cost for [inputTokens]/[outputTokens] on [modelId]: the registered
  /// per-model rate when present, otherwise the documented [defaultPricing].
  static double costFor(String modelId, int inputTokens, int outputTokens) {
    final rate = _rates[modelId];
    if (rate == null) {
      return defaultPricing.calculateTotalCost(inputTokens, outputTokens, 0);
    }
    return (inputTokens * rate.inputPerMillion + outputTokens * rate.outputPerMillion) / 1000000;
  }
}

class _ModelRate {
  final double inputPerMillion;
  final double outputPerMillion;

  const _ModelRate(this.inputPerMillion, this.outputPerMillion);
}
