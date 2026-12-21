import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;

import 'logger.dart';

/// Redaction helpers that keep API keys out of LLM-visible and persisted text.
///
/// Agent tool calls for `switch_provider` carry the new provider's raw API key
/// in their arguments. The key must reach the secure credential store via the
/// tool callback, but it must never be echoed back to the model in a
/// tool-result message nor written to conversation memory: both would disclose
/// the new provider's key to the previous provider and persist it outside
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

  static String redactText(String input) {
    if (input.isEmpty) return input;
    var redacted = _redactJsonText(input);
    redacted = redacted
        .replaceAllMapped(
          _doubleQuotedPair,
          (match) => '"${match[1]}":"$redactedApiKeyValue"',
        )
        .replaceAllMapped(
          _singleQuotedPair,
          (match) => "'${match[1]}':'$redactedApiKeyValue'",
        )
        .replaceAllMapped(
          _queryParameter,
          (match) => '${match[1]}$redactedApiKeyValue',
        );
    return redacted;
  }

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
