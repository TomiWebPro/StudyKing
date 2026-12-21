import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart' show rootBundle;
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:pdf/widgets.dart' as pw;

import 'logger.dart';

/// Unicode fallback fonts for every exported PDF (#2000).
///
/// The pdf package's default Helvetica is a Type1 font limited to
/// U+0000-U+00FF; without a fallback every other rune (CJK, Arabic, ...)
/// is silently drawn as a placeholder box while the export still reports
/// success. Helvetica stays the base font so Latin-only documents keep
/// their current output, and the bundled TrueType fonts are used only for
/// runes the base font cannot render.
class PdfFonts {
  static const arabicAsset = 'assets/fonts/NotoSansArabic-Regular.ttf';
  static const cjkAsset = 'assets/fonts/DroidSansFallbackFull.ttf';

  static final Logger _logger = const Logger('PdfFonts');

  static pw.ThemeData? _theme;
  static Future<pw.ThemeData>? _loading;

  /// Loads the fallback fonts once successfully and returns the PDF
  /// document theme. A failed load is not cached: the next call retries.
  static Future<pw.ThemeData> theme() {
    final cached = _theme;
    // SynchronousFuture: awaiting it schedules no microtask, so a theme
    // loaded outside the caller's zone (e.g. in a test's setUpAll) is
    // still usable inside testWidgets' fake-async zone.
    if (cached != null) return SynchronousFuture(cached);
    return _loading ??= _loadAndCache();
  }

  static Future<pw.ThemeData> _loadAndCache() async {
    try {
      final value = await _load();
      _theme = value;
      return value;
    } catch (error, stack) {
      // Do not memoize a failed load: a transient bundle error would
      // otherwise fail every later PDF export for the rest of the process.
      _loading = null;
      _logger.w(
        'Failed to load PDF fallback fonts; next call retries',
        error,
        stack,
      );
      rethrow;
    }
  }

  static Future<pw.ThemeData> _load() async {
    final fallback = <pw.Font>[
      // More specific scripts first: the fallback list is searched in
      // order and the CJK font has no Arabic glyphs anyway.
      pw.Font.ttf(await rootBundle.load(arabicAsset)),
      pw.Font.ttf(await rootBundle.load(cjkAsset)),
    ];
    return pw.ThemeData.withFont(fontFallback: fallback);
  }

  @visibleForTesting
  static void resetCache() {
    _theme = null;
    _loading = null;
  }
}
