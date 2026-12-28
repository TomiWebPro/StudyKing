import 'package:studyking/core/utils/logger.dart';

/// A Hive frame that cannot be decoded into its model.
///
/// Adapters must never fabricate a legitimate-looking record out of corrupt
/// data: this exception propagates out of the adapter and is caught at the
/// repository boundary, which maps it to `Result.failure` (#2267).
class AdapterDecodeException implements Exception {
  AdapterDecodeException(
    this.adapter,
    this.field, {
    this.index,
    this.value,
  });

  /// Adapter/model name, e.g. `UserProfile`.
  final String adapter;

  /// Human-readable field name.
  final String field;

  /// Hive field index, when known.
  final int? index;

  /// The undecodable value, when there was one.
  final Object? value;

  @override
  String toString() {
    final at = index != null ? ' (field $index)' : '';
    final got = value != null ? ', got ${value.runtimeType}' : '';
    return 'AdapterDecodeException: $adapter$at "$field" is corrupt$got';
  }
}

/// Eager, type-checked decoding helpers for Hive adapter frames.
///
/// Hive adapters read a `Map<int, dynamic>` of persisted fields. Calling
/// `.cast<T>()` on a persisted list returns a lazy view: a wrong-typed
/// element does not fail during the box read (inside the repository's
/// `Result` boundary) but later during UI iteration, outside any error
/// boundary (#2820). Likewise `Map<String, dynamic>.from(raw)` after only
/// a null check throws a raw `TypeError` for non-map or non-String-keyed
/// frames (#2821). These helpers validate eagerly at read time:
///
/// - lists keep only elements of the expected type (`whereType`),
/// - maps are converted only when every key is a `String`,
/// - anything else degrades to an empty list / `null` with a warning log,
///   so one corrupt record cannot crash a screen long after the read.
///
/// The field contract (#2267) keeps two causes distinguishable:
/// - an **old record** simply lacks a field added later: it is backfilled
///   with the model's documented default and logged, and the versioned
///   migration persists the upgraded record;
/// - a **corrupt frame** has a field of the wrong type: it throws
///   [AdapterDecodeException] instead of silently defaulting to a
///   legitimate-looking record.
abstract final class AdapterDecodeUtils {
  static final Logger _logger = const Logger('AdapterDecodeUtils');

  /// Returns the elements of [raw] that are of type [T], eagerly.
  ///
  /// Returns an empty list when [raw] is `null` or not a [List], and drops
  /// wrong-typed elements (logging how many were dropped).
  static List<T> filterTypedList<T>(dynamic raw, {String context = ''}) {
    if (raw == null) return <T>[];
    if (raw is! List) {
      _logger.w(
        'Expected a List for $context but found ${raw.runtimeType}; '
        'falling back to an empty list.',
      );
      return <T>[];
    }
    final result = raw.whereType<T>().toList();
    if (result.length != raw.length) {
      _logger.w(
        'Dropped ${raw.length - result.length} element(s) of the wrong '
        'type in $context; kept ${result.length} of type $T.',
      );
    }
    return result;
  }

  /// Returns the [values] entry encoded by [raw], or [fallback] when the
  /// payload cannot be resolved to exactly one entry.
  ///
  /// Hive stores enums as their `index` (there is no built-in enum
  /// support), but older records may hold a raw enum instance (written
  /// through a since-removed adapter) or the enum's `name`. All three are
  /// accepted; a missing field, an out-of-range index or any other type
  /// degrades to [fallback] with a warning log instead of throwing
  /// [RangeError] during the box read.
  static T enumByIndex<T extends Enum>(
    List<T> values,
    dynamic raw, {
    required T fallback,
    String context = '',
  }) {
    if (raw is T) return raw;
    if (raw is int && raw >= 0 && raw < values.length) return values[raw];
    if (raw is String) {
      for (final value in values) {
        if (value.name == raw) return value;
      }
    }
    if (raw != null) {
      _logger.w(
        'Unrecognised enum value $raw (${raw.runtimeType}) for $context; '
        'falling back to ${fallback.name}.',
      );
    }
    return fallback;
  }

  /// Returns [raw] as a `Map<String, dynamic>`, or `null` when [raw] is
  /// `null`, is not a [Map], or has any non-`String` key.
  static Map<String, dynamic>? safeStringMap(
    dynamic raw, {
    String context = '',
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      _logger.w(
        'Expected a Map for $context but found ${raw.runtimeType}; '
        'falling back to null.',
      );
      return null;
    }
    for (final key in raw.keys) {
      if (key is! String) {
        _logger.w(
          'Found a non-String key (${key.runtimeType}) in $context; '
          'falling back to null.',
        );
        return null;
      }
    }
    return Map<String, dynamic>.from(raw);
  }

  /// A field present since the first release: absent or wrongly typed
  /// values are corruption and throw.
  static T required<T>(
    Map<int, dynamic> fields,
    int index,
    String adapter,
    String field,
  ) {
    final value = fields[index];
    if (value is T) return value;
    throw AdapterDecodeException(adapter, field, index: index, value: value);
  }

  /// A nullable field: null when absent, but a present value of the wrong
  /// type is corruption and throws.
  static T? optional<T>(
    Map<int, dynamic> fields,
    int index,
    String adapter,
    String field,
  ) {
    final value = fields[index];
    if (value == null) return null;
    if (value is T) return value;
    throw AdapterDecodeException(adapter, field, index: index, value: value);
  }

  /// A field added after the first release: a record written by an older
  /// version lacks it, so [migrationDefault] (the model's documented
  /// default) is returned and the pending backfill is logged. A present
  /// value of the wrong type is corruption and throws.
  static T migrated<T>(
    Map<int, dynamic> fields,
    int index,
    T migrationDefault,
    String adapter,
    String field,
  ) {
    if (!fields.containsKey(index)) {
      _logger.w(
        '$adapter: field $index "$field" missing (record written by an '
        'older version); using documented default and queuing backfill',
      );
      return migrationDefault;
    }
    final value = fields[index];
    if (value is T) return value;
    throw AdapterDecodeException(adapter, field, index: index, value: value);
  }

  /// Reads an optional enum persisted as its [index] into [values].
  ///
  /// Returns `null` when [raw] is not a valid index, instead of throwing a
  /// `RangeError` out of the whole box read. Used where "no value" is a
  /// meaningful state (e.g. an absent slide type) and an out-of-range index
  /// must not be guessed as an unrelated enum entry.
  static T? enumOrNull<T extends Enum>(
    List<T> values,
    dynamic raw, {
    String context = '',
  }) {
    if (raw is T) return raw;
    if (raw is int && raw >= 0 && raw < values.length) return values[raw];
    if (raw != null) {
      _logger.w(
        'Unrecognised enum value $raw (${raw.runtimeType}) for $context; '
        'falling back to null.',
      );
    }
    return null;
  }

  /// Returns [raw] as a [String], or [fallback] when it is `null` or not a
  /// [String].
  ///
  /// A wrong-typed value is logged with [context] rather than throwing a
  /// cast error out of the whole box read; a missing (`null`) legacy field
  /// silently uses [fallback].
  static String safeString(
    dynamic raw, {
    required String fallback,
    required String context,
  }) {
    if (raw is String) return raw;
    if (raw != null) {
      _logger.w(
        'Expected a String for $context but found ${raw.runtimeType}; '
        'falling back to "$fallback".',
      );
    }
    return fallback;
  }
}
