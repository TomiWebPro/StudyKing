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
abstract final class DateTimeCodec {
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
