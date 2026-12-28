/// Builds an unambiguous Hive storage key from typed parts.
///
/// Every part is prefixed with its length, so a part that contains any
/// separator character can never make two different identities collide:
/// `['s1', 't10']` and `['s1_t1', '0']` produce different keys. The result
/// is an opaque storage key: no query may parse it back into its parts.
/// Look rows up by their typed fields instead.
String buildStorageKey(Iterable<String> parts) {
  final buffer = StringBuffer();
  for (final part in parts) {
    buffer
      ..write(part.length)
      ..write(':')
      ..write(part);
  }
  return buffer.toString();
}
