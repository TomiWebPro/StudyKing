import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/status_badge.dart';

/// The optional leading level dot is the only circular decoration a badge
/// paints, so a circular [DecoratedBox] identifies it unambiguously.
Finder _indicatorDot() => find.byWidgetPredicate(
  (widget) =>
      widget is DecoratedBox &&
      widget.decoration is BoxDecoration &&
      (widget.decoration as BoxDecoration).shape == BoxShape.circle,
);

void main() {
  testWidgets('a long badge wraps and announces one label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 95,
            child: StatusBadge(
              icon: Icons.flag,
              label: 'Pendiente de revisión',
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Pendiente de revisión'), findsOneWidget);
    expect(tester.getSize(find.byIcon(Icons.flag)), const Size.square(12));
    expect(tester.getSize(find.byType(StatusBadge)).height, greaterThan(24));
  });

  testWidgets('no indicator dot is painted by default', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StatusBadge(label: 'Proficient')),
      ),
    );
    expect(_indicatorDot(), findsNothing);
  });

  testWidgets('indicator dot is 8dp, round, leading and full opacity', (
    tester,
  ) async {
    const levelColor = Color(0xFF33691E);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StatusBadge(label: 'Expert', indicatorColor: levelColor),
        ),
      ),
    );

    final dot = _indicatorDot();
    expect(dot, findsOneWidget);
    expect(tester.getSize(dot), const Size.square(StatusBadge.indicatorSize));

    final decoration =
        tester.widget<DecoratedBox>(dot).decoration as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    // Stored unchanged: no alpha, so the level color is painted at full
    // opacity over the neutral chip background.
    expect(decoration.color, levelColor);
    expect(decoration.color!.a, 1.0);

    // Leading: the dot sits left of the label.
    final label = find.text('Expert');
    expect(tester.getTopLeft(dot).dx, lessThan(tester.getTopLeft(label).dx));
    expect(
      tester.getCenter(dot).dy,
      moreOrLessEquals(tester.getCenter(label).dy, epsilon: 1.0),
    );
  });

  testWidgets('a long badge with an indicator still wraps and announces one '
      'label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 110,
            child: StatusBadge(
              label: 'Pendiente de revisión',
              indicatorColor: Color(0xFFB3261E),
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Pendiente de revisión'), findsOneWidget);
    expect(_indicatorDot(), findsOneWidget);
    expect(tester.getSize(find.byType(StatusBadge)).height, greaterThan(24));
    expect(tester.takeException(), isNull);
  });

  testWidgets('label keeps >= 4.5:1 on the chip background in every theme', (
    tester,
  ) async {
    double contrastRatio(Color foreground, Color background) {
      final a = foreground.computeLuminance();
      final b = background.computeLuminance();
      final lighter = a > b ? a : b;
      final darker = a > b ? b : a;
      return (lighter + 0.05) / (darker + 0.05);
    }

    for (final theme in [
      AppTheme.lightTheme(),
      AppTheme.darkTheme(),
      AppTheme.highContrastLightTheme(),
      AppTheme.highContrastDarkTheme(),
    ]) {
      final scheme = theme.colorScheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: StatusBadge(
              label: 'Expert',
              emphasis: true,
              foreground: scheme.onSurface,
              indicatorColor: scheme.primary,
            ),
          ),
        ),
      );
      // MaterialApp animates theme changes; read final colors only.
      await tester.pumpAndSettle();

      final labelColor = tester.widget<Text>(find.text('Expert')).style!.color!;
      final background =
          (tester
                      .widget<DecoratedBox>(
                        find
                            .ancestor(
                              of: find.text('Expert'),
                              matching: find.byType(DecoratedBox),
                            )
                            .first,
                      )
                      .decoration
                  as BoxDecoration)
              .color!;

      expect(
        contrastRatio(labelColor, background),
        greaterThanOrEqualTo(4.5),
        reason:
            '${theme.brightness} theme: '
            '$labelColor on $background',
      );
    }
  });
}
