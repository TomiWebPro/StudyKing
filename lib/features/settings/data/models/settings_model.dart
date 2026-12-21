import 'package:flutter/foundation.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/settings/data/models/llm_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// A usage record for a single LLM response.
class UsageRecord {
  final String id;
  final DateTime timestamp;
  final String provider;
  final String modelId;
  final int inputTokens;
  final int outputTokens;
  final Map<String, dynamic>? promptTokensDetails;
  final Map<String, dynamic>? completionTokensDetails;
  final double totalCost;
  final double? cachedTokensCost;
  final int promptTokens;
  final int completionTokens;

  UsageRecord({
    required this.id,
    required this.timestamp,
    required this.provider,
    required this.modelId,
    required this.inputTokens,
    required this.outputTokens,
    this.promptTokensDetails,
    this.completionTokensDetails,
    required this.totalCost,
    this.cachedTokensCost,
    this.completionTokens = 0,
    this.promptTokens = 0,
  });

  int get totalTokens => inputTokens + outputTokens;

  factory UsageRecord.fromResponse({
    required String id,
    required DateTime timestamp,
    required String provider,
    required String modelId,
    required Map<String, dynamic>? usage,
    Map<String, dynamic>? promptTokensDetails,
    Map<String, dynamic>? completionTokensDetails,
  }) {
    final inputTokens = usage?['prompt_tokens']?.toInt() ?? 0;
    final outputTokens = usage?['completion_tokens']?.toInt() ?? 0;
    final cachedTokens = usage?['cached_tokens']?.toInt() ?? 0;

    final totalCost = UsageRecord.calculateTotalCostForModel(
      modelId,
      inputTokens,
      outputTokens,
      cachedTokens,
      provider: provider,
      at: timestamp,
    );

    return UsageRecord(
      id: id,
      timestamp: timestamp,
      provider: provider,
      modelId: modelId,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      totalCost: totalCost,
      promptTokensDetails: promptTokensDetails,
      completionTokensDetails: completionTokensDetails,
      promptTokens: inputTokens,
      completionTokens: outputTokens,
    );
  }

  /// Fallback rate for models with no per-model price, delegated to the
  /// single [TokenPricingResolver] so the settings store and the usage meter
  /// can never disagree.
  static TokenPricingConfig get pricingConfig =>
      TokenPricingResolver.instance.fallback;

  static set pricingConfig(TokenPricingConfig value) =>
      TokenPricingResolver.instance.fallback = value;

  static double calculateTotalCost(
    int inputTokens,
    int outputTokens,
    int cachedTokensCost,
  ) {
    return pricingConfig.calculateTotalCost(
      inputTokens,
      outputTokens,
      cachedTokensCost,
    );
  }

  /// Cost of a call resolved per [modelId] (local providers are free,
  /// registered per-model prices win, [pricingConfig] is the fallback).
  static double calculateTotalCostForModel(
    String modelId,
    int inputTokens,
    int outputTokens,
    int cachedTokens, {
    String? provider,
    DateTime? at,
  }) {
    return TokenPricingResolver.instance.calculateCost(
      modelId,
      inputTokens,
      outputTokens,
      cachedInputTokens: cachedTokens,
      provider: provider,
      at: at,
    );
  }

  String priceDisplayWithLocale(String localeName) => formatCurrency(
    totalCost,
    localeName,
    minFractionDigits: 4,
    maxFractionDigits: 4,
  );

  String get tokenDisplay => '($inputTokens in / $outputTokens out)';

  /// Cost per token, guarded against zero-token records (0/0 would be NaN).
  double get costPerToken => totalTokens == 0 ? 0.0 : totalCost / totalTokens;

  String formattedTextWithLocale(String localeName) =>
      '${timestamp.toIso8601String().split(' ')[0]}: ${priceDisplayWithLocale(localeName)}, cost/tk: ${formatDecimal(costPerToken, localeName, minFractionDigits: 10, maxFractionDigits: 10)}';

  String formattedTextWithL10n(AppLocalizations l10n) => l10n.usageRecordFormat(
    timestamp.toIso8601String().split(' ')[0],
    priceDisplayWithLocale(l10n.localeName),
    formatDecimal(
      costPerToken,
      l10n.localeName,
      minFractionDigits: 10,
      maxFractionDigits: 10,
    ),
  );

  @override
  String toString() => 'UsageRecord(\$: ${formattedTextWithLocale('en')})';
}

/// In-memory LLM usage and pricing settings.
///
/// API keys are deliberately not stored here: secrets live in
/// `SecureApiKeyService` and are never serialized by settings models.
class LLMSettingsModel extends ChangeNotifier {
  final Map<String, ModelPrice> _modelPricing = {};
  final List<UsageRecord> _usageHistory = [];
  String? _lastCost;

  Map<String, ModelPrice> get modelPricing => Map.unmodifiable(_modelPricing);
  List<UsageRecord> get usageHistory => List.unmodifiable(_usageHistory);
  String? get lastCost => _lastCost;

  void addUsageRecord(UsageRecord record) {
    _usageHistory.insert(0, record);
    notifyListeners();
  }

  void setModelPricing(String modelId, ModelPrice pricing) {
    _modelPricing[modelId] = pricing;
    // Feed the shared resolver (#2424): the meter and both usage record
    // types price calls per model id, so a price set here must reach them.
    TokenPricingResolver.instance.registerModel(
      modelId,
      TokenPricingConfig.fromPerMillionTokens(
        inputPrice: pricing.inputPrice,
        outputPrice: pricing.outputPrice,
        cachedInputPrice: pricing.cacheReadPrice,
      ),
    );
    _lastCost = '${pricing.inputPrice}/${pricing.outputPrice}';
    notifyListeners();
  }

  int getTotalTokens() {
    return _usageHistory.fold(0, (sum, record) => sum + record.totalTokens);
  }

  double getTotalCost() {
    return _usageHistory.fold(0.0, (sum, record) => sum + record.totalCost);
  }

  double get avgCostPer1000Tokens {
    final totalTokens = getTotalTokens();
    if (totalTokens == 0) return 0.0;
    return (getTotalCost() / totalTokens) * 1000;
  }

  double get projectedMonthlyCost {
    if (_usageHistory.isEmpty) return 0.0;
    return (getTotalCost() / _usageHistory.length * 30);
  }

  String formatUsageSummary(String localeName) {
    final totalTokens = getTotalTokens();
    final totalCost = getTotalCost();

    return 'Usage: ${formatCurrency(totalCost, localeName, minFractionDigits: 2, maxFractionDigits: 2)} over $totalTokens tokens, avg: ${formatCurrency(avgCostPer1000Tokens, localeName, minFractionDigits: 2, maxFractionDigits: 2)} per 1k tokens';
  }

  String formatUsageSummaryWithL10n(AppLocalizations l10n) {
    final totalTokens = getTotalTokens();
    final totalCost = getTotalCost();
    final localeName = l10n.localeName;

    return l10n.usageSummary(
      formatCurrency(
        totalCost,
        localeName,
        minFractionDigits: 2,
        maxFractionDigits: 2,
      ),
      totalTokens.toString(),
      formatCurrency(
        avgCostPer1000Tokens,
        localeName,
        minFractionDigits: 2,
        maxFractionDigits: 2,
      ),
    );
  }
}
