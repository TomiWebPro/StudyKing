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

  /// Builds a per-token config from prices quoted per million tokens, the
  /// unit providers and [ModelPrice] use.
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

  /// Whether every rate is a real, non-negative amount.
  ///
  /// Provider listings may quote sentinels (`-1` for dynamic pricing) or
  /// `NaN`; a cost computed from them would permanently corrupt the usage
  /// aggregates, so such prices are rejected at registration.
  bool get isFiniteAndNonNegative =>
      inputCostPerToken.isFinite &&
      inputCostPerToken >= 0 &&
      outputCostPerToken.isFinite &&
      outputCostPerToken >= 0 &&
      cachedInputCostPerToken.isFinite &&
      cachedInputCostPerToken >= 0;

  double calculateTotalCost(int inputTokens, int outputTokens, int cachedTokens) {
    final cachedInputCost = cachedTokens * cachedInputCostPerToken;
    final inputCost = inputTokens * inputCostPerToken;
    final outputCost = outputTokens * outputCostPerToken;
    return cachedInputCost + inputCost + outputCost;
  }
}

/// Single source of truth for what an LLM call costs (issue #2424).
///
/// Both usage record types ([UsageRecord] in the settings model and
/// `LlmUsageRecord` in the usage meter) resolve their cost through this
/// resolver instead of each reading a flat global rate. Precedence:
///
/// 1. local provider/model → free (running on the student's own hardware),
/// 2. a per-model price registered from the provider listing or the settings
///    store,
/// 3. [fallback] (the legacy global [TokenPricingConfig]).
///
/// The resolved cost is stored on the record at creation time, so a later
/// price change never rewrites history.
class TokenPricingResolver {
  TokenPricingResolver._();

  static final TokenPricingResolver instance = TokenPricingResolver._();

  /// Provider ids whose inference runs locally. Compared normalized
  /// ([String.normalized]) so `Ollama`, `ollama ` and `OLLAMA` all match.
  static const Set<String> localProviders = {'ollama'};

  /// Rate used when a model has no registered price.
  TokenPricingConfig fallback = const TokenPricingConfig();

  final Map<String, TokenPricingConfig> _modelPrices = {};
  final Set<String> _localModels = {};

  /// Registers the price of [modelId], replacing any previous value.
  ///
  /// A non-finite or negative price (a provider sentinel such as `-1`) is
  /// ignored so the model keeps its previous or fallback pricing instead of
  /// poisoning the permanent usage aggregates.
  void registerModel(String modelId, TokenPricingConfig pricing) {
    if (modelId.isEmpty) return;
    if (!pricing.isFiniteAndNonNegative) return;
    _modelPrices[modelId] = pricing;
    _localModels.remove(modelId);
  }

  /// Marks [modelId] as locally hosted, so it never bills the student when
  /// the provider id is not available at record time.
  ///
  /// Kept separate from the registered prices: an explicit non-local
  /// [isLocal] provider still bills a hosted model that shares the id.
  void registerLocalModel(String modelId) {
    if (modelId.isEmpty) return;
    _localModels.add(modelId);
  }

  /// Whether the call runs on local hardware.
  ///
  /// An explicit [provider] decides on its own: a known local provider is
  /// free, and any other named provider is billed even when a local model
  /// shares the id. Only without a provider id does a locally listed model
  /// count as local.
  bool isLocal(String modelId, {String? provider}) {
    final normalizedProvider = provider?.normalized;
    if (normalizedProvider != null && normalizedProvider.isNotEmpty) {
      return localProviders.contains(normalizedProvider);
    }
    return _localModels.contains(modelId);
  }

  /// Per-token price for [modelId], preferring local (free) and registered
  /// per-model prices over an explicit [fallback] or the global [fallback].
  TokenPricingConfig resolve(
    String modelId, {
    String? provider,
    TokenPricingConfig? fallback,
  }) {
    if (isLocal(modelId, provider: provider)) return TokenPricingConfig.free;
    return _modelPrices[modelId] ?? fallback ?? this.fallback;
  }

  /// Cost of a call with [inputTokens] prompt tokens (of which
  /// [cachedInputTokens] were served from the prompt cache), [outputTokens]
  /// completion tokens.
  ///
  /// Cached tokens are a subset of the prompt tokens (OpenAI-style usage
  /// reporting), so they are charged once at the cache-read rate and the
  /// remaining prompt tokens at the full input rate (#2695).
  double calculateCost(
    String modelId,
    int inputTokens,
    int outputTokens, {
    int cachedInputTokens = 0,
    String? provider,
  }) {
    final pricing = resolve(modelId, provider: provider);
    final cached = cachedInputTokens.clamp(0, inputTokens);
    final uncachedInput = inputTokens - cached;
    return uncachedInput * pricing.inputCostPerToken +
        cached * pricing.cachedInputCostPerToken +
        outputTokens * pricing.outputCostPerToken;
  }

  /// Drops every registered price and restores [fallback]. Tests only: the
  /// resolver is process-wide state shared with the Hive-backed stores.
  void reset() {
    _modelPrices.clear();
    _localModels.clear();
    fallback = const TokenPricingConfig();
  }
}
