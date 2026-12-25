import 'package:studyking/core/utils/logger.dart';

/// Fallback logger for callers that do not pass their own.
final Logger _logger = const Logger('ElementWiseDecode');

/// One element that an element-wise decode could not turn into a value.
///
/// Kept alongside the survivors so callers can surface *what* was dropped
/// instead of silently losing it.
class ElementDecodeError {
  /// Position of the element in the decoded collection.
  final int index;

  /// The raw value that failed to decode.
  final Object? value;

  /// The error thrown while decoding [value].
  final Object error;

  /// Stack trace of [error], when available.
  final StackTrace? stackTrace;

  const ElementDecodeError({
    required this.index,
    required this.value,
    required this.error,
    this.stackTrace,
  });

  @override
  String toString() => 'element $index ($value): $error';
}

/// Outcome of an element-wise decode: the values that decoded plus one
/// [ElementDecodeError] per dropped element.
class ElementDecodeResult<T> {
  final List<T> items;
  final List<ElementDecodeError> errors;

  const ElementDecodeResult({required this.items, required this.errors});

  const ElementDecodeResult.empty()
      : items = const [],
        errors = const [];

  bool get hasErrors => errors.isNotEmpty;

  int get droppedCount => errors.length;
}

/// Decodes [raw] element by element, keeping every element [decode] accepts
/// and recording (plus logging) an [ElementDecodeError] for the rest.
///
/// This is the shared replacement for lazy `.cast<T>()` / eager
/// `List<T>.from(...)` collection decoding, which throws on the first bad
/// element and makes the enclosing catch discard every valid sibling.
ElementDecodeResult<T> decodeListElementWise<T>(
  List<dynamic> raw,
  T Function(dynamic element) decode, {
  Logger? logger,
  String context = 'list',
}) {
  final items = <T>[];
  final errors = <ElementDecodeError>[];
  for (var i = 0; i < raw.length; i++) {
    final element = raw[i];
    try {
      items.add(decode(element));
    } catch (e, st) {
      errors.add(ElementDecodeError(
        index: i,
        value: element,
        error: e,
        stackTrace: st,
      ));
      (logger ?? _logger).w(
        'Dropped malformed $context element at index $i',
        e,
        st,
      );
    }
  }
  return ElementDecodeResult(items: items, errors: errors);
}

/// Map-entry variant of [decodeListElementWise] for adapters that restore a
/// persisted `Map` entry by entry (e.g. a Hive adapter casting keys/values).
ElementDecodeResult<MapEntry<K, V>> decodeMapElementWise<K, V>(
  Map<dynamic, dynamic> raw,
  MapEntry<K, V> Function(dynamic key, dynamic value) decode, {
  Logger? logger,
  String context = 'map',
}) {
  final items = <MapEntry<K, V>>[];
  final errors = <ElementDecodeError>[];
  var index = 0;
  for (final entry in raw.entries) {
    try {
      items.add(decode(entry.key, entry.value));
    } catch (e, st) {
      errors.add(ElementDecodeError(
        index: index,
        value: entry,
        error: e,
        stackTrace: st,
      ));
      (logger ?? _logger).w(
        'Dropped malformed $context entry at index $index',
        e,
        st,
      );
    }
    index++;
  }
  return ElementDecodeResult(items: items, errors: errors);
}
