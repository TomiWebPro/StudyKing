import 'package:studyking/core/data/bounded_ttl_cache.dart';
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
/// when a persistent cache is unavailable. Bounded by the same shared policy
/// as the Hive cache (#2591, #499), so the fallback cannot grow without
/// bound either.
class InMemoryScrapeCache implements ScrapeCache {
  final Duration ttl;
  final BoundedTtlCache _bounded;
  final Map<String, Map<dynamic, dynamic>> _entries = {};

  InMemoryScrapeCache({
    this.ttl = const Duration(hours: 24),
    int maxEntries = BoundedTtlCache.defaultMaxEntries,
    DateTime Function()? clock,
  }) : _bounded = BoundedTtlCache(maxEntries: maxEntries, clock: clock);

  @override
  Future<ScrapedPage?> get(String url) async {
    final entry = _entries[url];
    if (entry == null) return null;
    final page = entry['page'];
    if (page is! ScrapedPage ||
        BoundedTtlCache.isExpiredEntry(entry, _bounded.nowMs)) {
      _entries.remove(url);
      return null;
    }
    return page;
  }

  @override
  Future<void> put(String url, ScrapedPage page) async {
    // An entry cap of zero disables writes (same policy as
    // LlmResponseCache and BoundedTtlCache.isDisabled).
    if (_bounded.isDisabled) return;
    final nowMs = _bounded.nowMs;
    for (final key in _bounded.keysToEvictForInsert(_entries, url, nowMs)) {
      _entries.remove(key);
    }
    _entries[url] = {
      'page': page,
      'expiresAt': nowMs + ttl.inMilliseconds,
      'createdAt': BoundedTtlCache.nextCreatedAtMs(_entries, nowMs),
    };
  }

  @override
  Future<void> clear() async => _entries.clear();
}

/// Hive-backed persistent cache with a time-to-live, bounded by the shared
/// [BoundedTtlCache] policy (#2591, #499): every write prunes expired entries
/// and evicts the oldest entries so the box stays bounded during the session,
/// eviction is deterministic in write order under an injected clock, and a
/// transient failure never disables the cache permanently - the next
/// operation retries. Corrupt entries are quarantined instead of replayed.
class HiveScrapeCache implements ScrapeCache {
  static final Logger _logger = const Logger('HiveScrapeCache');

  /// Upper bound on stored pages so the cache cannot grow without bound.
  static const int defaultMaxEntries = BoundedTtlCache.defaultMaxEntries;

  final String boxName;
  final Duration ttl;
  final int maxEntries;
  final BoundedTtlCache _bounded;
  final Future<Box> Function(String name) _openBox;

  Box? _box;

  HiveScrapeCache({
    this.boxName = 'web_scraper_cache',
    this.ttl = const Duration(hours: 24),
    this.maxEntries = defaultMaxEntries,
    DateTime Function()? clock,
    Future<Box> Function(String name)? openBox,
  }) : _bounded = BoundedTtlCache(maxEntries: maxEntries, clock: clock),
       _openBox = openBox ?? HiveInitializer.box<dynamic>;

  /// Opens (or reopens) the box. A failed open is not sticky (#499): the
  /// next operation tries again instead of the cache being disabled for the
  /// rest of the process.
  Future<Box> _ensureBox() async {
    final cached = _box;
    if (cached != null && cached.isOpen) return cached;
    final box = await _openBox(boxName);
    _box = box;
    return box;
  }

  void _logFailure(String message, Object error, StackTrace stackTrace) {
    _logger.w(message, error, stackTrace);
  }

  @override
  Future<ScrapedPage?> get(String url) {
    return _bounded.attempt<ScrapedPage>(
      operation: 'Scrape cache read',
      log: _logFailure,
      action: () async {
        final box = await _ensureBox();
        final raw = box.get(url);
        if (raw == null) return null;
        if (raw is! Map) {
          // Structurally corrupt entry: quarantine it, never replay it.
          await box.delete(url);
          _logger.w('Quarantined corrupt scrape-cache entry');
          return null;
        }
        if (BoundedTtlCache.isExpiredEntry(raw, _bounded.nowMs)) {
          await box.delete(url);
          return null;
        }
        final metaRaw = raw['metadata'];
        if (metaRaw != null && metaRaw is! Map) {
          await box.delete(url);
          _logger.w('Quarantined scrape-cache entry with corrupt metadata');
          return null;
        }
        final meta = metaRaw is Map
            ? PageMetadata.fromMap(Map<String, dynamic>.from(metaRaw))
            : const PageMetadata();
        return ScrapedPage(
          content: (raw['content'] as String?) ?? '',
          metadata: meta,
          fromCache: true,
        );
      },
    );
  }

  @override
  Future<void> put(String url, ScrapedPage page) async {
    // An entry cap of zero disables writes (same policy as
    // LlmResponseCache and BoundedTtlCache.isDisabled).
    if (_bounded.isDisabled) return;
    await _bounded.attempt<void>(
      operation: 'Scrape cache write',
      log: _logFailure,
      action: () async {
        final box = await _ensureBox();
        final nowMs = _bounded.nowMs;
        final snapshot = box.toMap();
        final keysToDelete = _bounded.keysToEvictForInsert(
          snapshot,
          url,
          nowMs,
        );
        final createdAt = BoundedTtlCache.nextCreatedAtMs(snapshot, nowMs);
        // Invoke both operations before awaiting either: Hive applies them to
        // its in-memory map synchronously, so the next snapshot stays
        // consistent with this write.
        final deleteFuture = keysToDelete.isEmpty
            ? null
            : box.deleteAll(keysToDelete);
        final putFuture = box.put(url, {
          'content': page.content,
          'metadata': page.metadata.toMap(),
          'expiresAt': nowMs + ttl.inMilliseconds,
          'createdAt': createdAt,
        });
        await deleteFuture;
        await putFuture;
      },
    );
  }

  @override
  Future<void> clear() async {
    await _bounded.attempt<void>(
      operation: 'Scrape cache clear',
      log: _logFailure,
      action: () async {
        final box = await _ensureBox();
        await box.clear();
      },
    );
  }

  Future<void> dispose() async {
    try {
      await _box?.close();
    } catch (e) {
      _logger.w('Scrape cache close failed', e);
    }
  }
}
