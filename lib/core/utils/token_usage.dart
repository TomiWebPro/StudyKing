/// A provider-reported token count, or null when it is not a usable one: some
/// send decimals, and a negative count would raise the remaining preparation
/// budget (#3865).
int? tokenCount(Object? raw) =>
    raw is num && raw.isFinite && raw >= 0 ? raw.toInt() : null;

/// Cached prompt tokens of a provider [usage] block. They are a subset of the
/// prompt tokens, billed at the cached-input rate (#1674).
///
/// OpenAI and OpenRouter report them under `prompt_tokens_details` (#2695); a
/// few compatible servers put them beside the totals. [details] is for callers
/// that have already taken the details out of the block.
int cachedPromptTokens(Map<String, dynamic>? usage, {Object? details}) {
  final block = details ?? usage?['prompt_tokens_details'];
  return (block is Map ? tokenCount(block['cached_tokens']) : null) ??
      tokenCount(usage?['cached_tokens']) ??
      0;
}
