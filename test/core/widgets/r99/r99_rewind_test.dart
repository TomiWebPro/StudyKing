import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_rewind.dart';

final _now = DateTime(2026, 12, 22, 20, 15);

const _caption = 'The rain is going back up';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

R99Rewind _rewind({
  String caption = _caption,
  VoidCallback? onCovered,
  VoidCallback? onDone,
}) => R99Rewind(
  now: _now,
  caption: caption,
  skipLabel: 'Skip',
  onCovered: onCovered ?? () {},
  onDone: onDone ?? () {},
);

void main() {
  testWidgets('the interface under the rewind leaves the semantics tree', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              container: true,
              label: 'Interface Style',
              child: const SizedBox.expand(),
            ),
            _rewind(),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('Interface Style'), findsNothing);
    expect(find.bySemanticsLabel('Skip'), findsOneWidget);

    await tester.pump(R99Rewind.length);
    handle.dispose();
  });

  testWidgets('the keyboard can skip the rewind', (tester) async {
    var done = 0;
    await tester.pumpWidget(_app(_rewind(onDone: () => done++)));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();

    expect(done, 1);
  });

  testWidgets('the change under the cover is announced', (tester) async {
    await tester.pumpWidget(_app(_rewind()));
    await tester.pump();
    expect(tester.takeAnnouncements(), isEmpty);

    await tester.pump(R99Rewind.length * 0.25);

    final announcements = tester.takeAnnouncements();
    expect(announcements.map((announcement) => announcement.message), [
      _caption,
    ]);

    await tester.pump(R99Rewind.length);
  });
}
