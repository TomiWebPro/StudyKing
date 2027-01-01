import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_dusk.dart';

/// A tab with its own navigator, and the painter that shades what is beside.
Future<GlobalKey<NavigatorState>> _pump(
  WidgetTester tester, {
  bool active = true,
}) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      home: R99Dusk(
        active: active,
        child: Builder(
          builder: (context) => Navigator(
            key: navigator,
            observers: [?R99Dusk.observerOf(context)],
            onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => const Text('page')),
          ),
        ),
      ),
    ),
  );
  return navigator;
}

bool _shaded(WidgetTester tester) =>
    tester
        .widget<CustomPaint>(
          find
              .descendant(
                of: find.byType(R99Dusk),
                matching: find.byType(CustomPaint),
              )
              .first,
        )
        .foregroundPainter !=
    null;

void main() {
  testWidgets('a sheet of the tab shades what is beside it', (tester) async {
    final navigator = await _pump(tester);
    expect(_shaded(tester), isFalse);

    unawaited(
      showModalBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const Text('sheet'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsOneWidget);
    expect(_shaded(tester), isTrue);
    expect(tester.takeException(), isNull);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsNothing);
    // What stays behind is fully clear and does not keep a finger away.
    expect(tester.takeException(), isNull);
  });

  testWidgets('another page is not a sheet', (tester) async {
    final navigator = await _pump(tester);
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('next')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
    expect(_shaded(tester), isFalse);
  });

  testWidgets('the standard interface paints nothing', (tester) async {
    final navigator = await _pump(tester, active: false);
    unawaited(
      showModalBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const Text('sheet'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsOneWidget);
    expect(_shaded(tester), isFalse);
  });
}
