import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/scheduler.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_hologram.dart';

/// What the room of 2077 and the way into it both paint, so that one can take
/// over from the other and nobody sees it.
abstract final class N77Picture {
  /// The time of the city, for a frame that is being made. It is the same
  /// wherever the city is shown.
  static double get secondsNow =>
      SchedulerBinding.instance.currentFrameTimeStamp.inMicroseconds /
      Duration.microsecondsPerSecond;

  /// How the thing turns while nobody does anything.
  static double turnAt(double seconds) => 0.12 + 0.2 * math.sin(seconds * 0.31);

  /// How bright the projector is when the thing is so far out of it.
  static double light(double rise) =>
      Curves.easeOut.transform((rise * 3).clamp(0.0, 1.0));

  /// The thing on the projector and the light it is made of. [rise] is how far
  /// it is out of the projector; for the rest see [N77Hologram.paint].
  static void thing(
    Canvas canvas,
    Rect frame, {
    required N77Hologram hologram,
    required N77Style style,
    required int from,
    int? to,
    required double share,
    required double rise,
    required Offset gaze,
    required double seconds,
    required double day,
    required double pixel,
  }) {
    // Light by night and ink by day; between the two there is nothing.
    final strength = (day - 0.5).abs() * 2;
    _beam(canvas, frame, style, gaze, rise * strength, day);
    hologram.paint(
      canvas,
      frame,
      from: from,
      to: to,
      share: share,
      turn: turnAt(seconds),
      gaze: gaze,
      seconds: seconds,
      strength: strength,
      day: day,
      pixel: pixel,
    );
  }

  /// The light in the air between the lens and the thing. By day it cannot be
  /// seen; there the thing throws a shadow on the lens.
  static void _beam(
    Canvas canvas,
    Rect frame,
    N77Style style,
    Offset gaze,
    double k,
    double day,
  ) {
    if (k <= 0) return;
    Offset at(double x, double y, [double z = 0]) =>
        N77Hologram.project((x, y, z), frame, gaze);
    if (day > 0.5) {
      final foot = Rect.fromPoints(at(-0.4, -0.07, -0.3), at(0.4, -0.07, 0.3));
      canvas.drawOval(
        foot,
        Paint()
          ..color = Color.fromRGBO(4, 62, 74, 0.42 * k)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, foot.height * 0.22),
      );
      return;
    }
    final foot = at(0, -0.07), top = at(0, 1.25);
    canvas.drawPath(
      Path()..addPolygon([
        at(-0.2, -0.07),
        at(-0.56, 1.25),
        at(0.56, 1.25),
        at(0.2, -0.07),
      ], true),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            style.signal.withValues(alpha: 0.2 * k),
            style.signal.withValues(alpha: 0.05 * k),
            style.signal.withValues(alpha: 0),
          ],
          stops: const [0, 0.4, 1],
        ).createShader(Rect.fromPoints(foot, top).inflate(1))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, frame.height * 0.008),
    );
  }

  /// Up close, or from afar, the wall ends before the screen does.
  static void ends(Canvas canvas, Rect frame, Rect whole, Color ground) {
    const long = 140.0;
    void end(Rect at, Alignment from, Alignment to) => canvas.drawRect(
      at,
      Paint()
        ..shader = LinearGradient(
          begin: from,
          end: to,
          colors: [ground, ground.withValues(alpha: 0)],
        ).createShader(at),
    );
    if (frame.left > 0) {
      end(
        Rect.fromLTRB(frame.left - 1, 0, frame.left + long, whole.bottom),
        Alignment.centerLeft,
        Alignment.centerRight,
      );
    }
    if (frame.right < whole.right) {
      end(
        Rect.fromLTRB(frame.right - long, 0, frame.right + 1, whole.bottom),
        Alignment.centerRight,
        Alignment.centerLeft,
      );
    }
    if (frame.bottom < whole.bottom) {
      // It is gone before the words begin.
      final low = math.min(long, frame.height * 0.3);
      final foot = frame.bottom - frame.height * 0.1;
      end(
        Rect.fromLTRB(0, foot - low, whole.right, foot),
        Alignment.bottomCenter,
        Alignment.topCenter,
      );
      canvas.drawRect(
        Rect.fromLTRB(0, foot - 0.5, whole.right, frame.bottom + 1),
        Paint()..color = ground,
      );
    }
  }
}
