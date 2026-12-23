import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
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
    final steps = [
      for (var i = 1; i < path.length; i++) path[i] - path[i - 1],
    ];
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

  testWidgets('nothing moves when motion is not wanted', (tester) async {
    await _pump(tester, still: true);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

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
