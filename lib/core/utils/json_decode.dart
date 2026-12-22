/// Typed failure of a persisted JSON field decode.
///
/// Extends [FormatException] so callers that already catch format errors keep
/// working, and adds the offending [field] name so the per-entry loader can
/// log exactly which field was bad instead of a bare cast error.
class JsonDecodeException extends FormatException {
  /// Name of the field that failed to decode (e.g. `inputTokens`).
  final String field;

  JsonDecodeException(this.field, Object? value, [String? expected])
      : super(
          'Invalid $field'
          '${expected == null ? '' : ' (expected $expected)'}: $value',
          value,
        );
}

/// One shared decoder for persisted JSON maps.
///
/// Hive records are untyped maps: a renamed field, a numeric string from an
/// older schema, or a malformed timestamp must not abort the whole restore,
/// but it also must not be silently defaulted to a different value depending
/// on which model reads it. Every helper applies the same policy:
///
/// - `null` is accepted only where the caller declares a [fallback] (or via
///   the explicit nullable variants),
/// - `num`/numeric `String` values are coerced for numeric fields,
/// - anything else throws a [JsonDecodeException] carrying the field name,
///   which the per-entry `try/catch` in the loading service turns into
///   "skip this record, keep the rest" with a keyed warning log.
abstract final class JsonDecode {
  /// Requires a non-null [String].
  static String requireString(Object? value, String field) {
    if (value is String) return value;
    throw JsonDecodeException(field, value, 'a String');
  }

  /// Accepts a [String] or `null`.
  static String? nullableString(Object? value, String field) {
    if (value == null) return null;
    if (value is String) return value;
    throw JsonDecodeException(field, value, 'a String or null');
  }

  /// Coerces `num` values and numeric strings to [int].
  ///
  /// A `null` value returns [fallback] when one is given (legacy records
  /// predate the field); a present but unparseable value always throws so
  /// corrupt data is skipped instead of silently zeroed.
  static int toInt(Object? value, String field, {int? fallback}) {
    if (value == null) {
      if (fallback != null) return fallback;
      throw JsonDecodeException(field, value, 'an int');
    }
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = int.tryParse(value) ?? double.tryParse(value)?.toInt();
      if (parsed != null) return parsed;
    }
    throw JsonDecodeException(field, value, 'an int or numeric String');
  }

  /// Coerces `num` values and numeric strings to [double].
  ///
  /// Same [fallback] policy as [toInt].
  static double toDouble(Object? value, String field, {double? fallback}) {
    if (value == null) {
      if (fallback != null) return fallback;
      throw JsonDecodeException(field, value, 'a double');
    }
    if (value is num) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw JsonDecodeException(field, value, 'a double or numeric String');
  }

  /// Accepts [DateTime] instances and ISO-8601 strings.
  static DateTime toDateTime(Object? value, String field, {DateTime? fallback}) {
    if (value == null) {
      if (fallback != null) return fallback;
      throw JsonDecodeException(field, value, 'an ISO-8601 timestamp');
    }
    if (value is DateTime) return value;
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw JsonDecodeException(field, value, 'an ISO-8601 timestamp');
  }

  /// Accepts a [DateTime], an ISO-8601 string, or `null`.
  ///
  /// A present but malformed value throws (same policy as [toDateTime])
  /// instead of silently becoming `null`.
  static DateTime? nullableDateTime(Object? value, String field) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw JsonDecodeException(field, value, 'an ISO-8601 timestamp or null');
  }

  /// Accepts [bool] values; a `null` value returns [fallback] when given.
  static bool toBool(Object? value, String field, {bool? fallback}) {
    if (value == null) {
      if (fallback != null) return fallback;
      throw JsonDecodeException(field, value, 'a bool');
    }
    if (value is bool) return value;
    throw JsonDecodeException(field, value, 'a bool');
  }

  /// Resolves an enum value by its `name`.
  ///
  /// A `null` value returns [fallback] when given (legacy records); an
  /// unknown name throws instead of silently resetting to the first enum
  /// value, which would mislabel the record.
  static T toEnum<T extends Enum>(
    Object? value,
    String field,
    List<T> values, {
    T? fallback,
  }) {
    if (value == null) {
      if (fallback != null) return fallback;
      throw JsonDecodeException(field, value, 'one of the enum names');
    }
    if (value is String) {
      for (final candidate in values) {
        if (candidate.name == value) return candidate;
      }
    }
    throw JsonDecodeException(
      field,
      value,
      'one of ${values.map((v) => v.name).join(', ')}',
    );
  }
}
