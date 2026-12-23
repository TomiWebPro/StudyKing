import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_tower.dart';

/// The clock on a small picture, with the middle of the dial in its middle.
Future<Color Function(double x, double y)> _look(
  R99Tower tower, {
  double hours = 3,
  double year = 1999,
  double speed = 0,
  double shut = 0,
}) async {
  const side = 120, reach = 50.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..translate(side / 2, side / 2)
    ..scale(reach);
  tower
    ..paintSky(canvas)
    ..paintWalls(canvas)
    ..paintNear(canvas, 1)
    ..paintFace(
      canvas,
      hours: hours,
      speed: speed,
      year: year,
      yearSpeed: speed,
      shut: shut,
    )
    ..paintSpill(canvas, 1);
  final image = recorder.endRecording().toImageSync(side, side);
  final data = (await image.toByteData())!;
  image.dispose();
  return (x, y) {
    final at =
        ((side / 2 + y * reach).round() * side +
            (side / 2 + x * reach).round()) *
        4;
    return Color.fromARGB(
      data.getUint8(at + 3),
      data.getUint8(at),
      data.getUint8(at + 1),
      data.getUint8(at + 2),
    );
  };
}

R99Tower _tower(Brightness brightness) {
  final tower = R99Tower(
    brightness: brightness,
    hour: R99Hour.of(R99Plate.home, brightness),
    time: const DialTime.hours(3),
    pixels: 50,
  );
  addTearDown(tower.dispose);
  return tower;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('drumAt', () {
    double at(double year, int place) => R99Tower.drumAt(year, place);

    test('a whole year shows its figures', () {
      for (final (year, figures) in const [
        (1999.0, [9, 9, 9, 1]),
        (2026.0, [6, 2, 0, 2]),
      ]) {
        for (final (place, figure) in figures.indexed) {
          expect(at(year, place), closeTo(figure, 1e-6));
        }
      }
    });

    test('only the last drum turns between two common years', () {
      expect(at(2025.5, 0), closeTo(5.5, 1e-6));
      expect(at(2025.5, 1), closeTo(2, 1e-6));
      expect(at(2025.5, 3), closeTo(2, 1e-6));
    });

    test('all four turn together at the end of the century', () {
      expect(at(1999.5, 0), closeTo(9.5, 1e-6));
      expect(at(1999.5, 1), closeTo(9.5, 1e-6));
      expect(at(1999.5, 2), closeTo(9.5, 1e-6));
      expect(at(1999.5, 3), closeTo(1.5, 1e-6));
    });
  });

  group('slotFor', () {
    test('the year stands below the middle when no hand is there', () {
      final slot = R99Tower.slotFor(DialTime.of(DateTime(2026, 1, 1, 20, 15)));
      expect(slot.center.dy, greaterThan(0));
      expect(slot.center.dx, closeTo(0, 1e-9));
    });

    test('it makes way for the hands, at any time of the day', () {
      for (var minute = 0; minute < 12 * 60; minute++) {
        final time = DialTime.hours(minute / 60);
        final slot = R99Tower.slotFor(time);
        final turns = (slot.center.direction / 6.283185307 + 0.25) % 1;
        for (final hand in [time.hour, time.minute]) {
          final away = (hand - turns) % 1;
          expect(
            away > 0.5 ? 1 - away : away,
            greaterThan(0.08),
            reason: 'at minute $minute',
          );
        }
      }
    });
  });

  test('by night the glass is the light, and the city is dark', () async {
    final at = await _look(_tower(Brightness.dark));
    final glass = at(-0.3, -0.35).computeLuminance();
    expect(glass, greaterThan(0.5));
    expect(at(-1.15, 1.15).computeLuminance(), lessThan(glass / 5));
  });

  test('by day the dial is no lamp', () async {
    final at = await _look(_tower(Brightness.light));
    final glass = at(-0.3, -0.35);
    expect(glass.r - glass.b, lessThan(0.15), reason: 'it is not yellow');
  });

  test('a hand that flies is seen as what it leaves behind', () async {
    final tower = _tower(Brightness.dark);
    final still = await _look(tower, hours: 3);
    final fast = await _look(tower, hours: 3, speed: 12);
    // The minute hand is at twelve.
    expect(
      fast(0, -0.4).computeLuminance(),
      greaterThan(still(0, -0.4).computeLuminance() + 0.1),
    );
  });

  test('it leaves its trace there where it comes from', () async {
    final tower = _tower(Brightness.light);
    final still = await _look(tower, hours: 3);
    for (final speed in [3.0, -3.0]) {
      final fast = await _look(tower, hours: 3, speed: speed);
      // What the glass loses along the way of the minute hand, which is at
      // twelve: to its left (-1) or to its right (1).
      double lost(int side) => [
        for (var angle = 0.12; angle < 0.6; angle += 0.04)
          still(
                side * 0.5 * math.sin(angle),
                -0.5 * math.cos(angle),
              ).computeLuminance() -
              fast(
                side * 0.5 * math.sin(angle),
                -0.5 * math.cos(angle),
              ).computeLuminance(),
      ].reduce((a, b) => a + b);
      final behind = speed > 0 ? -1 : 1;
      expect(lost(behind), greaterThan(lost(-behind) + 0.05));
    }
  });

  test('a shutter closes over the year', () async {
    final tower = _tower(Brightness.light);
    final slot = R99Tower.slotFor(const DialTime.hours(3)).deflate(0.06);
    // The drums are black between their figures, and the glass nowhere is.
    double darkest(Color Function(double, double) at) => [
      for (var i = 0; i < 400; i++)
        at(
          slot.left + slot.width * (i % 40) / 39,
          slot.top + slot.height * (i ~/ 40) / 9,
        ).computeLuminance(),
    ].reduce(math.min);

    expect(darkest(await _look(tower)), lessThan(0.3));
    expect(darkest(await _look(tower, shut: 1)), greaterThan(0.45));
  });
}
