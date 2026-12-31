import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/token_usage.dart';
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
    final inputTokens = tokenCount(usage?['prompt_tokens']) ?? 0;
    final outputTokens = tokenCount(usage?['completion_tokens']) ?? 0;
    final cachedTokens = math.min(
      cachedPromptTokens(usage, details: promptTokensDetails),
      inputTokens,
    );

    final totalCost = UsageRecord.calculateTotalCost(
      inputTokens,
      outputTokens,
      cachedTokens,
      modelId: modelId,
      provider: provider,
      timestamp: timestamp,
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

  /// Estimated cost of a response, priced by [modelId] through the single
  /// [TokenPricingConfig] table the usage meter reads, falling back to its
  /// documented default for unknown models (#393).
  static double calculateTotalCost(
    int inputTokens,
    int outputTokens,
    int cachedTokensCost, {
    String modelId = '',
    String? provider,
    DateTime? timestamp,
  }) {
    // Cached tokens are a subset of the input tokens: bill them at the
    // cached rate and the rest at the input rate, never twice (#1674).
    final cost = TokenPricingConfig.costForModel(
      modelId,
      timestamp ?? DateTime.now(),
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      cachedInputTokens: cachedTokensCost,
      provider: provider,
    );
    // Sentinel/NaN guard, same as the usage meter (#2424).
    return cost.isFinite && cost >= 0 ? cost : 0.0;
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
      '${timestamp.toIso8601String().split('T')[0]}: ${priceDisplayWithLocale(localeName)}, cost/tk: ${formatDecimal(costPerToken, localeName, minFractionDigits: 10, maxFractionDigits: 10)}';

  String formattedTextWithL10n(AppLocalizations l10n) => l10n.usageRecordFormat(
    timestamp.toIso8601String().split('T')[0],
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

/// In-memory LLM pricing settings.
///
/// API keys are deliberately not stored here: secrets live in
/// `SecureApiKeyService` and are never serialized by settings models.
///
/// Pricing is not kept here either: [setModelPricing] registers learned
/// prices in `TokenPricingConfig`, the single table the usage meter, the
/// task portal and the preparation caps read (architect
/// `usage-ledger-single-owner`, #1674).
class LLMSettingsModel extends ChangeNotifier {
  String? _lastCost;

  String? get lastCost => _lastCost;

  void setModelPricing(String modelId, ModelPrice pricing) {
    // registerModelPricing ignores sentinel (negative/non-finite) prices,
    // so a poisoned settings entry keeps fallback pricing instead (#2424).
    TokenPricingConfig.registerModelPricing(
      modelId,
      (_) => TokenPricingConfig.fromPerMillionTokens(
        inputPrice: pricing.inputPrice,
        outputPrice: pricing.outputPrice,
        cachedInputPrice: pricing.cacheReadPrice,
      ),
    );
    _lastCost = '${pricing.inputPrice}/${pricing.outputPrice}';
    notifyListeners();
  }
}
