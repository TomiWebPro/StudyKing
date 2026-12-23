import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/bounded_ttl_cache.dart';

void main() {
  group('BoundedTtlCache', () {
    late DateTime frozen;
    DateTime clock() => frozen;

    setUp(() {
      frozen = DateTime.utc(2026, 1, 1, 12);
    });

    Map<dynamic, dynamic> snapshot(
      Map<String, Map<dynamic, dynamic>> entries,
    ) => Map<dynamic, dynamic>.from(entries);

    test('injected clock drives expiry instead of the wall clock', () {
      final cache = BoundedTtlCache(maxEntries: 5, clock: clock);
      expect(cache.nowMs, frozen.millisecondsSinceEpoch);

      frozen = frozen.add(const Duration(hours: 1));
      expect(cache.nowMs, frozen.millisecondsSinceEpoch);
    });

    test('createdAt is monotonic even with a frozen clock', () {
      final entries = <String, Map<dynamic, dynamic>>{};
      final first = BoundedTtlCache.nextCreatedAtMs(
        snapshot(entries),
        frozen.millisecondsSinceEpoch,
      );
      entries['a'] = {'expiresAt': 1, 'createdAt': first};
      final second = BoundedTtlCache.nextCreatedAtMs(
        snapshot(entries),
        frozen.millisecondsSinceEpoch,
      );
      entries['b'] = {'expiresAt': 1, 'createdAt': second};

      expect(second, greaterThan(first));
    });

    test('expired and corrupt entries are evicted before live ones', () {
      final nowMs = frozen.millisecondsSinceEpoch;
      final entries = <String, Map<dynamic, dynamic>>{
        'live': {'expiresAt': nowMs + 1000, 'createdAt': 1},
        'expired': {'expiresAt': nowMs - 1, 'createdAt': 2},
        'corrupt': {},
      };
      final victims = BoundedTtlCache.expiredKeys(snapshot(entries), nowMs);
      expect(victims, containsAll(<String>['expired', 'corrupt']));
      expect(victims, isNot(contains('live')));
    });

    test('oldest live entry is evicted deterministically by write order', () {
      final nowMs = frozen.millisecondsSinceEpoch;
      final entries = <String, Map<dynamic, dynamic>>{
        'a': {'expiresAt': nowMs + 10, 'createdAt': 1},
        'b': {'expiresAt': nowMs + 20, 'createdAt': 2},
      };
      final bounded = BoundedTtlCache(maxEntries: 2, clock: clock);
      final victims = bounded.keysToEvictForInsert(
        snapshot(entries),
        'c',
        nowMs,
      );
      expect(victims, <String>['a']);
    });

    test('overwriting an existing key does not evict another entry', () {
      final nowMs = frozen.millisecondsSinceEpoch;
      final entries = <String, Map<dynamic, dynamic>>{
        'a': {'expiresAt': nowMs + 10, 'createdAt': 1},
        'b': {'expiresAt': nowMs + 20, 'createdAt': 2},
      };
      final bounded = BoundedTtlCache(maxEntries: 2, clock: clock);
      expect(
        bounded.keysToEvictForInsert(snapshot(entries), 'a', nowMs),
        isEmpty,
      );
    });

    test('legacy entries without createdAt order by expiresAt', () {
      final nowMs = frozen.millisecondsSinceEpoch;
      final entries = <String, Map<dynamic, dynamic>>{
        'late': {'expiresAt': nowMs + 2000},
        'early': {'expiresAt': nowMs + 1000},
      };
      final bounded = BoundedTtlCache(maxEntries: 2, clock: clock);
      expect(
        bounded.keysToEvictForInsert(snapshot(entries), 'new', nowMs),
        <String>['early'],
      );
    });

    test('byte cap only applies when configured', () {
      expect(
        BoundedTtlCache(maxEntries: 1).exceedsEntryByteCap(1 << 30),
        isFalse,
      );
      final capped = BoundedTtlCache(maxEntries: 1, maxEntryBytes: 10);
      expect(capped.exceedsEntryByteCap(10), isFalse);
      expect(capped.exceedsEntryByteCap(11), isTrue);
    });

    test('a failed attempt is logged but does not disable the cache', () async {
      final bounded = BoundedTtlCache(maxEntries: 1, clock: clock);
      final logs = <String>[];
      var calls = 0;

      Future<int?> flaky() async {
        calls++;
        if (calls == 1) throw StateError('transient box failure');
        return 42;
      }

      final first = await bounded.attempt<int>(
        operation: 'read',
        action: flaky,
        log: (message, error, stackTrace) => logs.add(message),
      );
      expect(first, isNull);
      expect(logs, hasLength(1));

      final second = await bounded.attempt<int>(
        operation: 'read',
        action: flaky,
        log: (message, error, stackTrace) => logs.add(message),
      );
      expect(second, 42, reason: 'the next call retries the store');
      expect(calls, 2);
    });

    test('entry cap of zero disables writes through isDisabled', () {
      expect(BoundedTtlCache(maxEntries: 0).isDisabled, isTrue);
      expect(BoundedTtlCache(maxEntries: 1).isDisabled, isFalse);
    });
  });
}
