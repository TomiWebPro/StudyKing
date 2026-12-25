import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/errors/result.dart';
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

/// Opens the Hive box a [HiveScrapeCache] stores entries in.
typedef ScrapeBoxOpener = Future<Box<dynamic>> Function(String name);

/// Hive-backed persistent cache with a time-to-live.
///
/// A storage failure stays local to the call: reads return null, writes are
/// skipped and scraping still works. The cache is never permanently disabled
/// by one error - after [HiveScrapeCache.retryAfter] consecutive-failure
/// pauses it retries, and any success resets the counter. Corrupt entries are
/// deleted instead of poisoning every later read.
class HiveScrapeCache implements ScrapeCache {
  static final Logger _logger = const Logger('HiveScrapeCache');

  /// Consecutive storage failures before the cache pauses instead of
  /// retrying (and logging) on every call.
  static const int _maxConsecutiveFailures = 3;

  final String boxName;
  final Duration ttl;
  final Duration retryAfter;
  final ScrapeBoxOpener _openBox;

  Box? _box;
  int _consecutiveFailures = 0;
  DateTime? _pausedUntil;
  bool _disposed = false;

  HiveScrapeCache({
    this.boxName = HiveBoxNames.webScraperCache,
    this.ttl = const Duration(hours: 24),
    this.retryAfter = const Duration(minutes: 5),
    ScrapeBoxOpener? openBox,
  }) : _openBox = openBox ?? _defaultOpenBox;

  static Future<Box<dynamic>> _defaultOpenBox(String name) =>
      HiveInitializer.box<Map>(name);

  /// The cache box, or null when the cache is disposed or paused after
  /// repeated storage failures - callers then skip the operation instead of
  /// treating it as a fresh failure.
  Future<Box?> _ensureBox() async {
    if (_disposed) {
      _logger.w('Scrape cache disposed; skipping operation');
      return null;
    }
    final pausedUntil = _pausedUntil;
    if (pausedUntil != null) {
      if (DateTime.now().isBefore(pausedUntil)) {
        return null;
      }
      // Retry window elapsed: start a fresh attempt.
      _pausedUntil = null;
      _consecutiveFailures = 0;
    }
    if (_box != null && _box!.isOpen) return _box;
    final box = await _openBox(boxName);
    if (_disposed) {
      await box.close();
      _logger.w('Scrape cache disposed while opening its box; closed it');
      return null;
    }
    _box = box;
    return box;
  }

  void _recordFailure(String operation, Object error) {
    final now = DateTime.now();
    final pausedUntil = _pausedUntil;
    if (pausedUntil != null && now.isBefore(pausedUntil)) {
      // Already paused: do not count, extend the pause or repeat the log
      // for calls made while waiting for the retry window.
      return;
    }
    _consecutiveFailures++;
    if (_consecutiveFailures >= _maxConsecutiveFailures) {
      _pausedUntil = now.add(retryAfter);
      _logger.w(
        'Scrape cache $operation failed $_consecutiveFailures times in a row; '
        'pausing for ${retryAfter.inSeconds}s',
        error,
      );
    } else {
      _logger.w('Scrape cache $operation failed; retrying on next call', error);
    }
  }

  void _recordSuccess() {
    _consecutiveFailures = 0;
    _pausedUntil = null;
  }

  /// Quarantines one entry. A successful delete also counts as a healthy
  /// box; a failed delete is recorded as a storage failure.
  Future<void> _dropCorruptEntry(Box box, String url, Object error) async {
    _logger.w('Dropping corrupt scrape cache entry for $url', error);
    try {
      await box.delete(url);
      _recordSuccess();
    } catch (e) {
      _logger.w('Could not delete corrupt scrape cache entry', e);
      _recordFailure('delete', e);
    }
  }

  /// Decodes one stored entry. Returns a failed [Result] when the entry does
  /// not match the written schema so the caller can quarantine it.
  Result<ScrapedPage> _decodeEntry(Map raw) {
    final expiresAt = raw['expiresAt'];
    if (expiresAt is! int) {
      return Result.failure('missing or invalid expiresAt');
    }
    final content = raw['content'];
    if (content != null && content is! String) {
      return Result.failure('invalid content');
    }
    final metaRaw = raw['metadata'];
    final PageMetadata metadata;
    if (metaRaw == null) {
      metadata = const PageMetadata();
    } else if (metaRaw is Map) {
      try {
        metadata = PageMetadata.fromMap(Map<String, dynamic>.from(metaRaw));
      } catch (e) {
        return Result.failure('invalid metadata: $e');
      }
    } else {
      return Result.failure('invalid metadata');
    }
    return Result.success(
      ScrapedPage(
        content: content as String? ?? '',
        metadata: metadata,
        fromCache: true,
      ),
    );
  }

  @override
  Future<ScrapedPage?> get(String url) async {
    final Box box;
    try {
      final opened = await _ensureBox();
      if (opened == null) return null;
      box = opened;
    } catch (e) {
      _recordFailure('read', e);
      return null;
    }

    dynamic raw;
    try {
      raw = box.get(url);
    } catch (e) {
      // A stored value can fail to decode (e.g. its Hive adapter was
      // removed). Quarantine it so one bad entry cannot poison every read.
      await _dropCorruptEntry(box, url, e);
      return null;
    }

    if (raw == null) {
      _recordSuccess();
      return null;
    }
    if (raw is! Map) {
      await _dropCorruptEntry(
        box,
        url,
        FormatException('not a map (${raw.runtimeType})'),
      );
      return null;
    }

    final ScrapedPage page;
    final decoded = _decodeEntry(raw);
    if (decoded.isFailure) {
      await _dropCorruptEntry(
        box,
        url,
        FormatException(decoded.error ?? 'invalid cache entry'),
      );
      return null;
    }
    page = decoded.data as ScrapedPage;

    final expiresAt = raw['expiresAt'] as int;
    if (DateTime.now().millisecondsSinceEpoch >= expiresAt) {
      try {
        await box.delete(url);
      } catch (e) {
        _recordFailure('read', e);
      }
      return null;
    }
    _recordSuccess();
    return page;
  }

  @override
  Future<void> put(String url, ScrapedPage page) async {
    try {
      final box = await _ensureBox();
      if (box == null) return;
      await box.put(url, {
        'content': page.content,
        'metadata': page.metadata.toMap(),
        'expiresAt': DateTime.now().add(ttl).millisecondsSinceEpoch,
      });
      _recordSuccess();
    } catch (e) {
      _recordFailure('write', e);
    }
  }

  @override
  Future<void> clear() async {
    try {
      final box = await _ensureBox();
      if (box == null) return;
      await box.clear();
      _recordSuccess();
    } catch (e) {
      _recordFailure('clear', e);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    final box = _box;
    _box = null;
    // The registry owns the shared scrape-cache box. Clearing study data
    // needs it open, so leave it to HiveInitializer's lifecycle (#561).
    if (boxName == HiveBoxNames.webScraperCache) return;
    try {
      await box?.close();
    } catch (e) {
      _logger.w('Scrape cache close failed', e);
    }
  }
}
