import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';

Widget _app(Widget child, {ThemeData? theme, bool still = false}) =>
    MaterialApp(
      theme: theme ?? AppTheme.archive1999Theme(brightness: Brightness.dark),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              height: 2000,
              child: Align(alignment: const Alignment(0, -0.9), child: child),
            ),
          ),
        ),
      ),
    );

const _frame = Duration(milliseconds: 10);

/// Lets [milliseconds] go by in frames.
Future<void> _wait(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 10) {
    await tester.pump(_frame);
  }
}

void main() {
  final label = find.text('Go');

  testWidgets('the face goes down with its label and comes back', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(FilledButton(onPressed: () => taps++, child: const Text('Go'))),
    );
    final rest = tester.getTopLeft(label);
    final block = tester.getRect(find.byType(FilledButton));

    final finger = await tester.startGesture(tester.getCenter(label));
    await _wait(tester, 400);
    expect(tester.getTopLeft(label) - rest, const Offset(0.5, 1.25));
    // It stays down as long as the finger is.
    await _wait(tester, 400);
    expect(tester.getTopLeft(label) - rest, const Offset(0.5, 1.25));
    // Nothing on the page around it moves.
    expect(tester.getRect(find.byType(FilledButton)), block);

    await finger.up();
    await _wait(tester, 300);
    expect(tester.getTopLeft(label), rest);
    expect(taps, 1);
  });

  testWidgets('a tap too quick for the button is seen all the same', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(FilledButton(onPressed: () {}, child: const Text('Go'))),
    );
    final rest = tester.getTopLeft(label);
    await tester.tap(label);
    await tester.pump();
    await _wait(tester, 60);
    expect(tester.getTopLeft(label).dy - rest.dy, closeTo(1.25, 0.05));
    await _wait(tester, 70);
    expect(tester.getTopLeft(label).dy - rest.dy, closeTo(1.25, 0.05));
    await _wait(tester, 220);
    expect(tester.getTopLeft(label), rest);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a finger that scrolls does not press', (tester) async {
    await tester.pumpWidget(
      _app(FilledButton(onPressed: () {}, child: const Text('Go'))),
    );
    final rest = tester.getTopLeft(label).dx;
    final finger = await tester.startGesture(tester.getCenter(label));
    await finger.moveBy(const Offset(0, -60));
    await tester.pump();
    await finger.up();
    await _wait(tester, 60);
    expect(tester.getTopLeft(label).dx, rest);
    await tester.pumpAndSettle();
  });

  testWidgets('without motion it is pressed but does not travel', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        FilledButton(onPressed: () {}, child: const Text('Go')),
        still: true,
      ),
    );
    final rest = tester.getTopLeft(label);
    final finger = await tester.startGesture(tester.getCenter(label));
    await _wait(tester, 200);
    expect(tester.getTopLeft(label), rest);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('one that is out of use does not answer', (tester) async {
    await tester.pumpWidget(
      _app(const FilledButton(onPressed: null, child: Text('Go'))),
    );
    final rest = tester.getTopLeft(label);
    await tester.tap(label);
    await _wait(tester, 60);
    expect(tester.getTopLeft(label), rest);
  });

  testWidgets('it may go away while it is down', (tester) async {
    await tester.pumpWidget(
      _app(FilledButton(onPressed: () {}, child: const Text('Go'))),
    );
    final finger = await tester.startGesture(tester.getCenter(label));
    await _wait(tester, 150);
    await tester.pumpWidget(_app(const SizedBox()));
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('its ring can be seen with the keyboard', (tester) async {
    await tester.pumpWidget(
      _app(
        FilledButton(
          autofocus: true,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byType(FilledButton);
    final shape = tester
        .widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)),
        )
        .shape!;
    final size = tester.getSize(button);
    // The button is cut out along its shape, which has room for the ring.
    expect(
      shape
          .getOuterPath(Offset.zero & size)
          .contains(Offset(-5, size.height / 2)),
      isTrue,
    );
  });

  group('a button with a colour of its own', () {
    ButtonStyle style() => FilledButton.styleFrom(
      backgroundColor: const Color(0xFF8A1420),
      foregroundColor: Colors.white,
    );

    testWidgets('has it on its cloth', (tester) async {
      late ButtonStyle on;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              on = R99Press.on(context, style());
              return FilledButton(
                onPressed: () {},
                style: on,
                child: const Text('Go'),
              );
            },
          ),
        ),
      );
      expect(on.backgroundColor!.resolve({}), Colors.transparent);
      expect(on.shape!.resolve({}), isA<R99ReachBorder>());
      expect(on.foregroundColor!.resolve({}), Colors.white);
      expect(on.backgroundBuilder, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is as it was in the other interfaces', (tester) async {
      final plain = style();
      late ButtonStyle on;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              on = R99Press.on(context, plain);
              return const SizedBox();
            },
          ),
          theme: AppTheme.lightTheme(),
        ),
      );
      expect(on, same(plain));
    });
  });

  testWidgets('a floating one has a name when it has no label', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        R99Floating(
          icon: const Icon(Icons.add),
          tooltip: 'Create',
          onPressed: () => taps++,
        ),
      ),
    );
    expect(tester.getSize(find.byType(FilledButton)), const Size(56, 56));
    await tester.tap(find.byTooltip('Create'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });
}
