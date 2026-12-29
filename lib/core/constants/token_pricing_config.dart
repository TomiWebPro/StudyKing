import 'package:meta/meta.dart' show visibleForTesting;
import 'package:studyking/core/utils/string_extensions.dart';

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
  /// entry here (callers fall back to their own default pricing) or the
  /// registered entry is a sentinel (negative/non-finite, #2422/#2424): a
  /// poisoned rate must never reach the permanent usage aggregates.
  static TokenPricingConfig? pricingFor(String modelId, DateTime timestamp) {
    final pricing = _modelPricing[modelId]?.call(timestamp);
    if (pricing == null || !pricing.isFiniteAndNonNegative) return null;
    return pricing;
  }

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
    String? provider,
    TokenPricingConfig? fallback,
  }) {
    final pricing = resolvePricing(
      modelId,
      provider: provider,
      timestamp: timestamp,
      fallback: fallback,
    );
    final cached = cachedInputTokens.clamp(0, inputTokens);
    return pricing.calculateTotalCost(
      inputTokens - cached,
      outputTokens,
      cached,
    );
  }

  /// Registers (or overwrites) the pricing of [modelId] in the single table
  /// read by [pricingFor]. Called when a model catalog or settings entry
  /// teaches the app a model's price. A sentinel sampled now (negative or
  /// non-finite, e.g. a provider's `-1` dynamic-routing quote) is ignored
  /// so the model keeps its previous or fallback pricing (#2424).
  static void registerModelPricing(
    String modelId,
    TokenPricingConfig Function(DateTime) pricing,
  ) {
    if (modelId.isEmpty) return;
    if (!pricing(DateTime.now()).isFiniteAndNonNegative) return;
    _modelPricing[modelId] = pricing;
    _localModels.remove(modelId);
  }

  /// Provider ids whose inference runs locally. Compared normalized
  /// ([String.normalized]) so `Ollama`, `ollama ` and `OLLAMA` all match.
  static const Set<String> localProviders = {'ollama'};

  static final Set<String> _localModels = {};

  /// Marks [modelId] as locally hosted, so it never bills the student when
  /// the provider id is not available at record time (#2424). Kept separate
  /// from registered prices: an explicit non-local provider still bills a
  /// hosted model that shares the id.
  static void registerLocalModel(String modelId) {
    if (modelId.isEmpty) return;
    _localModels.add(modelId);
  }

  /// Whether the call runs on local hardware. An explicit [provider]
  /// decides on its own; only without one does a locally listed model count.
  static bool isLocal(String modelId, {String? provider}) {
    final normalizedProvider = provider?.normalized;
    if (normalizedProvider != null && normalizedProvider.isNotEmpty) {
      return localProviders.contains(normalizedProvider);
    }
    return _localModels.contains(modelId);
  }

  /// Per-token price for [modelId]: local calls are free, then the
  /// registered per-model price, then [fallback] or the default config.
  static TokenPricingConfig resolvePricing(
    String modelId, {
    String? provider,
    DateTime? timestamp,
    TokenPricingConfig? fallback,
  }) {
    if (isLocal(modelId, provider: provider)) return free;
    return pricingFor(modelId, timestamp ?? DateTime.now()) ??
        fallback ??
        const TokenPricingConfig();
  }

  /// Clears every registered model price, restoring the built-in entries
  /// (tests only).
  @visibleForTesting
  static void clearModelPricing() {
    _modelPricing
      ..clear()
      ..[jevModel] = jevPricing;
    _localModels.clear();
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

  /// Whether every rate is a real, non-negative amount (rejects provider
  /// sentinels such as `-1`/`NaN`, #2424).
  bool get isFiniteAndNonNegative =>
      inputCostPerToken.isFinite &&
      inputCostPerToken >= 0 &&
      outputCostPerToken.isFinite &&
      outputCostPerToken >= 0 &&
      cachedInputCostPerToken.isFinite &&
      cachedInputCostPerToken >= 0;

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
