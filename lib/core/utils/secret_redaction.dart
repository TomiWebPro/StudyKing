import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;

import 'logger.dart';

/// Redaction helpers that keep API keys out of LLM-visible and persisted text.
///
/// The `switch_provider` tool no longer accepts a key through chat (#2500):
/// keys come only from secure stored settings. This redaction remains as
/// defense in depth — any key material that nevertheless appears in tool
/// arguments/results or pasted chat text must never be echoed back to the
/// model in a tool-result message nor written to conversation memory: both
/// would disclose it to the previous provider and persist it outside
/// secure storage.
///
/// Redaction is structured rather than a single value regex (#1182): decoded
/// JSON is walked and keys are matched by name semantics, and non-JSON text
/// falls back to escape-aware patterns for double-quoted, single-quoted and
/// query-string shapes.
const String redactedApiKeyValue = '[REDACTED]';

/// Fully redacts API key material in [input].
///
/// When [input] is valid JSON it is decoded, every entry whose key names an
/// API key (case-insensitively, e.g. `apiKey`, `API_KEY`, `backupApiKey`,
/// nested anywhere) is replaced with [redactedApiKeyValue], and the structure
/// is re-encoded. Otherwise the raw text is scrubbed with escape-aware
/// patterns so escaped quotes cannot leave part of a value behind.
String redactApiKeyValues(String input) => _SecretRedactor.redactText(input);

/// Describes a decode [error] without its source text. A [FormatException]
/// prints the payload that failed to parse, which can carry an API key, and
/// pattern redaction cannot be trusted on a truncated window of it (#1333).
String describeParseError(Object error) => error is FormatException
    ? '${error.message} (offset ${error.offset})'
    : error.runtimeType.toString();

/// Replaces every API key entry in [args] with the redacted marker, in place,
/// so in-memory tool-call records no longer carry key material. Key names are
/// matched case-insensitively and nested maps/lists are scrubbed too. Entries
/// under any other key are left untouched.
void redactApiKeyInArgs(Map<String, dynamic> args) =>
    _SecretRedactor.redactArgs(args);

/// Stable short fingerprint for an identifier (student id, user id, ...).
///
/// Logs stay correlatable ("which export failed?") without disclosing the
/// identifier itself: the fingerprint is the first 8 hex characters of the
/// SHA-256 digest, deterministic across runs and processes but not
/// reversible to the original id (#208).
String redactIdentifier(String identifier) {
  if (identifier.isEmpty) return identifier;
  final digest = sha256.convert(utf8.encode(identifier)).toString();
  return 'id#${digest.substring(0, 8)}';
}

/// Reduces a filesystem [path] to its basename.
///
/// Logs keep the file name for diagnosis while hiding the storage location
/// and directory structure (which aid targeted theft, #208). Both POSIX and
/// Windows separators are handled, and trailing separators are ignored.
String redactPath(String path) {
  if (path.isEmpty) return path;
  final segments = path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty);
  return segments.isEmpty ? path : segments.last;
}

/// Whether [input] carries secret material, decided by exactly the same
/// pattern list [redactSecretMaterial] scrubs: "is this a secret?" and
/// "scrub this secret" can never disagree.
bool isSecretMaterial(String input) => _SecretRedactor.isSecret(input);

/// Scrubs every secret shape in [input] (structured `apiKey` entries and
/// key-shaped tokens such as PEM blocks, bearer/labelled values and known
/// provider prefixes) using the one shared pattern list.
String redactSecretMaterial(String input) =>
    _SecretRedactor.redactSecret(input);

/// True when [input] carries key material that must never be persisted:
/// exactly what the shared pattern list would scrub. Values already
/// replaced by [redactedApiKeyValue] and presence flags such as
/// `"apiKeySet":true` are not secret material.
bool containsUnredactedSecretMaterial(String input) =>
    isSecretMaterial(input) && redactSecretMaterial(input) != input;

/// True when an LLM [response] may be written to the on-disk response
/// cache. Agent tool-call turns are never cacheable: a `TOOL_CALL:` turn
/// (e.g. `switch_provider`) can carry a raw API key in its arguments, and
/// the agent loop only redacts recorded copies *after* the service has
/// already cached the raw response. Responses containing unredacted secret
/// material are likewise refused, even without a tool-call marker.
bool isSafeToCacheLlmResponse(String response) {
  // Match the case handling in ToolCallStreamParser._startsLike (#4193).
  if (response.toUpperCase().contains('TOOL_CALL:')) return false;
  return !containsUnredactedSecretMaterial(response);
}

class _SecretRedactor {
  static final Logger _logger = const Logger('SecretRedaction');

  /// Matches key names that denote an API key: `apiKey`, `api_key`,
  /// `api-key`, any casing, also prefixed forms such as `backupApiKey`.
  /// Anchored at the end so `apiKeySet` is not treated as a secret.
  static final RegExp _apiKeyName = RegExp(
    r'api[_-]?key$',
    caseSensitive: false,
  );

  // Escape-aware fallbacks for text that is not valid JSON: the value may
  // contain escaped quotes/backslashes, so match character-or-escape pairs
  // instead of `[^"]*` (which stops at the first escaped quote).
  static final RegExp _doubleQuotedPair = RegExp(
    r'"([A-Za-z0-9_-]*api[_-]?key)"\s*:\s*"(?:[^"\\]|\\.)*"',
    caseSensitive: false,
  );
  static final RegExp _singleQuotedPair = RegExp(
    r"'([A-Za-z0-9_-]*api[_-]?key)'\s*:\s*'(?:[^'\\]|\\.)*'",
    caseSensitive: false,
  );
  static final RegExp _queryParameter = RegExp(
    r'([?&][A-Za-z0-9_.-]*api[_-]?key=)[^&\s#]+',
    caseSensitive: false,
  );

  /// The ONE list of secret patterns, in scrub order.
  ///
  /// Both [isSecret] and [redactSecret] run exactly this list, so detection
  /// and scrubbing cannot drift apart (a pattern added for one is
  /// automatically seen by the other). Add new credential shapes here only.
  /// The PEM block is first so no token pattern can match inside its
  /// base64 body before the whole block is scrubbed.
  static final List<_SecretPattern> secretPatterns = [
    _SecretPattern(
      RegExp(
        r'-----BEGIN [^-]*PRIVATE KEY-----[\s\S]*?-----END [^-]*PRIVATE KEY-----',
      ),
      (_) => redactedApiKeyValue,
    ),
    _SecretPattern(
      _doubleQuotedPair,
      (match) => '"${match[1]}":"$redactedApiKeyValue"',
    ),
    _SecretPattern(
      _singleQuotedPair,
      (match) => "'${match[1]}':'$redactedApiKeyValue'",
    ),
    _SecretPattern(
      _queryParameter,
      (match) => '${match[1]}$redactedApiKeyValue',
    ),
    _SecretPattern(
      RegExp(
        r'\b(authorization\s*:\s*bearer|api[_\- ]?key\s*[:=])\s*[^\s&,;]+',
        caseSensitive: false,
      ),
      (m) => '${m[1]} $redactedApiKeyValue',
    ),
    // Without that label, 'bearer' is also an ordinary word: require a value
    // long enough and with a digit in it (#4042).
    _SecretPattern(
      RegExp(
        r'\b(bearer)\s+(?=[A-Za-z._~+/=-]*[0-9])[A-Za-z0-9._~+/=-]{6,}',
        caseSensitive: false,
      ),
      (m) => '${m[1]} $redactedApiKeyValue',
    ),
    _SecretPattern(
      RegExp(
        r'\b(?:sk-[A-Za-z0-9_-]{8,}|AIza[A-Za-z0-9_-]{10,}|ghp_[A-Za-z0-9]{10,}|github_pat_[A-Za-z0-9_]{10,}|AKIA[0-9A-Z]{12,}|xox[baprs]-[A-Za-z0-9-]{10,})',
      ),
      (_) => redactedApiKeyValue,
    ),
  ];

  static String redactText(String input) {
    if (input.isEmpty) return input;
    var redacted = _redactJsonText(input);
    for (final p in secretPatterns) {
      redacted = redacted.replaceAllMapped(p.pattern, p.replacement);
    }
    return redacted;
  }

  /// Whether [input] contains secret material according to the shared list.
  static bool isSecret(String input) {
    if (input.isEmpty) return false;
    Object? decoded;
    try {
      decoded = jsonDecode(input);
    } on FormatException {
      decoded = null;
    }
    if (decoded != null) {
      final (_, changed) = _redactJsonValue(decoded);
      if (changed) return true;
    }
    return secretPatterns.any((p) => p.pattern.hasMatch(input));
  }

  /// Scrubs [input] with the same pattern list [isSecret] inspects.
  static String redactSecret(String input) => redactText(input);

  /// Returns [input] with decoded-JSON API keys redacted, or [input] itself
  /// when it is not JSON or contains nothing to redact.
  static String _redactJsonText(String input) {
    Object? decoded;
    try {
      decoded = jsonDecode(input);
    } on FormatException catch (error) {
      // Not JSON: the escape-aware text patterns below are the fallback.
      _logger.d('Input is not JSON; using text redaction: $error');
      return input;
    }
    final (redacted, changed) = _redactJsonValue(decoded);
    return changed ? jsonEncode(redacted) : input;
  }

  /// Walks a decoded JSON value, redacting API key entries by key name.
  static (Object?, bool) _redactJsonValue(Object? value) {
    if (value is Map) {
      var changed = false;
      final result = <String, Object?>{};
      for (final entry in value.entries) {
        final name = entry.key.toString();
        if (_apiKeyName.hasMatch(name)) {
          result[name] = redactedApiKeyValue;
          changed = true;
        } else {
          final (child, childChanged) = _redactJsonValue(entry.value);
          result[name] = child;
          changed = changed || childChanged;
        }
      }
      return (result, changed);
    }
    if (value is List) {
      var changed = false;
      final result = <Object?>[];
      for (final item in value) {
        final (child, childChanged) = _redactJsonValue(item);
        result.add(child);
        changed = changed || childChanged;
      }
      return (result, changed);
    }
    return (value, false);
  }

  static void redactArgs(Map<dynamic, dynamic> args) {
    for (final key in args.keys.toList()) {
      if (_apiKeyName.hasMatch(key.toString())) {
        args[key] = redactedApiKeyValue;
      } else {
        _redactNested(args[key]);
      }
    }
  }

  static void _redactNested(Object? value) {
    if (value is Map) {
      redactArgs(value);
    } else if (value is List) {
      for (final item in value) {
        _redactNested(item);
      }
    }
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
String redactKeyShapedText(String input) => redactSecretMaterial(input);

/// One entry of the shared secret-pattern list: what to match and how to
/// scrub it. Detection only needs [pattern]; scrubbing uses [replacement].
class _SecretPattern {
  const _SecretPattern(this.pattern, this.replacement);

  final RegExp pattern;
  final String Function(Match) replacement;
}
