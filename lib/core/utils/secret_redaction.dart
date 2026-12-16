/// Redaction helpers that keep API keys out of LLM-visible and persisted text.
///
/// The `switch_provider` tool no longer accepts a key through chat (#2500):
/// keys come only from secure stored settings. This redaction remains as
/// defense in depth — any key material that nevertheless appears in tool
/// arguments/results or pasted chat text must never be echoed back to the
/// model in a tool-result message nor written to conversation memory: both
/// would disclose it to the previous provider and persist it outside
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

/// Scrubs key-shaped tokens from free-form [input] (e.g. a student chat
/// message) so a pasted API key never enters an LLM prompt or conversation
/// memory (#2500). Covers PEM private-key blocks, JSON `apiKey` fragments,
/// labelled values (`apiKey: ...`, `Authorization: Bearer ...`), and
/// well-known provider key prefixes (`sk-...`, `AIza...`, ...).
///
/// This is secret redaction only: it removes credential-shaped text and
/// never interprets what the user means.
String redactKeyShapedText(String input) {
  var result = input.replaceAllMapped(
    RegExp(
      r'-----BEGIN [^-]*PRIVATE KEY-----[\s\S]*?-----END [^-]*PRIVATE KEY-----',
    ),
    (_) => redactedApiKeyValue,
  );
  result = redactApiKeyValues(result);
  result = result.replaceAllMapped(
    RegExp(
      r'\b(authorization\s*:\s*bearer|bearer|api[_\- ]?key\s*[:=])\s*\S{8,}',
      caseSensitive: false,
    ),
    (m) => '${m[1]} $redactedApiKeyValue',
  );
  result = result.replaceAll(
    RegExp(
      r'\b(?:sk-[A-Za-z0-9_-]{8,}|AIza[A-Za-z0-9_-]{10,}|ghp_[A-Za-z0-9]{10,}|github_pat_[A-Za-z0-9_]{10,}|AKIA[0-9A-Z]{12,}|xox[baprs]-[A-Za-z0-9-]{10,})',
    ),
    redactedApiKeyValue,
  );
  return result;
}
