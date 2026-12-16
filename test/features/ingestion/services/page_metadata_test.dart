import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';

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
  });

  group('HiveScrapeCache eviction', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sk_scrape_cache_test');
      Hive.init(tempDir.path);
    });

    tearDown(() async {
      await Hive.close();
      await tempDir.delete(recursive: true);
    });

    Future<Box<dynamic>> openBox(String name) => Hive.openBox<dynamic>(name);

    test('put prunes expired entries so the box stays bounded', () async {
      const boxName = 'scrape_cache_prune';
      final box = await openBox(boxName);
      final expiredAt = DateTime.now()
          .subtract(const Duration(minutes: 1))
          .millisecondsSinceEpoch;
      await box.put(
          'expired-1', {'content': 'a', 'metadata': {}, 'expiresAt': expiredAt});
      await box.put(
          'expired-2', {'content': 'b', 'metadata': {}, 'expiresAt': expiredAt});
      await box.put('fresh', {
        'content': 'c',
        'metadata': {},
        'expiresAt': DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      });

      final cache = HiveScrapeCache(
        boxName: boxName,
        maxEntries: 10,
        openBox: openBox,
      );
      await cache.put(
          'new', ScrapedPage(content: 'n', metadata: const PageMetadata()));

      expect(box.containsKey('expired-1'), isFalse);
      expect(box.containsKey('expired-2'), isFalse);
      expect(box.containsKey('fresh'), isTrue);
      expect(box.containsKey('new'), isTrue);
      expect(box.length, lessThanOrEqualTo(10));
      await cache.dispose();
    });

    test('put evicts the oldest entries over the max-entries budget', () async {
      const boxName = 'scrape_cache_budget';
      final box = await openBox(boxName);
      final now = DateTime.now().millisecondsSinceEpoch;
      await box.put(
          'oldest', {'content': 'a', 'metadata': {}, 'expiresAt': now + 1000});
      await box.put(
          'middle', {'content': 'b', 'metadata': {}, 'expiresAt': now + 2000});

      final cache = HiveScrapeCache(
        boxName: boxName,
        maxEntries: 2,
        openBox: openBox,
      );
      await cache.put(
          'newest', ScrapedPage(content: 'n', metadata: const PageMetadata()));

      // The soonest-expiring entry is evicted first.
      expect(box.containsKey('oldest'), isFalse);
      expect(box.containsKey('middle'), isTrue);
      expect(box.containsKey('newest'), isTrue);
      expect(box.length, 2);
      await cache.dispose();
    });
  });

}
