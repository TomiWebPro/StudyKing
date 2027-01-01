import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_give.dart';

/// What the room does when an object lands on the plinth: the shadow under it
/// gets tighter, some dust leaves from below, and at night the lamp burns a
/// little brighter for a moment. It says that the change is over.
abstract final class R99Landing {
  /// How long the dust is in the air, in seconds.
  static const double _air = 0.75;

  static final List<_Mote> _motes = () {
    final random = math.Random(1999);
    return [
      for (var i = 0; i < 12; i++)
        _Mote(
          side: i.isEven ? -1 : 1,
          from: random.nextDouble() * 0.3,
          speed: 90 + 150 * random.nextDouble(),
          lift: 8 + 34 * random.nextDouble(),
          size: 1.1 + 1.5 * random.nextDouble(),
          late: 0.05 * random.nextDouble(),
        ),
    ];
  }();

  /// Paints it on a canvas in pixels of the plate, for an object of [build].
  static void paint(
    Canvas canvas,
    R99Build build,
    R99Give give, {
    required Brightness brightness,
  }) {
    if (brightness == Brightness.dark) _flare(canvas, give);
    canvas.save();
    if (build.overhang.isNotEmpty) {
      final edge = build.overhang, bottom = R99Reel.plate.height;
      canvas.clipPath(
        Path()..addPolygon([
          Offset(0, bottom),
          Offset(0, edge.first.dy),
          ...edge,
          Offset(R99Reel.plate.width, edge.last.dy),
          Offset(R99Reel.plate.width, bottom),
        ], true),
      );
    }
    _ground(canvas, build, give, brightness);
    canvas.restore();
  }

  /// The shadow and the dust, where the object stands.
  static void _ground(
    Canvas canvas,
    R99Build build,
    R99Give give,
    Brightness brightness,
  ) {
    final (left, right) = build.feet;
    final pressed = give.body();
    if (pressed > 0.01) {
      // A circle that is pressed flat, so that it fades on all sides.
      const flat = 0.09;
      final wide = (right - left) * 0.62;
      final shadow = Rect.fromCircle(center: Offset.zero, radius: wide);
      canvas
        ..save()
        ..translate((left + right) / 2, build.ground)
        ..scale(1, flat)
        ..drawRect(
          shadow,
          Paint()
            ..shader = RadialGradient(
              colors: [
                Color.fromRGBO(0, 0, 0, math.min(0.32, 0.26 * pressed)),
                Color.fromRGBO(0, 0, 0, math.min(0.26, 0.21 * pressed)),
                const Color(0x00000000),
              ],
              stops: const [0, 0.72, 1],
            ).createShader(shadow),
        )
        ..restore();
    }
    final t = give.sinceLanding, force = give.force;
    if (t < 0 || t > _air) return;
    final dust = brightness == Brightness.dark
        ? const Color(0xFFE2C49C)
        : const Color(0xFFFFF8E6);
    for (final mote in _motes) {
      final age = (t - mote.late) / _air;
      if (age <= 0 || age >= 1) continue;
      final way = mote.speed * 0.22 * (1 - math.exp(-age * _air / 0.22));
      final foot = mote.side < 0 ? left : right;
      final inwards = mote.from * (right - left) * 0.5;
      final at = Offset(
        foot + mote.side * (way - inwards),
        build.ground - 2 - mote.lift * math.sin(math.pi * math.sqrt(age)),
      );
      final seen = math.min(1.0, age * 12) * math.pow(1 - age, 1.4);
      canvas.drawCircle(
        at,
        mote.size,
        Paint()..color = dust.withValues(alpha: 0.5 * force * seen),
      );
    }
  }

  /// The pool of light on the wall, as `R99Lamplight` has it.
  static void _flare(Canvas canvas, R99Give give) {
    final t = give.sinceLanding;
    if (t < 0 || t > _air) return;
    final light = math.min(1.0, t / 0.05) * math.exp(-t / 0.17) * give.force;
    if (light < 0.01) return;
    const plate = R99Reel.plate;
    final pool = Rect.fromCircle(
      center: Offset(0.486 * plate.width, 0.428 * plate.height),
      radius: 0.15 * plate.width,
    );
    canvas.drawRect(
      pool,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            Color.fromRGBO(255, 178, 112, 0.075 * light),
            const Color(0x00000000),
          ],
        ).createShader(pool),
    );
  }
}

/// A grain of dust: from which side and how far below the object it leaves,
/// how fast, how high it goes and when. Lengths are pixels of the plate.
class _Mote {
  const _Mote({
    required this.side,
    required this.from,
    required this.speed,
    required this.lift,
    required this.size,
    required this.late,
  });

  final int side;
  final double from, speed, lift, size, late;
}
