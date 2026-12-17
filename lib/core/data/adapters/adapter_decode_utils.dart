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

/// Shared decode contract for Hive adapters (#2267).
///
/// Two causes must stay distinguishable:
/// - an **old record** simply lacks a field added later: it is backfilled
///   with the model's documented default and logged, and the versioned
///   migration persists the upgraded record;
/// - a **corrupt frame** has a field of the wrong type: it throws
///   [AdapterDecodeException] instead of silently defaulting to a
///   legitimate-looking record.
class AdapterDecodeUtils {
  AdapterDecodeUtils._();

  static final Logger _logger = const Logger('AdapterDecodeUtils');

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
}
