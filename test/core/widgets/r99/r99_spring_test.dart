import 'package:flutter/physics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_spring.dart';

void main() {
  group('a swing', () {
    const swing = R99Swing(0.3, 0.5);

    test('does nothing before it is pushed', () {
      expect(swing.step(-1), 0);
      expect(swing.step(0), 0);
      expect(swing.kick(0), 0);
    });

    test('goes a little too far on its way, and stays where it should', () {
      final way = [for (var t = 0.0; t < 1; t += 0.005) swing.step(t)];
      expect(way.reduce((a, b) => a > b ? a : b), closeTo(1.163, 0.01));
      expect(swing.step(1.5), closeTo(1, 1e-3));
    });

    test('gives way to a blow by one, and swings back over', () {
      final way = [for (var t = 0.0; t < 1; t += 0.002) swing.kick(t)];
      expect(way.reduce((a, b) => a > b ? a : b), closeTo(1, 1e-3));
      expect(
        way.reduce((a, b) => a < b ? a : b),
        inInclusiveRange(-0.3, -0.05),
      );
      expect(swing.kick(1.5), closeTo(0, 1e-3));
    });
  });

  group('an arrival', () {
    final spring = SpringDescription.withDurationAndBounce(
      duration: const Duration(milliseconds: 1000),
      bounce: 0.3,
    );

    double end(Simulation way) {
      var t = 0.0;
      while (!way.isDone(t)) {
        t += 0.001;
      }
      return t;
    }

    test('is on the move when it hits, and goes no further', () {
      final way = R99Arrival(spring, 0, 1);
      final hit = end(way);
      expect(hit, inInclusiveRange(0.4, 0.7));
      expect(way.dx(hit), greaterThan(0.3));
      for (var t = 0.0; t < 2; t += 0.01) {
        expect(way.x(t), inInclusiveRange(0, 1));
      }
      expect(way.x(hit + 0.1), 1);
    });

    test('does most of it early', () {
      final way = R99Arrival(spring, 0, 1);
      expect(way.x(end(way) / 2), greaterThan(0.55));
    });

    test('brakes before it turns round', () {
      final way = R99Arrival(spring, 0.5, 0, 2);
      expect(way.x(0.05), greaterThan(0.5));
      expect(way.dx(0), closeTo(2, 1e-6));
      expect(way.x(end(way)), 0);
    });
  });

  test('a curve on a spring begins and ends where a curve must', () {
    const curve = R99SpringCurve(R99Swing(0.36, 0.62), 0.52);
    expect(curve.transform(0), 0);
    expect(curve.transform(1), 1);
    expect(curve.transform(0.999), closeTo(1, 0.01));
    final most = [
      for (var t = 0.0; t < 1; t += 0.01) curve.transform(t),
    ].reduce((a, b) => a > b ? a : b);
    expect(most, inInclusiveRange(1.03, 1.12));
  });
}
