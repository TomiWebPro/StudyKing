import 'package:flutter/foundation.dart';

/// Canonical parser for provider token-usage payloads.
///
/// Every provider speaks the same OpenAI-compatible usage block, but cached
/// prompt tokens are nested under `prompt_tokens_details` (OpenAI,
/// OpenRouter) instead of the top level. Parsing that shape in one place keeps
/// billing and metering from diverging into several parsers that disagree.
///
/// `prompt_tokens` ALWAYS includes the cached tokens, so a cost calculation
/// must split them: `(input - cached) * inputRate + cached * cachedRate +
/// output * outputRate`. Billing cached tokens on top of the full prompt total
/// charges them twice.
@immutable
class TokenUsage {
  /// Prompt tokens as reported by the provider (includes [cachedTokens]).
  final int inputTokens;

  /// Completion tokens as reported by the provider.
  final int outputTokens;

  /// Prompt tokens served from the provider's prompt cache.
  final int cachedTokens;

  const TokenUsage({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cachedTokens = 0,
  });

  static const TokenUsage zero = TokenUsage();

  /// Parses an OpenAI-compatible `usage` map.
  ///
  /// Cached tokens are read from `prompt_tokens_details.cached_tokens` (the
  /// only shape providers actually emit) with a flat `cached_tokens` fallback
  /// for older payloads. [promptTokensDetails] wins when the caller already
  /// extracted the details block. Ollama's `prompt_eval_count`/`eval_count`
  /// keys and the optional fallbacks cover streams that report no usage at
  /// all (estimates).
  factory TokenUsage.fromUsage(
    Map<String, dynamic>? usage, {
    Map<String, dynamic>? promptTokensDetails,
    int? fallbackInputTokens,
    int? fallbackOutputTokens,
  }) {
    final inputTokens = _asInt(usage?['prompt_tokens']) ??
        _asInt(usage?['prompt_eval_count']) ??
        fallbackInputTokens ??
        0;
    final outputTokens = _asInt(usage?['completion_tokens']) ??
        _asInt(usage?['eval_count']) ??
        fallbackOutputTokens ??
        0;
    final details =
        promptTokensDetails ?? _asMap(usage?['prompt_tokens_details']);
    final cachedTokens = _asInt(details?['cached_tokens']) ??
        _asInt(usage?['cached_tokens']) ??
        0;

    return TokenUsage(
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      // A provider reporting more cached tokens than prompt tokens would
      // otherwise produce a negative billable remainder.
      cachedTokens: cachedTokens.clamp(0, inputTokens),
    );
  }

  /// Tokens billed at the full input rate.
  int get uncachedInputTokens => inputTokens - cachedTokens;

  /// Total tokens reported for this request.
  int get totalTokens => inputTokens + outputTokens;

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static Map<String, dynamic>? _asMap(Object? value) {
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  @override
  String toString() =>
      'TokenUsage($inputTokens in, $outputTokens out, $cachedTokens cached)';
}
