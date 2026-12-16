import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/utils/logger.dart';

/// Metadata extracted from a fetched web page.
class PageMetadata {
  final String? title;
  final String? description;
  final String? author;
  final String? publicationDate;
  final String? siteName;
  final String? canonicalUrl;

  const PageMetadata({
    this.title,
    this.description,
    this.author,
    this.publicationDate,
    this.siteName,
    this.canonicalUrl,
  });

  factory PageMetadata.fromMap(Map<String, dynamic> map) {
    String? str(String key) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      return null;
    }

    return PageMetadata(
      title: str('title'),
      description: str('description'),
      author: str('author'),
      publicationDate: str('publicationDate'),
      siteName: str('siteName'),
      canonicalUrl: str('canonicalUrl'),
    );
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'description': description,
        'author': author,
        'publicationDate': publicationDate,
        'siteName': siteName,
        'canonicalUrl': canonicalUrl,
      };

  PageMetadata copyWith({
    String? title,
    String? description,
    String? author,
    String? publicationDate,
    String? siteName,
    String? canonicalUrl,
  }) {
    return PageMetadata(
      title: title ?? this.title,
      description: description ?? this.description,
      author: author ?? this.author,
      publicationDate: publicationDate ?? this.publicationDate,
      siteName: siteName ?? this.siteName,
      canonicalUrl: canonicalUrl ?? this.canonicalUrl,
    );
  }

  bool get isEmpty =>
      title == null &&
      description == null &&
      author == null &&
      publicationDate == null &&
      siteName == null &&
      canonicalUrl == null;
}

/// The result of scraping a web page: cleaned main content plus metadata.
class ScrapedPage {
  final String content;
  final PageMetadata metadata;
  final bool fromCache;

  const ScrapedPage({
    required this.content,
    required this.metadata,
    this.fromCache = false,
  });

  ScrapedPage copyWith({
    String? content,
    PageMetadata? metadata,
    bool? fromCache,
  }) {
    return ScrapedPage(
      content: content ?? this.content,
      metadata: metadata ?? this.metadata,
      fromCache: fromCache ?? this.fromCache,
    );
  }
}

/// Abstraction over a cache for scraped pages so the scraper can be tested
/// without Hive and without performing real network calls.
abstract class ScrapeCache {
  Future<ScrapedPage?> get(String url);
  Future<void> put(String url, ScrapedPage page);
  Future<void> clear();
}

/// In-memory cache used for offline/deterministic tests and as a fallback
/// when a persistent cache is unavailable.
class InMemoryScrapeCache implements ScrapeCache {
  final Duration ttl;
  final Map<String, _CacheEntry> _entries = {};

  InMemoryScrapeCache({this.ttl = const Duration(hours: 24)});

  @override
  Future<ScrapedPage?> get(String url) async {
    final entry = _entries[url];
    if (entry == null) return null;
    if (!DateTime.now().isBefore(entry.expiresAt)) {
      _entries.remove(url);
      return null;
    }
    return entry.page;
  }

  @override
  Future<void> put(String url, ScrapedPage page) async {
    _entries[url] = _CacheEntry(
      page: page,
      expiresAt: DateTime.now().add(ttl),
    );
  }

  @override
  Future<void> clear() async => _entries.clear();
}

class _CacheEntry {
  final ScrapedPage page;
  final DateTime expiresAt;
  _CacheEntry({required this.page, required this.expiresAt});
}

/// Hive-backed persistent cache with a time-to-live. Any failure (e.g. Hive
/// not initialised in the current environment) is logged and the cache is
/// transparently disabled so scraping still works.
class HiveScrapeCache implements ScrapeCache {
  static final Logger _logger = const Logger('HiveScrapeCache');

  /// Upper bound on stored pages so the cache cannot grow without bound.
  static const int defaultMaxEntries = 50;

  final String boxName;
  final Duration ttl;
  final int maxEntries;
  final Future<Box> Function(String name) _openBox;

  Box? _box;
  bool _unavailable = false;

  HiveScrapeCache({
    this.boxName = 'web_scraper_cache',
    this.ttl = const Duration(hours: 24),
    this.maxEntries = defaultMaxEntries,
    Future<Box> Function(String name)? openBox,
  }) : _openBox = openBox ?? HiveInitializer.box<dynamic>;

  Future<Box> _ensureBox() async {
    if (_unavailable) throw StateError('cache unavailable');
    if (_box != null && _box!.isOpen) return _box!;
    _box = await _openBox(boxName);
    return _box!;
  }

  @override
  Future<ScrapedPage?> get(String url) async {
    try {
      final box = await _ensureBox();
      final raw = box.get(url);
      if (raw is! Map) return null;
      final expiresAt = raw['expiresAt'] as int?;
      if (expiresAt != null &&
          DateTime.now().millisecondsSinceEpoch >= expiresAt) {
        await box.delete(url);
        return null;
      }
      final metaRaw = raw['metadata'];
      final meta = metaRaw is Map
          ? PageMetadata.fromMap(Map<String, dynamic>.from(metaRaw))
          : const PageMetadata();
      return ScrapedPage(
        content: (raw['content'] as String?) ?? '',
        metadata: meta,
        fromCache: true,
      );
    } catch (e) {
      _unavailable = true;
      _logger.w('Scrape cache read failed; disabling cache', e);
      return null;
    }
  }

  @override
  Future<void> put(String url, ScrapedPage page) async {
    try {
      final box = await _ensureBox();
      await _pruneExpired(box);
      await box.put(url, {
        'content': page.content,
        'metadata': page.metadata.toMap(),
        'expiresAt': DateTime.now().add(ttl).millisecondsSinceEpoch,
      });
      await _enforceBudget(box);
    } catch (e) {
      _unavailable = true;
      _logger.w('Scrape cache write failed; disabling cache', e);
    }
  }

  /// Removes every entry whose TTL has elapsed so expired pages do not
  /// accumulate in Hive forever (#2591).
  Future<void> _pruneExpired(Box box) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final expired = <String>[];
    for (final key in box.keys) {
      if (key is! String) continue;
      final raw = box.get(key);
      final expiresAt = raw is Map ? raw['expiresAt'] : null;
      if (expiresAt is int && now >= expiresAt) expired.add(key);
    }
    if (expired.isEmpty) return;
    await box.deleteAll(expired);
    _logger.d('Pruned ${expired.length} expired scrape-cache entries');
  }

  /// Evicts the soonest-expiring (oldest) entries until the box is back
  /// within [maxEntries].
  Future<void> _enforceBudget(Box box) async {
    final excess = box.length - maxEntries;
    if (excess <= 0) return;
    final oldestFirst = <MapEntry<String, int>>[];
    for (final key in box.keys) {
      if (key is! String) continue;
      final raw = box.get(key);
      final expiresAt = raw is Map && raw['expiresAt'] is int
          ? raw['expiresAt'] as int
          : 0; // Entries without an expiry are evicted first.
      oldestFirst.add(MapEntry(key, expiresAt));
    }
    oldestFirst.sort((a, b) => a.value.compareTo(b.value));
    final victims = oldestFirst.take(excess).map((e) => e.key).toList();
    if (victims.isEmpty) return;
    await box.deleteAll(victims);
    _logger.d(
      'Evicted ${victims.length} scrape-cache entries over the $maxEntries-entry budget',
    );
  }

  @override
  Future<void> clear() async {
    try {
      final box = await _ensureBox();
      await box.clear();
    } catch (e) {
      _logger.w('Scrape cache clear failed', e);
    }
  }

  Future<void> dispose() async {
    try {
      await _box?.close();
    } catch (e) {
      _logger.w('Scrape cache close failed', e);
    }
  }
}
