import 'package:studyking/core/utils/logger.dart';

/// Type- and range-checked decoding of persisted enum indexes.
///
/// Enums are persisted as their `index` (Hive adapter frames, JSON backups).
/// A frame written by an older or newer build, a removed enum value or plain
/// corruption can therefore carry an index that does not exist anymore;
/// indexing `Enum.values[...]` directly throws `RangeError` and aborts the
/// whole box read, hiding every other record too (#335, #565).
///
/// [enumAt] is the single decoder for those sites: it accepts only an [int]
/// inside `0..values.length - 1` and otherwise logs the discarded value and
/// returns the caller's documented [fallback].
abstract final class EnumDecodeUtils {
  static final Logger _logger = const Logger('EnumDecodeUtils');

  /// Returns `values[raw]` when [raw] is an in-range [int], else [fallback].
  ///
  /// [context] names the field being decoded so the warning points at the
  /// corrupted record. [fallback] must be a deliberate, documented default
  /// for that field - never an arbitrary first/last element.
  static T enumAt<T>(
    List<T> values,
    Object? raw, {
    required T fallback,
    String context = '',
  }) {
    if (raw is int && raw >= 0 && raw < values.length) {
      return values[raw];
    }
    _logger.w(
      'Discarding invalid enum index '
      '${raw == null ? 'null' : '$raw (${raw.runtimeType})'}'
      '${context.isEmpty ? '' : ' for $context'}; '
      'valid range is 0..${values.length - 1}. Using fallback $fallback.',
    );
    return fallback;
  }
}
