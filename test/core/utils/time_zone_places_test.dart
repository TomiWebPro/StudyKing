import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/time_zone_places.dart';
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(data.initializeTimeZones);

  test('knows the towns that readers live in', () {
    expect(placeOfTimeZone('Asia/Shanghai')!.latitude, closeTo(31.2, 0.2));
    expect(placeOfTimeZone('Asia/Shanghai')!.longitude, closeTo(121.5, 0.2));
    expect(placeOfTimeZone('Europe/Madrid')!.latitude, closeTo(40.4, 0.2));
    expect(placeOfTimeZone('America/New_York')!.longitude, closeTo(-74, 0.2));
    expect(placeOfTimeZone('Australia/Sydney')!.latitude, closeTo(-33.9, 0.2));
    expect(
      placeOfTimeZone('America/Argentina/Buenos_Aires')!.latitude,
      closeTo(-34.6, 0.2),
    );
  });

  test('knows a zone by its old name too', () {
    for (final (old, name) in const [
      ('Asia/Calcutta', 'Asia/Kolkata'),
      ('Asia/Saigon', 'Asia/Ho_Chi_Minh'),
      ('Europe/Kiev', 'Europe/Kyiv'),
      ('America/Buenos_Aires', 'America/Argentina/Buenos_Aires'),
    ]) {
      expect(placeOfTimeZone(old), isNotNull, reason: old);
      expect(placeOfTimeZone(old), placeOfTimeZone(name), reason: old);
    }
  });

  test('has no place for a zone that is nowhere', () {
    for (final zone in ['UTC', 'GMT', 'Etc/UTC', '', 'Mars/Olympus', 'Asia/']) {
      expect(placeOfTimeZone(zone), isNull, reason: zone);
    }
  });

  test('has a place for every zone, there where its clock fits', () {
    final missing = <String>[], wrong = <String>[];
    for (final MapEntry(key: name, value: location)
        in tz.timeZoneDatabase.locations.entries) {
      if (!name.contains('/') || name.startsWith('Etc/')) continue;
      final place = placeOfTimeZone(name);
      if (place == null) {
        missing.add(name);
        continue;
      }
      expect(place.latitude.abs(), lessThanOrEqualTo(90), reason: name);
      expect(place.longitude.abs(), lessThanOrEqualTo(180), reason: name);
      // The sun and the clock of a town may differ, but not by half a day.
      final clock = tz.TZDateTime(location, 2026).timeZoneOffset.inMinutes / 60;
      var apart = (place.longitude / 15 - clock).abs() % 24;
      if (apart > 12) apart = 24 - apart;
      if (apart > 3.6) wrong.add('$name: $place at $clock h');
    }
    expect(missing, isEmpty);
    expect(wrong, isEmpty);
  });
}
