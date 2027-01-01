import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_morph.dart';
import 'package:studyking/core/widgets/r99/r99_nav.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

Widget _room({
  R99Plate plate = R99Plate.home,
  R99Page page = R99Page.cover,
  bool still = false,
}) => MaterialApp(
  theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: R99Room(
        style: R99Style.night,
        plate: plate,
        page: page,
        railWidth: 132,
        clock: () => DateTime(2026, 12, 22, 21, 15),
      ),
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester, {
  R99Plate plate = R99Plate.home,
  R99Page page = R99Page.cover,
  bool still = false,
  Size size = const Size(1440, 900),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_room(plate: plate, page: page, still: still));
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('rain runs behind the cover and stops beside a sheet', (
    tester,
  ) async {
    await _pump(tester);
    expect(tester.hasRunningAnimations, isTrue);

    await _pump(tester, plate: R99Plate.focus, page: R99Page.sheet);
    // The lamp breathes on, a few times a second and without a ticker.
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text(R99Plate.focus.caption), findsOneWidget);
    expect(find.text('05'), findsOneWidget);
  });

  testWidgets('the camera brakes before it turns round', (tester) async {
    await _pump(tester);
    double left() => tester.getTopLeft(find.byType(Image).first).dx;
    final start = left();
    await tester.pumpWidget(_room(page: R99Page.sheet));

    final path = <double>[];
    for (var i = 0; i < 90; i++) {
      // It has passed its fastest moment when the tab before is wanted again.
      if (i == 22) await tester.pumpWidget(_room());
      await tester.pump(const Duration(milliseconds: 10));
      // An animation shows where it begins for one frame.
      if (i != 22) path.add(left());
    }
    final steps = [for (var i = 1; i < path.length; i++) path[i] - path[i - 1]];
    final fastest = steps.map((s) => s.abs()).reduce(math.max);
    expect(fastest, greaterThan(4), reason: 'it does move');
    for (var i = 1; i < steps.length; i++) {
      expect(
        (steps[i] - steps[i - 1]).abs(),
        lessThan(fastest * 0.35),
        reason: 'a jolt at $i: ${steps[i - 1]}, ${steps[i]}',
      );
    }
    await tester.pump(const Duration(seconds: 1));
    expect(left(), closeTo(start, 0.01));
  });

  testWidgets(
    'the room is seen from where the mouse is',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));
      Offset place() => tester.getTopLeft(find.byType(Image).first);
      final middle = place();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(720, 450));
      await mouse.moveTo(const Offset(1440, 0));
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      // The wall goes along with the eye, and no edge of it is ever seen.
      expect(place().dx, greaterThan(middle.dx + 8));
      expect(place().dy, lessThan(middle.dy - 4));
      expect(place().dx, lessThanOrEqualTo(0));
      expect(
        tester.getBottomRight(find.byType(Image).first).dy,
        greaterThanOrEqualTo(900),
      );
      // What stands before it is drawn anew.
      expect(
        find.descendant(
          of: find.byType(R99Morph),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
      await mouse.removePointer();
    },
  );

  testWidgets(
    'the room runs out into the page, wherever the eye is',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      const size = Size(436, 579);
      await _pump(tester, size: size);
      await tester.pump(const Duration(seconds: 1));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(218, 290));
      await mouse.moveTo(const Offset(218, 579));
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final end = R99Room.frameIn(size).bottom;
      expect(
        tester.getBottomLeft(find.byType(Image).first).dy,
        greaterThan(end + 4),
        reason: 'the picture has come down',
      );

      final pixels = await tester.runAsync(() async {
        final image = await captureImage(tester.element(find.byType(R99Room)));
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!;
      });
      final ground = R99Style.night.background;
      for (var y = end.ceil(); y < end + 40; y++) {
        for (var x = 0; x < 436; x += 3) {
          final at = (y * 436 + x) * 4;
          expect(
            [for (var i = 0; i < 3; i++) pixels!.getUint8(at + i)],
            [
              for (final part in [ground.r, ground.g, ground.b])
                closeTo(part * 255, 1.5),
            ],
            reason: 'at $x, $y',
          );
        }
      }
      await mouse.removePointer();
    },
  );

  testWidgets(
    'nothing moves when motion is not wanted',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      await _pump(tester, still: true);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      final place = tester.getTopLeft(find.byType(Image).first);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(720, 450));
      await mouse.moveTo(const Offset(1440, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(Image).first), place);
      await mouse.removePointer();
    },
  );

  testWidgets('is a picture only: no taps, nothing spoken', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, plate: R99Plate.mentor, page: R99Page.sheet);
    expect(find.bySemanticsLabel(R99Plate.mentor.caption), findsNothing);
    expect(
      tester.hitTestOnBinding(const Offset(300, 400)).path.map((e) => e.target),
      isNot(contains(tester.renderObject(find.byType(Image)))),
    );
    handle.dispose();
  });

  testWidgets('the rail names the tabs and marks the current one', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.archive1999Theme(brightness: Brightness.light),
        home: Scaffold(
          body: R99Rail(
            style: R99Style.paperDay,
            selectedIndex: 1,
            onSelected: opened.add,
            year: 2026,
            items: const ['Home', 'Practice'],
          ),
        ),
      ),
    );

    expect(find.text('MMXXVI'), findsOneWidget);
    await tester.tap(find.text('Home'));
    expect(opened, [0]);
    expect(
      tester.getSemantics(find.text('Practice')),
      isSemantics(
        label: 'Practice\nTab 2 of 2',
        isSelected: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
