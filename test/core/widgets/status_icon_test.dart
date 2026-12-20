import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/status_icon.dart';

/// WCAG 2.x relative-luminance contrast ratio.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// The colour actually painted behind [finder] (nearest Material ancestor),
/// falling back to the theme surface when that Material is transparent.
Color surfaceUnder(WidgetTester tester, Finder finder) {
  final material = tester.widget<Material>(
    find.ancestor(of: finder, matching: find.byType(Material)).first,
  );
  final color = material.color;
  if (color != null && color.a > 0) return color;
  return Theme.of(tester.element(finder)).colorScheme.surface;
}

Future<void> pumpToneMatrix(WidgetTester tester, ThemeData theme) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final tone in StatusTone.values)
                  StatusIcon(
                    Icons.star_rounded,
                    key: ValueKey(tone),
                    tone: tone,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('StatusIcon colour roles', () {
    test('each tone maps to its documented ColorScheme role', () {
      final colors = AppTheme.lightTheme().colorScheme;
      expect(StatusIcon.colorFor(StatusTone.positive, colors), colors.primary);
      expect(StatusIcon.colorFor(StatusTone.warning, colors), colors.tertiary);
      expect(StatusIcon.colorFor(StatusTone.negative, colors), colors.error);
      expect(
        StatusIcon.colorFor(StatusTone.neutral, colors),
        colors.onSurfaceVariant,
      );
    });

    test('tones resolve to distinct colours', () {
      final colors = AppTheme.lightTheme().colorScheme;
      final resolved = StatusTone.values
          .map((tone) => StatusIcon.colorFor(tone, colors))
          .toSet();
      expect(resolved, hasLength(StatusTone.values.length));
    });
  });

  group('StatusIcon non-text contrast (WCAG 1.4.11 >= 3:1)', () {
    final themes = <String, ThemeData Function()>{
      'light': AppTheme.lightTheme,
      'dark': AppTheme.darkTheme,
      'high contrast light': AppTheme.highContrastLightTheme,
    };

    for (final entry in themes.entries) {
      testWidgets(
        'every tone keeps >= 3:1 against the actual surface (${entry.key})',
        (tester) async {
          await pumpToneMatrix(tester, entry.value());

          for (final tone in StatusTone.values) {
            final finder = find.byKey(ValueKey(tone));
            expect(finder, findsOneWidget);

            final icon = tester.widget<Icon>(
              find.descendant(of: finder, matching: find.byType(Icon)),
            );
            expect(
              icon.color,
              StatusIcon.colorFor(tone, entry.value().colorScheme),
              reason: '$tone must use its theme role, not a hardcoded colour',
            );

            final surface = surfaceUnder(tester, finder);
            final ratio = contrastRatio(icon.color!, surface);
            expect(
              ratio,
              greaterThanOrEqualTo(3.0),
              reason:
                  '$tone (${icon.color}) on $surface is '
                  '${ratio.toStringAsFixed(2)}:1, below the 3:1 non-text '
                  'contrast minimum',
            );
          }
        },
      );
    }
  });

  group('StatusIcon widget contract', () {
    testWidgets('forwards size and semantic label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(
            body: StatusIcon(
              Icons.check_circle,
              tone: StatusTone.positive,
              size: 32,
              semanticLabel: 'Submitted successfully',
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.size, 32);
      expect(icon.semanticLabel, 'Submitted successfully');
      expect(
        icon.color,
        AppTheme.lightTheme().colorScheme.primary,
      );
    });

    testWidgets('defaults to neutral tone and theme icon size', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(body: StatusIcon(Icons.info_outline)),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(
        icon.color,
        AppTheme.lightTheme().colorScheme.onSurfaceVariant,
      );
      expect(icon.size, isNull);
    });
  });
}
