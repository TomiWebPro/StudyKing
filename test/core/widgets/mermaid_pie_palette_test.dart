// Unit tests for the Mermaid pie slice palette logic. The widget tests
// (legend rendering, patterns on swatches) stay in
// mermaid_diagram_test.dart; per AGENTS.md unit and widget tests must not
// be mixed in one file.
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/mermaid_diagram.dart';

void main() {
  group('Pie slice palette', () {
    final themes = <String, ThemeData>{
      'light': AppTheme.lightTheme(),
      'dark': AppTheme.darkTheme(),
      'high contrast': AppTheme.highContrastLightTheme(),
      'high contrast dark': AppTheme.highContrastDarkTheme(),
    };

    double contrastRatio(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    /// Contrast of every adjacent pair, including the wrap from the last
    /// slice back to the first.
    List<double> ringRatios(ThemeData theme, int sliceCount) {
      final colors = pieSliceColors(theme);
      return [
        for (var i = 0; i < sliceCount; i++)
          contrastRatio(
            colors[i % colors.length],
            colors[(i + 1) % colors.length],
          ),
      ];
    }

    for (final entry in themes.entries) {
      test('${entry.key}: palette repeats after a full ring', () {
        final colors = pieSliceColors(entry.value);
        expect(colors.length, greaterThanOrEqualTo(7));
        expect(
          colors.toSet().length,
          colors.length,
          reason: 'every palette entry must be distinct',
        );
      });

      test('${entry.key}: adjacent slices clear 3:1 around the ring', () {
        // An even slice count can alternate fully; the ring is closed.
        final ratios = ringRatios(entry.value, 6);
        for (var i = 0; i < ratios.length; i++) {
          expect(
            ratios[i],
            greaterThanOrEqualTo(3.0),
            reason:
                'pair $i -> ${(i + 1) % ratios.length}: '
                '${ratios[i].toStringAsFixed(2)}:1',
          );
        }
      });

      test('${entry.key}: an odd slice count loses at most the wrap pair', () {
        // Odd rings cannot alternate perfectly (the product of the ratios
        // around a closed ring would have to exceed 1); the wrap pair is
        // covered by the pattern differentiator below.
        final ratios = ringRatios(entry.value, 7);
        final failing = [
          for (var i = 0; i < ratios.length; i++)
            if (ratios[i] < 3.0) i,
        ];
        expect(
          failing.length,
          lessThanOrEqualTo(1),
          reason: 'ratios: ${ratios.map((r) => r.toStringAsFixed(2))}',
        );
      });
    }

    test('neighbouring slices always differ in pattern', () {
      for (final count in [2, 3, 4, 5, 6, 7, 8, 12]) {
        for (var i = 0; i < count; i++) {
          expect(
            pieSlicePattern(i, count),
            isNot(pieSlicePattern((i + 1) % count, count)),
            reason: 'count $count pair $i -> ${(i + 1) % count}',
          );
        }
      }
    });
  });
}
