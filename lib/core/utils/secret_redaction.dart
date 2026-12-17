/// Redaction helpers that keep API keys out of LLM-visible and persisted text.
///
/// Agent tool calls for `switch_provider` carry the new provider's raw API key
/// in their arguments. The key must reach the secure credential store via the
/// tool callback, but it must never be echoed back to the model in a
/// tool-result message nor written to conversation memory: both would disclose
/// the new provider's key to the previous provider and persist it outside
/// secure storage.
const String redactedApiKeyValue = '[REDACTED]';

/// Replaces `"apiKey": "<value>"` JSON fragments in [input] with a redacted
/// marker. Covers the exact shapes produced by `jsonEncode` and by raw LLM
/// `ARGUMENTS` payloads (tolerating whitespace around the colon).
String redactApiKeyValues(String input) {
  return input
      .replaceAll(
        RegExp(r'"apiKey"\s*:\s*"[^"]*"'),
        '"apiKey":"$redactedApiKeyValue"',
      )
      .replaceAll(
        RegExp(r"'apiKey'\s*:\s*'[^']*'"),
        "'apiKey':'$redactedApiKeyValue'",
      );
}

/// Replaces any `apiKey` entry in [args] with the redacted marker, in place,
/// so in-memory tool-call records no longer carry key material. Entries under
/// any other key are left untouched.
void redactApiKeyInArgs(Map<String, dynamic> args) {
  if (args.containsKey('apiKey')) {
    args['apiKey'] = redactedApiKeyValue;
  }
}

final RegExp _doubleQuotedApiKeyPattern = RegExp(r'"apiKey"\s*:\s*"([^"]*)"');
final RegExp _singleQuotedApiKeyPattern = RegExp(r"'apiKey'\s*:\s*'([^']*)'");

/// Bare `sk-…` key shapes (OpenAI/OpenRouter/Anthropic style). Short
/// placeholders such as `sk-xxxx` do not match.
final RegExp _secretShapedKeyPattern = RegExp(
  r'\bsk-[A-Za-z0-9][A-Za-z0-9_-]{7,}\b',
);

/// True when [input] carries key material that must never be persisted:
/// an `apiKey` entry with a non-empty, non-redacted value, or a bare
/// `sk-…`-shaped token. Presence flags such as `"apiKeySet":true` and the
/// [redactedApiKeyValue] marker itself are not secret material.
bool containsUnredactedSecretMaterial(String input) {
  if (_secretShapedKeyPattern.hasMatch(input)) return true;
  for (final pattern in [
    _doubleQuotedApiKeyPattern,
    _singleQuotedApiKeyPattern,
  ]) {
    for (final match in pattern.allMatches(input)) {
      final value = match.group(1) ?? '';
      if (value.isNotEmpty && value != redactedApiKeyValue) return true;
    }
  }
  return false;
}

/// True when an LLM [response] may be written to the on-disk response
/// cache. Agent tool-call turns are never cacheable: a `TOOL_CALL:` turn
/// (e.g. `switch_provider`) can carry a raw API key in its arguments, and
/// the agent loop only redacts recorded copies *after* the service has
/// already cached the raw response. Responses containing unredacted secret
/// material are likewise refused, even without a tool-call marker.
bool isSafeToCacheLlmResponse(String response) {
  if (response.contains('TOOL_CALL:')) return false;
  return !containsUnredactedSecretMaterial(response);
}
