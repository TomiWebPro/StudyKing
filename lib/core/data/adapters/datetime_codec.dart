import 'package:studyking/core/utils/logger.dart';

/// Shared codec for [DateTime] values persisted in Hive adapter frames.
///
/// Storing a bare epoch millisecond int is ambiguous: the default read
/// (`DateTime.fromMillisecondsSinceEpoch`) returns a local time, so a stored
/// UTC instant reloads as local and loses `isUtc`, `==` and stable ISO-8601
/// rendering (#2416). The codec stores the instant as a UTC epoch plus the
/// original `isUtc` flag in a separate adapter field:
///
/// - [encode] -> `value.toUtc().millisecondsSinceEpoch`
/// - [encodeIsUtc] -> `value.isUtc`
/// - [decode] -> `DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: flag)`
///
/// Legacy frames written before the flag existed have no flag field; callers
/// pass the field's `false` default for them, so old records keep decoding as
/// local time exactly as before.
///
/// Missing or unreadable persisted timestamps decode to [unknown] - the one
/// sentinel shared by every model and adapter - never to a fabricated
/// `DateTime.now()`. The display layer ([formatDate]) renders it as the
/// localized unknown label.
abstract final class DateTimeCodec {
  static final Logger _logger = const Logger('DateTimeCodec');

  /// Canonical sentinel for a persisted timestamp that was missing or could
  /// not be read: epoch 0.
  ///
  /// Compare with [isUnknown] rather than `==`: equality also compares
  /// `isUtc`, while the sentinel is about the instant.
  static final DateTime unknown = DateTime.fromMillisecondsSinceEpoch(0);

  /// Whether [value] is the [unknown] sentinel.
  static bool isUnknown(DateTime value) => value.millisecondsSinceEpoch == 0;

  /// [value] when present, else [unknown] with one shared warning log.
  ///
  /// [context] names the record and field, e.g. `BadgeModel abc unlockedAt`.
  static DateTime orUnknown(DateTime? value, {String? context}) {
    if (value != null) return value;
    _logger.w(
      'Missing persisted timestamp${context == null ? '' : ' ($context)'}; '
      'using the unknown sentinel instead of the current time',
    );
    return unknown;
  }

  /// [decode] for a nullable persisted epoch: absent means [unknown].
  static DateTime decodeOrUnknown(
    int? epochMillis, {
    bool isUtc = false,
    String? context,
  }) {
    if (epochMillis == null) return orUnknown(null, context: context);
    return decode(epochMillis, isUtc: isUtc);
  }

  /// Epoch milliseconds of [value], normalized to UTC.
  static int encode(DateTime value) => value.toUtc().millisecondsSinceEpoch;

  /// Whether [value] was UTC, persisted next to [encode]'s epoch.
  static bool encodeIsUtc(DateTime value) => value.isUtc;

  /// Restores a value from a stored epoch and its `isUtc` flag.
  ///
  /// [isUtc] defaults to `false` for legacy frames that predate the flag.
  static DateTime decode(int epochMillis, {bool isUtc = false}) =>
      DateTime.fromMillisecondsSinceEpoch(epochMillis, isUtc: isUtc);
}
