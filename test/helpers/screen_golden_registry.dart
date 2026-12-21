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

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_to_image/flutter_to_image.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'visual_goldens.dart'
    show desktop, expectVisualGolden, narrow, phone;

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
}

/// Locales covered by every registry entry.
const screenGoldenLocales = [Locale('en'), Locale('es')];

/// Widths covered by every registry entry.
const screenGoldenSizes = [phone, desktop];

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
/// - `en` differs from `es`, phone differs from desktop, light differs from
///   dark (all at the 1.0x base cell),
/// - the re-rendered base cell is byte-identical (determinism),
/// - RTL differs from LTR for [ScreenGoldenEntry.directionSensitive] entries.
void runScreenGoldenRegistry(List<ScreenGoldenEntry> entries) {
  for (final entry in entries) {
    testWidgets('screen golden matrix: ${entry.name}', (tester) async {
      final base = <String, Uint8List>{};
      final overflowed = <String>[];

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
                  ? buildGoldenPath(entry.name, locale, size, theme)
                  : buildGoldenPathWithTextScale(
                      entry.name,
                      locale,
                      size,
                      scale,
                      theme,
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

      // Narrow-phone pass: 320x640 at 1.0x only (en/es x light/dark). Kept
      // out of [screenGoldenSizes] so 320 is never rendered at 1.5x/2.0x,
      // where it overflows broadly and would only grow the tolerance list.
      for (final locale in screenGoldenLocales) {
        for (final theme in screenGoldenThemes) {
          final png = await _renderCatchingOverflow(
            entry,
            locale: locale,
            size: screenGoldenNarrowSize,
            theme: theme,
            textScale: 1.0,
            overflowed: overflowed,
          );
          if (!listEquals(png, base[_cell(locale, phone, theme)])) {
            _narrowDiffersFromPhone = true;
          }
          await expectVisualGolden(
            png,
            buildGoldenPath(entry.name, locale, screenGoldenNarrowSize, theme),
          );
        }
      }

      if (overflowed.isNotEmpty) {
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
        wide,
        isNot(equals(en)),
        reason: '${entry.name}: 375 and 1200 wide renders are identical',
      );
      expect(
        dark,
        isNot(equals(en)),
        reason: '${entry.name}: dark and light renders are identical',
      );

      if (entry.directionSensitive) {
        final rtl = await _renderCatchingOverflow(
          entry,
          locale: const Locale('en'),
          size: phone,
          theme: ThemeMode.light,
          textScale: 1.0,
          textDirection: TextDirection.rtl,
          overflowed: overflowed,
        );
        await expectVisualGolden(
          rtl,
          buildGoldenPath(
            entry.name,
            const Locale('en'),
            phone,
            ThemeMode.light,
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
      final again = await _renderCatchingOverflow(
        entry,
        locale: const Locale('en'),
        size: phone,
        theme: ThemeMode.light,
        textScale: 1.0,
        overflowed: overflowed,
      );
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
    });
  }

  // Regression guard for the narrow pass: at least one entry must render
  // differently at 320dp than at 375dp (same locale/theme). An empty loop or
  // a width that never reached the screen would otherwise pass vacuously -
  // golden PNGs are untracked, so in CI the distinctness check is the only
  // real narrow assertion.
  testWidgets('screen golden narrow pass renders distinct cells', (_) async {
    expect(
      _narrowDiffersFromPhone,
      isTrue,
      reason:
          'every 320dp render equals its 375dp counterpart - the narrow loop '
          'rendered nothing or the width never reached the screen',
    );
  });
}

String _cell(Locale locale, Size size, ThemeMode theme) =>
    '${locale.languageCode}_${size.width.toInt()}_${theme.name}';

/// True once any narrow render differed from the 375dp render of the same
/// locale/theme. Guards the narrow pass against silently rendering nothing.
bool _narrowDiffersFromPhone = false;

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
}) async {
  final previousOnError = FlutterError.onError;
  final cell =
      '${_cell(locale, size, theme)}@${textScale}x'
      '${textDirection == TextDirection.rtl ? '_rtl' : ''}';
  FlutterError.onError = (FlutterErrorDetails details) {
    final exception = details.exception;
    if (exception is FlutterError &&
        exception.message.contains('overflowed')) {
      if (!overflowed.contains(cell)) overflowed.add(cell);
      return;
    }
    previousOnError?.call(details);
  };
  try {
    return await renderScreenToPng(
      entry.build(locale, theme, textScale),
      size: size,
      locale: locale,
      themeMode: theme,
      textScale: textScale,
      textDirection: textDirection,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    );
  } finally {
    FlutterError.onError = previousOnError;
  }
}
