import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// A place on the earth, in degrees: north and east count up.
typedef GeoPlace = ({double latitude, double longitude});

/// Where the sun stands for somebody on the ground.
@immutable
class Sun {
  const Sun({required this.height, this.rising = true, double? turn})
    : turn = turn ?? (rising ? -45 : 45);

  /// The sun at [time] over [place].
  ///
  /// The short formulas of the Astronomical Almanac: right to about a minute of
  /// time in this century, which is more than anybody can see in a sky.
  factory Sun.over(GeoPlace place, DateTime time) {
    final days =
        time.toUtc().difference(DateTime.utc(2000, 1, 1, 12)).inMilliseconds /
        Duration.millisecondsPerDay;
    final anomaly = _radians(357.529 + 0.98560028 * days);
    final along = _radians(
      280.459 +
          0.98564736 * days +
          1.915 * math.sin(anomaly) +
          0.020 * math.sin(2 * anomaly),
    );
    final tilt = _radians(23.439 - 0.00000036 * days);
    final right = math.atan2(math.cos(tilt) * math.sin(along), math.cos(along));
    final up = math.asin(math.sin(tilt) * math.sin(along));
    // How far the earth has turned.
    final turned = _radians(
      (18.697374558 + 24.06570982441908 * days) * 15 + place.longitude,
    );
    final hour = turned - right, north = _radians(place.latitude);
    final height = math.asin(
      math.sin(north) * math.sin(up) +
          math.cos(north) * math.cos(up) * math.cos(hour),
    );
    return Sun(
      height: height * 180 / math.pi,
      // Before noon it still is on its way to the south.
      rising: math.sin(hour) < 0,
      turn: math.atan2(math.sin(hour), math.cos(hour)) * 180 / math.pi,
    );
  }

  /// Where somebody may be of whom only the clock is known: the hours it is
  /// ahead tell how far east, and most people live nearer to the middle of the
  /// north than to anywhere else.
  static GeoPlace by(DateTime clock) => (
    latitude: 40,
    longitude: clock.timeZoneOffset.inMinutes / 4,
  );

  /// In degrees over the horizon; less than nothing when it is down.
  final double height;
  final bool rising;

  /// How far it has gone round since noon, in degrees: 15 in an hour, and less
  /// than nothing in the morning.
  final double turn;

  /// What can be seen of the sun is gone when its middle stands here: it is a
  /// disc, and the air bends its light.
  static const double sets = -0.833;

  static double _radians(double degrees) => degrees * math.pi / 180;

  @override
  bool operator ==(Object other) =>
      other is Sun &&
      other.height == height &&
      other.rising == rising &&
      other.turn == turn;

  @override
  int get hashCode => Object.hash(height, rising, turn);

  @override
  String toString() =>
      'Sun(${height.toStringAsFixed(2)}, ${rising ? 'rising' : 'setting'})';
}
