import 'dart:convert';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Shared decoder for JSON produced by an LLM.
///
/// LLM output is untrusted: it can be wrapped in markdown fences, surrounded
/// by prose, contain the wrong container type, or mix valid and malformed
/// items. Every decode problem is surfaced as a [Result] failure with the raw
/// structure logged - never as an empty value that looks like a successful
/// empty response.
class LlmJson {
  LlmJson._();

  static final Logger _logger = const Logger('LlmJson');

  static const int _previewLimit = 240;

  static final RegExp _fencedBlock =
      RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false);

  /// A fence that wraps the whole response. Greedy on purpose: payloads can
  /// contain their own markdown fences (e.g. chart code inside a JSON string),
  /// and those inner fences must not truncate the outer block.
  static final RegExp _outerFence = RegExp(
    r'^```(?:json)?\s*\n([\s\S]*)\n\s*```$',
    caseSensitive: false,
  );

  /// Decodes [raw] into a JSON value, tolerating markdown fences, prose
  /// around the payload, and one level of stringified JSON.
  ///
  /// Returns a failure (and logs the raw structure) when no JSON value can be
  /// decoded.
  static Result<Object?> decode(String raw, {required String context}) {
    final text = _stripFences(raw).trim();
    if (text.isEmpty) {
      _logger.w('$context: empty LLM response, expected JSON');
      return Result.failure('$context: empty response');
    }

    final direct = _tryDecode(text);
    if (direct.ok) {
      return Result.success(_unwrapStringified(direct.value));
    }

    final span = _extractJsonSpan(text);
    if (span != null) {
      final nested = _tryDecode(span);
      if (nested.ok) {
        return Result.success(_unwrapStringified(nested.value));
      }
    }

    _logger.w(
      '$context: could not decode JSON from LLM response: ${_preview(raw)}',
    );
    return Result.failure('$context: response is not valid JSON');
  }

  /// Decodes [raw] and requires the payload to be a JSON object.
  static Result<Map<String, dynamic>> decodeObject(
    String raw, {
    required String context,
  }) {
    final decoded = decode(raw, context: context);
    if (decoded.isFailure) return Result.failure(decoded.error);

    final value = decoded.data;
    if (value is Map<String, dynamic>) return Result.success(value);

    _logger.w(
      '$context: expected a JSON object, got ${value.runtimeType}: '
      '${_preview(raw)}',
    );
    return Result.failure('$context: expected a JSON object');
  }

  /// Decodes [raw] and extracts an item list that is either a bare JSON array
  /// or an object whose [itemsKey] holds the array.
  ///
  /// A map under [itemsKey] is normalised: a map of item maps yields its
  /// values, any other map is treated as one flat item. Anything else is a
  /// failure - a wrongly shaped container never becomes an empty list.
  static Result<List<dynamic>> decodeItems(
    String raw, {
    required String itemsKey,
    required String context,
  }) {
    final decoded = decode(raw, context: context);
    if (decoded.isFailure) return Result.failure(decoded.error);

    final value = decoded.data;
    if (value is List) return Result.success(value);
    if (value is Map<String, dynamic>) {
      return _itemsFromMap(value, itemsKey: itemsKey, context: context);
    }

    _logger.w(
      '$context: expected a JSON array or an object with "$itemsKey", got '
      '${value.runtimeType}: ${_preview(raw)}',
    );
    return Result.failure(
      '$context: unexpected response structure (${value.runtimeType})',
    );
  }

  /// Maps every raw [items] entry through [parse], isolating bad items.
  ///
  /// A [parse] that returns null or throws skips only that item; the number of
  /// skipped items is logged. When all items are bad the result is a failure,
  /// never a successful empty list. An empty input list is a success with 0.
  static Result<List<T>> mapItems<T>(
    List<dynamic> items, {
    required T? Function(dynamic item) parse,
    required String context,
  }) {
    final parsed = <T>[];
    var skipped = 0;

    for (final item in items) {
      try {
        final value = parse(item);
        if (value == null) {
          skipped++;
        } else {
          parsed.add(value);
        }
      } catch (e) {
        skipped++;
        _logger.w('$context: skipping malformed item ${_preview(item)}', e);
      }
    }

    if (skipped > 0) {
      _logger.w(
        '$context: skipped $skipped of ${items.length} malformed item(s)',
      );
    }
    if (items.isNotEmpty && parsed.isEmpty) {
      return Result.failure('$context: all ${items.length} item(s) were malformed');
    }
    return Result.success(parsed);
  }

  static Result<List<dynamic>> _itemsFromMap(
    Map<String, dynamic> value, {
    required String itemsKey,
    required String context,
  }) {
    if (!value.containsKey(itemsKey)) {
      _logger.w(
        '$context: JSON object is missing "$itemsKey": ${_preview(value)}',
      );
      return Result.failure('$context: missing "$itemsKey"');
    }

    final items = value[itemsKey];
    if (items is List) return Result.success(items);
    if (items is Map<String, dynamic>) {
      final nested = items.values.toList();
      if (nested.isNotEmpty && nested.every((item) => item is Map)) {
        return Result.success(nested);
      }
      // A single flat item map, e.g. {"flashcards": {"front": "...", ...}}.
      return Result.success(<dynamic>[items]);
    }

    _logger.w(
      '$context: "$itemsKey" was ${items.runtimeType}, expected a JSON array: '
      '${_preview(value)}',
    );
    return Result.failure('$context: "$itemsKey" is not a JSON array');
  }

  static String _stripFences(String raw) {
    final trimmed = raw.trim();
    // Prefer an outer fence over the first fenced span: JSON strings may hold
    // their own fences (chart/markdown content), which would end the
    // non-greedy match early and corrupt the payload.
    final outer = _outerFence.firstMatch(trimmed);
    if (outer != null) return outer.group(1) ?? trimmed;
    final fenced = _fencedBlock.firstMatch(trimmed);
    if (fenced != null) return fenced.group(1) ?? trimmed;
    return trimmed;
  }

  /// Finds the first balanced JSON value (object or array) inside prose,
  /// e.g. `Here you go: [{"front": "Q"}] Enjoy!`.
  ///
  /// Each opening bracket is scanned to its matching closer with nesting
  /// tracked on a stack while string literals and escapes are respected, so
  /// a bracket inside a string or in trailing prose (`option [B] is ...`)
  /// never truncates the payload. A candidate that does not decode is
  /// abandoned and the scan continues after its opening bracket.
  static String? _extractJsonSpan(String text) {
    for (var start = 0; start < text.length; start++) {
      final ch = text[start];
      if (ch != '{' && ch != '[') continue;
      final end = _balancedEnd(text, start);
      if (end == null) continue;
      final candidate = text.substring(start, end + 1);
      if (_tryDecode(candidate).ok) return candidate;
    }
    return null;
  }

  /// Index of the closer matching the `{`/`[` at [start], or null when the
  /// value never closes or a closer mismatches the open stack.
  static int? _balancedEnd(String text, int start) {
    final closers = <String>[];
    var inString = false;
    var escaped = false;
    for (var i = start; i < text.length; i++) {
      final ch = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == '\\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        closers.add('}');
      } else if (ch == '[') {
        closers.add(']');
      } else if (ch == '}' || ch == ']') {
        if (closers.isEmpty || closers.last != ch) return null;
        closers.removeLast();
        if (closers.isEmpty) return i;
      }
    }
    return null;
  }

  static Object? _unwrapStringified(Object? value) {
    if (value is! String) return value;
    final trimmed = value.trim();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return value;
    final inner = _tryDecode(trimmed);
    return inner.ok ? inner.value : value;
  }

  static ({bool ok, Object? value}) _tryDecode(String text) {
    try {
      return (ok: true, value: jsonDecode(text));
    } on FormatException {
      return (ok: false, value: null);
    }
  }

  static String _preview(Object? value) {
    final text = value is String ? value : value.toString();
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.length <= _previewLimit) return flat;
    return '${flat.substring(0, _previewLimit)}…';
  }
}
