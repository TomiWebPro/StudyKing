import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';

const _page = ScrapedPage(
  content: 'cached content',
  metadata: PageMetadata(title: 'Cached title'),
);

/// Hand-written Hive box stand-in so the cache failure policy is testable
/// without Hive I/O. Only the members [HiveScrapeCache] uses are implemented.
class _FakeCacheBox implements Box<dynamic> {
  final Map<dynamic, dynamic> store = {};
  Object? throwOnNextGet;
  Object? throwOnNextPut;
  bool closed = false;

  @override
  bool get isOpen => !closed;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) {
    final error = throwOnNextGet;
    if (error != null) {
      throwOnNextGet = null;
      throw error;
    }
    return store[key] ?? defaultValue;
  }

  @override
  Future<void> put(dynamic key, dynamic value) async {
    final error = throwOnNextPut;
    if (error != null) {
      throwOnNextPut = null;
      throw error;
    }
    store[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    store.remove(key);
  }

  @override
  Iterable<dynamic> get keys => store.keys;

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    for (final key in keys) {
      store.remove(key);
    }
  }

  @override
  int get length => store.length;

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('PageMetadata', () {
    test('fromMap ignores blank strings', () {
      final m = PageMetadata.fromMap({
        'title': 'T',
        'description': '   ',
        'author': 'A',
      });
      expect(m.title, 'T');
      expect(m.description, isNull);
      expect(m.author, 'A');
    });

    test('toMap round-trips populated values', () {
      final m = PageMetadata(
        title: 'T',
        author: 'A',
        canonicalUrl: 'https://x.com',
      );
      final map = m.toMap();
      expect(map['title'], 'T');
      expect(map['author'], 'A');
      expect(map['canonicalUrl'], 'https://x.com');
      expect(PageMetadata.fromMap(map).title, 'T');
    });

    test('isEmpty is true when nothing is set', () {
      expect(const PageMetadata().isEmpty, isTrue);
      expect(const PageMetadata(title: 'x').isEmpty, isFalse);
    });

    test('copyWith overrides only provided fields', () {
      final m = const PageMetadata(title: 'T').copyWith(description: 'D');
      expect(m.title, 'T');
      expect(m.description, 'D');
    });
  });

  group('InMemoryScrapeCache', () {
    test('stores, retrieves and clears pages', () async {
      final cache = InMemoryScrapeCache();
      final page = ScrapedPage(
        content: 'c',
        metadata: const PageMetadata(title: 'T'),
      );
      await cache.put('u', page);

      final got = await cache.get('u');
      expect(got, isNotNull);
      expect(got!.content, 'c');
      expect(got.metadata.title, 'T');

      await cache.clear();
      expect(await cache.get('u'), isNull);
    });

    test('expires entries after the ttl', () async {
      final cache = InMemoryScrapeCache(ttl: Duration.zero);
      await cache.put('u', ScrapedPage(
        content: 'c',
        metadata: const PageMetadata(),
      ));
      // With a zero ttl the entry is immediately expired.
      expect(await cache.get('u'), isNull);
    });

    test('put evicts the soonest-expiring entries over the budget (#2591)',
        () async {
      final cache = InMemoryScrapeCache(maxEntries: 2);
      ScrapedPage page(String c) =>
          ScrapedPage(content: c, metadata: const PageMetadata());
      await cache.put('a', page('a'));
      await cache.put('b', page('b'));
      await cache.put('c', page('c'));

      expect(await cache.get('a'), isNull);
      expect((await cache.get('b'))?.content, 'b');
      expect((await cache.get('c'))?.content, 'c');
    });

    test('a zero entry cap disables writes (#2591)', () async {
      final cache = InMemoryScrapeCache(maxEntries: 0);
      await cache.put('u', _page);
      expect(await cache.get('u'), isNull);
    });
  });

  group('HiveScrapeCache failure policy', () {
    test('one transient write failure does not disable the cache', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      box.throwOnNextPut = HiveError('transient write failure');

      await cache.put('u', _page);

      await cache.put('u', _page);
      expect((await cache.get('u'))?.content, 'cached content');
    });

    test('non-map entry is dropped instead of poisoning the cache', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      box.store['u'] = 'garbage';

      expect(await cache.get('u'), isNull);
      expect(box.store.containsKey('u'), isFalse);
    });

    test('undecodable entry is dropped, not poisoning the cache', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      box.store['u'] = _page;
      box.throwOnNextGet = HiveError('adapter for type not found');

      expect(await cache.get('u'), isNull);
      expect(box.store.containsKey('u'), isFalse);

      await cache.put('u', _page);
      expect((await cache.get('u'))?.content, 'cached content');
    });

    test('one transient read failure does not disable the cache', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      box.throwOnNextGet = HiveError('transient read failure');

      expect(await cache.get('u'), isNull);

      await cache.put('u', _page);
      final got = await cache.get('u');
      expect(got, isNotNull);
      expect(got!.content, 'cached content');
      expect(got.metadata.title, 'Cached title');
    });

    test(
      'corrupt expiresAt entry is dropped instead of poisoning the cache',
      () async {
        final box = _FakeCacheBox();
        final cache = HiveScrapeCache(openBox: (_) async => box);
        box.store['u'] = {'expiresAt': 'not-an-int', 'content': 'x'};

        expect(await cache.get('u'), isNull);
        expect(box.store.containsKey('u'), isFalse);

        await cache.put('u', _page);
        expect((await cache.get('u'))?.content, 'cached content');
      },
    );

    test(
      'corrupt metadata entry is dropped instead of poisoning the cache',
      () async {
        final box = _FakeCacheBox();
        final cache = HiveScrapeCache(openBox: (_) async => box);
        box.store['u'] = {
          'expiresAt': DateTime.now()
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
          'metadata': 42,
          'content': 'x',
        };

        expect(await cache.get('u'), isNull);
        expect(box.store.containsKey('u'), isFalse);
      },
    );

    test('metadata map with non-string keys is dropped, not thrown', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      box.store['u'] = {
        'expiresAt': DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
        'metadata': {1: 'x'},
        'content': 'x',
      };

      expect(await cache.get('u'), isNull);
      expect(box.store.containsKey('u'), isFalse);
    });

    test('put prunes expired entries for other URLs (#2591)', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      final past = DateTime.now()
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      box.store['old'] = {'expiresAt': past, 'content': 'x'};

      await cache.put('new-url', _page);

      expect(box.store.containsKey('old'), isFalse);
      expect(box.store.containsKey('new-url'), isTrue);
    });

    test('put evicts the soonest-expiring entries over the budget (#2591)',
        () async {
      final box = _FakeCacheBox();
      final cache =
          HiveScrapeCache(maxEntries: 2, openBox: (_) async => box);
      Map<String, dynamic> entry(int expiresAtMs) => {
            'expiresAt': expiresAtMs,
            'content': 'x',
            'metadata': const PageMetadata().toMap(),
          };
      final now = DateTime.now().millisecondsSinceEpoch;
      box.store['a'] = entry(now + 1000);
      box.store['b'] = entry(now + 2000);

      await cache.put('c', _page);

      expect(box.store.containsKey('a'), isFalse);
      expect(box.store.containsKey('b'), isTrue);
      expect(box.store.containsKey('c'), isTrue);
      expect(box.length, 2);
    });

    test('a zero entry cap disables writes (#2591)', () async {
      final box = _FakeCacheBox();
      final cache =
          HiveScrapeCache(maxEntries: 0, openBox: (_) async => box);
      await cache.put('u', _page);
      expect(box.store.containsKey('u'), isFalse);
    });

    test('expired entry is deleted', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      box.store['u'] = {
        'expiresAt': DateTime.now()
            .subtract(const Duration(hours: 1))
            .millisecondsSinceEpoch,
        'content': 'x',
      };

      expect(await cache.get('u'), isNull);
      expect(box.store.containsKey('u'), isFalse);
    });

    test('dispose keeps the registry-owned default box open (#561)', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(openBox: (_) async => box);
      await cache.get('u');

      await cache.dispose();

      // The shared scrape-cache box must stay open so clearing study data
      // can empty it (#561). HiveInitializer owns its lifecycle.
      expect(box.closed, isFalse);
    });

    test('dispose closes a caller-owned custom box', () async {
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(boxName: 'custom_cache', openBox: (_) async => box);
      await cache.get('u');

      await cache.dispose();

      expect(box.closed, isTrue);
    });

    test('repeated failures pause retries until the pause expires', () async {
      var opens = 0;
      final cache = HiveScrapeCache(
        retryAfter: const Duration(minutes: 5),
        openBox: (_) async {
          opens++;
          throw HiveError('hive not initialised');
        },
      );

      await cache.get('u');
      await cache.get('u');
      await cache.get('u');
      expect(opens, 3);

      // Paused: no further box-open attempts (and no log spam).
      await cache.get('u');
      await cache.put('u', _page);
      expect(opens, 3);
    });

    test('after the pause the cache retries and can recover', () async {
      var opens = 0;
      final box = _FakeCacheBox();
      final cache = HiveScrapeCache(
        retryAfter: Duration.zero,
        openBox: (_) async {
          opens++;
          if (opens <= 3) throw HiveError('transient hive failure');
          return box;
        },
      );

      await cache.get('u');
      await cache.get('u');
      await cache.get('u');
      expect(opens, 3);

      await cache.put('u', _page);
      expect(opens, 4);
      expect((await cache.get('u'))?.content, 'cached content');
    });
  });
}
