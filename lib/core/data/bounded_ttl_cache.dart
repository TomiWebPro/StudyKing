/// The one bounded TTL-cache policy shared by every cache in the app.
///
/// Caches keep entries as maps carrying an `expiresAt` epoch-millisecond
/// timestamp and, written by this policy, a strictly increasing `createdAt`
/// stamp. The policy is:
///
/// - **Entry cap enforced on write:** every write first prunes expired
///   entries, then evicts the oldest live entries, so the store stays bounded
///   during the session and not only at launch.
/// - **Deterministic write-order eviction:** the oldest entry is decided by
///   `createdAt`, which is monotonic even when the clock is frozen or two
///   writes share a millisecond. Legacy entries without `createdAt` fall back
///   to `expiresAt`, so an old box still evicts soonest-expiring first.
/// - **Injected clock:** TTL and eviction are computed from [nowMs], so tests
///   are deterministic under a frozen clock.
/// - **One error policy:** through [attempt], a failed operation is logged and
///   behaves as a miss/no-op; the cache is never permanently disabled by a
///   transient failure, and the next operation retries the store (#499).
///   Structurally corrupt entries are reported by [expiredKeys] as evictable,
///   i.e. quarantined (deleted) instead of thrown.
///
/// `HiveScrapeCache`, `InMemoryScrapeCache` and `LlmResponseCache` all use
/// this class instead of hand-rolling their own eviction.
class BoundedTtlCache {
  BoundedTtlCache({
    required this.maxEntries,
    this.maxEntryBytes = 0,
    DateTime Function()? clock,
  }) : assert(maxEntries >= 0, 'maxEntries must not be negative'),
       assert(maxEntryBytes >= 0, 'maxEntryBytes must not be negative'),
       _clock = clock ?? DateTime.now;

  /// Default entry budget for caches that do not configure their own.
  static const int defaultMaxEntries = 50;

  /// Maximum number of entries retained.
  final int maxEntries;

  /// Entries encoded as more than this many bytes are skipped. Zero disables
  /// the byte cap.
  final int maxEntryBytes;

  final DateTime Function() _clock;

  /// Current epoch milliseconds from the injected clock.
  int get nowMs => _clock().millisecondsSinceEpoch;

  /// Whether the entry cap disables writes entirely.
  bool get isDisabled => maxEntries <= 0;

  /// Whether an entry of [bytes] bytes may be stored under the byte cap.
  bool exceedsEntryByteCap(int bytes) =>
      maxEntryBytes > 0 && bytes > maxEntryBytes;

  /// Ordering timestamp of [entry]: `createdAt` when present, else the
  /// entry's `expiresAt` (legacy shape), else 0.
  static int createdAtMs(Map<dynamic, dynamic> entry) {
    final createdAt = entry['createdAt'];
    if (createdAt is int) return createdAt;
    final expiresAt = entry['expiresAt'];
    return expiresAt is int ? expiresAt : 0;
  }

  /// Whether [entry] can no longer be served at [nowMs]. Entries without an
  /// integer `expiresAt` are unusable and therefore expired.
  static bool isExpiredEntry(Map<dynamic, dynamic> entry, int nowMs) {
    final expiresAt = entry['expiresAt'];
    return expiresAt is! int || expiresAt <= nowMs;
  }

  /// Keys to delete before anything else: expired entries and structurally
  /// corrupt values (not a map). Corrupt entries are quarantined rather than
  /// replayed or thrown (#499).
  static List<dynamic> expiredKeys(Map<dynamic, dynamic> snapshot, int nowMs) {
    final expired = <dynamic>[];
    for (final entry in snapshot.entries) {
      final value = entry.value;
      if (value is! Map || isExpiredEntry(value, nowMs)) {
        expired.add(entry.key);
      }
    }
    return expired;
  }

  /// Ordering timestamp for a write happening at [nowMs]: strictly greater
  /// than every `createdAt` already stored. Two writes in the same
  /// millisecond (or with a frozen injected clock) therefore still order by
  /// insertion instead of tying and being evicted by the store's arbitrary
  /// key iteration order.
  static int nextCreatedAtMs(Map<dynamic, dynamic> snapshot, int nowMs) {
    var next = nowMs;
    for (final value in snapshot.values) {
      if (value is! Map) continue;
      final createdAt = createdAtMs(value);
      if (createdAt >= next) next = createdAt + 1;
    }
    return next;
  }

  /// Keys of the [count] oldest entries, oldest `createdAt` first. Entries
  /// written through this policy carry strictly increasing stamps; store
  /// iteration order only breaks ties between legacy entries and is stable
  /// for a given store state.
  static List<dynamic> oldestKeys(
    Map<dynamic, dynamic> snapshot,
    int count, {
    Set<dynamic> exclude = const <dynamic>{},
  }) {
    if (count <= 0) return const <dynamic>[];
    final indexed = <({int index, dynamic key, int createdAt})>[];
    var index = 0;
    for (final entry in snapshot.entries) {
      final value = entry.value;
      if (!exclude.contains(entry.key) && value is Map) {
        indexed.add((
          index: index,
          key: entry.key,
          createdAt: createdAtMs(value),
        ));
      }
      index++;
    }
    indexed.sort((a, b) {
      final byAge = a.createdAt.compareTo(b.createdAt);
      return byAge != 0 ? byAge : a.index.compareTo(b.index);
    });
    return indexed.take(count).map((entry) => entry.key).toList();
  }

  /// Keys to remove before inserting [insertingKey]: every expired entry,
  /// plus enough oldest live entries to keep the store within [maxEntries]
  /// after the insert. Overwriting an existing key does not count as a new
  /// entry and never evicts itself.
  List<dynamic> keysToEvictForInsert(
    Map<dynamic, dynamic> snapshot,
    dynamic insertingKey,
    int nowMs,
  ) {
    final keysToDelete = expiredKeys(
      snapshot,
      nowMs,
    ).where((key) => key != insertingKey).toList();
    final remaining = snapshot.length - keysToDelete.length;
    final projected = remaining + (snapshot.containsKey(insertingKey) ? 0 : 1);
    if (projected > maxEntries) {
      keysToDelete.addAll(
        oldestKeys(
          snapshot,
          projected - maxEntries,
          exclude: {...keysToDelete.toSet(), insertingKey},
        ),
      );
    }
    return keysToDelete;
  }

  /// The single error policy shared by every cache: run one cache operation
  /// and, on failure, log it and return null (a miss / no-op).
  ///
  /// The cache is never disabled permanently: the next operation tries the
  /// underlying store again, so a transient Hive failure cannot silence the
  /// cache for the rest of the process (#499).
  Future<T?> attempt<T>({
    required String operation,
    required Future<T?> Function() action,
    required void Function(String message, Object error, StackTrace stackTrace)
    log,
  }) async {
    try {
      return await action();
    } catch (e, stackTrace) {
      log(
        '$operation failed; the cache stays enabled and retries on the next call',
        e,
        stackTrace,
      );
      return null;
    }
  }
}
