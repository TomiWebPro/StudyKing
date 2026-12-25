import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';

void main() {
  group('LoadingIndicator', () {
    testWidgets('renders CircularProgressIndicator', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LoadingIndicator(),
        ),
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('renders message when provided', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LoadingIndicator(message: 'Loading...'),
        ),
      ));

      expect(find.text('Loading...'), findsOneWidget);
    });

    testWidgets('does not render text when message is null', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: LoadingIndicator(),
        ),
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // Only the CircularProgressIndicator is rendered, no Text widget
      expect(find.byType(Text), findsNothing);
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
