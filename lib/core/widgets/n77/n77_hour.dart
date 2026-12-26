import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:studyking/core/utils/sun.dart';

/// Linear light: red, green and blue, which may be more than one.
typedef N77Tone = (double, double, double);

/// The light over the city of 2077 and what of it comes into the room.
///
/// The interface decides whether it is night or day in here, and the sun over
/// the reader decides how late: by night the sky never gets brighter than dusk,
/// by day it never gets darker than the haze of an early morning.
@immutable
class N77Hour {
  const N77Hour({
    required this.low,
    required this.top,
    required this.shade,
    required this.beam,
    required this.lamps,
    required this.air,
    required this.window,
    required this.sun,
    required this.even,
    required this.day,
    this.from = _noon,
  });

  /// The sky over the roofs and at the top, what it gives the city, and what
  /// the sun or the moon does there.
  final N77Tone low, top, shade, beam;

  /// How bright the lamps of the city are, and how thick its air is.
  final double lamps, air;

  /// What comes through the window, from the sky and straight from the sun, and
  /// what the walls behind the viewer give back of it.
  final N77Tone window, sun, even;

  /// 1 by day, 0 by night.
  final double day;

  /// Where the sun stands, for somebody who looks out of the window: a way of
  /// the length one to the right, up, and towards the viewer.
  final N77Tone from;

  static const N77Tone _noon = (0.6, 0.6, -0.52915);

  static N77Hour of(Brightness brightness, [Sun? sun]) {
    final day = brightness == Brightness.light;
    // The morning is not as warm as the evening, and nothing jumps at noon.
    final late = sun == null
        ? (day ? 0.0 : 1.0)
        : _smooth(-0.5, 0.5, math.sin(sun.turn * math.pi / 180));
    final steps = day ? _days : _nights;
    // Without a sun it is late in the evening, or late in the morning.
    final height = sun?.height ?? (day ? 34 : -13);
    return lerp(
      _at(steps(true), height),
      _at(steps(false), height),
      late,
    ).facing(way(height, sun?.turn ?? 38));
  }

  static N77Hour _at(List<(double, N77Hour)> steps, double height) {
    if (height <= steps.first.$1) return steps.first.$2;
    for (var i = 1; i < steps.length; i++) {
      final (from, a) = steps[i - 1];
      final (to, b) = steps[i];
      if (height < to) return lerp(a, b, _smooth(from, to, height));
    }
    return steps.last.$2;
  }

  /// Where the sun stands before the window when it is so high and has gone so
  /// far round since noon. The window looks at noon, and the sun does not leave
  /// it all day: it goes less far aside than it would, and it is never so low
  /// that its light would go through the whole room.
  static N77Tone way(double height, double turn) {
    final up = (24 + 0.55 * height.clamp(0.0, 90.0)) * math.pi / 180;
    final aside = 52 * math.sin(turn.clamp(-90.0, 90.0) * math.pi / 180);
    final round = aside * math.pi / 180, flat = math.cos(up);
    return (flat * math.sin(round), math.sin(up), -flat * math.cos(round));
  }

  /// The same light from somewhere else, and so many times as much of it
  /// through the [window].
  N77Hour facing(N77Tone from, {double window = 1}) => N77Hour(
    low: low,
    top: top,
    shade: shade,
    beam: beam,
    lamps: lamps,
    air: air,
    window: (
      this.window.$1 * window,
      this.window.$2 * window,
      this.window.$3 * window,
    ),
    sun: sun,
    even: even,
    day: day,
    from: from,
  );

  static N77Hour _cast(
    int low,
    int top, {
    required bool day,
    double gain = 1,
    double lamps = 1,
    double air = 1,
    N77Tone beam = (0, 0, 0),
    double sun = 0,
  }) {
    final l = _light(low, gain), t = _light(top, gain);
    N77Tone mix(double a, double b) =>
        (l.$1 * a + t.$1 * b, l.$2 * a + t.$2 * b, l.$3 * a + t.$3 * b);
    return N77Hour(
      low: l,
      top: t,
      // What the sun does not reach is blue, and what it does reach is white.
      shade: day ? mix(0.12, 0.95) : mix(0.26, 0.9),
      beam: beam,
      lamps: lamps,
      air: air,
      window: day ? mix(1.5, 2.6) : mix(0.95, 0.9),
      sun: (beam.$1 * sun, beam.$2 * sun, beam.$3 * sun),
      even: day ? mix(0.5, 0.5) : const (0, 0, 0),
      day: day ? 1 : 0,
    );
  }

  /// By the height of the sun in degrees.
  static List<(double, N77Hour)> _nights(bool rising) => [
    (
      -18,
      _cast(0x3A5663, 0x0B1420, day: false, beam: const (0.02, 0.035, 0.05)),
    ),
    (
      -9,
      _cast(
        0x4A6876,
        0x10233A,
        day: false,
        beam: const (0.02, 0.035, 0.05),
        lamps: 0.96,
      ),
    ),
    (
      -3,
      rising
          ? _cast(0x8A7C78, 0x1D3650, day: false, lamps: 0.9, air: 1.1)
          : _cast(0xB0744C, 0x1C344F, day: false, lamps: 0.92, air: 1.1),
    ),
    (
      5,
      rising
          ? _cast(0x74858C, 0x1E3D59, day: false, lamps: 0.88, air: 1.1)
          : _cast(0x9C7050, 0x1E3A56, day: false, lamps: 0.9, air: 1.1),
    ),
    // However bright the day is, in here it is the hour after it.
    (16, _cast(0x5F7E8D, 0x1B3A57, day: false, lamps: 0.88, air: 1.05)),
  ];

  static List<(double, N77Hour)> _days(bool rising) => [
    (
      -8,
      _cast(
        0xDDE0E2,
        0x9FB0C2,
        day: true,
        gain: 1.95,
        lamps: 0.5,
        beam: const (0.16, 0.18, 0.2),
        sun: 0.8,
      ),
    ),
    (
      2,
      rising
          ? _cast(
              0xF0DCC8,
              0xA9BCCB,
              day: true,
              gain: 1.45,
              lamps: 0.34,
              beam: const (2.3, 1.45, 0.85),
              sun: 2.1,
            )
          : _cast(
              0xF6CF9C,
              0xAFB6C0,
              day: true,
              gain: 1.2,
              lamps: 0.4,
              beam: const (2.5, 1.2, 0.45),
              sun: 2.2,
            ),
    ),
    (
      16,
      _cast(
        0xF2E5D3,
        0xAABDCD,
        day: true,
        gain: 1.32,
        lamps: 0.2,
        air: 0.9,
        beam: const (3.0, 2.4, 1.6),
        sun: 2.1,
      ),
    ),
    (
      40,
      _cast(
        0xF1EBDD,
        0x8FC0D8,
        day: true,
        gain: 1.42,
        lamps: 0.16,
        air: 0.8,
        beam: const (3.8, 3.3, 2.5),
        sun: 1.9,
      ),
    ),
  ];

  static N77Tone _light(int hex, double gain) {
    double of(int shift) {
      final x = (hex >> shift & 255) / 255;
      return gain *
          (x <= 0.04045
              ? x / 12.92
              : math.pow((x + 0.055) / 1.055, 2.4).toDouble());
    }

    return (of(16), of(8), of(0));
  }

  /// As long as one.
  static N77Tone _one(N77Tone way) {
    final (x, y, z) = way;
    final long = math.sqrt(x * x + y * y + z * z);
    return (x / long, y / long, z / long);
  }

  static double _smooth(double from, double to, double x) {
    final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static N77Hour lerp(N77Hour a, N77Hour b, double t) {
    if (t <= 0 || identical(a, b)) return a;
    if (t >= 1) return b;
    double of(double p, double q) => p + (q - p) * t;
    N77Tone mix(N77Tone p, N77Tone q) =>
        (of(p.$1, q.$1), of(p.$2, q.$2), of(p.$3, q.$3));
    return N77Hour(
      low: mix(a.low, b.low),
      top: mix(a.top, b.top),
      shade: mix(a.shade, b.shade),
      beam: mix(a.beam, b.beam),
      lamps: of(a.lamps, b.lamps),
      air: of(a.air, b.air),
      window: mix(a.window, b.window),
      sun: mix(a.sun, b.sun),
      even: mix(a.even, b.even),
      day: of(a.day, b.day),
      from: _one(mix(a.from, b.from)),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is N77Hour &&
      other.low == low &&
      other.top == top &&
      other.shade == shade &&
      other.beam == beam &&
      other.lamps == lamps &&
      other.air == air &&
      other.window == window &&
      other.sun == sun &&
      other.even == even &&
      other.day == day &&
      other.from == from;

  @override
  int get hashCode => Object.hash(
    low,
    top,
    shade,
    beam,
    lamps,
    air,
    window,
    sun,
    even,
    day,
    from,
  );
}
