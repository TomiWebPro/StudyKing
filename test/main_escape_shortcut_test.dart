import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/main.dart' show studyKingActions, studyKingShortcuts;

import 'helpers/navigator_observer_helper.dart';

Widget _appWithShortcuts({TestNavigatorObserver? observer}) {
  return MaterialApp(
    shortcuts: studyKingShortcuts(),
    actions: studyKingActions(),
    navigatorObservers: observer != null ? [observer] : const [],
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(
                title: Text('Close me'),
                content: Text('Dialog body'),
              ),
            ),
            child: const Text('Open dialog'),
          ),
        ),
      ),
    ),
  );
}

Widget _appWithGuardedDialog({TestNavigatorObserver? observer}) {
  return MaterialApp(
    shortcuts: studyKingShortcuts(),
    actions: studyKingActions(),
    navigatorObservers: observer != null ? [observer] : const [],
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const PopScope(
                canPop: false,
                child: AlertDialog(
                  title: Text('Guarded'),
                  content: Text('Guarded body'),
                ),
              ),
            ),
            child: const Text('Open guarded'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('Escape shortcut (#2072, #2075)', () {
    testWidgets('Escape closes the top dialog without throwing', (
      tester,
    ) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_appWithShortcuts(observer: observer));

      await tester.tap(find.text('Open dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Dialog body'), findsOneWidget);
      expect(observer.pushedRoutes.length, greaterThanOrEqualTo(2));

      // Give the dialog subtree focus so the key event resolves a
      // below-Navigator context, as it would for a focused dialog action.
      await tester.tap(find.text('Dialog body'));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.text('Dialog body'), findsNothing);
      expect(find.text('Open dialog'), findsOneWidget);
      expect(observer.poppedRoutes, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Escape does not dismiss a dialog guarded by PopScope(canPop: false)',
      (tester) async {
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(_appWithGuardedDialog(observer: observer));

        await tester.tap(find.text('Open guarded'));
        await tester.pumpAndSettle();
        expect(find.text('Guarded body'), findsOneWidget);

        await tester.tap(find.text('Guarded body'));
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // PopScope vetoes the pop: the dialog stays and no route was
        // popped, so a completion flag cannot be skipped by Escape
        // (#424).
        expect(find.text('Guarded body'), findsOneWidget);
        expect(observer.poppedRoutes, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Escape with no dialog open is a no-op, not an exception', (
      tester,
    ) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_appWithShortcuts(observer: observer));
      observer.reset();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.text('Open dialog'), findsOneWidget);
      expect(observer.poppedRoutes, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('default Tab traversal still works with the custom map', (
      tester,
    ) async {
      final shortcuts = studyKingShortcuts();
      // Merge retains platform defaults (Tab -> traversal, Enter/Space ->
      // activation) and adds Escape.
      expect(shortcuts.values.whereType<NextFocusIntent>(), isNotEmpty);
      expect(shortcuts[LogicalKeySet(LogicalKeyboardKey.escape)], isNotNull);
      expect(shortcuts.length, greaterThan(1));

      final firstFocus = FocusNode();
      final secondFocus = FocusNode();
      addTearDown(firstFocus.dispose);
      addTearDown(secondFocus.dispose);

      await tester.pumpWidget(
        MaterialApp(
          shortcuts: shortcuts,
          actions: studyKingActions(),
          home: Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    focusNode: firstFocus,
                    onPressed: () {},
                    child: const Text('First'),
                  ),
                  TextButton(
                    focusNode: secondFocus,
                    onPressed: () {},
                    child: const Text('Second'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      firstFocus.requestFocus();
      await tester.pump();
      expect(firstFocus.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      expect(secondFocus.hasPrimaryFocus, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
