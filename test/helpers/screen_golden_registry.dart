// Registry-driven screen golden matrix (see issue #2359 and
// docs/development/visual-testing.md).
//
// Instead of one hand-written golden file per screen, every screen is a
// single entry in a registry: a name, a builder that returns the fully
// wrapped screen (ProviderScope overrides + Scaffold as needed) for a given
// locale/theme/text-scale, and a flag for direction-sensitive screens.
//
// The runner renders every entry across the documented matrix
// (en/es × phone/desktop × light/dark × 1.0/1.5/2.0 text scale) and, crucially,
// asserts that the variants actually differ. A golden that is byte-identical
// across text scales (or locales, sizes, themes) is a failure, not a pass -
// this catches the "harness auto-passes because nothing rendered" class of
// bug that plain `matchesGoldenFile` cannot.
//
// Golden PNGs stay untracked (test/goldens/.gitignore), regenerated on demand
// with `flutter test --update-goldens`.

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_to_image/flutter_to_image.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'visual_goldens.dart'
    show
        GoldenKind,
        contrastSupersampling,
        desktop,
        expectAccessible,
        expectVisualGolden,
        goldenPath,
        goldenPathWithTextScale,
        goldenPixelRatioFor,
        narrow,
        phone,
        pumpForContrast,
        tablet;

/// Builds the complete screen tree (including any `ProviderScope` or
/// `Scaffold` ancestors) for one matrix cell.
typedef ScreenGoldenBuilder =
    Widget Function(Locale locale, ThemeMode theme, double textScale);

/// One screen in the golden registry.
class ScreenGoldenEntry {
  const ScreenGoldenEntry({
    required this.name,
    required this.build,
    this.directionSensitive = false,
    this.expectLocaleVariantsDiffer = true,
    this.tolerateLayoutOverflow = false,
    this.accessibilityOptOutReason,
  });

  /// Stable golden file prefix, e.g. `practice_results_screen`.
  final String name;

  /// Builds the screen for one matrix cell.
  final ScreenGoldenBuilder build;

  /// When true an RTL render is added and asserted to differ from LTR.
  final bool directionSensitive;

  /// When false the en/es renders are allowed to be identical (e.g. a screen
  /// whose visible content is entirely data-driven with no localised string).
  final bool expectLocaleVariantsDiffer;

  /// When true, `RenderFlex overflowed` errors at large text scales are
  /// recorded and printed instead of failing the test. The golden still
  /// captures the overflow stripes, so a later layout fix changes the pixels
  /// and is caught on review. Any other exception still fails.
  final bool tolerateLayoutOverflow;

  /// When non-null, the accessibility pass is skipped for this entry and this
  /// reason is printed instead.
  ///
  /// Only for pre-existing defects that are tracked elsewhere: the reason must
  /// name the failure and link its issue. Never use it to silence a new
  /// failure - fix the screen instead.
  final String? accessibilityOptOutReason;
}

/// Locales covered by every registry entry.
const screenGoldenLocales = [Locale('en'), Locale('es')];

/// Widths covered by every registry entry: phone, tablet and desktop.
const screenGoldenSizes = [phone, tablet, desktop];

/// Narrowest supported phone width (xs is < 600dp), rendered at 1.0x only:
/// the text-scale sweep stays at [phone]/[desktop] because 320dp at
/// 1.5x/2.0x overflows broadly and would only grow the tolerance list.
/// See docs/development/visual-testing.md.
const screenGoldenNarrowSize = narrow;

/// Themes covered by every registry entry.
const screenGoldenThemes = [ThemeMode.light, ThemeMode.dark];

/// Text scales covered by every registry entry.
const screenGoldenTextScales = [1.0, 1.5, 2.0];

/// Registers and runs one `testWidgets` per [entries] element.
///
/// Each entry renders the full matrix, submits every PNG through
/// [expectVisualGolden], and asserts variant distinctness:
/// - 1.5x / 2.0x renders differ from the 1.0x render of the same cell,
/// - `en` differs from `es`, phone differs in layout from desktop, light
///   differs from dark (all at the 1.0x base cell),
/// - the re-rendered base cell is byte-identical (determinism),
/// - RTL differs from LTR for [ScreenGoldenEntry.directionSensitive] entries.
void runScreenGoldenRegistry(List<ScreenGoldenEntry> entries) {
  for (final entry in entries) {
    testWidgets(
      'screen golden matrix: ${entry.name}',
      (tester) => runScreenGoldenEntry(tester, entry),
    );
  }
}

/// Runs the full matrix for one [entry].
///
/// Exposed for the guard tests in
/// `test/helpers/screen_golden_registry_guards_test.dart`, which prove that
/// the overflow and width assertions fail for deliberately broken fixtures
/// instead of passing vacuously.
@visibleForTesting
Future<void> runScreenGoldenEntry(
  WidgetTester tester,
  ScreenGoldenEntry entry,
) async {
  final base = <String, Uint8List>{};
  final overflowed = <String>[];

  await runEntryAccessibility(tester, entry, overflowed: overflowed);

  for (final locale in screenGoldenLocales) {
    for (final size in screenGoldenSizes) {
      for (final theme in screenGoldenThemes) {
        Uint8List? atOne;
        for (final scale in screenGoldenTextScales) {
          final png = await _renderCatchingOverflow(
            entry,
            locale: locale,
            size: size,
            theme: theme,
            textScale: scale,
            overflowed: overflowed,
          );
          final path = scale == 1.0
              ? goldenPath(
                  entry.name,
                  locale,
                  size,
                  theme,
                  kind: GoldenKind.screen,
                )
              : goldenPathWithTextScale(
                  entry.name,
                  locale,
                  size,
                  scale,
                  theme,
                  kind: GoldenKind.screen,
                );
          if (scale == 1.0) {
            atOne = png;
            base[_cell(locale, size, theme)] = png;
          } else {
            expect(
              png,
              isNot(equals(atOne)),
              reason:
                  '$path must differ from the 1.0x render - a text scale '
                  'that produces identical pixels means the scale never '
                  'reached the screen',
            );
          }
          await expectVisualGolden(png, path);
        }
      }
    }
  }

  // Narrow 320dp cells must never use the large-text overflow exemption.
  final narrowOverflowed = <String>[];
  for (final locale in screenGoldenLocales) {
    for (final theme in screenGoldenThemes) {
      final png = await _renderCatchingOverflow(
        entry,
        locale: locale,
        size: screenGoldenNarrowSize,
        theme: theme,
        textScale: 1.0,
        overflowed: narrowOverflowed,
      );
      final image = await _decodeRgba(png);
      final narrowRatio = goldenPixelRatioFor(screenGoldenNarrowSize);
      expect(
        image.width,
        (screenGoldenNarrowSize.width * narrowRatio).toInt(),
        reason: '${entry.name}: the 320dp viewport must reach the renderer',
      );
      expect(
        image.height,
        (screenGoldenNarrowSize.height * narrowRatio).toInt(),
      );
      await expectVisualGolden(
        png,
        goldenPath(
          entry.name,
          locale,
          screenGoldenNarrowSize,
          theme,
          kind: GoldenKind.screen,
        ),
      );
    }
  }
  expect(
    narrowOverflowed,
    isEmpty,
    reason: '${entry.name} overflows at 320dp: $narrowOverflowed',
  );
  _reportOverflow(entry, overflowed);

  // Cross-dimension assertions on the 1.0x base cells.
  final en = base[_cell(const Locale('en'), phone, ThemeMode.light)]!;
  final es = base[_cell(const Locale('es'), phone, ThemeMode.light)]!;
  final wide = base[_cell(const Locale('en'), desktop, ThemeMode.light)]!;
  final dark = base[_cell(const Locale('en'), phone, ThemeMode.dark)]!;
  if (entry.expectLocaleVariantsDiffer) {
    expect(
      es,
      isNot(equals(en)),
      reason:
          '${entry.name}: es and en renders are identical - localised '
          'strings are not reaching the screen',
    );
  }
  expect(
    await layoutsDiffer(
      en,
      wide,
      narrowPixelRatio: goldenPixelRatioFor(phone),
      widePixelRatio: goldenPixelRatioFor(desktop),
    ),
    isTrue,
    reason:
        '${entry.name}: ${phone.width.toInt()} and ${desktop.width.toInt()} '
        'wide renders lay out identically - '
        'the screen ignores the desktop width',
  );
  expect(
    dark,
    isNot(equals(en)),
    reason: '${entry.name}: dark and light renders are identical',
  );

  if (entry.directionSensitive) {
    final rtlOverflowed = <String>[];
    final rtl = await _renderCatchingOverflow(
      entry,
      locale: const Locale('en'),
      size: phone,
      theme: ThemeMode.light,
      textScale: 1.0,
      textDirection: TextDirection.rtl,
      overflowed: rtlOverflowed,
    );
    _reportOverflow(entry, rtlOverflowed);
    await expectVisualGolden(
      rtl,
      goldenPath(
        entry.name,
        const Locale('en'),
        phone,
        ThemeMode.light,
        kind: GoldenKind.screen,
        textDirection: TextDirection.rtl,
      ),
    );
    expect(
      rtl,
      isNot(equals(en)),
      reason: '${entry.name}: RTL and LTR renders are identical',
    );
  }

  // Determinism: the same cell rendered again must be byte-identical.
  final againOverflowed = <String>[];
  final again = await _renderCatchingOverflow(
    entry,
    locale: const Locale('en'),
    size: phone,
    theme: ThemeMode.light,
    textScale: 1.0,
    overflowed: againOverflowed,
  );
  _reportOverflow(entry, againOverflowed);
  expect(
    again,
    equals(en),
    reason:
        '${entry.name}: two renders of the same cell differ - the screen '
        'is not deterministic (clock, random id, unseeded data...)',
  );

  // Dispose the last rendered tree so pending timers/tickers are
  // cancelled before the test framework checks for leaks.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

/// Prints recorded overflow and, unless the entry tolerates it, fails.
void _reportOverflow(ScreenGoldenEntry entry, List<String> overflowed) {
  if (overflowed.isEmpty) return;
  // ignore: avoid_print
  print(
    '[screen_golden_registry] ${entry.name}: RenderFlex overflow in '
    '${overflowed.length} cell(s): ${overflowed.join(', ')}',
  );
  if (!entry.tolerateLayoutOverflow) {
    fail(
      '${entry.name} overflows at ${overflowed.join(', ')}. Either fix '
      'the layout or set tolerateLayoutOverflow with a documented '
      'reason on the registry entry.',
    );
  }
}

/// Whether two renders of one entry at different widths differ in *layout*.
///
/// Comparing encoded PNG bytes cannot answer this: the IHDR chunk embeds the
/// canvas dimensions, so a phone and a desktop capture are never byte-equal
/// even when the screen lays out identically. This compares a
/// translation-invariant row profile instead - the number of inked pixels per
/// row, ignoring the background colour. A screen that ignores the width just
/// places the same content on a wider canvas, which keeps the profile; an
/// adaptive screen reflows it.
@visibleForTesting
Future<bool> layoutsDiffer(
  Uint8List narrowPng,
  Uint8List widePng, {
  double narrowPixelRatio = 1,
  double widePixelRatio = 1,
}) async {
  final narrow = await _decodeRgba(narrowPng);
  final wide = await _decodeRgba(widePng);
  final narrowProfile = _rowProfile(narrow, narrowPixelRatio);
  final wideProfile = _rowProfile(wide, widePixelRatio);
  final sharedRows = narrowProfile.length < wideProfile.length
      ? narrowProfile.length
      : wideProfile.length;
  // Sampling at logical resolution from different DPRs can shift a few
  // antialiased glyph pixels; reflows move whole rows of ink by many pixels.
  final tolerance = (narrow.width / narrowPixelRatio * 0.02).ceil().clamp(
    2,
    64,
  );
  for (var y = 0; y < sharedRows; y++) {
    if ((narrowProfile[y] - wideProfile[y]).abs() > tolerance) return true;
  }
  return false;
}

/// Decoded RGBA pixels of one PNG.
class _RgbaImage {
  const _RgbaImage(this.width, this.height, this.pixels);

  final int width;
  final int height;
  final Uint8List pixels;
}

Future<_RgbaImage> _decodeRgba(Uint8List png) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final image = await binding.runAsync<ui.Image>(() async {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    return frame.image;
  });
  if (image == null) {
    throw StateError('screen_golden_registry: failed to decode a PNG render.');
  }
  final data = await binding.runAsync<ByteData?>(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  if (data == null) {
    throw StateError('screen_golden_registry: failed to decode a PNG render.');
  }
  return _RgbaImage(
    image.width,
    image.height,
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
}

/// Inked pixel count per row, ignoring the background colour.
///
/// Sampled every second pixel in each direction: the profile only needs to
/// tell "same layout" from "reflowed layout", and the full-resolution walk
/// over 1200x800@2x renders is the most expensive part of the matrix.
List<int> _rowProfile(_RgbaImage image, double pixelRatio) {
  final background = _mostCommonColor(image);
  final logicalWidth = (image.width / pixelRatio).round();
  final logicalHeight = (image.height / pixelRatio).round();
  final profile = <int>[];
  for (var y = 0; y < logicalHeight; y += 2) {
    final py = (y * pixelRatio).floor().clamp(0, image.height - 1);
    var ink = 0;
    for (var x = 0; x < logicalWidth; x += 2) {
      final px = (x * pixelRatio).floor().clamp(0, image.width - 1);
      if (_colorAt(image, px, py) != background) ink++;
    }
    profile.add(ink);
  }
  return profile;
}

int _mostCommonColor(_RgbaImage image) {
  final counts = <int, int>{};
  for (var y = 0; y < image.height; y += 2) {
    for (var x = 0; x < image.width; x += 2) {
      final color = _colorAt(image, x, y);
      counts[color] = (counts[color] ?? 0) + 1;
    }
  }
  var best = 0;
  var bestCount = -1;
  counts.forEach((color, count) {
    if (count > bestCount) {
      best = color;
      bestCount = count;
    }
  });
  return best;
}

int _colorAt(_RgbaImage image, int x, int y) {
  final i = (y * image.width + x) * 4;
  final p = image.pixels;
  return (p[i] << 24) | (p[i + 1] << 16) | (p[i + 2] << 8) | p[i + 3];
}

String _cell(Locale locale, Size size, ThemeMode theme) =>
    '${locale.languageCode}_${size.width.toInt()}_${theme.name}';

/// Runs the accessibility guidelines for one [entry].
///
/// The pass mirrors the matrix cell it belongs to: phone width, English, light
/// theme, at 1.0x and 2.0x text scale, checked with [expectAccessible]. Returns
/// false when the entry opted out via
/// [ScreenGoldenEntry.accessibilityOptOutReason] (the reason is printed), true
/// when the checks ran. Throws a [TestFailure] when a guideline fails.
Future<bool> runEntryAccessibility(
  WidgetTester tester,
  ScreenGoldenEntry entry, {
  List<String>? overflowed,
}) async {
  final optOutReason = entry.accessibilityOptOutReason;
  if (optOutReason != null) {
    // ignore: avoid_print
    print(
      '[screen_golden_registry] ${entry.name}: accessibility checks '
      'skipped - $optOutReason',
    );
    return false;
  }
  final overflowedCells = overflowed ?? <String>[];
  try {
    for (final scale in const [1.0, 2.0]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = phone;
      await _demotingLayoutOverflow(
        () async {
          await tester.pumpWidget(_accessibilityApp(entry, scale));
          await _settle(tester);
        },
        overflowed: overflowedCells,
        cell: '${_cell(const Locale('en'), phone, ThemeMode.light)}@${scale}x',
      );
      // Same split as visualMatrix: where the rasteriser blurs small text,
      // contrast is measured on a larger painting of the same layout.
      final supersample = contrastSupersampling > 1;
      await expectAccessible(tester, checkContrast: !supersample);
      if (supersample) {
        await pumpForContrast(
          tester,
          _accessibilityApp(entry, scale),
          phone,
          factor: contrastSupersampling,
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
    }
  } finally {
    tester.view.reset();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }
  return true;
}

/// The app wrapper the accessibility pass pumps for [entry].
///
/// Mirrors the [MaterialApp] `renderScreenToPng` builds for the golden cell
/// (same locale, localisations, light theme and text-scale media query) so the
/// guidelines see the same tree the golden captures.
Widget _accessibilityApp(ScreenGoldenEntry entry, double textScale) {
  const locale = Locale('en');
  const themeMode = ThemeMode.light;
  return SizedBox.fromSize(
    size: phone,
    child: Center(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData.light(),
        darkTheme: ThemeData.light(),
        themeMode: themeMode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: entry.build(locale, themeMode, textScale),
      ),
    ),
  );
}

/// Settles like the golden renderer: pump until no frame is scheduled, capped
/// so an endless animation cannot hang the a11y pass.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  var iterations = 0;
  while (tester.binding.hasScheduledFrame && iterations < 50) {
    await tester.pump(const Duration(milliseconds: 16));
    iterations++;
  }
}

/// Runs [body] with `RenderFlex overflowed` errors demoted to entries in
/// [overflowed] (keyed by [cell]) while letting every other exception reach the
/// test binding.
Future<T> _demotingLayoutOverflow<T>(
  Future<T> Function() body, {
  required List<String> overflowed,
  required String cell,
}) async {
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    final exception = details.exception;
    if (exception is FlutterError && exception.message.contains('overflowed')) {
      if (!overflowed.contains(cell)) overflowed.add(cell);
      return;
    }
    previousOnError?.call(details);
  };
  try {
    return await body();
  } finally {
    FlutterError.onError = previousOnError;
  }
}

/// Renders one cell, demoting `RenderFlex overflowed` errors to entries in
/// [overflowed] while letting every other exception reach the test binding.
Future<Uint8List> _renderCatchingOverflow(
  ScreenGoldenEntry entry, {
  required Locale locale,
  required Size size,
  required ThemeMode theme,
  required double textScale,
  required List<String> overflowed,
  TextDirection textDirection = TextDirection.ltr,
}) {
  return _demotingLayoutOverflow(
    () => renderScreenToPng(
      entry.build(locale, theme, textScale),
      size: size,
      locale: locale,
      themeMode: theme,
      textScale: textScale,
      pixelRatio: goldenPixelRatioFor(size),
      textDirection: textDirection,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
    overflowed: overflowed,
    cell:
        '${_cell(locale, size, theme)}@${textScale}x'
        '${textDirection == TextDirection.rtl ? '_rtl' : ''}',
  );
}
