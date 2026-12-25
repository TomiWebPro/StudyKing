import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

void main() {
  double bright(R99Tone tone) =>
      0.3 * tone.$1 + 0.59 * tone.$2 + 0.11 * tone.$3;

  test('every tab has a night of its own, and all share one day', () {
    final nights = {
      for (final plate in R99Plate.values) R99Hour.of(plate, Brightness.dark),
    };
    expect(nights, hasLength(R99Plate.values.length));
    final days = {
      for (final plate in R99Plate.values) R99Hour.of(plate, Brightness.light),
    };
    expect(days, hasLength(1));
    for (final night in nights) {
      expect(night.day, 0);
      expect(night.stars, greaterThan(0));
      // The lights of the town are below, and so the sky is paler there.
      expect(bright(night.low), greaterThan(bright(night.mid)));
      expect(bright(night.mid), greaterThan(bright(night.top)));
      expect(bright(days.single.low), greaterThan(2.5 * bright(night.low)));
      // Its lamps are warm.
      expect(night.warm.$1, greaterThan(2 * night.warm.$3));
    }
    expect(days.single.stars, 0);
  });

  test('one hour passes into the next', () {
    const passage = R99Passage(R99Plate.home, R99Plate.focus, 0.25);
    final from = R99Hour.of(R99Plate.home, Brightness.dark),
        to = R99Hour.of(R99Plate.focus, Brightness.dark);
    expect(
      const R99Passage(R99Plate.home, R99Plate.focus).hour(Brightness.dark),
      from,
    );
    expect(
      const R99Passage(R99Plate.home, R99Plate.focus, 1).hour(Brightness.dark),
      to,
    );
    expect(const R99Passage(R99Plate.focus).hour(Brightness.dark), to);
    final hour = passage.hour(Brightness.dark);
    expect(hour.low.$1, closeTo(from.low.$1 * 0.75 + to.low.$1 * 0.25, 1e-12));
    expect(
      hour.beam.$3,
      closeTo(from.beam.$3 * 0.75 + to.beam.$3 * 0.25, 1e-12),
    );
    expect(hour, isNot(from));
  });

  group('under a sun', () {
    final heights = [for (var h = -60.0; h <= 60; h += 0.5) h];

    /// How bright the window is as a picture, from 0 to 1.
    double seen(R99Hour hour) =>
        [
          for (final up in [0.05, 0.3, 0.6, 0.95])
            hour.skyAt(up).computeLuminance(),
        ].reduce((a, b) => a + b) /
        4;

    test('without one it is the hour of the plate', () {
      for (final plate in R99Plate.values) {
        for (final brightness in Brightness.values) {
          final hour = R99Hour.of(plate, brightness);
          expect(hour.under(null), hour);
        }
      }
    });

    test('the night stays dark and the day stays bright', () {
      for (final rising in [true, false]) {
        for (final height in heights) {
          final sun = Sun(height: height, rising: rising);
          final day = seen(
            R99Hour.of(R99Plate.home, Brightness.light).under(sun),
          );
          expect(day, greaterThan(0.55), reason: 'by day, sun at $height');
          for (final plate in R99Plate.values) {
            final night = R99Hour.of(plate, Brightness.dark).under(sun);
            expect(night.day, 0);
            expect(seen(night), lessThan(0.32), reason: '$plate at $height');
          }
        }
      }
    });

    test('nothing in the sky jumps while it goes on', () {
      for (final brightness in Brightness.values) {
        for (final rising in [true, false]) {
          final hour = R99Hour.of(R99Plate.home, brightness);
          R99Hour? last;
          for (final height in heights) {
            final next = hour.under(Sun(height: height, rising: rising));
            if (last != null) {
              expect((seen(next) - seen(last)).abs(), lessThan(0.02));
              expect((next.stars - last.stars).abs(), lessThan(0.1));
            }
            last = next;
          }
        }
      }
    });

    test(
      'it is darkest, and has the most stars, in the depth of the night',
      () {
        final hour = R99Hour.of(R99Plate.home, Brightness.dark);
        final deep = hour.under(const Sun(height: -40));
        final noon = hour.under(const Sun(height: 40));
        expect(seen(deep), lessThan(seen(hour) * 0.6));
        expect(deep.stars, greaterThan(hour.stars));
        expect(noon.stars, 0);
      },
    );

    test('morning and evening are warm, each in its way', () {
      for (final brightness in Brightness.values) {
        final hour = R99Hour.of(R99Plate.home, brightness);
        double warmth(R99Hour hour) {
          final low = hour.skyAt(0.05);
          return low.r - low.b;
        }

        final morning = hour.under(const Sun(height: 0));
        final evening = hour.under(const Sun(height: 0, rising: false));
        final midnight = hour.under(const Sun(height: -40));
        expect(warmth(morning), greaterThan(warmth(midnight) + 0.02));
        expect(warmth(evening), greaterThan(warmth(morning)));
      }
    });

    test('by day the town puts its lamps out when the sun is up', () {
      final hour = R99Hour.of(R99Plate.home, Brightness.light);
      final before = hour.under(const Sun(height: -10));
      final noon = hour.under(const Sun(height: 30));
      expect(before.warm.$1, greaterThan(2 * noon.warm.$1));
      expect(noon, hour);
    });
  });

  test('says when the light changes, and only then', () {
    final light = R99Light(R99Plate.home);
    addTearDown(light.dispose);
    var told = 0;
    light.passage.addListener(() => told++);
    light.passage.value = const R99Passage(R99Plate.home);
    expect(told, 0);
    light.passage.value = const R99Passage(R99Plate.home, R99Plate.mentor, 0.5);
    expect(told, 1);
  });
}
