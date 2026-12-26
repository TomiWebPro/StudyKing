import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_give.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

void main() {
  const frame = Duration(milliseconds: 10);

  testWidgets('a finger presses it down until it is let go', (tester) async {
    final give = R99Give(tester);
    addTearDown(give.dispose);
    expect(give.isQuiet, isTrue);

    give.press();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(give.body(), greaterThan(0.15), reason: 'it answers at once');
    // However long the finger lies there, nothing has to be drawn again.
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
    final pressed = give.body();
    expect(pressed, greaterThan(0.5));
    expect(give.isQuiet, isFalse);

    give.rest();
    await tester.pump();
    expect(give.body(), closeTo(pressed, 1e-6), reason: 'nothing jumps');
    await tester.pump(const Duration(seconds: 2));
    expect(give.isQuiet, isTrue);
    expect(give.body(), 0);
  });

  testWidgets('it lands with a blow and is soon quiet', (tester) async {
    final give = R99Give(tester);
    addTearDown(give.dispose);
    give.rise();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(give.body(), lessThan(-0.3), reason: 'it is off the ground');

    give.land();
    final way = <double>[], limb = <double>[];
    for (var i = 0; i < 60; i++) {
      await tester.pump(frame);
      way.add(give.body());
      limb.add(give.limb);
    }
    expect(way.reduce((a, b) => a > b ? a : b), greaterThan(0.6));
    for (var i = 1; i < way.length; i++) {
      expect((way[i] - way[i - 1]).abs(), lessThan(0.35), reason: 'at $i');
    }
    expect(way.skip(45).every((it) => it.abs() < 0.05), isTrue);
    int deepest(List<double> way) =>
        way.indexOf(way.reduce((a, b) => a > b ? a : b));
    expect(deepest(limb), greaterThan(deepest(way)), reason: 'joints are late');
    expect(give.sinceLanding, closeTo(0.6, 0.02));

    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
    expect(give.isQuiet, isTrue);
  });

  testWidgets('only the object moves', (tester) async {
    final give = R99Give(tester);
    addTearDown(give.dispose);
    give.press();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    for (final plate in R99Plate.values) {
      final build = R99Build.of(plate);
      // The front of the plinth, the sill, the window and the far wall.
      for (final still in const [
        Offset(943, 700),
        Offset(1145, 530),
        Offset(1160, 300),
        Offset(600, 400),
        Offset(943, 60),
      ]) {
        expect(build.move(still, give), Offset.zero, reason: '$plate $still');
      }
      var most = 0.0;
      for (var y = build.top; y < build.base; y += 10) {
        for (var x = 780.0; x < 1100; x += 10) {
          final by = build.move(Offset(x, y), give).distance;
          if (by > most) most = by;
        }
      }
      expect(most, inInclusiveRange(1.5, 14), reason: '$plate');
    }
  });

  testWidgets('things of brass and glass are not pressed like books', (
    tester,
  ) async {
    final give = R99Give(tester);
    addTearDown(give.dispose);
    give.press();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    double down(R99Plate plate, Offset at) =>
        R99Build.of(plate).move(at, give).dy;
    expect(down(R99Plate.home, const Offset(943, 400)), greaterThan(3));
    expect(down(R99Plate.focus, const Offset(943, 300)), lessThan(3));
    // The lamp nods: its shade goes down, its foot stays.
    expect(down(R99Plate.mentor, const Offset(880, 380)), greaterThan(3));
    expect(down(R99Plate.mentor, const Offset(1045, 600)), 0);
  });
}
