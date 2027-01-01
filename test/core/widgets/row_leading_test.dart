import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/row_leading.dart';

void main() {
  testWidgets('the drill-in arrow points outward in both directions', (
    tester,
  ) async {
    for (final dir in TextDirection.values) {
      await tester.pumpWidget(
        Directionality(textDirection: dir, child: const DirectionalChevron()),
      );
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(
        icon.icon,
        dir == TextDirection.ltr ? Icons.chevron_right : Icons.chevron_left,
      );
      expect(icon.textDirection, TextDirection.ltr);
    }
  });
  testWidgets('nav chevron is painted only for interactive rows', (
    tester,
  ) async {
    for (final enabled in [true, false]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RowLeading.navChevron(enabled: enabled),
        ),
      );
      expect(
        find.byType(DirectionalChevron),
        enabled ? findsOneWidget : findsNothing,
      );
      expect(
        find.byIcon(Icons.chevron_right),
        enabled ? findsOneWidget : findsNothing,
      );
    }
  });
  testWidgets('only the tile grows on wide screens', (tester) async {
    for (final width in [375.0, 1200.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(size: Size(width, 800)),
              child: Builder(
                builder: (context) => Row(
                  children: [
                    RowLeading.icon(Icons.book),
                    RowLeading.avatar(child: const Icon(Icons.person)),
                    RowLeading.tile(context, Icons.school, Colors.blue),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byIcon(Icons.book)), const Size.square(24));
      expect(tester.getSize(find.byType(CircleAvatar)), const Size.square(40));
      expect(
        tester.getSize(
          find
              .ancestor(
                of: find.byIcon(Icons.school),
                matching: find.byType(Container),
              )
              .first,
        ),
        Size.square(width == 375 ? 48 : 56),
      );
    }
  });

  testWidgets('shared row icons follow one clamped text-scale rule', (
    tester,
  ) async {
    Future<void> pumpAt(double scale) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Column(
              children: [
                RowLeading.icon(Icons.book),
                DirectionalChevron(),
                RowLeading.navChevron(enabled: true),
              ],
            ),
          ),
        ),
      ),
    );

    // base 24dp, growing with text and clamped at 1.5x.
    for (final (scale, expected) in [
      (1.0, 24.0),
      (1.5, 36.0),
      (2.0, 36.0),
      (3.0, 36.0),
    ]) {
      await pumpAt(scale);
      expect(
        tester.getSize(find.byIcon(Icons.book)),
        Size.square(expected),
        reason: 'RowLeading.icon at ${scale}x',
      );
      expect(
        tester.getSize(find.byIcon(Icons.chevron_right).first).width,
        expected,
        reason: 'DirectionalChevron at ${scale}x',
      );
      expect(
        tester.getSize(find.byIcon(Icons.chevron_right).last).width,
        expected,
        reason: 'RowLeading.navChevron at ${scale}x',
      );
    }
  });

  testWidgets('a dense chevron keeps its explicit fixed size', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: const Scaffold(body: DirectionalChevron(size: 16)),
        ),
      ),
    );
    expect(tester.getSize(find.byIcon(Icons.chevron_right)).width, 16);
  });
}
