import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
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
