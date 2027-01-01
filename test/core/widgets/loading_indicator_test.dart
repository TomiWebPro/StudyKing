import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';

void main() {
  group('LoadingIndicator', () {
    testWidgets('renders CircularProgressIndicator', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LoadingIndicator())),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('renders message when provided', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: LoadingIndicator(message: 'Loading...')),
        ),
      );

      expect(find.text('Loading...'), findsOneWidget);
    });

    testWidgets('does not render text when message is null', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LoadingIndicator())),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // Only the CircularProgressIndicator is rendered, no Text widget
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('1.0x keeps the 36dp ring, 16dp gap and bodyMedium label', (
      tester,
    ) async {
      await tester.pumpWidget(_harness(scale: 1.0));

      final ring = tester.getSize(find.byType(CircularProgressIndicator));
      final label = tester.widget<Text>(find.text('Loading...'));
      final ringBottom = tester.getBottomLeft(
        find.byType(CircularProgressIndicator),
      );
      final labelTop = tester.getTopLeft(find.text('Loading...'));

      expect(ring.width, 36);
      expect(labelTop.dy - ringBottom.dy, 16);
      expect(
        label.style,
        Theme.of(
          tester.element(find.byType(LoadingIndicator)),
        ).textTheme.bodyMedium,
      );
    });

    testWidgets('1200px keeps the 48dp tablet ring at 1.0x', (tester) async {
      await tester.pumpWidget(_harness(scale: 1.0, width: 1200));

      expect(tester.getSize(find.byType(CircularProgressIndicator)).width, 48);
    });

    testWidgets('2.0x grows the ring and keeps it at least twice the label', (
      tester,
    ) async {
      await tester.pumpWidget(_harness(scale: 2.0));

      final ring = tester.getSize(find.byType(CircularProgressIndicator));
      final label = tester.getSize(find.text('Loading...'));

      expect(ring.width, greaterThanOrEqualTo(36 * 1.5));
      // The design ratio is exactly 2.0 at the 2.0x cap; text metrics are
      // fractional, so allow a floating-point epsilon.
      expect(ring.width / label.height, greaterThanOrEqualTo(2.0 - 1e-6));
    });

    testWidgets('the FittedBox still scales the ring down in a narrow slot', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          scale: 2.0,
          child: const SizedBox(
            width: 30,
            child: LoadingIndicator(message: 'Loading...'),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(FittedBox)).width, 30);
    });

    testWidgets('hairline default stays 12dp without an explicit size', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LoadingIndicator(strokeWidth: 2))),
      );

      final spinner = tester.getSize(
        find.descendant(
          of: find.byType(FittedBox),
          matching: find.byType(SizedBox),
        ),
      );
      expect(spinner, const Size.square(12));
    });

    testWidgets('explicit size overrides the hairline default', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: LoadingIndicator(strokeWidth: 2, size: 24)),
        ),
      );

      final spinner = tester.getSize(
        find.descendant(
          of: find.byType(FittedBox),
          matching: find.byType(SizedBox),
        ),
      );
      expect(spinner, const Size.square(24));
    });

    testWidgets('announces as a live region by default', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LoadingIndicator())),
      );

      final liveRegions = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .where((s) => s.properties.liveRegion == true)
          .toList();
      expect(liveRegions, hasLength(1));
      expect(liveRegions.single.properties.label, 'Loading');
    });

    testWidgets('announce false keeps the label without a live region', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LoadingIndicator(announce: false))),
      );

      final labelled = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .where((s) => s.properties.label == 'Loading')
          .toList();
      expect(labelled, hasLength(1));
      expect(labelled.single.properties.liveRegion, isNot(true));
    });
  });
}

Widget _harness({required double scale, double width = 375, Widget? child}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 800),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(
        body: child ?? const LoadingIndicator(message: 'Loading...'),
      ),
    ),
  );
}
