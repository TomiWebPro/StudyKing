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
/// `ARGUMENTS` payloads (tolerating whitespace around the colon). The
/// closing quote is optional so a truncated fragment (e.g. the window a
/// `FormatException` shows around its error offset) is still redacted.
String redactApiKeyValues(String input) {
  return input
      .replaceAll(
        RegExp(r'"apiKey"\s*:\s*"[^"]*"?'),
        '"apiKey":"$redactedApiKeyValue"',
      )
      .replaceAll(
        RegExp(r"'apiKey'\s*:\s*'[^']*'?"),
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
