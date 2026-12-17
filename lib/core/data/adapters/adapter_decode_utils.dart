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
}
