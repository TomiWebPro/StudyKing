import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

/// Linear light: red, green and blue, which may be more than one.
typedef R99Tone = (double, double, double);

/// The light over the town outside. Every tab has its own hour of the night,
/// and all of them share one day.
///
/// The numbers are those of `hourOf` in `tool/r99_plates/lib/scenes.dart`, or
/// the window would not agree with the plate around it.
@immutable
class R99Hour {
  const R99Hour._({
    required this.low,
    required this.mid,
    required this.top,
    required this.shade,
    required this.beam,
    required this.warm,
    required this.stars,
    required this.clouds,
    required this.day,
  });

  factory R99Hour._of(
    int low,
    int mid,
    int top, {
    double gain = 1,
    bool day = false,
  }) {
    final l = _light(low, gain), m = _light(mid, gain), t = _light(top, gain);
    R99Tone mix(double a, double b, double c) => (
      l.$1 * a + m.$1 * b + t.$1 * c,
      l.$2 * a + m.$2 * b + t.$2 * c,
      l.$3 * a + m.$3 * b + t.$3 * c,
    );
    return R99Hour._(
      low: l,
      mid: m,
      top: t,
      shade: day ? mix(0.30, 0.16, 0) : mix(0.20, 0.34, 0.2),
      beam: day ? const (0.86, 0.74, 0.56) : mix(0.16, 0.42, 0.1),
      warm: day ? const (0.16, 0.13, 0.09) : const (0.86, 0.50, 0.19),
      stars: day ? 0 : 0.42,
      clouds: day ? 0.75 : 0.85,
      day: day ? 1 : 0,
    );
  }

  static R99Hour of(R99Plate plate, Brightness brightness) =>
      brightness == Brightness.light ? _day : _nights[plate]!;

  static final R99Hour _day = R99Hour._of(
    0xF1E7D3,
    0xD9DED8,
    0xA9BEC4,
    gain: 1.45,
    day: true,
  );
  static final Map<R99Plate, R99Hour> _nights = {
    R99Plate.home: R99Hour._of(0x7F9DB0, 0x48688A, 0x22364F),
    R99Plate.subjects: R99Hour._of(0x9DB4A2, 0x55796F, 0x22403C),
    R99Plate.practice: R99Hour._of(0x6787B4, 0x2F4C80, 0x121F40),
    R99Plate.mentor: R99Hour._of(0xB59A83, 0x66687A, 0x2A3348),
    R99Plate.focus: R99Hour._of(0xC58E7C, 0x7A566C, 0x2F2744),
  };

  static R99Tone _light(int hex, double gain) {
    double of(int shift) {
      final x = (hex >> shift & 255) / 255;
      return gain *
          (x <= 0.04045
              ? x / 12.92
              : math.pow((x + 0.055) / 1.055, 2.4).toDouble());
    }

    return (of(16), of(8), of(0));
  }

  /// The sky over the roofs, half way up and at the top of the window.
  final R99Tone low, mid, top;

  /// What the sky gives the town, what the moon or the sun does, and what its
  /// lamps do.
  final R99Tone shade, beam, warm;
  final double stars, clouds;

  /// 1 by day, 0 by night.
  final double day;

  static R99Hour lerp(R99Hour a, R99Hour b, double t) {
    if (t <= 0 || identical(a, b)) return a;
    if (t >= 1) return b;
    double of(double p, double q) => p + (q - p) * t;
    R99Tone mix(R99Tone p, R99Tone q) =>
        (of(p.$1, q.$1), of(p.$2, q.$2), of(p.$3, q.$3));
    return R99Hour._(
      low: mix(a.low, b.low),
      mid: mix(a.mid, b.mid),
      top: mix(a.top, b.top),
      shade: mix(a.shade, b.shade),
      beam: mix(a.beam, b.beam),
      warm: mix(a.warm, b.warm),
      stars: of(a.stars, b.stars),
      clouds: of(a.clouds, b.clouds),
      day: of(a.day, b.day),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is R99Hour &&
      other.low == low &&
      other.mid == mid &&
      other.top == top &&
      other.shade == shade &&
      other.beam == beam &&
      other.warm == warm &&
      other.stars == stars &&
      other.clouds == clouds &&
      other.day == day;

  @override
  int get hashCode =>
      Object.hash(low, mid, top, shade, beam, warm, stars, clouds, day);
}

/// How far the room is on its way from the light of one plate to that of the
/// next.
@immutable
class R99Passage {
  const R99Passage(this.from, [this.to, this.share = 0]);

  final R99Plate from;
  final R99Plate? to;
  final double share;

  R99Hour hour(Brightness brightness) {
    final here = R99Hour.of(from, brightness), to = this.to;
    return to == null
        ? here
        : R99Hour.lerp(here, R99Hour.of(to, brightness), share);
  }

  @override
  bool operator ==(Object other) =>
      other is R99Passage &&
      other.from == from &&
      other.to == to &&
      other.share == share;

  @override
  int get hashCode => Object.hash(from, to, share);
}

/// The light in the room as it is just now. The object on the plinth sets it,
/// because it knows how far a change has come; the window and the breath of
/// the lamp follow.
class R99Light {
  R99Light(R99Plate plate) : passage = ValueNotifier(R99Passage(plate));

  final ValueNotifier<R99Passage> passage;

  /// Where the lamp of the night hangs, from -1 to 1: to the right and up.
  final ValueNotifier<Offset> lamp = ValueNotifier(Offset.zero);

  void dispose() {
    passage.dispose();
    lamp.dispose();
  }
}
