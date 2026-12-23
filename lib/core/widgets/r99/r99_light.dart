import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:studyking/core/utils/sun.dart';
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
    final lit = _town(l, m, t, day: day);
    return R99Hour._(
      low: l,
      mid: m,
      top: t,
      shade: lit.shade,
      beam: lit.beam,
      warm: day ? const (0.16, 0.13, 0.09) : const (0.86, 0.50, 0.19),
      stars: day ? 0 : 0.42,
      clouds: day ? 0.75 : 0.85,
      day: day ? 1 : 0,
    );
  }

  /// What a sky gives the town under it, and what the moon or the sun does.
  static ({R99Tone shade, R99Tone beam}) _town(
    R99Tone l,
    R99Tone m,
    R99Tone t, {
    required bool day,
  }) {
    R99Tone mix(double a, double b, double c) => (
      l.$1 * a + m.$1 * b + t.$1 * c,
      l.$2 * a + m.$2 * b + t.$2 * c,
      l.$3 * a + m.$3 * b + t.$3 * c,
    );
    return (
      shade: day ? mix(0.30, 0.16, 0) : mix(0.20, 0.34, 0.2),
      beam: day ? const (0.86, 0.74, 0.56) : mix(0.16, 0.42, 0.1),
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

  /// The same place while [sun] stands over it. Without a sun it is the hour of
  /// the plate.
  ///
  /// The interface decides whether it is night or day in here. By night the sky
  /// never gets brighter than dusk, and by day never darker than mist, whatever
  /// the sun does; within that it is morning, evening or deep night outside.
  R99Hour under(Sun? sun) {
    if (sun == null) return this;
    final steps = day > 0.5 ? _daySteps(sun.rising) : _nightSteps(sun.rising);
    final height = sun.height;
    if (height <= steps.first.$1) return steps.first.$2;
    for (var i = 1; i < steps.length; i++) {
      final (from, a) = steps[i - 1];
      final (to, b) = steps[i];
      if (height < to) return lerp(a, b, _smooth(from, to, height));
    }
    return steps.last.$2;
  }

  /// By the height of the sun in degrees, from the depth of the night on.
  List<(double, R99Hour)> _nightSteps(bool rising) => [
    (-16, _cast(0x2A3B58, 0x172640, 0x091120, 0.5, gain: 0.46, stars: 0.85)),
    (-9, _cast(0x56648A, 0x2E426A, 0x13213C, 0.45, gain: 0.66, stars: 0.5)),
    (
      -3.5,
      rising
          ? _cast(0xCC9484, 0x5F6B8E, 0x24385A, 0.58, gain: 0.86, stars: 0.1)
          : _cast(0xD48A5C, 0x655F80, 0x213355, 0.6, gain: 0.86, stars: 0.14),
    ),
    (
      2,
      rising
          ? _cast(0xCFAA94, 0x6C80A0, 0x2E4B6E, 0.5, stars: 0)
          : _cast(0xD89E6E, 0x6E7492, 0x2A4366, 0.54, stars: 0),
    ),
    (10, _cast(0, 0, 0, 0, stars: 0)),
  ];

  List<(double, R99Hour)> _daySteps(bool rising) => [
    (-14, _cast(0xD9DCE2, 0xBFC8D4, 0x98A6BC, 0.9, beam: 0.25, lamps: 0.62)),
    (-6, _cast(0xEAD9D3, 0xD0CEDA, 0xA6B2C8, 0.86, beam: 0.35, lamps: 0.55)),
    (
      0,
      rising
          ? _cast(0xF6DACB, 0xE2D7DA, 0xB1C0D2, 0.84, beam: 0.7, lamps: 0.36)
          : _cast(0xF8D3AE, 0xE6D3C9, 0xB3BDCC, 0.86, beam: 0.8, lamps: 0.4),
    ),
    (
      6,
      rising
          ? _cast(0xF7E2C6, 0xE2DED6, 0xAEC2CE, 0.7, beam: 1.1, lamps: 0.2)
          : _cast(0xF9DDB2, 0xE6DAC6, 0xB0BFC6, 0.76, beam: 1.15, lamps: 0.22),
    ),
    (18, this),
  ];

  /// This hour with [share] of another sky over it. The town takes its light
  /// from the sky it stands under.
  R99Hour _cast(
    int low,
    int mid,
    int top,
    double share, {
    double gain = 1,
    double? stars,
    double beam = 1,
    double? lamps,
  }) {
    final bright = day > 0.5 ? 1.45 : 1.0;
    R99Tone of(R99Tone own, int other) =>
        _scale(_blend(own, _light(other, bright), share), gain);
    final l = of(this.low, low), m = of(this.mid, mid), t = of(this.top, top);
    final lit = _town(l, m, t, day: day > 0.5);
    return R99Hour._(
      low: l,
      mid: m,
      top: t,
      shade: lit.shade,
      beam: _scale(lit.beam, beam),
      warm: lamps == null ? warm : (lamps, lamps * 0.6, lamps * 0.25),
      stars: stars ?? this.stars,
      clouds: clouds,
      day: day,
    );
  }

  static R99Tone _scale(R99Tone a, double by) =>
      (a.$1 * by, a.$2 * by, a.$3 * by);

  static R99Tone _blend(R99Tone a, R99Tone b, double t) => (
    a.$1 + (b.$1 - a.$1) * t,
    a.$2 + (b.$2 - a.$2) * t,
    a.$3 + (b.$3 - a.$3) * t,
  );

  static double _smooth(double from, double to, double x) {
    final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// The colour of the clear sky at the height [up] of the window, from its
  /// sill (0) to the top (1), as the shader paints it.
  Color skyAt(double up) => _develop(
    _blend(
      _blend(low, mid, _smooth(0.1, 0.52, up)),
      top,
      _smooth(0.45, 1.02, up),
    ),
  );

  /// The colour of the tower where it takes so much of the light of the [sky]
  /// and of the [lamps] at its foot, seen through the air between.
  Color wall(double sky, double lamps) {
    final lit = (
      shade.$1 * sky + warm.$1 * lamps,
      shade.$2 * sky + warm.$2 * lamps,
      shade.$3 * sky + warm.$3 * lamps,
    );
    return _develop(_blend(lit, _scale(low, 0.8), 0.27));
  }

  /// From light to a picture: `develop` of `shaders/r99_outside.frag`, there
  /// where the clock stands.
  Color _develop(R99Tone light) {
    double mix(double night, double noon) => night + (noon - night) * day;
    final gain = mix(1.65, 1.24);
    double tone(double x) =>
        math.pow(1 - math.exp(-x * gain * 1.25), 1 / 2.2).toDouble();
    final r = tone(light.$1), g = tone(light.$2), b = tone(light.$3);
    final grey = r * 0.3 + g * 0.59 + b * 0.11, full = mix(0.94, 0.86);
    double channel(double x, double from, double to) {
      final c = grey + (x - grey) * full;
      final firm = c * 0.62 + c * c * (3 - 2 * c) * 0.38;
      return (from + (to - from) * firm).clamp(0.0, 1.0);
    }

    return Color.from(
      alpha: 1,
      red: channel(r, mix(0.047, 0.052), mix(0.90, 0.975)),
      green: channel(g, mix(0.045, 0.047), mix(0.875, 0.95)),
      blue: channel(b, mix(0.040, 0.042), mix(0.835, 0.90)),
    );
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

  R99Hour hour(Brightness brightness, [Sun? sun]) {
    final here = R99Hour.of(from, brightness), to = this.to;
    return (to == null
            ? here
            : R99Hour.lerp(here, R99Hour.of(to, brightness), share))
        .under(sun);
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
