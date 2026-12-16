import 'logger.dart';
import 'string_extensions.dart';

/// Decodes a persisted enum value from its index, its name, or an already
/// decoded enum instance.
///
/// Never clamps and never throws: an out-of-range index (corrupt data, or an
/// enum member removed since the data was written) resolves to [fallback]
/// instead of `values[values.length - 1]`. The last enum member is a real
/// value, not "unknown", so clamping would silently trust corrupt or future
/// data as a valid type.
///
/// A warning is logged through [logger] whenever [raw] is present but cannot
/// be decoded; a missing ([raw] == null) value falls back silently because
/// that is the normal shape of legacy records written before the field
/// existed.
T decodeEnumValue<T extends Enum>(
  List<T> values,
  Object? raw, {
  required T fallback,
  required String context,
  required Logger logger,
}) {
  final decoded = tryDecodeEnumValue(values, raw);
  if (decoded != null) return decoded;
  if (raw != null) {
    logger.w(
      '$context: cannot decode "$raw" as $T; falling back to ${fallback.name}',
    );
  }
  return fallback;
}

/// Like [decodeEnumValue] but returns `null` when [raw] cannot be decoded.
///
/// Accepts an enum instance, a valid index into [values], or an enum member
/// name (case-insensitive, surrounding whitespace ignored).
T? tryDecodeEnumValue<T extends Enum>(List<T> values, Object? raw) {
  if (raw is T) return raw;
  if (raw is int) {
    if (raw >= 0 && raw < values.length) return values[raw];
    return null;
  }
  if (raw is String) {
    final name = raw.normalized;
    for (final value in values) {
      if (value.name.normalized == name) return value;
    }
  }
  return null;
}
