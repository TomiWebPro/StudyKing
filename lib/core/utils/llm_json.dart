import 'dart:convert';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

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
    final found = _firstDecodable(raw);
    if (found != null) return Result.success(found.value);

    return Result.failure(_noJsonError(raw, context: context));
  }

  /// Decodes [raw] and requires the payload to be a JSON object.
  static Result<Map<String, dynamic>> decodeObject(
    String raw, {
    required String context,
  }) {
    final found = _firstDecodable(
      raw,
      accept: (value) => value is Map<String, dynamic>,
    );
    if (found != null) {
      return Result.success(found.value as Map<String, dynamic>);
    }

    final any = _firstDecodable(raw);
    if (any == null) {
      return Result.failure(_noJsonError(raw, context: context));
    }

    _logger.w(
      '$context: expected a JSON object, got ${any.value.runtimeType}: '
      '${_preview(raw)}',
    );
    return Result.failure('$context: expected a JSON object');
  }

  /// Decodes [raw] and requires the payload to be a JSON array.
  ///
  /// A decodable non-array (e.g. a metadata object printed before the array)
  /// never wins over a later array candidate, so callers that own an array
  /// contract do not have to re-scan the raw text themselves.
  static Result<List<dynamic>> decodeList(
    String raw, {
    required String context,
  }) {
    final found = _firstDecodable(raw, accept: (value) => value is List);
    if (found != null) {
      return Result.success(found.value as List<dynamic>);
    }

    final any = _firstDecodable(raw);
    if (any == null) {
      return Result.failure(_noJsonError(raw, context: context));
    }

    _logger.w(
      '$context: expected a JSON array, got ${any.value.runtimeType}: '
      '${_preview(raw)}',
    );
    return Result.failure('$context: expected a JSON array');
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
    final found = _firstDecodable(
      raw,
      accept: (value) => value is List || value is Map<String, dynamic>,
    );
    if (found == null) {
      final any = _firstDecodable(raw);
      if (any == null) {
        return Result.failure(_noJsonError(raw, context: context));
      }
      _logger.w(
        '$context: expected a JSON array or an object with "$itemsKey", got '
        '${any.value.runtimeType}: ${_preview(raw)}',
      );
      return Result.failure(
        '$context: unexpected response structure (${any.value.runtimeType})',
      );
    }

    final value = found.value;
    if (value is List) return Result.success(value);
    return _itemsFromMap(
      value as Map<String, dynamic>,
      itemsKey: itemsKey,
      context: context,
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

  /// Reads [key] from an untrusted LLM JSON object as a String.
  ///
  /// Absent/null yields null. A value of the wrong type is logged, recorded
  /// in [errors] (when given) and treated as absent, so a caller can reject
  /// the item instead of crashing on a cast.
  static String? stringField(
    Map<String, dynamic> json,
    String key, {
    required String context,
    List<String>? errors,
  }) {
    final value = json[key];
    if (value == null || value is String) return value as String?;
    final problem = 'field "$key" was ${value.runtimeType}, expected String';
    _logger.w('$context: $problem');
    errors?.add(problem);
    return null;
  }

  /// Reads [key] from an untrusted LLM JSON object as a list of strings.
  ///
  /// Absent/null yields an empty list. A non-list value, or a list element
  /// that is not a String, is logged and recorded in [errors] (when given);
  /// the string elements are kept so the caller sees the whole problem list.
  static List<String> stringListField(
    Map<String, dynamic> json,
    String key, {
    required String context,
    List<String>? errors,
  }) {
    final value = json[key];
    if (value == null) return const [];
    if (value is! List) {
      final problem = 'field "$key" was ${value.runtimeType}, expected List';
      _logger.w('$context: $problem');
      errors?.add(problem);
      return const [];
    }
    final strings = <String>[];
    for (final element in value) {
      if (element is String) {
        strings.add(element);
      } else {
        final problem =
            'field "$key" contained ${element.runtimeType}, expected String';
        _logger.w('$context: $problem');
        errors?.add(problem);
      }
    }
    return strings;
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

  /// First candidate of [raw] that decodes, optionally constrained to a shape.
  ///
  /// Candidates are tried in priority order (see [_candidates]); this is what
  /// keeps a stray bracket or code fence from masking the real payload.
  static ({Object? value})? _firstDecodable(
    String raw, {
    bool Function(Object? value)? accept,
  }) {
    for (final candidate in _candidates(raw)) {
      final decoded = _tryDecode(candidate);
      if (!decoded.ok) continue;
      final value = _unwrapStringified(decoded.value);
      if (accept == null || accept(value)) return (value: value);
    }
    return null;
  }

  /// Every plausible JSON payload in [raw], most likely first.
  ///
  /// Whole text, then the whole-response fence, then each fenced block (JSON
  /// fences before unlabelled ones before other languages), then balanced
  /// `{...}`/`[...]` regions in prose. Deduplicated so a payload is decoded
  /// once.
  static Iterable<String> _candidates(String raw) sync* {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final seen = <String>{};
    String? fresh(String? candidate) {
      final text = candidate?.trim();
      if (text == null || text.isEmpty || !seen.add(text)) return null;
      return text;
    }

    final whole = fresh(trimmed);
    if (whole != null) yield whole;

    // A fence wrapping the whole response is the payload wrapper: use its
    // content (greedy, so inner fences inside JSON strings survive).
    final outer = _outerFence.firstMatch(trimmed);
    if (outer != null) {
      final content = fresh(outer.group(1));
      if (content != null) {
        yield content;
        yield* _balancedRegions(content).map(fresh).whereType<String>();
      }
      return;
    }

    final blocks = _fencedBlock.allMatches(trimmed).toList();
    for (var rank = 0; rank < 3; rank++) {
      for (final block in blocks) {
        if (_fenceRank(block) != rank) continue;
        final content = fresh(block.group(1));
        if (content != null) yield content;
      }
    }

    yield* _balancedRegions(trimmed).map(fresh).whereType<String>();
  }

  /// 0 = `json` fence, 1 = unlabelled fence, 2 = another language.
  static int _fenceRank(Match block) {
    final opener = block
        .group(0)!
        .substring(3)
        .split('\n')
        .first
        .normalized;
    if (opener.startsWith('json')) return 0;
    if (opener.isEmpty) return 1;
    return 2;
  }

  /// Every balanced `{...}`/`[...]` region, left to right, string-aware.
  static Iterable<String> _balancedRegions(String text) sync* {
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch != '{' && ch != '[') continue;
      final end = _matchingCloser(text, i);
      if (end != null) yield text.substring(i, end + 1);
    }
  }

  /// Index of the closer matching the opener at [start], or null.
  ///
  /// Braces inside JSON strings and escaped quotes do not count.
  static int? _matchingCloser(String text, int start) {
    final stack = <String>[];
    var inString = false;
    var escaped = false;

    for (var i = start; i < text.length; i++) {
      final ch = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{' || ch == '[') {
        stack.add(ch);
      } else if (ch == '}' || ch == ']') {
        if (stack.isEmpty) return null;
        final open = stack.removeLast();
        final matches =
            (open == '{' && ch == '}') || (open == '[' && ch == ']');
        if (!matches) return null;
        if (stack.isEmpty) return i;
      }
    }
    return null;
  }

  static String? _noJsonError(String raw, {required String context}) {
    if (raw.trim().isEmpty) {
      _logger.w('$context: empty LLM response, expected JSON');
      return '$context: empty response';
    }
    _logger.w(
      '$context: could not decode JSON from LLM response: ${_preview(raw)}',
    );
    return '$context: response is not valid JSON';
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
