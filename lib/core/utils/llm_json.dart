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

  static String _stripFences(String raw) {
    final fenced = _fencedBlock.firstMatch(raw);
    if (fenced != null) return fenced.group(1) ?? raw;
    return raw;
  }

  /// Finds the outermost JSON span inside prose, e.g.
  /// `Here you go: [{"front": "Q"}] Enjoy!`.
  static String? _extractJsonSpan(String text) {
    final objectStart = text.indexOf('{');
    final arrayStart = text.indexOf('[');
    if (objectStart < 0 && arrayStart < 0) return null;

    final int start;
    if (objectStart < 0) {
      start = arrayStart;
    } else if (arrayStart < 0) {
      start = objectStart;
    } else {
      start = objectStart < arrayStart ? objectStart : arrayStart;
    }

    final closer = text[start] == '{' ? '}' : ']';
    final end = text.lastIndexOf(closer);
    if (end <= start) return null;
    return text.substring(start, end + 1);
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
