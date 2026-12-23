import 'package:flutter/foundation.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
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

    final totalCost = TokenPricingConfig.costForModel(
      modelId,
      timestamp,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      cachedInputTokens: cachedTokens,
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

  String priceDisplayWithLocale(String localeName) => formatCurrency(totalCost, localeName, minFractionDigits: 4, maxFractionDigits: 4);

  String get tokenDisplay => '($inputTokens in / $outputTokens out)';

  /// Cost per token, guarded against zero-token records (0/0 would be NaN).
  double get costPerToken => totalTokens == 0 ? 0.0 : totalCost / totalTokens;

  String formattedTextWithLocale(String localeName) => '${timestamp.toIso8601String().split('T')[0]}: ${priceDisplayWithLocale(localeName)}, cost/tk: ${formatDecimal(costPerToken, localeName, minFractionDigits: 10, maxFractionDigits: 10)}';

  String formattedTextWithL10n(AppLocalizations l10n) => l10n.usageRecordFormat(
    timestamp.toIso8601String().split('T')[0],
    priceDisplayWithLocale(l10n.localeName),
    formatDecimal(costPerToken, l10n.localeName, minFractionDigits: 10, maxFractionDigits: 10),
  );

  @override
  String toString() => 'UsageRecord(\$: ${formattedTextWithLocale('en')})';
}

/// In-memory LLM usage and pricing settings.
///
/// API keys are deliberately not stored here: secrets live in
/// `SecureApiKeyService` and are never serialized by settings models.
class LLMSettingsModel extends ChangeNotifier {
  final List<UsageRecord> _usageHistory = [];

  List<UsageRecord> get usageHistory => List.unmodifiable(_usageHistory);

  void addUsageRecord(UsageRecord record) {
    _usageHistory.insert(0, record);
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
      formatCurrency(totalCost, localeName, minFractionDigits: 2, maxFractionDigits: 2),
      totalTokens.toString(),
      formatCurrency(avgCostPer1000Tokens, localeName, minFractionDigits: 2, maxFractionDigits: 2),
    );
  }
}
