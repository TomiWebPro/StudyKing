import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_track.dart';

void main() {
  const track = R99Track([
    (0, 0, 1),
    (500, 1, 0),
    (1000, 1, 0),
    (2000, -1, -2),
  ]);

  group('R99Track', () {
    test('is at every knot, with its speed', () {
      for (final (ms, value, speed) in track.knots) {
        expect(track.at(ms), closeTo(value, 1e-9));
        expect(track.speedAt(ms), closeTo(speed, 1e-9));
      }
    });

    test('stands still between two knots that rest in one place', () {
      for (final ms in [550.0, 700.0, 950.0]) {
        expect(track.at(ms), closeTo(1, 1e-9));
        expect(track.speedAt(ms), closeTo(0, 1e-9));
      }
    });

    test('goes on with the speed it has at its ends', () {
      expect(track.at(-1000), closeTo(-1, 1e-9));
      expect(track.at(3000), closeTo(-3, 1e-9));
      expect(track.speedAt(3000), -2);
    });

    test('never jumps, and its speed is that of the place', () {
      for (var ms = -100.0; ms < 2100; ms += 7) {
        final moved = (track.at(ms + 0.01) - track.at(ms - 0.01)) / 0.00002;
        expect(track.speedAt(ms), closeTo(moved, 0.01), reason: 'at $ms');
      }
    });
  });

  group('r99Ramp', () {
    test('goes from nothing to all and stays there', () {
      expect(r99Ramp(0, 10, 20), 0);
      expect(r99Ramp(15, 10, 20), 0.5);
      expect(r99Ramp(99, 10, 20), 1);
    });

    test('can run the other way round', () {
      expect(r99Ramp(20, 20, 10), 0);
      expect(r99Ramp(10, 20, 10), 1);
    });
  });
}
