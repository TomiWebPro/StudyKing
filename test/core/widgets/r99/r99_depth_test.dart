import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_relight.dart';

void main() {
  const right = Offset(1, 0), up = Offset(0, -1);
  const wall = Offset(400, 300), object = Offset(940, 480);
  const floor = Offset(1400, 1000);

  test('the wall stands still and what is before it goes against the eye', () {
    expect(R99Depth.move(wall, right).distance, 0);
    expect(R99Depth.move(object, right).dx, lessThan(-8));
    expect(R99Depth.move(floor, right).dx, lessThan(-20));
    // Who looks from above sees near things lower.
    expect(R99Depth.move(object, up).dy, greaterThan(4));
    expect(R99Depth.move(object, right).dy, 0);
    for (final point in const [wall, object, floor]) {
      expect(R99Depth.move(point, Offset.zero).distance, 0);
      expect(
        R99Depth.move(point, right).dx,
        closeTo(-R99Depth.move(point, -right).dx, 1e-9),
      );
    }
  });

  test('the object goes as one, with the sand that is drawn over it', () {
    final whole = R99Depth.object(right);
    for (final point in const [
      Offset(740, 400),
      Offset(943, 250),
      Offset(943, 630),
      Offset(1080, 500),
    ]) {
      expect((R99Depth.move(point, right) - whole).distance, lessThan(0.6));
    }
  });

  test('the window in the wall does not bend', () {
    for (final point in const [
      Offset(1160, 82),
      Offset(1160, 505),
      Offset(1480, 300),
    ]) {
      expect(R99Depth.move(point, const Offset(0.7, 0.7)).distance, 0);
    }
  });

  test('the skirting runs on behind the plinth without a bend', () {
    for (final x in const [
      560.0,
      640.0,
      700.0,
      775.0,
      1110.0,
      1130.0,
      1200.0,
    ]) {
      expect(R99Depth.move(Offset(x, 750), up).dy, 0, reason: 'at $x');
    }
    // And the plinth before it does move.
    expect(R99Depth.move(const Offset(943, 750), up).dy, greaterThan(4));
  });

  test('nothing folds and nothing is torn off at the edges', () {
    const plate = R99Reel.plate;
    final (across, down) = R99Depth.net(const Rect.fromLTWH(0, 0, 1, 1));
    for (final eye in const [
      Offset(1, 0),
      Offset(-1, 0),
      Offset(0, 1),
      Offset(0, -1),
      Offset(0.7, 0.7),
      Offset(-0.7, 0.7),
    ]) {
      Offset at(double x, double y) {
        final point = Offset(x * plate.width, y * plate.height);
        return point + R99Depth.move(point, eye);
      }

      for (var i = 0; i < across.length; i++) {
        for (var j = 0; j < down.length; j++) {
          final here = at(across[i], down[j]);
          if (i > 0) {
            final gap = (across[i] - across[i - 1]) * plate.width;
            expect(
              here.dx - at(across[i - 1], down[j]).dx,
              greaterThan(0.2 * gap),
            );
          }
          if (j > 0) {
            final gap = (down[j] - down[j - 1]) * plate.height;
            expect(
              here.dy - at(across[i], down[j - 1]).dy,
              greaterThan(0.2 * gap),
            );
          }
        }
        expect(at(across[i], 0).dy, 0);
        expect(at(across[i], 1).dy, plate.height);
      }
      for (final y in down) {
        expect(at(0, y).dx, 0);
        expect(at(1, y).dx, plate.width);
      }
    }
  });

  test('parts of the plate bend with the lines of the whole', () {
    final (all, _) = R99Depth.net(const Rect.fromLTWH(0, 0, 1, 1));
    const soft = Offset(0.09, 0.06);
    for (final part in const [
      R99Reel.stage,
      R99Relight.stage,
      R99Relight.floor,
    ]) {
      final (across, down) = R99Depth.net(part, soft: soft);
      expect([across.first, across[1], across.last], [0, soft.dx, 1]);
      expect([down.first, down[1], down.last], [0, soft.dy, 1]);
      for (final lines in [across, down]) {
        for (var i = 1; i < lines.length; i++) {
          expect(lines[i], greaterThan(lines[i - 1]));
        }
      }
      for (final x in across.sublist(2, across.length - 2)) {
        final on = part.left + x * part.width;
        expect(all.any((line) => (line - on).abs() < 1e-9), isTrue);
      }
    }
  });

  test('the sway stays inside of what is drawn too large', () {
    const spare = (R99Depth.overscan - 1) / 2;
    for (final eye in const [Offset(1, 0), Offset(0, -1), Offset(-0.7, 0.7)]) {
      final by = R99Depth.swayOf(eye);
      expect(by.dx.abs(), lessThan(spare));
      expect(by.dy.abs(), lessThan(spare));
    }
  });

  test('a held picture goes back into its frame', () {
    const frame = Rect.fromLTWH(-100, 20, 1600, 900);
    final held = R99Depth.held(frame);
    expect((held.center - frame.center).distance, closeTo(0, 1e-9));
    expect(held.width, closeTo(frame.width * R99Depth.overscan, 1e-9));
    final back = R99Depth.held(held, back: true);
    expect(back.left, closeTo(frame.left, 1e-9));
    expect(back.bottom, closeTo(frame.bottom, 1e-9));
  });

  group('for a camera that comes from the window', () {
    double off(Offset point, double zoom, {bool object = false}) =>
        R99Depth.dolly(point, zoom, object: object).distance;

    test('everything is in its place when it is there', () {
      for (var x = 0.0; x <= 1920; x += 120) {
        for (var y = 0.0; y <= 1080; y += 120) {
          expect(off(Offset(x, y), 1), lessThan(1e-6));
          expect(off(Offset(x, y), 1, object: true), lessThan(1e-6));
        }
      }
    });

    test('the wall never bends, and the floor comes from below', () {
      for (var x = 0.0; x <= 1920; x += 120) {
        for (var y = 0.0; y <= 770; y += 70) {
          expect(off(Offset(x, y), 2.5), lessThan(1e-6), reason: '($x, $y)');
        }
      }
      expect(R99Depth.dolly(const Offset(1320, 1000), 2).dy, greaterThan(20));
    });

    test('the object comes after the wall, and gets there without a jump', () {
      const object = Offset(940, 560);
      expect(off(object, 2, object: true), greaterThan(60));
      var last = off(object, 3, object: true);
      for (var zoom = 2.98; zoom >= 1; zoom -= 0.02) {
        final next = off(object, zoom, object: true);
        expect(next, lessThan(last));
        expect(last - next, lessThan(8));
        last = next;
      }
    });
  });

  test('the pool of light goes away from the lamp', () {
    expect(R99Depth.poolOf(Offset.zero).distance, 0);
    expect(R99Depth.poolOf(const Offset(1, 0)).dx, lessThan(-30));
    expect(R99Depth.poolOf(const Offset(-1, 0)).dx, greaterThan(30));
    // A lamp that hangs higher shines lower.
    expect(R99Depth.poolOf(const Offset(0, 1)).dy, greaterThan(20));
  });
}
