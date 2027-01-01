import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/responsive_dialog_shell.dart';

void main() {
  Future<void> pumpShell(
    WidgetTester tester,
    Widget shell, {
    Size size = const Size(800, 600),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(body: shell),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Widget tallBody() {
    return Column(
      children: List.generate(
        20,
        (i) => SizedBox(height: 40, child: Text('row $i')),
      ),
    );
  }

  ScrollPosition bodyScrollPosition(WidgetTester tester) {
    return tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
  }

  testWidgets(
    'short viewport: body scrolls, no overflow, actions stay hit-testable',
    (tester) async {
      var taps = 0;
      await pumpShell(
        tester,
        ResponsiveDialogShell(
          scrollable: true,
          body: tallBody(),
          actions: SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: () => taps++,
              child: const Text('Continue'),
            ),
          ),
        ),
        size: const Size(480, 360),
      );

      expect(tester.takeException(), isNull);
      expect(bodyScrollPosition(tester).maxScrollExtent, greaterThan(0));
      expect(find.text('Continue').hitTestable(), findsOneWidget);

      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -120),
      );
      await tester.pump();
      expect(find.text('Continue').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Continue'));
      expect(taps, 1);
    },
  );

  testWidgets('2.0 text scale: no overflow and actions reachable', (
    tester,
  ) async {
    var taps = 0;
    await pumpShell(
      tester,
      ResponsiveDialogShell(
        scrollable: true,
        body: Column(
          children: List.generate(
            12,
            (i) => Text(
              'Scaled body line $i',
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ),
        actions: SizedBox(
          height: 72,
          child: FilledButton(
            onPressed: () => taps++,
            child: const Text('Continue'),
          ),
        ),
      ),
      size: const Size(480, 360),
      textScale: 2.0,
    );

    expect(tester.takeException(), isNull);
    expect(bodyScrollPosition(tester).maxScrollExtent, greaterThan(0));
    expect(find.text('Continue').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Continue'));
    expect(taps, 1);
  });

  testWidgets('width is capped at 480 by default on a wide surface', (
    tester,
  ) async {
    await pumpShell(
      tester,
      ResponsiveDialogShell(
        body: const SizedBox(key: Key('body'), height: 100),
      ),
      size: const Size(1200, 800),
    );

    expect(tester.takeException(), isNull);
    // 480 cap minus the shell's default horizontal padding (8 + 8).
    expect(tester.getSize(find.byKey(const Key('body'))).width, 464);
  });

  testWidgets('maxWidth is opt-in for wider dialogs', (tester) async {
    await pumpShell(
      tester,
      const ResponsiveDialogShell(
        maxWidth: 560,
        body: SizedBox(key: Key('body'), height: 100),
      ),
      size: const Size(1200, 800),
    );

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(const Key('body'))).width, 544);
  });
}
