import 'package:studyking/core/utils/logger.dart';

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
/// - enums are read by index with a documented fallback (#2578),
/// - strings are read with a documented fallback (#2740),
/// - anything else degrades to an empty list / `null` with a warning log,
///   so one corrupt record cannot crash a screen long after the read.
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

  /// Reads an enum persisted as its [index] into [values].
  ///
  /// Returns [fallback] when [index] is `null` (a field written before the
  /// enum existed) or out of range (a frame written by another build with
  /// renumbered/shrunk enums, or a corrupt record), instead of throwing a
  /// `RangeError` out of the whole box read. An out-of-range index is logged
  /// with [context] so the bad record stays observable.
  static T enumAt<T>(
    List<T> values,
    int? index, {
    required T fallback,
    required String context,
  }) {
    if (index == null) return fallback;
    if (index < 0 || index >= values.length) {
      _logger.w(
        'Invalid enum index $index for $context '
        '(valid: 0..${values.length - 1}); falling back to $fallback.',
      );
      return fallback;
    }
    return values[index];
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
