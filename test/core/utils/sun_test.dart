import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/sun.dart';

void main() {
  const shanghai = (latitude: 31.23, longitude: 121.47);
  const london = (latitude: 51.48, longitude: 0.0);
  const quito = (latitude: -0.2, longitude: -78.5);
  const tromso = (latitude: 69.65, longitude: 18.96);

  /// The minute of [day] at which the sun comes up or goes down over [place].
  DateTime crossing(GeoPlace place, DateTime day, {required bool up}) {
    for (var minute = 0; minute < 24 * 60; minute++) {
      final time = day.add(Duration(minutes: minute));
      final before = Sun.over(place, time).height;
      final after = Sun.over(
        place,
        time.add(const Duration(minutes: 1)),
      ).height;
      if (up && before < Sun.sets && after >= Sun.sets) return time;
      if (!up && before >= Sun.sets && after < Sun.sets) return time;
    }
    fail('The sun does not do that on $day');
  }

  Matcher near(DateTime almanac) => predicate<DateTime>(
    (found) => found.difference(almanac).inMinutes.abs() <= 3,
    'within three minutes of $almanac',
  );

  test('rises and sets when the almanac says', () {
    // The shortest and the longest day in Greenwich.
    final winter = DateTime.utc(2026, 12, 21),
        summer = DateTime.utc(2026, 6, 21);
    expect(
      crossing(london, winter, up: true),
      near(DateTime.utc(2026, 12, 21, 8, 4)),
    );
    expect(
      crossing(london, winter, up: false),
      near(DateTime.utc(2026, 12, 21, 15, 53)),
    );
    expect(
      crossing(london, summer, up: true),
      near(DateTime.utc(2026, 6, 21, 3, 43)),
    );
    expect(
      crossing(london, summer, up: false),
      near(DateTime.utc(2026, 6, 21, 20, 21)),
    );
    // Shanghai keeps the time of UTC+8, so its morning is the evening before.
    expect(
      crossing(shanghai, DateTime.utc(2026, 12, 21, 12), up: true),
      near(DateTime.utc(2026, 12, 21, 22, 48)),
    );
    expect(
      crossing(shanghai, DateTime.utc(2026, 12, 22), up: false),
      near(DateTime.utc(2026, 12, 22, 8, 56)),
    );
  });

  test('says whether it is morning or evening', () {
    expect(Sun.over(london, DateTime.utc(2026, 3, 20, 7)).rising, isTrue);
    expect(Sun.over(london, DateTime.utc(2026, 3, 20, 17)).rising, isFalse);
    expect(Sun.over(london, DateTime.utc(2026, 3, 20, 2)).rising, isTrue);
  });

  test('stands overhead on the equator when day and night are equal', () {
    final noon = DateTime.utc(2026, 3, 20, 17, 21);
    expect(Sun.over(quito, noon).height, greaterThan(89));
  });

  test('stays away all day, or all night, beyond the polar circle', () {
    for (var hour = 0; hour < 24; hour++) {
      expect(
        Sun.over(tromso, DateTime.utc(2026, 12, 21, hour)).height,
        lessThan(Sun.sets),
      );
      expect(
        Sun.over(tromso, DateTime.utc(2026, 6, 21, hour)).height,
        greaterThan(Sun.sets),
      );
    }
  });

  test('is the same sun, whichever clock tells the time', () {
    final utc = DateTime.utc(2026, 5, 4, 3, 2, 1);
    expect(Sun.over(shanghai, utc.toLocal()), Sun.over(shanghai, utc));
  });
}
